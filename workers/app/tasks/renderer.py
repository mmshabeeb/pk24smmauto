import base64
import html
import io
import os
from datetime import datetime, timezone, timedelta
from pathlib import Path
import httpx
from PIL import Image, ImageFilter
from playwright.sync_api import sync_playwright
from app.celery_app import celery_app
from app.config import settings
from app.db import get_conn
from app.storage import upload_bytes

TEMPLATE_PATH = Path(__file__).resolve().parent.parent / "templates" / "poster_base.html"
FONTS_DIR = Path(__file__).resolve().parent.parent / "templates" / "fonts"
LOGO_PATH = Path(__file__).resolve().parent.parent / "templates" / "assets" / "pk24_official_logo.png"
ENABLE_LOCAL_CUTOUT = os.getenv("ENABLE_LOCAL_CUTOUT", "true").lower() == "true"
IST = timezone(timedelta(hours=5, minutes=30))


def _build_embedded_fonts_css() -> str:
    """Base64-embeds Prime Kerala Sans TTFs so Playwright never falls back to system fonts under about:blank."""
    specs = [
        ("PK24Headline", "PrimeKeralaSans-Headline.ttf", "100 900"),
        ("PK24HeadlineWide", "PrimeKeralaSans-HeadlineWide.ttf", "100 900"),
        ("PK24Body", "PrimeKeralaSans-Bold.ttf", "100 900"),
        ("PK24Regular", "PrimeKeralaSans-Regular.ttf", "100 900"),
    ]
    blocks: list[str] = []
    for family, filename, weight in specs:
        fpath = FONTS_DIR / filename
        if not fpath.exists():
            continue
        b64 = base64.b64encode(fpath.read_bytes()).decode("ascii")
        blocks.append(
            f'@font-face {{ font-family: "{family}"; '
            f'src: url("data:font/ttf;base64,{b64}") format("truetype"); '
            f'font-weight: {weight}; font-style: normal; font-display: block; }}'
        )
    return "\n".join(blocks)


EMBEDDED_FONTS_CSS = _build_embedded_fonts_css()


def _compute_headline_size(text: str, width: int) -> int:
    length = len(text or "")
    if length > 78:
        return 52
    if length > 56:
        return 60
    if length > 40:
        return 68
    return 76


