#!/usr/bin/env bash
# Usage: ./scripts/smoke.sh http://HOST:8000
set -euo pipefail
curl -fsS "$1/readyz"; echo
curl -fsS -X POST "$1/payments" -H 'content-type: application/json' -H "Idempotency-Key: smoke-$(date +%s)" \
  -d '{"amount":500,"hour":14,"txn_count_1h":1,"new_device":0,"foreign":0}'; echo
