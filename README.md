# PK24 SMM Auto

Automated News Aggregation, AI Rewriting & Multi-Platform Publishing Platform built for Hostinger VPS deployment.

## Architecture
- **`api/`** — Node.js + TypeScript + Fastify REST API (JWT auth, RBAC, PostgreSQL, S3/MinIO uploads, Celery v2 Redis task publisher)
- **`workers/`** — Python 3.12 Celery workers (`scrape`, `ai`, `render`, `publish`) with pluggable **Gemini**, **OpenAI**, **Anthropic**, and zero-cost **Mock** providers + Playwright Chromium HTML/CSS poster rendering with Malayalam fonts
- **`app/`** — Flutter Web + Mobile dashboard (Feed, AI Poster Studio, Settings & Sources)
- **`deploy/`** — Hostinger VPS production Docker Compose, Caddy auto-HTTPS, and daily backup script

See [HOSTINGER_DEPLOY.md](./HOSTINGER_DEPLOY.md) for step-by-step VPS deployment instructions.
