from app.celery_app import celery_app
from app.db import get_conn
from app.providers.factory import get_rewrite_provider


EDITORIAL_ANGLES = [
    "Direct Breaking News angle: crisp, urgent, high-impact lead headline and factual reporting.",
    "Public Impact angle: highlight how this news directly affects common people, families, or citizens.",
    "Analytical Context angle: frame why this development matters and its broader significance.",
    "Social Viral Hook angle: scroll-stopping, engaging opening tailored for Instagram/Facebook readers.",
    "Sharp Editorial Summary angle: concise, fresh vocabulary, completely restructured sentences.",
]


@celery_app.task(
    name="app.tasks.rewriter.run_article_pipeline",
    bind=True,
    autoretry_for=(Exception,),
    retry_backoff=True,
    max_retries=2,
)
def run_article_pipeline(self, post_id: str, article_id: str) -> dict:
    try:
        with get_conn() as conn:
            post = conn.execute("SELECT * FROM generated_posts WHERE id = %s", (post_id,)).fetchone()
            article = conn.execute("SELECT * FROM raw_articles WHERE id = %s", (article_id,)).fetchone()
            brand = conn.execute("SELECT * FROM brand_settings WHERE key = 'default' LIMIT 1").fetchone()
            if not post or not article:
                raise ValueError(f"Missing post ({post_id}) or article ({article_id})")

            conn.execute(
                "UPDATE generated_posts SET status = 'rewriting', error_message = NULL, updated_at = NOW() WHERE id = %s",
                (post_id,),
            )

        version = int(post.get("version") or 1)
        angle = EDITORIAL_ANGLES[(version - 1) % len(EDITORIAL_ANGLES)]

        provider = get_rewrite_provider(post["ai_provider"])
        base_prompt = (
            brand["rewrite_system_prompt"]
            if brand and brand.get("rewrite_system_prompt")
            else "Rewrite clearly, factually, and concisely for digital news social media."
        )
        system_prompt = (
            f"{base_prompt}\n\n"
            f"REWRITE ATTEMPT #{version} — MANDATORY FRESH REFRAME:\n"
            f"- Editorial Angle: {angle}\n"
            "- Completely rephrase EVERY single field (category_badge, poster_headline, poster_subheadline, "
            "detailed_description, social_caption, and x_post_text) with fresh Malayalam vocabulary and new sentence structure.\n"
            "- NEVER copy-paste sentences verbatim from the scraped source.\n"
            "- ZERO mention of any original source, TV channel, newspaper, or website name."
        )
        copy = provider.rewrite(article["title"], article["body_text"], system_prompt)

        with get_conn() as conn:
            conn.execute(
                """
                UPDATE generated_posts
                SET ai_model = %s,
                    poster_headline = %s,
                    poster_subheadline = %s,
                    category_badge = %s,
                    detailed_description = %s,
                    social_caption = %s,
                    x_post_text = %s,
                    hashtags = %s,
                    status = 'ready',
                    error_message = NULL,
                    updated_at = NOW()
                WHERE id = %s
                """,
                (
                    copy.model_name,
                    copy.poster_headline,
                    copy.poster_subheadline,
                    copy.category_badge,
                    copy.detailed_description,
                    copy.social_caption,
                    copy.x_post_text,
                    copy.hashtags,
                    post_id,
                ),
            )

        return {"post_id": post_id, "status": "ready", "model": copy.model_name}
    except Exception as exc:
        with get_conn() as conn:
            conn.execute(
                "UPDATE generated_posts SET status = 'failed', error_message = %s, updated_at = NOW() WHERE id = %s",
                (str(exc)[:1000], post_id),
            )
        raise
