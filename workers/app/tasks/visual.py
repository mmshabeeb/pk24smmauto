from app.celery_app import celery_app
from app.db import get_conn
from app.providers.factory import get_image_provider, get_rewrite_provider
from app.storage import upload_bytes


@celery_app.task(
    name="app.tasks.visual.generate_background_and_render",
    bind=True,
    autoretry_for=(Exception,),
    retry_backoff=True,
    max_retries=2,
)
def generate_background_and_render(self, post_id: str, reuse_prompt: bool = False) -> dict:
    try:
        with get_conn() as conn:
            post = conn.execute("SELECT * FROM generated_posts WHERE id = %s", (post_id,)).fetchone()
            if not post:
                raise ValueError(f"Post {post_id} not found")
            tmpl = None
            if post.get("template_id"):
                tmpl = conn.execute(
                    "SELECT width, height FROM poster_templates WHERE id = %s",
                    (post["template_id"],),
                ).fetchone()
            conn.execute(
                "UPDATE generated_posts SET status = 'imaging', error_message = NULL, updated_at = NOW() WHERE id = %s",
                (post_id,),
            )

        width = tmpl["width"] if tmpl else 1080
        height = tmpl["height"] if tmpl else 1350

        prompt_text = post.get("image_prompt") or ""
        if not reuse_prompt or not prompt_text:
            rw_provider = get_rewrite_provider(post["ai_provider"])
            spec = rw_provider.build_image_prompt(
                post.get("poster_headline") or "",
                post.get("poster_subheadline") or post.get("social_caption") or "",
            )
            prompt_text = spec.full_prompt

        img_provider = get_image_provider(post["image_provider"])
        try:
            bg_bytes = img_provider.generate_background(prompt_text, width, height)
        except Exception:
            # Graceful fallback to verified free keyless Pollinations Image if paid/Imagen model returns 404/quota error
            from app.providers.free_providers import PollinationsImageProvider
            bg_bytes = PollinationsImageProvider().generate_background(prompt_text, width, height)
        bg_url = upload_bytes(f"backgrounds/{post_id}-v{post['version']}.png", bg_bytes, "image/png")

        with get_conn() as conn:
            conn.execute(
                """
                UPDATE generated_posts
                SET image_prompt = %s,
                    bg_image_url = %s,
                    status = 'rendering',
                    updated_at = NOW()
                WHERE id = %s
                """,
                (prompt_text, bg_url, post_id),
            )

        celery_app.send_task(
            "app.tasks.renderer.render_poster",
            kwargs={"post_id": post_id},
            queue="render",
        )
        return {"post_id": post_id, "bg_image_url": bg_url}
    except Exception as exc:
        with get_conn() as conn:
            conn.execute(
                "UPDATE generated_posts SET status = 'failed', error_message = %s, updated_at = NOW() WHERE id = %s",
                (str(exc)[:1000], post_id),
            )
        raise
