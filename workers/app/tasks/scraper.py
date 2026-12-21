import hashlib
import re
from datetime import datetime, timezone
from urllib.parse import parse_qsl, urlencode, urlparse, urlunparse
import feedparser
import httpx
from bs4 import BeautifulSoup
from app.celery_app import celery_app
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
    soup = BeautifulSoup(html_or_text, "html.parser")
    return re.sub(r"\s+", " ", soup.get_text(" ", strip=True)).strip()


def _extract_img_from_html(html_text: str) -> str | None:
    if not html_text:
        return None
    soup = BeautifulSoup(html_text, "html.parser")
    img = soup.find("img", src=True)
    if img and img["src"].startswith(("http://", "https://")):
        return img["src"].strip()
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
        media_url = None
        if getattr(entry, "media_content", None):
            media_url = entry.media_content[0].get("url")
        elif getattr(entry, "media_thumbnail", None):
            media_url = entry.media_thumbnail[0].get("url")
        elif getattr(entry, "enclosures", None):
            media_url = entry.enclosures[0].get("href")
        if not media_url:
            media_url = _extract_img_from_html(encoded_html) or _extract_img_from_html(raw_summary)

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

    inserted = 0
    processed = 0
    failed = 0

    for src in sources:
        processed += 1
        try:
            mode = src["source_mode"]
            if mode == "rss":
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
