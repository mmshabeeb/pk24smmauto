import hashlib
import io
from PIL import Image, ImageDraw
from app.providers.base import (
    ImagePromptSpec,
    ImageProvider,
    NO_TEXT_CONSTRAINT,
    RewriteProvider,
    RewrittenCopy,
)


class MockRewriteProvider(RewriteProvider):
    """Deterministic local provider so the full pipeline works with zero API keys."""

    def rewrite(self, title: str, body_text: str, system_prompt: str) -> RewrittenCopy:
        clean_title = (title or "Breaking News Update").strip()
        snippet = (body_text or clean_title).strip().replace("\n", " ")[:240]
        headline = clean_title[:85]
        subheadline = snippet[:110] if len(snippet) > 10 else "Latest developing news update."
        caption = f"{headline}\n\n{snippet}\n\nStay tuned to PK24 News for verified updates."
        x_text = f"{headline} — {snippet[:140]} #PK24News #KeralaNews"[:275]
        return RewrittenCopy(
            poster_headline=headline,
            poster_subheadline=subheadline,
            category_badge="BREAKING NEWS",
            detailed_description=f"{headline}\n\n{snippet}\n\nകൂടുതൽ വിവരങ്ങൾ ലഭ്യമാകുന്ന മുറയ്ക്ക് അപ്‌ഡേറ്റ് ചെയ്യുന്നതാണ്.",
            social_caption=caption,
            x_post_text=x_text,
            hashtags=["#PK24News", "#KeralaNews", "#BreakingNews", "#LatestUpdate"],
            model_name="mock-v1",
        )

    def build_image_prompt(self, headline: str, summary: str) -> ImagePromptSpec:
        return ImagePromptSpec(
            subject=f"Editorial visual representing: {headline[:90]}",
            setting="Modern Kerala newsroom or atmospheric cityscape backdrop",
            mood_lighting="Dramatic high-contrast studio lighting, deep navy and crimson accents",
            composition="Wide editorial frame with clean negative space in the lower third for headline overlay",
            full_prompt=(
                f"Photorealistic editorial news background depicting the theme of '{headline[:100]}'. "
                f"Dramatic atmospheric lighting, deep navy and crimson color grading, shallow depth of field, "
                f"ample clean darker negative space in the lower half for typography. {NO_TEXT_CONSTRAINT}"
            ),
        )


class MockImageProvider(ImageProvider):
    """Generates a clean branded abstract gradient PNG locally via Pillow."""

    def generate_background(self, prompt: str, width: int, height: int) -> bytes:
        digest = hashlib.sha256(prompt.encode("utf-8")).digest()
        c1 = (11 + digest[0] % 20, 19 + digest[1] % 25, 43 + digest[2] % 40)
        c2 = (90 + digest[3] % 95, 22 + digest[4] % 35, 58 + digest[5] % 55)

        img = Image.new("RGB", (width, height), c1)
        draw = ImageDraw.Draw(img)

        for y in range(height):
            t = y / max(1, height - 1)
            r = int(c1[0] * (1 - t) + c2[0] * t * 0.65)
            g = int(c1[1] * (1 - t) + c2[1] * t * 0.45)
            b = int(c1[2] * (1 - t) + c2[2] * t * 0.75)
            draw.line([(0, y), (width, y)], fill=(r, g, b))

        # Subtle geometric accent glow circles (zero text)
        overlay = Image.new("RGBA", (width, height), (0, 0, 0, 0))
        odraw = ImageDraw.Draw(overlay)
        cx1 = int(width * (0.2 + (digest[6] % 50) / 100.0))
        cy1 = int(height * (0.18 + (digest[7] % 30) / 100.0))
        rad = int(min(width, height) * 0.42)
        odraw.ellipse((cx1 - rad, cy1 - rad, cx1 + rad, cy1 + rad), fill=(225, 29, 72, 48))

        cx2 = int(width * (0.8 - (digest[8] % 40) / 100.0))
        cy2 = int(height * (0.35 + (digest[9] % 25) / 100.0))
        rad2 = int(min(width, height) * 0.34)
        odraw.ellipse((cx2 - rad2, cy2 - rad2, cx2 + rad2, cy2 + rad2), fill=(56, 189, 248, 36))

        combined = Image.alpha_composite(img.convert("RGBA"), overlay).convert("RGB")
        buf = io.BytesIO()
        combined.save(buf, format="PNG", optimize=True)
        return buf.getvalue()
