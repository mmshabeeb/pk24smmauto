import boto3
from botocore.config import Config
from app.config import settings

_s3 = boto3.client(
    "s3",
    endpoint_url=settings.s3_endpoint,
    region_name=settings.s3_region,
    aws_access_key_id=settings.s3_access_key,
    aws_secret_access_key=settings.s3_secret_key,
    config=Config(s3={"addressing_style": "path"}),
)


def upload_bytes(key: str, data: bytes, content_type: str = "image/png") -> str:
    _s3.put_object(
        Bucket=settings.s3_bucket,
        Key=key,
        Body=data,
        ContentType=content_type,
        CacheControl="public, max-age=31536000",
    )
    return f"{settings.s3_public_url.rstrip('/')}/{key}"
