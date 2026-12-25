#!/usr/bin/env bash
# Break it on purpose. Usage: ./chaos/chaos.sh eks|aks <lab> break|fix
set -euo pipefail
C=${1:?eks|aks}; LAB=${2:?lab}; A=${3:?break|fix}
K="kubectl --context $C -n sentinelpay"
# Argo CD selfHeal would silently repair the damage, so pause auto-sync while breaking
if [ "$A" = break ]; then
  kubectl --context "$C" -n argocd patch app sentinelpay --type merge -p '{"spec":{"syncPolicy":{"automated":null}}}' 2>/dev/null || true
fi
case "$LAB-$A" in
  pod-kill-break)   $K delete pod -l app=payment-api --wait=false ;;
  pod-kill-fix)     $K get pods ;;
  errors-break)     $K set env deploy/payment-api CHAOS_ERROR_RATE=0.3 ;;
  errors-fix)       $K set env deploy/payment-api CHAOS_ERROR_RATE- ;;
  latency-break)    $K set env deploy/payment-api CHAOS_LATENCY_MS=600 ;;
  latency-fix)      $K set env deploy/payment-api CHAOS_LATENCY_MS- ;;
  fraud-down-break) $K scale deploy/fraud-api --replicas=0 ;;
  fraud-down-fix)   $K scale deploy/fraud-api --replicas=2 ;;
  oom-break)        $K set resources deploy/fraud-api --requests=memory=40Mi --limits=memory=40Mi ;;
  oom-fix)          $K set resources deploy/fraud-api --requests=memory=256Mi --limits=memory=512Mi ;;
  bad-image-break)  $K set image deploy/payment-api payment-api=nginx:does-not-exist ;;
  bad-image-fix)    $K rollout undo deploy/payment-api ;;
  db-block-break)   $K apply -f - <<'YAML'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: chaos-block-db}
spec:
  podSelector: {matchLabels: {app: payment-api}}
  policyTypes: [Egress]
  egress:
    - ports: [{port: 53, protocol: UDP}, {port: 53, protocol: TCP}, {port: 8000}]
YAML
    ;;
  db-block-fix)     $K delete netpol chaos-block-db ;;
  drain-break)      NODE=$($K get pod -l app=payment-api -o jsonpath='{.items[0].spec.nodeName}')
                    kubectl --context "$C" drain "$NODE" --ignore-daemonsets --delete-emptydir-data --timeout=180s ;;
  drain-fix)        kubectl --context "$C" get nodes -o name | xargs -n1 kubectl --context "$C" uncordon ;;
  *) echo "labs: pod-kill errors latency fraud-down oom bad-image db-block drain"; exit 1 ;;
esac
