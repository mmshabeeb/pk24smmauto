import json
from urllib.parse import quote
import httpx
from app.config import settings
from app.providers.base import (
    ImagePromptSpec,
    ImageProvider,
    NO_TEXT_CONSTRAINT,
    RewriteProvider,
    RewrittenCopy,
)


def _extract_json(raw: str) -> dict:
    text = raw.strip()
    if text.startswith("```"):
        parts = text.split("```")
        text = parts[1] if len(parts) > 1 else text
        if text.startswith("json"):
            text = text[4:]
    return json.loads(text.strip())


class OpenAICompatibleRewriteProvider(RewriteProvider):
    """Works with Groq (free tier), OpenRouter (:free models), and Mistral."""

    def __init__(self, endpoint: str, api_key: str, model: str, label: str) -> None:
        self.endpoint = endpoint
        self.api_key = api_key
        self.model = model
        self.label = label

    def rewrite(self, title: str, body_text: str, system_prompt: str) -> RewrittenCopy:
        resp = httpx.post(
            self.endpoint,
            headers={"Authorization": f"Bearer {self.api_key}", "Content-Type": "application/json"},
            json={
                "model": self.model,
                "messages": [
                    {
                        "role": "system",
                        "content": (
                            f"{system_prompt}\nReturn STRICT JSON ONLY with keys: poster_headline, "
                            "poster_subheadline, category_badge, social_caption, x_post_text, hashtags."
                        ),
                    },
                    {"role": "user", "content": f"Headline: {title}\n\nBody:\n{body_text[:4000]}"},
                ],
            },
            timeout=30.0,
        )
        resp.raise_for_status()
        content = resp.json()["choices"][0]["message"]["content"]
        data = _extract_json(content)
        caption = str(data.get("social_caption", ""))
        return RewrittenCopy(
            poster_headline=str(data.get("poster_headline", title)),
            poster_subheadline=str(data.get("poster_subheadline", "")),
            category_badge=str(data.get("category_badge", "പ്രധാന വാർത്ത"))[:40],
            detailed_description=str(data.get("detailed_description", "") or caption),
            social_caption=caption,
            x_post_text=str(data.get("x_post_text", ""))[:280],
            hashtags=list(data.get("hashtags", [])),
            model_name=f"{self.label}:{self.model}",
        )

    def build_image_prompt(self, headline: str, summary: str) -> ImagePromptSpec:
        full_prompt = (
            f"Editorial news background depicting the theme of '{headline[:100]}'. "
            f"Dramatic studio lighting, deep navy and crimson grading, clean lower third. {NO_TEXT_CONSTRAINT}"
        )
        return ImagePromptSpec(
            subject=headline[:90],
            setting="Editorial newsroom / Kerala context",
            mood_lighting="Cinematic dramatic news lighting",
            composition="Negative space at lower third for headline",
            full_prompt=full_prompt,
        )


class PollinationsRewriteProvider(RewriteProvider):
    """Keyless free text API discovered via free-api-discovery."""

    def rewrite(self, title: str, body_text: str, system_prompt: str) -> RewrittenCopy:
        resp = httpx.post(
            "https://text.pollinations.ai/",
            json={
                "model": "openai",
                "jsonMode": True,
                "messages": [
                    {
                        "role": "system",
                        "content": (
                            f"{system_prompt}\nReturn STRICT JSON ONLY with keys: poster_headline, "
                            "poster_subheadline, category_badge, social_caption, x_post_text, hashtags."
                        ),
                    },
                    {"role": "user", "content": f"Headline: {title}\n\nBody:\n{body_text[:3500]}"},
                ],
            },
            timeout=30.0,
        )
        resp.raise_for_status()
        data = _extract_json(resp.text)
        caption = str(data.get("social_caption", ""))
        return RewrittenCopy(
            poster_headline=str(data.get("poster_headline", title)),
            poster_subheadline=str(data.get("poster_subheadline", "")),
            category_badge=str(data.get("category_badge", "പ്രധാന വാർത്ത"))[:40],
            detailed_description=str(data.get("detailed_description", "") or caption),
            social_caption=caption,
            x_post_text=str(data.get("x_post_text", ""))[:280],
            hashtags=list(data.get("hashtags", [])),
            model_name="pollinations-free",
        )

    def build_image_prompt(self, headline: str, summary: str) -> ImagePromptSpec:
        full_prompt = (
            f"Editorial news background depicting the theme of '{headline[:100]}'. "
            f"Dramatic atmospheric lighting, clean darker lower third for typography. {NO_TEXT_CONSTRAINT}"
        )
        return ImagePromptSpec(
            subject=headline[:90],
            setting="Modern editorial scene",
            mood_lighting="Dramatic lighting",
            composition="Lower third negative space",
            full_prompt=full_prompt,
        )


class PollinationsImageProvider(ImageProvider):
    """Keyless free image API verified live (HTTP 200 image/jpeg)."""

    def generate_background(self, prompt: str, width: int, height: int) -> bytes:
        full = f"{prompt}. {NO_TEXT_CONSTRAINT}"
        url = f"https://image.pollinations.ai/prompt/{quote(full)}?width={width}&height={height}&nologo=true"
        resp = httpx.get(url, timeout=45.0, follow_redirects=True, headers={"User-Agent": "Mozilla/5.0"})
        resp.raise_for_status()
        return resp.content
