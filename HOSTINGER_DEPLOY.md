# Deploying PK24 SMM Auto on a Hostinger VPS

Recommended plan: **Hostinger KVM 4** (4 vCPU, 16 GB RAM) — **KVM 2** (2 vCPU, 8 GB RAM) also works thanks to `--concurrency=1` on the Chromium poster renderer.

## 1. Point Your Domain
In Hostinger DNS, create an **A record** pointing your subdomain (e.g., `smm.yourdomain.com`) to your VPS IPv4 address.

## 2. Prepare VPS (Ubuntu 22.04 / 24.04)
```bash
sudo apt update && sudo apt upgrade -y
curl -fsSL https://get.docker.com | sh
sudo ufw allow OpenSSH
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp
sudo ufw enable
```

## 3. Upload Project & Configure `.env`
```bash
git clone <your-repo-url> /opt/pk24-smm
cd /opt/pk24-smm
cp .env.example .env
nano .env
```
Set strong values for:
- `APP_DOMAIN=smm.yourdomain.com`
- `POSTGRES_PASSWORD`
- `JWT_ACCESS_SECRET` & `JWT_REFRESH_SECRET`
- `ENCRYPTION_KEY` (generate with `openssl rand -hex 32`)
- `ADMIN_PASSWORD`
- `S3_PUBLIC_URL=https://smm.yourdomain.com/media/pk24-media`
- `S3_ACCESS_KEY` & `S3_SECRET_KEY`
- Optional API keys: `GEMINI_API_KEY`, `OPENAI_API_KEY`, `ANTHROPIC_API_KEY` (leave `mock` until ready)

## 4. Build Flutter Web Static Bundle
On your local machine (with Flutter installed):
```bash
cd app
flutter build web --release --dart-define=API_BASE_URL=https://smm.yourdomain.com
```
Upload `app/build/web` to `/opt/pk24-smm/app/build/web` on the VPS.

## 5. Start the Stack
```bash
cd /opt/pk24-smm/deploy
docker compose -f docker-compose.prod.yml --env-file ../.env up -d --build
```
Check health:
```bash
docker compose -f docker-compose.prod.yml ps
curl https://smm.yourdomain.com/health
```

## 6. Daily Backups (Cron)
```bash
chmod +x /opt/pk24-smm/deploy/backup.sh
crontab -e
# Add:
0 3 * * * /opt/pk24-smm/deploy/backup.sh >> /var/log/pk24-backup.log 2>&1
```
