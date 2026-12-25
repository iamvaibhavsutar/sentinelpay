#!/usr/bin/env bash
# Usage: ./scripts/github-ids.sh owner repo
set -euo pipefail
curl -fsS "https://api.github.com/repos/$1/$2" | python3 -c '
import json, sys
r = json.load(sys.stdin)
print("github_owner_id =", r["owner"]["id"])
print("github_repo_id  =", r["id"])
'
