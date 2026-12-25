#!/usr/bin/env bash
# Monitoring, autoscaler (EKS) and Argo CD. Usage: ./scripts/addons.sh eks|aks
set -euo pipefail
cd "$(dirname "$0")/.."
C=$1
: "${GRAFANA_PASSWORD:?export GRAFANA_PASSWORD first}"
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo add autoscaler https://kubernetes.github.io/autoscaler
helm repo add argo https://argoproj.github.io/argo-helm
helm repo update
helm --kube-context "$C" upgrade --install kps "${KPS_CHART:-prometheus-community/kube-prometheus-stack}" \
  -n monitoring --create-namespace -f deploy/monitoring/values.yaml \
  --set grafana.adminPassword="$GRAFANA_PASSWORD" --wait --timeout 10m
kubectl --context "$C" apply -f deploy/monitoring/servicemonitor.yaml \
  -f deploy/monitoring/rules.yaml -f deploy/monitoring/dashboard.yaml
if [ "$C" = eks ]; then
  helm --kube-context eks upgrade --install cluster-autoscaler autoscaler/cluster-autoscaler -n kube-system \
    --set autoDiscovery.clusterName=sentinelpay --set awsRegion=ap-south-1 \
    --set rbac.serviceAccount.name=cluster-autoscaler
fi
helm --kube-context "$C" upgrade --install argocd argo/argo-cd -n argocd --create-namespace \
  --set dex.enabled=false --set notifications.enabled=false --wait --timeout 10m
echo "Push your repo, then: kubectl --context $C apply -f deploy/argocd/app-$C.yaml"
