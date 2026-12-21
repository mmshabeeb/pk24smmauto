#!/usr/bin/env bash
set -euo pipefail

# Daily PostgreSQL backup script for Hostinger VPS
BACKUP_DIR="/var/backups/pk24"
RETENTION_DAYS=14
STAMP="$(date +%Y%m%d_%H%M%S)"

mkdir -p "$BACKUP_DIR"

docker exec pk24-postgres pg_dump -U "${POSTGRES_USER:-pk24}" "${POSTGRES_DB:-pk24_smm}" \
  | gzip > "${BACKUP_DIR}/pk24_db_${STAMP}.sql.gz"

find "$BACKUP_DIR" -name "pk24_db_*.sql.gz" -mtime +${RETENTION_DAYS} -delete

echo "[backup] Completed: ${BACKUP_DIR}/pk24_db_${STAMP}.sql.gz"
