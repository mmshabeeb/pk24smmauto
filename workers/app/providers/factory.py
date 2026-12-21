from app.config import settings
from app.providers.base import ImageProvider, RewriteProvider
from app.providers.free_providers import (
    OpenAICompatibleRewriteProvider,
    PollinationsImageProvider,
    PollinationsRewriteProvider,
)
from app.providers.mock_provider import MockImageProvider, MockRewriteProvider


def get_rewrite_provider(name: str | None = None) -> RewriteProvider:
    choice = (name or settings.default_rewrite_provider or "pollinations").lower()
    if choice == "gemini" and settings.gemini_api_key:
        from app.providers.gemini_provider import GeminiRewriteProvider
        return GeminiRewriteProvider()
    if choice == "openai" and settings.openai_api_key:
        from app.providers.openai_provider import OpenAIRewriteProvider
        return OpenAIRewriteProvider()
    if choice == "anthropic" and settings.anthropic_api_key:
        from app.providers.anthropic_provider import AnthropicRewriteProvider
        return AnthropicRewriteProvider()
    if choice == "groq" and settings.groq_api_key:
        return OpenAICompatibleRewriteProvider(
            "https://api.groq.com/openai/v1/chat/completions",
            settings.groq_api_key,
            settings.groq_model,
            "groq",
        )
    if choice == "openrouter" and settings.openrouter_api_key:
        return OpenAICompatibleRewriteProvider(
            "https://openrouter.ai/api/v1/chat/completions",
            settings.openrouter_api_key,
            settings.openrouter_model,
            "openrouter",
        )
    if choice == "pollinations":
        return PollinationsRewriteProvider()
    return MockRewriteProvider()


def get_image_provider(name: str | None = None) -> ImageProvider:
    choice = (name or settings.default_image_provider or "pollinations").lower()
    if choice == "gemini" and settings.gemini_api_key:
        from app.providers.gemini_provider import GeminiImageProvider
        return GeminiImageProvider()
    if choice == "openai" and settings.openai_api_key:
        from app.providers.openai_provider import OpenAIImageProvider
        return OpenAIImageProvider()
    if choice == "pollinations":
        return PollinationsImageProvider()
    return MockImageProvider()
