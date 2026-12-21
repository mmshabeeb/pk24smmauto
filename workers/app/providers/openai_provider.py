import base64
import json
from openai import OpenAI
from app.config import settings
from app.providers.base import (
    ImagePromptSpec,
    ImageProvider,
    NO_TEXT_CONSTRAINT,
    RewriteProvider,
    RewrittenCopy,
)


class OpenAIRewriteProvider(RewriteProvider):
    def __init__(self) -> None:
        self.client = OpenAI(api_key=settings.openai_api_key)
        self.model = settings.openai_rewrite_model

    def rewrite(self, title: str, body_text: str, system_prompt: str) -> RewrittenCopy:
        resp = self.client.chat.completions.create(
            model=self.model,
            response_format={"type": "json_object"},
            messages=[
                {
                    "role": "system",
                    "content": (
                        f"{system_prompt}\nReturn STRICT JSON with keys: poster_headline, "
                        "poster_subheadline, category_badge, detailed_description (2-4 paragraphs original Malayalam report), "
                        "social_caption, x_post_text (max 275 chars), hashtags (array of strings)."
                    ),
                },
                {"role": "user", "content": f"Headline: {title}\n\nBody:\n{body_text[:4000]}"},
            ],
        )
        data = json.loads(resp.choices[0].message.content or "{}")
        caption = str(data.get("social_caption", ""))
        return RewrittenCopy(
            poster_headline=str(data.get("poster_headline", title)),
            poster_subheadline=str(data.get("poster_subheadline", "")),
            category_badge=str(data.get("category_badge", "പ്രധാന വാർത്ത"))[:40],
            detailed_description=str(data.get("detailed_description", "") or caption),
            social_caption=caption,
            x_post_text=str(data.get("x_post_text", ""))[:280],
            hashtags=list(data.get("hashtags", [])),
            model_name=self.model,
        )

    def build_image_prompt(self, headline: str, summary: str) -> ImagePromptSpec:
        resp = self.client.chat.completions.create(
            model=self.model,
            response_format={"type": "json_object"},
            messages=[
                {
                    "role": "system",
                    "content": (
                        "Return STRICT JSON describing a clean editorial news background with keys: "
                        "subject, setting, mood_lighting, composition, full_prompt. "
                        f"CRITICAL RULE: {NO_TEXT_CONSTRAINT}"
                    ),
                },
                {"role": "user", "content": f"Headline: {headline}\nSummary: {summary[:1000]}"},
            ],
        )
        data = json.loads(resp.choices[0].message.content or "{}")
        full_prompt = f"{data.get('full_prompt', headline)}. {NO_TEXT_CONSTRAINT}"
        return ImagePromptSpec(
            subject=str(data.get("subject", "")),
            setting=str(data.get("setting", "")),
            mood_lighting=str(data.get("mood_lighting", "")),
            composition=str(data.get("composition", "")),
            full_prompt=full_prompt,
        )


class OpenAIImageProvider(ImageProvider):
    def __init__(self) -> None:
        self.client = OpenAI(api_key=settings.openai_api_key)
        self.model = settings.openai_image_model

    def generate_background(self, prompt: str, width: int, height: int) -> bytes:
        size = "1024x1536" if height > width else "1024x1024"
        res = self.client.images.generate(
            model=self.model,
            prompt=prompt,
            size=size,
            n=1,
        )
        b64 = res.data[0].b64_json
        if not b64:
            raise RuntimeError("OpenAI image response did not include b64_json")
        return base64.b64decode(b64)
