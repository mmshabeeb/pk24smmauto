import base64
import html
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


def _fetch_as_data_uri(url: str | None) -> str:
    """Downloads image server-side and embeds as base64 data URI so Chromium never fails on CORS/DNS."""
    if not url or not url.startswith(("http://", "https://")):
        return ""
    try:
        # Rewrite public /media/ URL to internal Docker S3 endpoint when possible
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
            return ""
        ct = r.headers.get("content-type", "image/jpeg").split(";", 1)[0]
        if not ct.startswith("image/"):
            return ""
        b64 = base64.b64encode(r.content).decode("ascii")
        return f"data:{ct};base64,{b64}"
    except Exception:
        return ""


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
            logo_data = _fetch_as_data_uri(logo_url) or logo_url
            logo_html = f'<img src="{html.escape(logo_data)}" alt="{html.escape(brand_name)}" />'
        else:
            logo_html = (
                '<div class="brand-wordmark">'
                'PRIME KERALA <span style="background:#E11D48;padding:4px 10px;border-radius:6px;margin-left:6px;">24x7</span>'
                "</div>"
            )

        # Prefer generated AI background; fallback to original news photo — embedded as base64!
        bg_data_uri = _fetch_as_data_uri(post.get("bg_image_url"))
        if not bg_data_uri:
            bg_data_uri = _fetch_as_data_uri(post.get("orig_media_url"))

        headline = post.get("poster_headline") or ""
        subheadline = post.get("poster_subheadline") or ""
        badge = post.get("category_badge") or "പ്രധാന വാർത്ത"

        raw_html = TEMPLATE_PATH.read_text(encoding="utf-8")
        rendered_html = (
            raw_html.replace("{{WIDTH}}", str(width))
            .replace("{{HEIGHT}}", str(height))
            .replace("{{PRIMARY_COLOR}}", html.escape(primary_color))
            .replace("{{ACCENT_COLOR}}", html.escape(accent_color))
            .replace("{{BG_IMAGE_URL}}", bg_data_uri)
            .replace("{{LOGO_HTML}}", logo_html)
            .replace("{{CATEGORY_BADGE}}", html.escape(badge))
            .replace("{{HEADLINE_SIZE}}", str(_compute_headline_size(headline, width)))
            .replace("{{HEADLINE}}", html.escape(headline))
            .replace("{{SUBHEADLINE}}", html.escape(subheadline))
            .replace("{{BRAND_NAME}}", html.escape(brand_name))
            .replace("{{SOURCE_TAG}}", "primekerala24x7")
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

        with get_conn() as conn:
            conn.execute(
                """
                UPDATE generated_posts
                SET final_poster_url = %s,
                    status = 'ready',
                    error_message = NULL,
                    updated_at = NOW()
                WHERE id = %s
                """,
                (poster_url, post_id),
            )

        return {"post_id": post_id, "final_poster_url": poster_url, "has_bg": bool(bg_data_uri)}
    except Exception as exc:
        with get_conn() as conn:
            conn.execute(
                "UPDATE generated_posts SET status = 'failed', error_message = %s, updated_at = NOW() WHERE id = %s",
                (str(exc)[:1000], post_id),
            )
        raise
