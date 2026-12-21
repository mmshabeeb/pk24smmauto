from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    database_url: str = "postgresql://pk24:pk24_dev_password@localhost:5432/pk24_smm"
    celery_broker_url: str = "redis://localhost:6379/0"
    celery_result_backend: str = "redis://localhost:6379/1"

    encryption_key: str = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"

    s3_endpoint: str = "http://localhost:9000"
    s3_public_url: str = "http://localhost:9000/pk24-media"
    s3_bucket: str = "pk24-media"
    s3_region: str = "us-east-1"
    s3_access_key: str = "minioadmin"
    s3_secret_key: str = "minioadmin123"

    default_rewrite_provider: str = "pollinations"
    default_image_provider: str = "pollinations"

    groq_api_key: str = ""
    groq_model: str = "llama-3.3-70b-versatile"

    openrouter_api_key: str = ""
    openrouter_model: str = "meta-llama/llama-3.3-70b-instruct:free"

    gemini_api_key: str = ""
    gemini_rewrite_model: str = "gemini-3.5-flash-lite"
    gemini_image_model: str = "imagen-3.0-generate-002"

    openai_api_key: str = ""
    openai_rewrite_model: str = "gpt-4o-mini"
    openai_image_model: str = "gpt-image-1"

    anthropic_api_key: str = ""
    anthropic_rewrite_model: str = "claude-3-5-sonnet-latest"

    publish_dry_run: bool = True
    meta_graph_version: str = "v21.0"


settings = Settings()
