#!/usr/bin/env bash
# Prints the numeric IDs needed for OIDC (public repo). Usage: ./scripts/github-ids.sh owner repo
set -euo pipefail
curl -fsS "https://api.github.com/repos/$1/$2" | python3 -c 'import json,sys; r=json.load(sys.stdin); print(f"github_owner_id = {r[\"owner\"][\"id\"]}\ngithub_repo_id  = {r[\"id\"]}")'
