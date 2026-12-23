import hashlib
import html as html_lib
import re
from datetime import datetime, timezone
from urllib.parse import parse_qsl, urlencode, urlparse, urlunparse
import feedparser
import httpx
from bs4 import BeautifulSoup
from app.celery_app import celery_app
from app.config import settings
from app.crypto import decrypt_secret
from app.db import get_conn


def _normalize_url(url: str) -> str:
    parsed = urlparse(url.strip())
    query_pairs = [
        (k, v)
        for k, v in parse_qsl(parsed.query)
        if not k.lower().startswith("utm_") and k.lower() not in {"fbclid", "gclid", "ref"}
    ]
    return urlunparse(
        (parsed.scheme.lower(), parsed.netloc.lower(), parsed.path.rstrip("/"), "", urlencode(query_pairs), "")
    )


def _sha256(val: str) -> str:
    return hashlib.sha256(val.encode("utf-8")).hexdigest()


def _clean_text(html_or_text: str) -> str:
    if not html_or_text:
        return ""
    unescaped = html_lib.unescape(str(html_or_text))
    soup = BeautifulSoup(unescaped, "html.parser")
    text = soup.get_text(" ", strip=True)
    # Run once more in case of double-escaped entities like &lt;p&gt;
    if "<" in text and ">" in text:
        text = BeautifulSoup(text, "html.parser").get_text(" ", strip=True)
    return re.sub(r"\s+", " ", html_lib.unescape(text)).strip()


def _is_likely_image_url(url: str | None) -> bool:
    if not url or not url.startswith(("http://", "https://")):
        return False
    low = url.lower().split("?", 1)[0]
    bad_markers = (".html", ".htm", ".mp4", ".m3u8", ".mp3", "dailymotion.com/player", "youtube.com/embed")
    if any(b in url.lower() for b in bad_markers):
        return False
    good_exts = (".jpg", ".jpeg", ".png", ".webp", ".gif", ".avif")
    return low.endswith(good_exts) or "image" in url.lower() or "img" in url.lower() or "media" in url.lower() or "static" in url.lower()


def _extract_img_from_html(html_text: str) -> str | None:
    if not html_text:
        return None
    soup = BeautifulSoup(html_lib.unescape(html_text), "html.parser")
    for img in soup.find_all("img", src=True):
        src = img["src"].strip()
        if _is_likely_image_url(src):
            return src
    return None


def _fetch_og_image(article_url: str) -> str | None:
    try:
        r = httpx.get(
            article_url,
            timeout=6.0,
            follow_redirects=True,
            headers={"User-Agent": "Mozilla/5.0 PK24-NewsBot/1.0"},
        )
        if r.status_code != 200:
            return None
        soup = BeautifulSoup(r.text, "html.parser")
        for prop in ("og:image", "twitter:image"):
            tag = soup.find("meta", attrs={"property": prop}) or soup.find("meta", attrs={"name": prop})
            if tag and tag.get("content") and _is_likely_image_url(tag["content"].strip()):
                return tag["content"].strip()
    except Exception:
        return None
    return None


def _fetch_rss(url: str) -> list[dict]:
    resp = httpx.get(url, timeout=20.0, follow_redirects=True, headers={"User-Agent": "Mozilla/5.0 PK24-NewsBot/1.0"})
    resp.raise_for_status()
    parsed = feedparser.parse(resp.content)
    items = []
    for entry in parsed.entries[:25]:
        link = getattr(entry, "link", "") or ""
        title = _clean_text(getattr(entry, "title", ""))
        if not link or not title:
            continue
        encoded_html = ""
        if getattr(entry, "content", None):
            encoded_html = entry.content[0].get("value", "") or ""
        raw_summary = getattr(entry, "summary", "") or getattr(entry, "description", "") or ""
        chosen_html = encoded_html if len(encoded_html) > len(raw_summary) else raw_summary
        body = _clean_text(chosen_html)

        # Pick only real image URLs (skip Dailymotion/YouTube HTML player embeds)
        candidates: list[str] = []
        for mc in getattr(entry, "media_content", None) or []:
            if mc.get("url"):
                candidates.append(str(mc["url"]))
        for mt in getattr(entry, "media_thumbnail", None) or []:
            if mt.get("url"):
                candidates.append(str(mt["url"]))
        for enc in getattr(entry, "enclosures", None) or []:
            if enc.get("href"):
                candidates.append(str(enc["href"]))

        media_url = next((c for c in candidates if _is_likely_image_url(c)), None)
        if not media_url:
            media_url = _extract_img_from_html(encoded_html) or _extract_img_from_html(raw_summary)
        if not media_url:
            media_url = _fetch_og_image(link)

        pub_dt = None
        if getattr(entry, "published_parsed", None):
            pub_dt = datetime(*entry.published_parsed[:6], tzinfo=timezone.utc)

        items.append(
            {
                "external_id": getattr(entry, "id", None) or link,
                "title": title,
                "body_text": body,
                "media_url": media_url,
                "source_url": link,
                "published_at": pub_dt,
            }
        )
    return items