def _build_layout_override_css(layout: dict | None, canvas_width: int = 1080) -> str:
    """Translates interactive Flutter editor layout_json into exact CSS rules for all 7 layers."""
    if not isinstance(layout, dict) or not layout:
        return ""
    rules: list[str] = []
    selector_map = {
        "glow": ".glow-orb",
        "beam": ".beam",
        "beam2": ".beam-secondary",
        "slice3": ".slice-accent",
        "dots": ".dots",
        "dots2": ".dots-strip",
        "frame": ".corner-frame",
        "logo": ".pk-logo-wrap",
        "date": ".date-wrap",
        "kicker": ".kicker",
        "headline": ".headline",
        "attrib": ".attrib-row",
        "subcard": ".sub-card",
        "hero": ".hero-cutout, .hero-photo",
    }
    z_index_map = {
        "glow": 1,
        "beam": 2,
        "beam2": 2,
        "slice3": 2,
        "dots": 3,
        "dots2": 3,
        "frame": 3,
        "hero": 4,
        "logo": 20,
        "date": 20,
        "kicker": 15,
        "headline": 16,
        "attrib": 17,
        "subcard": 18,
    }
    bg_keys = ("glow", "beam", "beam2", "slice3", "dots", "dots2", "frame")
    for key, sel in selector_map.items():
        cfg = layout.get(key)
        if not isinstance(cfg, dict):
            continue
        decls: list[str] = [f"z-index: {z_index_map.get(key, 10)} !important;"]
        if cfg.get("visible") is False:
            decls.append("display: none !important;")
        else:
            if key in bg_keys:
                decls.append("display: block !important;")
            x = cfg.get("x")
            y = cfg.get("y")
            scale = max(0.25, float(cfg.get("scale", 1.0) or 1.0))
            rotation = float(cfg.get("rotation", 0.0) or 0.0)
            opacity = cfg.get("opacity", 1.0)
            fs = cfg.get("font_size")
            mw = cfg.get("max_width")
            if x is not None and y is not None:
                fx = float(x)
                fy = float(y)
                decls.append(
                    f"position: fixed !important; left: {fx:.1f}px !important; top: {fy:.1f}px !important; "
                    "right: auto !important; bottom: auto !important; margin: 0 !important;"
                )
            else:
                fx = 0.0
            decls.append(
                f"transform: scale({scale:.3f}) rotate({rotation:.1f}deg) !important; "
                "transform-origin: top left !important;"
            )
            if opacity is not None:
                decls.append(f"opacity: {max(0.05, min(1.0, float(opacity))):.3f} !important;")
            if fs is not None and key in ("kicker", "headline", "attrib", "subcard"):
                decls.append(f"font-size: {float(fs):.1f}px !important;")
            if key in ("kicker", "headline", "attrib", "subcard"):
                ff = cfg.get("font_family")
                if ff in ("PK24Headline", "PK24HeadlineWide", "PK24Body", "PK24Regular"):
                    decls.append(f'font-family: "{ff}", "Noto Sans Malayalam", sans-serif !important;')
                if "bold" in cfg:
                    decls.append(f"font-weight: {'800' if cfg['bold'] else '400'} !important;")
                if "italic" in cfg:
                    decls.append(f"font-style: {'italic' if cfg['italic'] else 'normal'} !important;")
                align = cfg.get("align")
                if align in ("left", "center", "right", "justify"):
                    decls.append(f"text-align: {align} !important;")
            if mw is not None and key in ("headline", "subcard"):
                # Prevent scaled text boxes from ever overflowing & clipping off the right canvas edge!
                avail = max(240.0, (canvas_width - max(0.0, fx) - 32.0) / scale)
                clamped_w = min(float(mw), avail)
                decls.append(
                    f"width: {clamped_w:.1f}px !important; max-width: {clamped_w:.1f}px !important; "
                    "white-space: normal !important; overflow-wrap: break-word !important;"
                )
            if key == "attrib":
                avail_attr = max(180.0, (canvas_width - max(0.0, fx) - 28.0) / scale)
                decls.append(f"max-width: {avail_attr:.1f}px !important; white-space: nowrap !important;")
            if key == "hero":
                if mw is not None:
                    decls.append(
                        f"width: {float(mw):.1f}px !important; max-width: none !important; "
                        "height: auto !important; max-height: none !important; object-fit: contain !important; object-position: top left !important;"
                    )
                ct = max(0.0, min(45.0, float(cfg.get("crop_top", 0) or 0)))
                cr = max(0.0, min(45.0, float(cfg.get("crop_right", 0) or 0)))
                cb = max(0.0, min(45.0, float(cfg.get("crop_bottom", 0) or 0)))
                cl = max(0.0, min(45.0, float(cfg.get("crop_left", 0) or 0)))
                if ct > 0 or cr > 0 or cb > 0 or cl > 0:
                    decls.append(f"clip-path: inset({ct:.1f}% {cr:.1f}% {cb:.1f}% {cl:.1f}%) !important;")
                b_top = bool(cfg.get("blend_top", False))
                b_bot = bool(cfg.get("blend_bottom", False))
                if b_top or b_bot:
                    s_top = "rgba(0,0,0,0) 0%, rgba(0,0,0,1) 28%" if b_top else "rgba(0,0,0,1) 0%"
                    s_bot = "rgba(0,0,0,1) 72%, rgba(0,0,0,0) 100%" if b_bot else "rgba(0,0,0,1) 100%"
                    mask_val = f"linear-gradient(to bottom, {s_top}, {s_bot})"
                    decls.append(f"mask-image: {mask_val} !important; -webkit-mask-image: {mask_val} !important;")
        if decls:
            rules.append(f"{sel} {{ {' '.join(decls)} }}")
    return "\n".join(rules)


def _highlight_tail_words(text: str, tail_count: int = 2) -> str:
    """Renders the iconic PK24 style: white lead words + coral-red final punch words."""
    words = (text or "").strip().split()
    if len(words) <= 2:
        return html.escape(text or "")
    split_at = max(1, len(words) - tail_count)
    head = html.escape(" ".join(words[:split_at]))
    tail = html.escape(" ".join(words[split_at:]))
    return f'{head} <span class="hl-red">{tail}</span>'


