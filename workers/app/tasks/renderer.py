import base64
import html
import json
from pathlib import Path
import httpx
from playwright.sync_api import sync_playwright
from app.celery_app import celery_app
from app.config import settings
from app.db import get_conn
from app.storage import upload_bytes

TEMPLATE_PATH = Path(__file__).resolve().parent.parent / "templates" / "poster_base.html"


def _compute_headline_size(text: str, width: int) -> int:
    length = len(text or "")
    base = 62 if width >= 1080 else 52
    if length > 75:
        return base - 14
    if length > 50:
        return base - 6
    return base


def _fetch_image_bytes(url: str | None) -> tuple[bytes, str]:
    """Downloads image server-side (rewriting public /media/ URL to internal Docker S3 when possible)."""
    if not url or not url.startswith(("http://", "https://")):
        return b"", ""
    try:
        fetch_url = url
        if "/media/" in url and settings.s3_endpoint:
            rel = url.split("/media/", 1)[1]
            fetch_url = f"{settings.s3_endpoint.rstrip('/')}/{rel}"
        r = httpx.get(
            fetch_url,
            timeout=15.0,
            follow_redirects=True,
            headers={"User-Agent": "Mozilla/5.0 PK24-Renderer/1.0"},
        )
        if r.status_code != 200 or not r.content:
            return b"", ""
        ct = r.headers.get("content-type", "image/jpeg").split(";", 1)[0]
        if not ct.startswith("image/"):
            return b"", ""
        return r.content, ct
    except Exception:
        return b"", ""


def _analyze_subject_framing(img_bytes: bytes, content_type: str, headline: str) -> dict:
    """
    Uses Gemini Vision to locate the primary person / face(s) in the original news photo
    so the 4:5 (1080x1350) poster frames their full face cleanly without cropping or covering it.
    """
    default = {
        "focus_x_pct": 50,
        "focus_y_pct": 20,
        "zoom": 1.0,
        "scrim_strength": 0.90,
        "poster_prompt": f"4:5 social media editorial news poster featuring the subject of: {headline[:100]}",
    }
    if not img_bytes or not settings.gemini_api_key:
        return default

    try:
        from google import genai
        from google.genai import types

        client = genai.Client(api_key=settings.gemini_api_key)
        prompt = (
            "You are a senior social media art director composing a 4:5 vertical (1080x1350) news poster.\n"
            "Inspect this original news photo carefully and locate the main person/face(s) "
            "(if it is a split/collage photo, focus on the sharpest, clearest human face).\n"
            "Return STRICT JSON ONLY with keys:\n"
            "- focus_x_pct: integer 0-100 (horizontal % center of the main person's face)\n"
            "- focus_y_pct: integer 0-100 (vertical % center of the main person's face/head, prefer upper portion so text at bottom does not cover the face)\n"
            "- zoom: number 1.0 to 1.45 (use >1.0 if the face is small or part of a busy wide collage)\n"
            "- scrim_strength: number 0.80 to 0.96 (darkness of bottom gradient scrim for legible white text)\n"
            "- poster_prompt: concise description of how the person/subject should be framed for the 4:5 Prime Kerala 24x7 poster\n\n"
            f"Headline context: {headline[:160]}"
        )
        resp = client.models.generate_content(
            model=settings.gemini_rewrite_model,
            contents=[
                types.Part.from_bytes(data=img_bytes, mime_type=content_type or "image/jpeg"),
                prompt,
            ],
            config=types.GenerateContentConfig(response_mime_type="application/json"),
        )
        raw = (resp.text or "{}").strip()
        if raw.startswith("```"):
            raw = raw.split("```", 2)[1]
            if raw.startswith("json"):
                raw = raw[4:]
        data = json.loads(raw.strip())
        return {
            "focus_x_pct": max(0, min(100, int(data.get("focus_x_pct", 50)))),
            "focus_y_pct": max(0, min(100, int(data.get("focus_y_pct", 20)))),
            "zoom": max(1.0, min(1.5, float(data.get("zoom", 1.0)))),
            "scrim_strength": max(0.75, min(0.98, float(data.get("scrim_strength", 0.90)))),
            "poster_prompt": str(data.get("poster_prompt", default["poster_prompt"]))[:500],
        }
    except Exception:
        return default