def _fetch_html_og(url: str) -> list[dict]:
    resp = httpx.get(url, timeout=20.0, follow_redirects=True, headers={"User-Agent": "PK24-NewsBot/1.0"})
    resp.raise_for_status()
    soup = BeautifulSoup(resp.text, "html.parser")

    def meta_val(prop: str) -> str:
        tag = soup.find("meta", attrs={"property": prop}) or soup.find("meta", attrs={"name": prop})
        return tag.get("content", "").strip() if tag and tag.get("content") else ""

    title = meta_val("og:title") or (soup.title.string.strip() if soup.title and soup.title.string else "")
    desc = meta_val("og:description") or meta_val("description")
    image = meta_val("og:image") or None
    if not title:
        return []
    return [
        {
            "external_id": url,
            "title": title,
            "body_text": desc,
            "media_url": image,
            "source_url": url,
            "published_at": datetime.now(timezone.utc),
        }
    ]


def _fetch_facebook_page(page_id_or_url: str, token: str) -> list[dict]:
    """Fetches posts + full_picture images from a Facebook Page via Meta Graph API."""
    base = f"https://graph.facebook.com/{settings.meta_graph_version}"
    raw = page_id_or_url.strip().rstrip("/")
    page_ref = raw.split("/")[-1].split("?")[0] if "facebook.com" in raw.lower() else raw
    resp = httpx.get(
        f"{base}/{page_ref}/posts",
        params={
            "fields": "id,message,story,full_picture,permalink_url,created_time",
            "limit": 15,
            "access_token": token,
        },
        timeout=20.0,
    )
    resp.raise_for_status()
    items = []
    for p in resp.json().get("data", []):
        text = _clean_text(p.get("message") or p.get("story") or "")
        if not text:
            continue
        title = text.split("\n", 1)[0][:140].strip()
        pub_dt = None
        if p.get("created_time"):
            try:
                pub_dt = datetime.fromisoformat(p["created_time"].replace("Z", "+00:00"))
            except Exception:
                pub_dt = datetime.now(timezone.utc)
        items.append(
            {
                "external_id": p.get("id") or p.get("permalink_url"),
                "title": title,
                "body_text": text,
                "media_url": p.get("full_picture"),
                "source_url": p.get("permalink_url") or f"https://www.facebook.com/{p.get('id')}",
                "published_at": pub_dt or datetime.now(timezone.utc),
            }
        )
    return items


def _fetch_instagram_account(my_ig_id: str, target_handle_or_url: str, token: str) -> list[dict]:
    """Fetches recent IG posts (caption + image) via own account /media or Business Discovery."""
    base = f"https://graph.facebook.com/{settings.meta_graph_version}"
    raw = target_handle_or_url.strip().rstrip("/")
    handle = raw.split("/")[-1].lstrip("@").split("?")[0] if raw else ""

    # If handle is empty or equals connected account ID, read own media directly
    if not handle or handle == my_ig_id:
        resp = httpx.get(
            f"{base}/{my_ig_id}/media",
            params={
                "fields": "id,caption,media_type,media_url,thumbnail_url,permalink,timestamp",
                "limit": 15,
                "access_token": token,
            },
            timeout=20.0,
        )
        resp.raise_for_status()
        media_list = resp.json().get("data", [])
    else:
        fields = f"business_discovery.username({handle}){{media.limit(15){{id,caption,media_type,media_url,thumbnail_url,permalink,timestamp}}}}"
        resp = httpx.get(
            f"{base}/{my_ig_id}",
            params={"fields": fields, "access_token": token},
            timeout=20.0,
        )
        resp.raise_for_status()
        media_list = (
            resp.json().get("business_discovery", {}).get("media", {}).get("data", [])
        )

    items = []
    for m in media_list:
        caption = _clean_text(m.get("caption") or "")
        if not caption:
            continue
        media_url = m.get("media_url") if m.get("media_type") != "VIDEO" else (m.get("thumbnail_url") or m.get("media_url"))
        title = caption.split("\n", 1)[0][:140].strip()
        pub_dt = None
        if m.get("timestamp"):
            try:
                pub_dt = datetime.fromisoformat(m["timestamp"].replace("Z", "+00:00"))
            except Exception:
                pub_dt = datetime.now(timezone.utc)
        items.append(
            {
                "external_id": m.get("id") or m.get("permalink"),
                "title": title,
                "body_text": caption,
                "media_url": media_url,
                "source_url": m.get("permalink") or f"https://www.instagram.com/p/{m.get('id')}/",
                "published_at": pub_dt or datetime.now(timezone.utc),
            }
        )
    return items


