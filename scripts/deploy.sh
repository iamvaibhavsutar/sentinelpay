#!/usr/bin/env bash
# Usage: ./scripts/deploy.sh eks|aks TAG
set -euo pipefail
cd "$(dirname "$0")/.."
C=$1; TAG=$2
if [ "$C" = eks ]; then
  aws eks update-kubeconfig --region ap-south-1 --name sentinelpay --alias eks
  REG=$(terraform -chdir=terraform/aws-bootstrap output -raw registry)
  DB_HOST=$(terraform -chdir=terraform/aws output -raw db_host)
  SECRET=$(aws secretsmanager get-secret-value --region ap-south-1 --query SecretString --output text \
    --secret-id "$(terraform -chdir=terraform/aws output -raw db_secret_arn)")
  DB_PASSWORD=$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["password"])' "$SECRET")
else
  az aks get-credentials -g sentinelpay-lab -n sentinelpay --context aks --overwrite-existing
  REG=$(terraform -chdir=terraform/azure-bootstrap output -raw registry)
  DB_HOST=$(terraform -chdir=terraform/azure output -raw db_host)
  DB_PASSWORD=$(terraform -chdir=terraform/azure output -raw db_password)
fi
K="deploy/overlays/$C/kustomization.yaml"
sed -i.bak -E "s#newName: .*/sentinelpay/#newName: $REG/sentinelpay/#; s#newTag: .*#newTag: $TAG#" "$K" && rm "$K.bak"
kubectl --context "$C" apply -f deploy/base/namespace.yaml
kubectl --context "$C" -n sentinelpay create secret generic db-secret \
  --from-literal=DB_HOST="$DB_HOST" --from-literal=DB_USER=payadmin \
  --from-literal=DB_PASSWORD="$DB_PASSWORD" --from-literal=DB_NAME=payments \
  --dry-run=client -o yaml | kubectl --context "$C" apply -f -
kubectl --context "$C" apply -k "deploy/overlays/$C"
kubectl --context "$C" -n sentinelpay rollout status deploy/payment-api --timeout=180s
kubectl --context "$C" -n sentinelpay get svc payment-api
