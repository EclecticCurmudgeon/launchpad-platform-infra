#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# get-caller-token.sh
#
# Mints a bearer token for launchpad-platform-api as launchpad-agent-caller
# (client credentials), using the client id/secret Terraform keeps in the
# platform Key Vault (cluster/identity.tf). Prints only the token, so it can
# be captured straight into a variable. Tokens last about an hour.
#
# You need read access to the vault's secrets ("Key Vault Secrets User" --
# the same grant platform-api uses in Key Vault mode) and an `az login`.
#
# Usage:
#   ./scripts/get-caller-token.sh [<platform-keyvault-name>]
#     (default: the launchpad-platform-kv* vault in launchpad-rg)
#
#   bash:  export TOKEN="$(./scripts/get-caller-token.sh)"
#   fish:  set -x TOKEN (./scripts/get-caller-token.sh)
# ---------------------------------------------------------------------------
set -euo pipefail

VAULT_NAME="${1:-$(az keyvault list -g launchpad-rg --query "[?starts_with(name, 'launchpad-platform-kv')].name | [0]" -o tsv)}"
if [ -z "$VAULT_NAME" ]; then
  echo "Could not find the platform Key Vault; pass its name as the first argument." >&2
  exit 1
fi

TENANT_ID="$(az account show --query tenantId -o tsv)"
CLIENT_ID="$(az keyvault secret show --vault-name "$VAULT_NAME" -n agent-caller-client-id --query value -o tsv)"
CLIENT_SECRET="$(az keyvault secret show --vault-name "$VAULT_NAME" -n agent-caller-client-secret --query value -o tsv)"

RESPONSE="$(curl -s -X POST "https://login.microsoftonline.com/${TENANT_ID}/oauth2/v2.0/token" \
  --data-urlencode "client_id=${CLIENT_ID}" \
  --data-urlencode "client_secret=${CLIENT_SECRET}" \
  --data-urlencode "scope=api://${TENANT_ID}/launchpad-platform-api/.default" \
  --data-urlencode "grant_type=client_credentials")"

TOKEN="$(jq -r '.access_token // empty' <<<"$RESPONSE")"
if [ -z "$TOKEN" ]; then
  # Entra's error text never contains the secret.
  jq -r '"Token request failed: " + .error + ": " + (.error_description | split("\r\n")[0])' <<<"$RESPONSE" >&2
  exit 1
fi
printf '%s\n' "$TOKEN"