def _fetch_image_bytes(url: str | None) -> tuple[bytes, str]:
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
    """Detects prominent human face(s) via free local OpenCV Haar Cascade (~50ms CPU)."""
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
        faces = detector.detectMultiScale(gray, scaleFactor=1.1, minNeighbors=5, minSize=(45, 45))
        if len(faces) == 0:
            return None
        x, y, fw, fh = max(faces, key=lambda f: f[2] * f[3])
        area_ratio = (fw * fh) / float(max(1, w * h))
        cx_pct = int(max(0, min(100, round(((x + fw / 2.0) / w) * 100))))
        cy_pct = int(max(0, min(100, round(((y + fh * 0.45) / h) * 100))))
        return {
            "focus_x_pct": cx_pct,
            "focus_y_pct": cy_pct,
            "face_count": len(faces),
            "area_ratio": round(area_ratio, 4),
            "is_portrait": area_ratio >= 0.025 and len(faces) <= 2,
            "engine": "local-opencv",
        }
    except Exception:
        return None


def _cutout_person_local(img_bytes: bytes) -> bytes | None:
    """
    Free local CPU person cutout via rembg u2netp (~4.5MB) with strict QUALITY GATE:
    - Discards broken sliver masks (< 12% opaque) or failed removals (> 92% opaque)
    - Applies subtle Gaussian alpha feathering for smooth, natural portrait edges
    """
    if not ENABLE_LOCAL_CUTOUT or not img_bytes:
        return None
    try:
        import numpy as np
        from rembg import new_session, remove

        session = new_session("u2netp")
        out = remove(img_bytes, session=session)
        pil_img = Image.open(io.BytesIO(out)).convert("RGBA")
        alpha = np.array(pil_img.getchannel("A"))
        fg_ratio = float((alpha > 128).sum()) / float(max(1, alpha.size))

        # Quality gate: reject tiny random slivers (rockets, weapons) or un-removed scenes
        if fg_ratio < 0.12 or fg_ratio > 0.92:
            return None

        # Subtle edge feathering so cutout blends cleanly onto crimson PK24 backdrop
        feathered = pil_img.getchannel("A").filter(ImageFilter.GaussianBlur(radius=1.4))
        pil_img.putalpha(feathered)

        bbox = pil_img.getbbox()
        if bbox is None:
            return None
        cropped = pil_img.crop(bbox)
        buf = io.BytesIO()
        cropped.save(buf, format="PNG")
        return buf.getvalue()
    except Exception:
        return None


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

        now_ist = datetime.now(IST)
        date_day = now_ist.strftime("%d")
        date_month = now_ist.strftime("%b").upper()
        date_year = now_ist.strftime("%Y")

        headline = (post.get("poster_headline") or "").strip()
        subheadline = (post.get("poster_subheadline") or "").strip()
        badge = (post.get("category_badge") or "പ്രധാന വാർത്ത").strip()

        headline_html = _highlight_tail_words(headline, tail_count=2 if len(headline.split()) >= 4 else 1)
        sub_html = (
            f'<div class="sub-card">{_highlight_tail_words(subheadline[:140], tail_count=1)}</div>'
            if subheadline
            else ""
        )
        attrib_text = "PRIME KERALA 24x7"

        # Prefer AI-generated background if explicitly requested; otherwise use original news photo
        img_bytes, img_ct = _fetch_image_bytes(post.get("orig_media_url"))
        if not img_bytes:
            img_bytes, img_ct = _fetch_image_bytes(post.get("bg_image_url"))

        face = _detect_face_opencv(img_bytes)
        fx = face["focus_x_pct"] if face else 50
        fy = face["focus_y_pct"] if face else 22

        layout_dict = post.get("layout_json") if isinstance(post.get("layout_json"), dict) else {}
        hero_cfg = layout_dict.get("hero") if isinstance(layout_dict.get("hero"), dict) else {}
        attrib_cfg = layout_dict.get("attrib") if isinstance(layout_dict.get("attrib"), dict) else {}
        custom_attrib = str(attrib_cfg.get("text") or "").strip()
        if custom_attrib:
            attrib_text = custom_attrib

        # Remove BG (cutout) is OFF by default — enabled only when the user
        # toggles "Remove BG (Cutout)" ON in the Interactive Poster Layer Editor.
        want_remove_bg = bool(hero_cfg.get("remove_bg", False))

        clean_hero_url = None
        cutout_bytes = _cutout_person_local(img_bytes) if (img_bytes and want_remove_bg) else None

        if cutout_bytes:
            clean_hero_url = upload_bytes(f"cutouts/{post_id}-v{post['version']}.png", cutout_bytes, "image/png")
            data_uri = f"data:image/png;base64,{base64.b64encode(cutout_bytes).decode('ascii')}"
            hero_css = (
                ".hero-cutout { position: absolute; right: 0; bottom: 0; "
                "max-width: 680px; max-height: 700px; width: auto; height: 660px; "
                "object-fit: contain; object-position: bottom right; z-index: 8; "
                "filter: drop-shadow(-10px 10px 28px rgba(0,0,0,0.62)); }"
            )
            hero_img_tag = f'<img class="hero-cutout" src="{data_uri}" />'
            photo_fade_tag = ""
            engine_label = "portrait-cutout-pk24"
        elif img_bytes:
            clean_hero_url = post.get("bg_image_url") or post.get("orig_media_url")
            data_uri = f"data:{img_ct};base64,{base64.b64encode(img_bytes).decode('ascii')}"
            # When the user saves from the Layer Editor (hero_cfg present), skip the legacy
            # .photo-fade overlay curtain because it cuts across y=610 above the background
            # frame/slices/dots (z-index 1..3) and darkens the hero photo differently from the editor.
            # Editor-controlled Blend Top/Bottom uses CSS mask-image directly on .hero-photo.
            use_legacy_fade = not bool(hero_cfg)
            hero_css = (
                ".hero-photo { position: absolute; left: 0; right: 0; bottom: 0; "
                f"width: {width}px; height: 680px; object-fit: cover; object-position: {fx}% {fy}%; z-index: 4; }}"
                + (
                    ".photo-fade { position: absolute; left: 0; right: 0; bottom: 0; height: 680px; z-index: 5; pointer-events: none; "
                    "background: linear-gradient(180deg, rgba(30,3,5,0.0) 0%, rgba(30,3,5,0.68) 12%, rgba(30,3,5,0.18) 38%, rgba(12,1,2,0.0) 70%); }"
                    if use_legacy_fade
                    else ""
                )
            )
            hero_img_tag = f'<img class="hero-photo" src="{data_uri}" />'
            photo_fade_tag = '<div class="photo-fade"></div>' if use_legacy_fade else ""
            engine_label = "full-scene-blend-pk24"
        else:
            hero_css = ""
            hero_img_tag = ""
            photo_fade_tag = ""
            engine_label = "pk24-text-only"

        logo_data_uri = ""
        if LOGO_PATH.exists():
            logo_b64 = base64.b64encode(LOGO_PATH.read_bytes()).decode("ascii")
            logo_data_uri = f"data:image/png;base64,{logo_b64}"

        override_css = _build_layout_override_css(post.get("layout_json"), width)
        raw_html = TEMPLATE_PATH.read_text(encoding="utf-8")
        rendered_html = (
            raw_html.replace("{{WIDTH}}", str(width))
            .replace("{{HEIGHT}}", str(height))
            .replace("{{EMBEDDED_FONTS_CSS}}", EMBEDDED_FONTS_CSS)
            .replace("{{LOGO_DATA_URI}}", logo_data_uri)
            .replace("{{HERO_CSS}}", f"{hero_css}\n{override_css}")
            .replace("{{HERO_IMG_TAG}}", hero_img_tag)
            .replace("{{PHOTO_FADE_TAG}}", photo_fade_tag)
            .replace("{{DATE_DAY}}", date_day)
            .replace("{{DATE_MONTH}}", date_month)
            .replace("{{DATE_YEAR}}", date_year)
            .replace("{{CATEGORY_BADGE}}", html.escape(badge))
            .replace("{{HEADLINE_SIZE}}", str(_compute_headline_size(headline, width)))
            .replace("{{HEADLINE_HTML}}", headline_html)
            .replace("{{ATTRIB_TEXT}}", html.escape(attrib_text))
            .replace("{{SUBHEADLINE_HTML}}", sub_html)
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
                    bg_image_url = COALESCE(%s, bg_image_url),
                    image_prompt = %s,
                    status = 'ready',
                    error_message = NULL,
                    updated_at = NOW()
                WHERE id = %s
                """,
                (poster_url, clean_hero_url, f"[{engine_label}] PK24 Signature 4:5 poster", post_id),
            )

        return {"post_id": post_id, "final_poster_url": poster_url, "engine": engine_label}
    except Exception as exc:
        with get_conn() as conn:
            conn.execute(
                "UPDATE generated_posts SET status = 'failed', error_message = %s, updated_at = NOW() WHERE id = %s",
                (str(exc)[:1000], post_id),
            )
        raise
