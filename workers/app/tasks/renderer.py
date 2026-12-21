import base64
import html
import io
import json
import os
from pathlib import Path
import httpx
from PIL import Image
from playwright.sync_api import sync_playwright
from app.celery_app import celery_app
from app.config import settings
from app.db import get_conn
from app.storage import upload_bytes

TEMPLATE_PATH = Path(__file__).resolve().parent.parent / "templates" / "poster_base.html"
ENABLE_LOCAL_CUTOUT = os.getenv("ENABLE_LOCAL_CUTOUT", "true").lower() == "true"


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


def _detect_face_opencv(img_bytes: bytes) -> dict | None:
    """
    100% FREE local CPU face detection via OpenCV Haar Cascade (~50ms, zero API cost).
    Returns exact face center (%) and smart zoom for a 4:5 (1080x1350) poster.
    """
    if not img_bytes:
        return None
    try:
        import cv2
        import numpy as np

        arr = np.frombuffer(img_bytes, dtype=np.uint8)
        img = cv2.imdecode(arr, cv2.IMREAD_COLOR)
        if img is None:
            return None
        h, w = img.shape[:2]
        gray = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY)
        cascade_path = cv2.data.haarcascades + "haarcascade_frontalface_default.xml"
        detector = cv2.CascadeClassifier(cascade_path)
        faces = detector.detectMultiScale(gray, scaleFactor=1.1, minNeighbors=5, minSize=(40, 40))
        if len(faces) == 0:
            return None

        # Pick the largest face (primary person in the news photo)
        x, y, fw, fh = max(faces, key=lambda f: f[2] * f[3])
        cx_pct = int(max(0, min(100, round(((x + fw / 2.0) / w) * 100))))
        cy_pct = int(max(0, min(100, round(((y + fh * 0.45) / h) * 100))))
        face_area_ratio = (fw * fh) / float(max(1, w * h))
        zoom = 1.28 if face_area_ratio < 0.04 else (1.15 if face_area_ratio < 0.09 else 1.0)
        return {
            "focus_x_pct": cx_pct,
            "focus_y_pct": cy_pct,
            "zoom": zoom,
            "scrim_strength": 0.92,
            "engine": "local-opencv",
            "poster_prompt": f"4:5 PK24 poster centered on detected person (local OpenCV face at {cx_pct}%,{cy_pct}%)",
        }
    except Exception:
        return None


def _cutout_person_local(img_bytes: bytes) -> bytes | None:
    """
    100% FREE local CPU person cutout using rembg lightweight u2netp (~4.5MB).
    Returns transparent PNG bytes if successful, else None (graceful fallback).
    """
    if not ENABLE_LOCAL_CUTOUT or not img_bytes:
        return None
    try:
        from rembg import new_session, remove

        session = new_session("u2netp")
        out = remove(img_bytes, session=session)
        # Sanity check output is valid non-empty image
        pil_img = Image.open(io.BytesIO(out)).convert("RGBA")
        if pil_img.getbbox() is None:
            return None
        return out
    except Exception:
        return None


