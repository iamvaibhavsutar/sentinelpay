#!/usr/bin/env bash
# Usage: ./scripts/build-push.sh aws|azure TAG
set -euo pipefail
cd "$(dirname "$0")/.."
CLOUD=$1; TAG=$2
[ -f model/model.joblib ] || python3 ml/train.py --out model
if [ "$CLOUD" = aws ]; then
  REG=$(terraform -chdir=terraform/aws-bootstrap output -raw registry)
  aws ecr get-login-password --region ap-south-1 | docker login -u AWS --password-stdin "$REG"
else
  REG=$(terraform -chdir=terraform/azure-bootstrap output -raw registry)
  az acr login --name "$(terraform -chdir=terraform/azure-bootstrap output -raw acr_name)"
fi
for s in payment-api fraud-api; do
  docker build --platform linux/amd64 -f services/$s/Dockerfile -t "$REG/sentinelpay/$s:$TAG" .
  docker push "$REG/sentinelpay/$s:$TAG"
done
