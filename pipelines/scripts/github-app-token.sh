#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# github-app-token.sh <app-id> <owner> <repo>
#
# Mints a GitHub App installation token scoped to one repository, for
# Azure DevOps pipelines (the GitHub Actions equivalent is
# actions/create-github-app-token). Reads the App's PEM private key from the
# GITHUB_APP_PRIVATE_KEY environment variable (map it from a secret pipeline
# variable; never pass it as an argument). Prints only the token; the caller
# must mark it secret (##vso[task.setvariable ...;issecret=true]).
# Needs: openssl, curl, jq.
# ---------------------------------------------------------------------------
set -euo pipefail
app_id="$1" owner="$2" repo="$3"
: "${GITHUB_APP_PRIVATE_KEY:?GITHUB_APP_PRIVATE_KEY is not set}"

b64url() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
now="$(date +%s)"
header="$(printf '{"alg":"RS256","typ":"JWT"}' | b64url)"
# iat 60 s in the past for clock skew; GitHub allows at most 10 min lifetime.
payload="$(printf '{"iat":%d,"exp":%d,"iss":"%s"}' "$((now - 60))" "$((now + 540))" "$app_id" | b64url)"
key_file="$(mktemp)"; trap 'rm -f "$key_file"' EXIT
printf '%s\n' "$GITHUB_APP_PRIVATE_KEY" > "$key_file"
sig="$(printf '%s.%s' "$header" "$payload" | openssl dgst -sha256 -sign "$key_file" | b64url)"
jwt="$header.$payload.$sig"

gh_api() { curl -fsS -H "Authorization: Bearer $jwt" -H "Accept: application/vnd.github+json" \
  -H "X-GitHub-Api-Version: 2022-11-28" "$@"; }
inst_id="$(gh_api "https://api.github.com/repos/$owner/$repo/installation" | jq -r .id)"
gh_api -X POST "https://api.github.com/app/installations/$inst_id/access_tokens" \
  -d "$(jq -cn --arg r "$repo" '{repositories:[$r]}')" | jq -r .token
