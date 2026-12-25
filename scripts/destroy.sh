#!/usr/bin/env bash
# Run at the END OF EVERY SESSION. Usage: ./scripts/destroy.sh aws|azure
set -euo pipefail
cd "$(dirname "$0")/.."
: "${TF_VAR_my_ip_cidr:=0.0.0.0/32}"; export TF_VAR_my_ip_cidr
if [ "$1" = aws ]; then
  : "${TF_VAR_email:?export TF_VAR_email}"
  # Load balancers are created by Kubernetes, not Terraform: remove them first or the VPC gets stuck
  kubectl --context eks -n argocd delete app sentinelpay --ignore-not-found || true
  kubectl --context eks -n sentinelpay delete svc payment-api --ignore-not-found || true
  sleep 90
  terraform -chdir=terraform/aws destroy
  echo "--- leftovers (all should be empty) ---"
  aws eks list-clusters --region ap-south-1
  aws elbv2 describe-load-balancers --region ap-south-1 --query 'LoadBalancers[].LoadBalancerName'
  aws ec2 describe-nat-gateways --region ap-south-1 --filter Name=state,Values=available --query 'NatGateways[].NatGatewayId'
  aws ec2 describe-volumes --region ap-south-1 --filters Name=status,Values=available --query 'Volumes[].VolumeId'
else
  : "${TF_VAR_acr_id:=$(terraform -chdir=terraform/azure-bootstrap output -raw acr_id)}"; export TF_VAR_acr_id
  terraform -chdir=terraform/azure destroy
  az group list -o table
fi
