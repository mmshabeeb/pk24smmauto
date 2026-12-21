from celery import Celery
from app.config import settings

celery_app = Celery(
    "pk24_workers",
    broker=settings.celery_broker_url,
    backend=settings.celery_result_backend,
    include=[
        "app.tasks.scraper",
        "app.tasks.rewriter",
        "app.tasks.visual",
        "app.tasks.renderer",
        "app.tasks.publisher",
    ],
)

celery_app.conf.update(
    task_serializer="json",
    accept_content=["json"],
    result_serializer="json",
    timezone="Asia/Kolkata",
    enable_utc=True,
    task_acks_late=True,
    worker_prefetch_multiplier=1,
    task_routes={
        "app.tasks.scraper.*": {"queue": "scrape"},
        "app.tasks.rewriter.*": {"queue": "ai"},
        "app.tasks.visual.*": {"queue": "ai"},
        "app.tasks.renderer.*": {"queue": "render"},
        "app.tasks.publisher.*": {"queue": "publish"},
    },
)
