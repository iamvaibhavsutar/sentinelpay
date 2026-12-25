#!/usr/bin/env bash
# Back up the AWS database and keep a copy in BOTH clouds
set -euo pipefail
cd "$(dirname "$0")/.."; source scripts/pg.sh
F="payments-$(date -u +%Y%m%dT%H%M%SZ).sql"
pg_up eks
trap 'pg_down eks' EXIT
kubectl --context eks -n sentinelpay exec pgtool -- pg_dump --no-owner --no-privileges --clean --if-exists > "/tmp/$F"
aws s3 cp "/tmp/$F" "s3://$(terraform -chdir=terraform/aws-bootstrap output -raw bucket)/backups/$F"
az storage blob upload --auth-mode key --only-show-errors -c db-backups -n "$F" -f "/tmp/$F" \
  --account-name "$(terraform -chdir=terraform/azure-bootstrap output -raw backup_account)"
echo "backup done: $F"