@celery_app.task(
    name="app.tasks.renderer.render_poster",
    bind=True,
    autoretry_for=(Exception,),
    retry_backoff=True,
    max_retries=2,
)
def render_poster(self, post_id: str) -> dict:
    try:
        with get_conn() as conn:
            post = conn.execute(
                """
                SELECT gp.*, a.media_url AS orig_media_url
                FROM generated_posts gp
                JOIN raw_articles a ON a.id = gp.raw_article_id
                WHERE gp.id = %s
                """,
                (post_id,),
            ).fetchone()
            brand = conn.execute("SELECT * FROM brand_settings WHERE key = 'default' LIMIT 1").fetchone()
            if not post:
                raise ValueError(f"Post {post_id} not found")
            tmpl = None
            if post.get("template_id"):
                tmpl = conn.execute(
                    "SELECT width, height FROM poster_templates WHERE id = %s",
                    (post["template_id"],),
                ).fetchone()

            conn.execute(
                "UPDATE generated_posts SET status = 'rendering', error_message = NULL, updated_at = NOW() WHERE id = %s",
                (post_id,),
            )

        width = tmpl["width"] if tmpl else 1080
        height = tmpl["height"] if tmpl else 1350
        brand_name = "PRIME KERALA 24x7"
        primary_color = (brand or {}).get("primary_color") or "#0B132B"
        accent_color = (brand or {}).get("accent_color") or "#E11D48"
        logo_url = (brand or {}).get("logo_url")

        if logo_url:
            lbytes, lct = _fetch_image_bytes(logo_url)
            logo_src = (
                f"data:{lct};base64,{base64.b64encode(lbytes).decode('ascii')}" if lbytes else logo_url
            )
            logo_html = f'<img src="{html.escape(logo_src)}" alt="{html.escape(brand_name)}" />'
        else:
            logo_html = (
                '<div class="brand-wordmark">'
                'PRIME KERALA <span style="background:#E11D48;padding:4px 10px;border-radius:6px;margin-left:6px;">24x7</span>'
                "</div>"
            )

        # Prefer AI background if explicitly generated; otherwise use original news photo
        img_bytes, img_ct = _fetch_image_bytes(post.get("orig_media_url"))
        if not img_bytes:
            img_bytes, img_ct = _fetch_image_bytes(post.get("bg_image_url"))

        bg_data_uri = (
            f"data:{img_ct};base64,{base64.b64encode(img_bytes).decode('ascii')}" if img_bytes else ""
        )

        headline = post.get("poster_headline") or ""
        subheadline = post.get("poster_subheadline") or ""
        badge = post.get("category_badge") or "പ്രധാന വാർത്ത"

        # AI face/subject smart framing for 4:5 (1080x1350) poster!
        framing = _analyze_subject_framing(img_bytes, img_ct, headline)
        fx = framing["focus_x_pct"]
        fy = framing["focus_y_pct"]
        zoom = framing["zoom"]
        scrim = framing["scrim_strength"]

        raw_html = TEMPLATE_PATH.read_text(encoding="utf-8")
        # Replace canvas background sizing/positioning with smart AI subject framing
        custom_img_css = (
            f'.hero-smart {{ position:absolute; inset:0; width:{width}px; height:{int(height * 0.78)}px; '
            f'object-fit:cover; object-position:{fx}% {fy}%; transform:scale({zoom}); transform-origin:{fx}% {fy}%; }}'
        )
        rendered_html = (
            raw_html.replace("{{WIDTH}}", str(width))
            .replace("{{HEIGHT}}", str(height))
            .replace("{{PRIMARY_COLOR}}", html.escape(primary_color))
            .replace("{{ACCENT_COLOR}}", html.escape(accent_color))
            .replace('background-image: url("{{BG_IMAGE_URL}}");', "background: #0B132B;")
            .replace("{{LOGO_HTML}}", logo_html)
            .replace("{{CATEGORY_BADGE}}", html.escape(badge))
            .replace("{{HEADLINE_SIZE}}", str(_compute_headline_size(headline, width)))
            .replace("{{HEADLINE}}", html.escape(headline))
            .replace("{{SUBHEADLINE}}", html.escape(subheadline))
            .replace("{{BRAND_NAME}}", html.escape(brand_name))
            .replace("{{SOURCE_TAG}}", "primekerala24x7")
            .replace("</style>", f"{custom_img_css}\n.scrim {{ background: linear-gradient(180deg, rgba(11,19,43,0.45) 0%, rgba(11,19,43,0.06) 28%, rgba(11,19,43,0.42) 52%, rgba(11,19,43,{scrim}) 72%, rgba(7,11,24,1.0) 100%) !important; }}\n</style>")
            .replace('<div class="canvas">', f'<div class="canvas">' + (f'<img class="hero-smart" src="{bg_data_uri}" />' if bg_data_uri else ""))
        )

        with sync_playwright() as p:
            browser = p.chromium.launch(args=["--no-sandbox", "--disable-dev-shm-usage"])
            try:
                page = browser.new_page(viewport={"width": width, "height": height}, device_scale_factor=1)
                page.set_content(rendered_html, wait_until="load")
                page.evaluate("() => document.fonts.ready")
                png_bytes = page.screenshot(type="png", full_page=False)
            finally:
                browser.close()

        poster_url = upload_bytes(f"posters/{post_id}-v{post['version']}.png", png_bytes, "image/png")

        # Save BOTH the final 4:5 poster URL and the AI framing prompt to PostgreSQL!
        with get_conn() as conn:
            conn.execute(
                """
                UPDATE generated_posts
                SET final_poster_url = %s,
                    image_prompt = %s,
                    status = 'ready',
                    error_message = NULL,
                    updated_at = NOW()
                WHERE id = %s
                """,
                (poster_url, framing["poster_prompt"], post_id),
            )

        return {
            "post_id": post_id,
            "final_poster_url": poster_url,
            "framing": framing,
        }
    except Exception as exc:
        with get_conn() as conn:
            conn.execute(
                "UPDATE generated_posts SET status = 'failed', error_message = %s, updated_at = NOW() WHERE id = %s",
                (str(exc)[:1000], post_id),
            )
        raise