def _analyze_subject_framing(img_bytes: bytes, content_type: str, headline: str) -> dict:
    """
    Smart framing priority (lowest cost first):
      1. Local OpenCV face detection (FREE, ~50ms on CPU, zero API quota)
      2. Gemini Vision fallback (only if OpenCV detects no face and GEMINI_API_KEY is set)
      3. Upper-portrait default (50%, 20%)
    """
    local_res = _detect_face_opencv(img_bytes)
    if local_res:
        return local_res

    default = {
        "focus_x_pct": 50,
        "focus_y_pct": 20,
        "zoom": 1.0,
        "scrim_strength": 0.92,
        "engine": "default-portrait",
        "poster_prompt": f"4:5 social media editorial news poster featuring the subject of: {headline[:100]}",
    }
    if not img_bytes or not settings.gemini_api_key:
        return default

    try:
        from google import genai
        from google.genai import types

        client = genai.Client(api_key=settings.gemini_api_key)
        prompt = (
            "Locate the main person/face in this news photo for a 4:5 vertical (1080x1350) poster.\n"
            "Return STRICT JSON ONLY with keys: focus_x_pct (0-100), focus_y_pct (0-100), "
            "zoom (1.0-1.45), scrim_strength (0.80-0.96), poster_prompt."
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
            "scrim_strength": max(0.75, min(0.98, float(data.get("scrim_strength", 0.92)))),
            "engine": "gemini-vision-fallback",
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

        img_bytes, img_ct = _fetch_image_bytes(post.get("orig_media_url"))
        if not img_bytes:
            img_bytes, img_ct = _fetch_image_bytes(post.get("bg_image_url"))

        headline = post.get("poster_headline") or ""
        subheadline = post.get("poster_subheadline") or ""
        badge = post.get("category_badge") or "പ്രധാന വാർത്ത"

        # 1. Free local OpenCV face detection (fallback to Gemini Vision only if needed)
        framing = _analyze_subject_framing(img_bytes, img_ct, headline)
        fx = framing["focus_x_pct"]
        fy = framing["focus_y_pct"]
        zoom = framing["zoom"]
        scrim = framing["scrim_strength"]

        # 2. Optional free local rembg (u2netp) person cutout composited over PK24 news backdrop
        cutout_bytes = _cutout_person_local(img_bytes) if img_bytes else None
        if cutout_bytes:
            hero_data_uri = f"data:image/png;base64,{base64.b64encode(cutout_bytes).decode('ascii')}"
            hero_css = (
                f".canvas {{ background: radial-gradient(circle at 75% 24%, #9F1239 0%, #1E293B 42%, #0B132B 100%) !important; }}"
                f".hero-smart {{ position:absolute; left:50%; top:36px; transform:translateX(-50%); "
                f"max-width:{int(width * 0.96)}px; max-height:{int(height * 0.72)}px; width:auto; height:auto; "
                f"object-fit:contain; filter: drop-shadow(0 20px 38px rgba(0,0,0,0.65)); }}"
            )
            framing["engine"] = f"{framing['engine']}+rembg-u2netp"
        else:
            hero_data_uri = (
                f"data:{img_ct};base64,{base64.b64encode(img_bytes).decode('ascii')}" if img_bytes else ""
            )
            hero_css = (
                f".hero-smart {{ position:absolute; inset:0; width:{width}px; height:{int(height * 0.78)}px; "
                f"object-fit:cover; object-position:{fx}% {fy}%; transform:scale({zoom}); transform-origin:{fx}% {fy}%; }}"
            )

        raw_html = TEMPLATE_PATH.read_text(encoding="utf-8")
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
            .replace(
                "</style>",
                f"{hero_css}\n.scrim {{ background: linear-gradient(180deg, rgba(11,19,43,0.40) 0%, rgba(11,19,43,0.04) 28%, rgba(11,19,43,0.38) 54%, rgba(11,19,43,{scrim}) 74%, rgba(7,11,24,1.0) 100%) !important; }}\n</style>",
            )
            .replace(
                '<div class="canvas">',
                '<div class="canvas">' + (f'<img class="hero-smart" src="{hero_data_uri}" />' if hero_data_uri else ""),
            )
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
                    image_prompt = %s,
                    status = 'ready',
                    error_message = NULL,
                    updated_at = NOW()
                WHERE id = %s
                """,
                (poster_url, f"[{framing['engine']}] {framing['poster_prompt']}", post_id),
            )

        return {"post_id": post_id, "final_poster_url": poster_url, "framing": framing}
    except Exception as exc:
        with get_conn() as conn:
            conn.execute(
                "UPDATE generated_posts SET status = 'failed', error_message = %s, updated_at = NOW() WHERE id = %s",
                (str(exc)[:1000], post_id),
            )
        raise
