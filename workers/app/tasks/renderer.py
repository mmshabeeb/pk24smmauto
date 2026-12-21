import html
from pathlib import Path
from playwright.sync_api import sync_playwright
from app.celery_app import celery_app
from app.db import get_conn
from app.storage import upload_bytes

TEMPLATE_PATH = Path(__file__).resolve().parent.parent / "templates" / "poster_base.html"


def _compute_headline_size(text: str, width: int) -> int:
    length = len(text or "")
    base = 64 if width >= 1080 else 54
    if length > 75:
        return base - 16
    if length > 50:
        return base - 8
    return base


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
                SELECT gp.*, s.name AS source_name
                FROM generated_posts gp
                JOIN raw_articles a ON a.id = gp.raw_article_id
                JOIN sources s ON s.id = a.source_id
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
        brand_name = (brand or {}).get("brand_name") or "PK24 News"
        primary_color = (brand or {}).get("primary_color") or "#0B132B"
        accent_color = (brand or {}).get("accent_color") or "#E11D48"
        logo_url = (brand or {}).get("logo_url")

        if logo_url:
            logo_html = f'<img src="{html.escape(logo_url)}" alt="{html.escape(brand_name)}" />'
        else:
            logo_html = f'<div class="brand-wordmark">{html.escape(brand_name)}</div>'

        headline = post.get("poster_headline") or ""
        subheadline = post.get("poster_subheadline") or ""
        badge = post.get("category_badge") or "BREAKING"
        bg_url = post.get("bg_image_url") or ""

        raw_html = TEMPLATE_PATH.read_text(encoding="utf-8")
        rendered_html = (
            raw_html.replace("{{WIDTH}}", str(width))
            .replace("{{HEIGHT}}", str(height))
            .replace("{{PRIMARY_COLOR}}", html.escape(primary_color))
            .replace("{{ACCENT_COLOR}}", html.escape(accent_color))
            .replace("{{BG_IMAGE_URL}}", html.escape(bg_url))
            .replace("{{LOGO_HTML}}", logo_html)
            .replace("{{CATEGORY_BADGE}}", html.escape(badge))
            .replace("{{HEADLINE_SIZE}}", str(_compute_headline_size(headline, width)))
            .replace("{{HEADLINE}}", html.escape(headline))
            .replace("{{SUBHEADLINE}}", html.escape(subheadline))
            .replace("{{BRAND_NAME}}", html.escape(brand_name))
            .replace("{{SOURCE_TAG}}", html.escape(f"via {post.get('source_name') or 'PK24'}"))
        )

        with sync_playwright() as p:
            browser = p.chromium.launch(args=["--no-sandbox", "--disable-dev-shm-usage"])
            try:
                page = browser.new_page(viewport={"width": width, "height": height}, device_scale_factor=1)
                page.set_content(rendered_html, wait_until="networkidle")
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

        return {"post_id": post_id, "final_poster_url": poster_url}
    except Exception as exc:
        with get_conn() as conn:
            conn.execute(
                "UPDATE generated_posts SET status = 'failed', error_message = %s, updated_at = NOW() WHERE id = %s",
                (str(exc)[:1000], post_id),
            )
        raise
