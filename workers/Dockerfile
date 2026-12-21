FROM python:3.12-slim-bookworm

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PLAYWRIGHT_BROWSERS_PATH=/ms-playwright

# System packages including Malayalam fonts (Noto Sans Malayalam / Lohit) for crisp HarfBuzz shaping
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    libpq-dev \
    fonts-noto-core \
    fonts-noto-extra \
    fonts-lohit-mlym \
    fontconfig \
    && fc-cache -fv \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# Install Chromium once inside the image for deterministic poster rendering
RUN playwright install --with-deps chromium

COPY app ./app

# Default command runs scrape/publish worker; docker-compose overrides per queue
CMD ["celery", "-A", "app.celery_app:celery_app", "worker", "-Q", "scrape,publish", "-c", "2", "--loglevel=info"]
