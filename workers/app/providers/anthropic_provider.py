import json
import anthropic
from app.config import settings
from app.providers.base import (
    ImagePromptSpec,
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


class AnthropicRewriteProvider(RewriteProvider):
    def __init__(self) -> None:
        self.client = anthropic.Anthropic(api_key=settings.anthropic_api_key)
        self.model = settings.anthropic_rewrite_model

    def rewrite(self, title: str, body_text: str, system_prompt: str) -> RewrittenCopy:
        msg = self.client.messages.create(
            model=self.model,
            max_tokens=1200,
            system=(
                f"{system_prompt}\nReturn ONLY valid JSON with keys: poster_headline, "
                "poster_subheadline, category_badge, detailed_description (2-4 paragraphs original Malayalam report), "
                "social_caption, x_post_text (max 275 chars), hashtags (array of strings)."
            ),
            messages=[
                {"role": "user", "content": f"Headline: {title}\n\nBody:\n{body_text[:4000]}"},
            ],
        )
        data = _extract_json(msg.content[0].text)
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
        msg = self.client.messages.create(
            model=self.model,
            max_tokens=600,
            system=(
                "Return ONLY valid JSON describing a clean editorial news background with keys: "
                "subject, setting, mood_lighting, composition, full_prompt. "
                f"CRITICAL RULE: {NO_TEXT_CONSTRAINT}"
            ),
            messages=[
                {"role": "user", "content": f"Headline: {headline}\nSummary: {summary[:1000]}"},
            ],
        )
        data = _extract_json(msg.content[0].text)
        full_prompt = f"{data.get('full_prompt', headline)}. {NO_TEXT_CONSTRAINT}"
        return ImagePromptSpec(
            subject=str(data.get("subject", "")),
            setting=str(data.get("setting", "")),
            mood_lighting=str(data.get("mood_lighting", "")),
            composition=str(data.get("composition", "")),
            full_prompt=full_prompt,
        )
