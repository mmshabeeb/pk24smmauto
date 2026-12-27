import uuid
import httpx
from app.celery_app import celery_app
from app.config import settings
from app.crypto import decrypt_secret
from app.db import get_conn


def _raise_with_body(resp: httpx.Response, label: str) -> None:
    if resp.status_code >= 400:
        raise RuntimeError(f"{label} HTTP {resp.status_code}: {resp.text[:500]}")


def _publish_meta_instagram(account_id: str, token: str, image_url: str, caption: str) -> tuple[str, str]:
    base = f"https://graph.facebook.com/{settings.meta_graph_version}"
    c_resp = httpx.post(
        f"{base}/{account_id}/media",
        data={"image_url": image_url, "caption": caption, "access_token": token},
        timeout=30.0,
    )
    _raise_with_body(c_resp, "Instagram media create")
    creation_id = c_resp.json()["id"]

    p_resp = httpx.post(
        f"{base}/{account_id}/media_publish",
        data={"creation_id": creation_id, "access_token": token},
        timeout=30.0,
    )
    _raise_with_body(p_resp, "Instagram media publish")
    remote_id = p_resp.json()["id"]
    return remote_id, f"https://www.instagram.com/p/{remote_id}/"


def _publish_meta_facebook(page_id: str, token: str, image_url: str, caption: str) -> tuple[str, str]:
    base = f"https://graph.facebook.com/{settings.meta_graph_version}"
    # Fetch poster bytes locally and upload directly via multipart (immune to Meta URL crawler 400 errors)
    img_bytes = b""
    if image_url:
        try:
            dl_url = image_url
            if "/media/" in image_url and settings.s3_endpoint:
                rel = image_url.split("/media/", 1)[1]
                dl_url = f"{settings.s3_endpoint.rstrip('/')}/{rel}"
            dl = httpx.get(dl_url, timeout=20.0, follow_redirects=True)
            if dl.status_code == 200 and dl.content:
                img_bytes = dl.content
        except Exception:
            img_bytes = b""

    if img_bytes:
        resp = httpx.post(
            f"{base}/{page_id}/photos",
            data={"caption": caption, "access_token": token},
            files={"source": ("pk24-poster.png", img_bytes, "image/png")},
            timeout=45.0,
        )
    else:
        resp = httpx.post(
            f"{base}/{page_id}/photos",
            data={"url": image_url, "caption": caption, "access_token": token},
            timeout=30.0,
        )
    _raise_with_body(resp, "Facebook photo publish")
    data = resp.json()
    remote_id = data.get("post_id") or data["id"]
    return remote_id, f"https://www.facebook.com/{remote_id}"


def _publish_threads(user_id: str, token: str, image_url: str, caption: str) -> tuple[str, str]:
    base = "https://graph.threads.net/v1.0"
    c_resp = httpx.post(
        f"{base}/{user_id}/threads",
        data={"media_type": "IMAGE", "image_url": image_url, "text": caption[:500], "access_token": token},
        timeout=30.0,
    )
    _raise_with_body(c_resp, "Threads create")
    creation_id = c_resp.json()["id"]

    p_resp = httpx.post(
        f"{base}/{user_id}/threads_publish",
        data={"creation_id": creation_id, "access_token": token},
        timeout=30.0,
    )
    _raise_with_body(p_resp, "Threads publish")
    remote_id = p_resp.json()["id"]
    return remote_id, f"https://www.threads.net/@pk24/post/{remote_id}"


def _publish_x(token: str, text: str) -> tuple[str, str]:
    # X API v2 text post (attach media_ids once OAuth 1.0a/v2 media upload credentials are configured)
    resp = httpx.post(
        "https://api.x.com/2/tweets",
        headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"},
        json={"text": text[:280]},
        timeout=30.0,
    )
    resp.raise_for_status()
    tweet_id = resp.json()["data"]["id"]
    return tweet_id, f"https://x.com/i/web/status/{tweet_id}"


@celery_app.task(
    name="app.tasks.publisher.publish_to_platform",
    bind=True,
    autoretry_for=(Exception,),
    retry_backoff=True,
    max_retries=2,
)
def publish_to_platform(self, publish_log_id: str, post_id: str, platform: str) -> dict:
    try:
        with get_conn() as conn:
            conn.execute(
                "UPDATE publish_logs SET status = 'publishing', attempts = attempts + 1, updated_at = NOW() WHERE id = %s",
                (publish_log_id,),
            )
            post = conn.execute("SELECT * FROM generated_posts WHERE id = %s", (post_id,)).fetchone()
            account = conn.execute(
                "SELECT * FROM social_accounts WHERE platform = %s AND is_active = TRUE ORDER BY updated_at DESC LIMIT 1",
                (platform,),
            ).fetchone()

        if not post:
            raise ValueError(f"Post {post_id} not found")

        base_desc = post.get("detailed_description") or post.get("social_caption") or post.get("poster_headline") or ""
        caption = post.get("social_caption") or base_desc
        tags = " ".join(post.get("hashtags") or [])
        full_caption = f"{base_desc}\n\n{tags}".strip() if platform in ("facebook", "instagram", "threads") else f"{caption}\n\n{tags}".strip()
        x_text = post.get("x_post_text") or caption[:275]
        image_url = post.get("final_poster_url") or ""

        if not account:
            raise ValueError(
                f"No connected active {platform.upper()} account found. "
                "Publishing is restricted to your connected accounts only — add it in Settings → Social Media Accounts."
            )

        if settings.publish_dry_run:
            remote_id = f"dryrun-{platform}-{uuid.uuid4().hex[:8]}"
            remote_url = f"https://dryrun.local/{platform}/{remote_id}"
        else:
            token = decrypt_secret(account["access_token_enc"])
            acc_id = account["remote_account_id"]
            if platform == "instagram":
                remote_id, remote_url = _publish_meta_instagram(acc_id, token, image_url, full_caption)
            elif platform == "facebook":
                remote_id, remote_url = _publish_meta_facebook(acc_id, token, image_url, full_caption)
            elif platform == "threads":
                remote_id, remote_url = _publish_threads(acc_id, token, image_url, full_caption)
            elif platform == "x":
                remote_id, remote_url = _publish_x(token, x_text)
            else:
                raise ValueError(f"Unsupported platform: {platform}")

        with get_conn() as conn:
            conn.execute(
                """
                UPDATE publish_logs
                SET status = 'published',
                    remote_post_id = %s,
                    remote_url = %s,
                    error_message = NULL,
                    published_at = NOW(),
                    updated_at = NOW()
                WHERE id = %s
                """,
                (remote_id, remote_url, publish_log_id),
            )
            conn.execute(
                "UPDATE generated_posts SET status = 'published', updated_at = NOW() WHERE id = %s",
                (post_id,),
            )

        return {"publish_log_id": publish_log_id, "platform": platform, "remote_url": remote_url}
    except Exception as exc:
        with get_conn() as conn:
            conn.execute(
                "UPDATE publish_logs SET status = 'failed', error_message = %s, updated_at = NOW() WHERE id = %s",
                (str(exc)[:1000], publish_log_id),
            )
        raise
