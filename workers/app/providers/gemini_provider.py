import json
from google import genai
from google.genai import types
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
        text = text.split("```", 2)[1]
        if text.startswith("json"):
            text = text[4:]
    return json.loads(text.strip())


class GeminiRewriteProvider(RewriteProvider):
    def __init__(self) -> None:
        self.client = genai.Client(api_key=settings.gemini_api_key)
        self.model = settings.gemini_rewrite_model

    def rewrite(self, title: str, body_text: str, system_prompt: str) -> RewrittenCopy:
        prompt = (
            f"{system_prompt}\n\n"
            "CRITICAL: Rewrite completely in original Malayalam with ZERO reference or attribution "
            "to any original news outlet, channel, or website.\n\n"
            "Return STRICT JSON with keys:\n"
            "- poster_headline (punchy short Malayalam headline for poster)\n"
            "- poster_subheadline (brief 1-line context)\n"
            "- category_badge (short Malayalam badge e.g. 'പ്രധാന വാർത്ത')\n"
            "- detailed_description (detailed 2-4 paragraph original Malayalam news report for Facebook/Instagram/Threads)\n"
            "- social_caption (engaging Malayalam social caption with call to follow Prime Kerala 24x7)\n"
            "- x_post_text (max 275 chars)\n"
            "- hashtags (array of strings)\n\n"
            f"Original Headline: {title}\n"
            f"Original Body: {body_text[:4000]}"
        )
        resp = self.client.models.generate_content(
            model=self.model,
            contents=prompt,
            config=types.GenerateContentConfig(
                response_mime_type="application/json",
                temperature=0.85,
            ),
        )
        data = _extract_json(resp.text or "{}")
        caption = str(data.get("social_caption", ""))
        detailed = str(data.get("detailed_description", "") or caption)
        return RewrittenCopy(
            poster_headline=str(data.get("poster_headline", title)),
            poster_subheadline=str(data.get("poster_subheadline", "")),
            category_badge=str(data.get("category_badge", "പ്രധാന വാർത്ത"))[:40],
            detailed_description=detailed,
            social_caption=caption,
            x_post_text=str(data.get("x_post_text", ""))[:280],
            hashtags=list(data.get("hashtags", [])),
            model_name=self.model,
        )

    def build_image_prompt(self, headline: str, summary: str) -> ImagePromptSpec:
        prompt = (
            "Analyze this news story and return STRICT JSON describing a clean, symbolic editorial "
            "background visual with keys: subject, setting, mood_lighting, composition, full_prompt. "
            f"CRITICAL RULE: {NO_TEXT_CONSTRAINT}\n\n"
            f"Headline: {headline}\nSummary: {summary[:1000]}"
        )
        resp = self.client.models.generate_content(
            model=self.model,
            contents=prompt,
            config=types.GenerateContentConfig(
                response_mime_type="application/json",
                temperature=0.85,
            ),
        )
        data = _extract_json(resp.text or "{}")
        full_prompt = f"{data.get('full_prompt', headline)}. {NO_TEXT_CONSTRAINT}"
        return ImagePromptSpec(
            subject=str(data.get("subject", "")),
            setting=str(data.get("setting", "")),
            mood_lighting=str(data.get("mood_lighting", "")),
            composition=str(data.get("composition", "")),
            full_prompt=full_prompt,
        )


class GeminiImageProvider(ImageProvider):
    def __init__(self) -> None:
        self.client = genai.Client(api_key=settings.gemini_api_key)
        self.model = settings.gemini_image_model

    def generate_background(self, prompt: str, width: int, height: int) -> bytes:
        aspect = "3:4" if height > width else "1:1"
        result = self.client.models.generate_images(
            model=self.model,
            prompt=prompt,
            config=types.GenerateImagesConfig(
                number_of_images=1,
                aspect_ratio=aspect,
                output_mime_type="image/png",
            ),
        )
        return result.generated_images[0].image.image_bytes
