#!/usr/bin/env bash
# Temporary Postgres client pod inside the cluster (the database is not reachable from your laptop)
pg_up() { # $1 = kube context
  kubectl --context "$1" -n sentinelpay apply -f - <<'YAML'
apiVersion: v1
kind: Pod
metadata: {name: pgtool}
spec:
  securityContext: {runAsNonRoot: true, runAsUser: 999, seccompProfile: {type: RuntimeDefault}}
  containers:
    - name: pg
      image: postgres:17
      command: [sleep, "900"]
      env:
        - {name: PGHOST, valueFrom: {secretKeyRef: {name: db-secret, key: DB_HOST}}}
        - {name: PGUSER, valueFrom: {secretKeyRef: {name: db-secret, key: DB_USER}}}
        - {name: PGPASSWORD, valueFrom: {secretKeyRef: {name: db-secret, key: DB_PASSWORD}}}
        - {name: PGDATABASE, value: payments}
        - {name: PGSSLMODE, value: require}
      securityContext: {allowPrivilegeEscalation: false, capabilities: {drop: [ALL]}}
YAML
  kubectl --context "$1" -n sentinelpay wait --for=condition=Ready pod/pgtool --timeout=120s
}
pg_down() { kubectl --context "$1" -n sentinelpay delete pod pgtool --now; }
