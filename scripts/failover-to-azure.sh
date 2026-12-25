#!/usr/bin/env bash
# DR drill: AWS is "down". Restore the newest backup into Azure. Time it: that is your real RTO.
# Before this: apply terraform/azure, push images, run ./scripts/deploy.sh aks TAG
set -euo pipefail
cd "$(dirname "$0")/.."; source scripts/pg.sh
START=$(date +%s)
ACC=$(terraform -chdir=terraform/azure-bootstrap output -raw backup_account)
F=$(az storage blob list --auth-mode key --account-name "$ACC" -c db-backups --query "sort_by([], &name)[-1].name" -o tsv)
az storage blob download --auth-mode key --only-show-errors --account-name "$ACC" -c db-backups -n "$F" -f "/tmp/$F"
pg_up aks
trap 'pg_down aks' EXIT
kubectl --context aks -n sentinelpay exec -i pgtool -- psql -v ON_ERROR_STOP=1 < "/tmp/$F"
kubectl --context aks -n sentinelpay rollout restart deploy/payment-api
kubectl --context aks -n sentinelpay rollout status deploy/payment-api
IP=$(kubectl --context aks -n sentinelpay get svc payment-api -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
./scripts/smoke.sh "http://$IP:8000"
echo "Restored $F. Failover took $(( $(date +%s) - START ))s. Now point clients/DNS to $IP"