@celery_app.task(name="app.tasks.scraper.refresh_all_sources", bind=True)
def refresh_all_sources(self, job_id: str) -> dict:
    with get_conn() as conn:
        conn.execute(
            "UPDATE jobs SET status = 'running', started_at = COALESCE(started_at, NOW()), updated_at = NOW() WHERE id = %s",
            (job_id,),
        )
        sources = conn.execute(
            "SELECT id, name, platform, source_mode, url FROM sources WHERE is_active = TRUE ORDER BY name ASC"
        ).fetchall()
        accounts_rows = conn.execute(
            "SELECT platform, remote_account_id, access_token_enc FROM social_accounts WHERE is_active = TRUE ORDER BY updated_at DESC"
        ).fetchall()

    meta_accounts: dict[str, dict] = {}
    for row in accounts_rows:
        p = row["platform"]
        if p not in meta_accounts:
            try:
                meta_accounts[p] = {
                    "id": row["remote_account_id"],
                    "token": decrypt_secret(row["access_token_enc"]),
                }
            except Exception:
                pass

    inserted = 0
    processed = 0
    failed = 0

    for src in sources:
        processed += 1
        try:
            mode = src["source_mode"]
            platform = (src.get("platform") or "website").lower()
            if platform == "facebook" and mode != "rss" and "facebook" in meta_accounts:
                items = _fetch_facebook_page(src["url"], meta_accounts["facebook"]["token"])
            elif platform == "instagram" and mode != "rss" and "instagram" in meta_accounts:
                ig = meta_accounts["instagram"]
                items = _fetch_instagram_account(ig["id"], src["url"], ig["token"])
            elif mode == "rss":
                items = _fetch_rss(src["url"])
            elif mode == "html":
                items = _fetch_html_og(src["url"])
            else:
                items = _fetch_rss(src["url"])

            with get_conn() as conn:
                for item in items:
                    norm_url = _normalize_url(item["source_url"])
                    content_hash = _sha256(f"{src['id']}|{norm_url}")
                    title_hash = _sha256(item["title"].lower().strip())
                    cur = conn.execute(
                        """
                        INSERT INTO raw_articles
                          (source_id, external_id, title, body_text, media_url, source_url, content_hash, title_hash, published_at, status)
                        VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, 'pending')
                        ON CONFLICT (content_hash) DO NOTHING
                        """,
                        (
                            src["id"],
                            item["external_id"],
                            item["title"],
                            item["body_text"],
                            item["media_url"],
                            item["source_url"],
                            content_hash,
                            title_hash,
                            item["published_at"],
                        ),
                    )
                    if cur.rowcount and cur.rowcount > 0:
                        inserted += 1

                conn.execute(
                    "UPDATE sources SET last_fetched_at = NOW(), last_error = NULL, updated_at = NOW() WHERE id = %s",
                    (src["id"],),
                )
        except Exception as exc:
            failed += 1
            with get_conn() as conn:
                conn.execute(
                    "UPDATE sources SET last_error = %s, updated_at = NOW() WHERE id = %s",
                    (str(exc)[:500], src["id"]),
                )

        with get_conn() as conn:
            conn.execute(
                "UPDATE jobs SET processed_items = %s, failed_items = %s, updated_at = NOW() WHERE id = %s",
                (processed, failed, job_id),
            )

    final_status = "completed" if failed == 0 else ("partial" if failed < len(sources) else "failed")
    with get_conn() as conn:
        conn.execute(
            """
            UPDATE jobs
            SET status = %s,
                total_items = %s,
                processed_items = %s,
                failed_items = %s,
                meta_json = jsonb_build_object('inserted_articles', %s),
                finished_at = NOW(),
                updated_at = NOW()
            WHERE id = %s
            """,
            (final_status, len(sources), processed, failed, inserted, job_id),
        )

    return {"job_id": job_id, "status": final_status, "inserted": inserted, "failed": failed}
