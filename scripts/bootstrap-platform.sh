#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# bootstrap-platform.sh
#
# Creates everything that has to exist before "Apply Cluster Infrastructure"
# can run, then (optionally) runs it. Idempotent: every step checks first and
# only creates what's missing, so it's safe to re-run at any time.
#
#   ./scripts/bootstrap-platform.sh --check   # report only, change nothing
#   ./scripts/bootstrap-platform.sh           # create what's missing
#   ./scripts/bootstrap-platform.sh --apply   # ...and then run Apply Cluster
#
# Needs: az (logged in as a subscription Owner who can also create app
# registrations and assign the Application Administrator directory role),
# gh (logged in to the GitHub owner), curl, jq.
#
# What it ensures:
#   1. Terraform state: resource groups, storage accounts, containers
#      (cluster state + generated apps' state), hardened: TLS 1.2, blob
#      versioning, blob/container soft delete (30 days), CanNotDelete lock
#   2. launchpad-cluster-apply: app + SP + GitHub OIDC credential for
#      launchpad-platform-infra main; Contributor + User Access Administrator
#      (subscription), Storage Blob Data Contributor (cluster state account),
#      Application Administrator (directory role)
#   3. launchpad-app-workflows: app + SP; Contributor + User Access
#      Administrator (subscription), Storage Blob Data Contributor (app state);
#      AcrPush on the ACR once it exists
#   4. GitHub Actions variables/secrets on launchpad-platform-infra, and its
#      Actions access setting (reusable workflows callable from your repos)
#   5. GitHub Actions variables on launchpad-platform-api (its build-deploy)
#   6. (--apply) dispatch Apply Cluster Infrastructure and wait
# Left manual on purpose, printed at the end: Graph admin consent for the
# orchestrator (a deliberate approval gate) and seeding external secrets.
# ---------------------------------------------------------------------------
set -euo pipefail

MODE="create"
case "${1:-}" in
  --check) MODE="check" ;;
  --apply) MODE="apply" ;;
  "") ;;
  *) echo "usage: $0 [--check|--apply]" >&2; exit 2 ;;
esac

PREFIX="${PREFIX:-launchpad}"
LOCATION="${LOCATION:-eastus}"
OWNER="${GITHUB_OWNER:-EclecticCurmudgeon}"
INFRA_REPO="$OWNER/launchpad-platform-infra"
APP_ADMIN_ROLE_TEMPLATE="9b895d92-2cd3-44c7-9d02-a6ac2d5ea5c3" # Application Administrator

missing=0
ok()   { printf '  \033[32mok\033[0m       %s\n' "$*"; }
todo() { printf '  \033[33mmissing\033[0m  %s\n' "$*"; missing=$((missing + 1)); }
made() { printf '  \033[36mcreated\033[0m  %s\n' "$*"; }
section() { printf '\n%s\n' "$*"; }
# ensure <description> <check-command> <create-command>
ensure() {
  local what="$1" check="$2" create="$3"
  if eval "$check" >/dev/null 2>&1; then ok "$what"; return 0; fi
  if [ "$MODE" = "check" ]; then todo "$what"; return 0; fi
  eval "$create" >/dev/null
  made "$what"
}
ghvar() { gh variable get "$1" -R "$INFRA_REPO" 2>/dev/null || true; }

SUB_ID="$(az account show --query id -o tsv)"
TENANT_ID="$(az account show --query tenantId -o tsv)"
ME="$(az ad signed-in-user show --query id -o tsv)"
echo "Subscription $SUB_ID, tenant $TENANT_ID, mode: $MODE"

# Names: an environment variable of the same name wins, then the existing
# GitHub variable, then a default, so re-runs never invent new names.
pick() { local env_val="${!1:-}"; [ -n "$env_val" ] && { echo "$env_val"; return; }; local v; v="$(ghvar "$1")"; echo "${v:-$2}"; }
TF_RG="$(pick TF_BACKEND_RESOURCE_GROUP "${PREFIX}-tfstate-rg")"
TF_SA="$(pick TF_BACKEND_STORAGE_ACCOUNT "${PREFIX}tfstate$(od -An -N2 -tu2 /dev/urandom | tr -d ' ')")"
TF_CONTAINER="$(pick TF_BACKEND_CONTAINER cluster)"
APP_RG="$(pick APP_TF_STATE_RG "$TF_RG")"
APP_SA="$(pick APP_TF_STATE_SA "$TF_SA")"
APP_CONTAINER="$(pick APP_TF_STATE_CONTAINER tfstate)"

section "1. Terraform state"
for pair in "$TF_RG:$TF_SA:$TF_CONTAINER" "$APP_RG:$APP_SA:$APP_CONTAINER"; do
  IFS=: read -r rg sa container <<<"$pair"
  ensure "resource group $rg" \
    "[ \"\$(az group exists -n $rg)\" = true ]" \
    "az group create -n $rg -l $LOCATION"
  ensure "storage account $sa" \
    "az storage account show -g $rg -n $sa" \
    "az storage account create -g $rg -n $sa -l $LOCATION --sku Standard_LRS --min-tls-version TLS1_2 --allow-blob-public-access false"
  # Control-plane (ARM) container calls: they need neither the account key
  # (shared key is turned off below) nor a data-plane role for whoever runs this.
  ensure "container $sa/$container" \
    "[ \"\$(az storage container-rm exists -g $rg --storage-account $sa -n $container --query exists -o tsv)\" = true ]" \
    "az storage container-rm create -g $rg --storage-account $sa -n $container"
  # Hardening (evolution S2): state must be recoverable and never deletable by
  # accident, and readable only with Entra auth. Every backend passes
  # use_azuread_auth=true (cluster workflows, backend.hcl.example, and the app
  # workflows since v0.8.2), so the account key has no remaining users.
  ensure "$sa: shared key access off (Entra auth only)" \
    "[ \"\$(az storage account show -g $rg -n $sa --query allowSharedKeyAccess -o tsv)\" = false ]" \
    "az storage account update -g $rg -n $sa --allow-shared-key-access false"
  ensure "$sa: minimum TLS 1.2" \
    "[ \"\$(az storage account show -g $rg -n $sa --query minimumTlsVersion -o tsv)\" = TLS1_2 ]" \
    "az storage account update -g $rg -n $sa --min-tls-version TLS1_2"
  ensure "$sa: blob versioning, blob and container soft delete (30 days)" \
    "[ \"\$(az storage account blob-service-properties show -g $rg --account-name $sa --query '[isVersioningEnabled, deleteRetentionPolicy.enabled, containerDeleteRetentionPolicy.enabled]' -o tsv | tr -d '[:space:]')\" = truetruetrue ]" \
    "az storage account blob-service-properties update -g $rg --account-name $sa --enable-versioning true --enable-delete-retention true --delete-retention-days 30 --enable-container-delete-retention true --container-delete-retention-days 30"
  ensure "$rg: delete lock" \
    "az lock show -g $rg -n ${PREFIX}-state-no-delete" \
    "az lock create -g $rg -n ${PREFIX}-state-no-delete --lock-type CanNotDelete --notes 'Terraform state: remove only with owner approval'"
done

# ensure_app <display-name>: prints the appId
ensure_app() {
  local name="$1" id
  id="$(az ad app list --display-name "$name" --query "[0].appId" -o tsv)"
  if [ -z "$id" ] && [ "$MODE" != "check" ]; then
    id="$(az ad app create --display-name "$name" --query appId -o tsv)"
    made "app registration $name" >&2
  elif [ -z "$id" ]; then
    todo "app registration $name" >&2
  else
    ok "app registration $name ($id)" >&2
  fi
  echo "$id"
}
# ensure_role <principal-object-id> <role> <scope> <label>
ensure_role() {
  ensure "$4: $2" \
    "[ -n \"\$(az role assignment list --assignee $1 --role '$2' --scope '$3' --query '[0].id' -o tsv)\" ]" \
    "az role assignment create --assignee-object-id $1 --assignee-principal-type ServicePrincipal --role '$2' --scope '$3'"
}

section "2. launchpad-cluster-apply (runs Apply Cluster Infrastructure)"
CA_APP="$(ensure_app "${PREFIX}-cluster-apply")"
CA_SP=""
if [ -n "$CA_APP" ]; then
  ensure "service principal" "az ad sp show --id $CA_APP" "az ad sp create --id $CA_APP"
  CA_SP="$(az ad sp show --id "$CA_APP" --query id -o tsv 2>/dev/null || true)"
  repo_json="$(gh api "repos/$INFRA_REPO")"
  # main runs the cluster workflows; develop (the integration branch, owner
  # only like main) runs provision-pipelines and other platform workflows
  # while work is tested before the merge to main (approved 2026-11-17).
  for branch in main develop; do
    subject="repo:${OWNER}@$(jq -r .owner.id <<<"$repo_json")/launchpad-platform-infra@$(jq -r .id <<<"$repo_json"):ref:refs/heads/$branch"
    fic="$(jq -cn --arg s "$subject" --arg n "gh-launchpad-platform-infra-$branch" '{name:$n, issuer:"https://token.actions.githubusercontent.com", subject:$s, audiences:["api://AzureADTokenExchange"]}')"
    ensure "GitHub OIDC credential ($subject)" \
      "az ad app federated-credential list --id $CA_APP --query \"[?subject=='$subject'] | [0].name\" -o tsv | grep -q ." \
      "az ad app federated-credential create --id $CA_APP --parameters '$fic'"
  done
fi
if [ -n "$CA_SP" ]; then
  ensure_role "$CA_SP" "Contributor" "/subscriptions/$SUB_ID" "cluster-apply"
  ensure_role "$CA_SP" "User Access Administrator" "/subscriptions/$SUB_ID" "cluster-apply"
  # Cluster state only: generated apps' state belongs to app-workflows.
  sa_id="$(az storage account show -g "$TF_RG" -n "$TF_SA" --query id -o tsv 2>/dev/null || true)"
  [ -n "$sa_id" ] && ensure_role "$CA_SP" "Storage Blob Data Contributor" "$sa_id" "cluster-apply (cluster state)"
  ensure "cluster-apply: Application Administrator (directory role)" \
    "az rest --method GET --url \"https://graph.microsoft.com/v1.0/roleManagement/directory/roleAssignments?\\\$filter=principalId eq '$CA_SP' and roleDefinitionId eq '$APP_ADMIN_ROLE_TEMPLATE'\" --query 'value[0].id' -o tsv | grep -q ." \
    "az rest --method POST --url https://graph.microsoft.com/v1.0/roleManagement/directory/roleAssignments --body '{\"principalId\":\"$CA_SP\",\"roleDefinitionId\":\"$APP_ADMIN_ROLE_TEMPLATE\",\"directoryScopeId\":\"/\"}'"
fi

section "3. launchpad-app-workflows (generated repos' CI)"
AW_APP="$(ensure_app "${PREFIX}-app-workflows")"
if [ -n "$AW_APP" ]; then
  ensure "service principal" "az ad sp show --id $AW_APP" "az ad sp create --id $AW_APP"
  AW_SP="$(az ad sp show --id "$AW_APP" --query id -o tsv 2>/dev/null || true)"
  if [ -n "$AW_SP" ]; then
    ensure_role "$AW_SP" "Contributor" "/subscriptions/$SUB_ID" "app-workflows"
    ensure_role "$AW_SP" "User Access Administrator" "/subscriptions/$SUB_ID" "app-workflows"
    app_sa_id="$(az storage account show -g "$APP_RG" -n "$APP_SA" --query id -o tsv 2>/dev/null || true)"
    [ -n "$app_sa_id" ] && ensure_role "$AW_SP" "Storage Blob Data Contributor" "$app_sa_id" "app-workflows"
    acr_id="$(az acr list -g "${PREFIX}-rg" --query '[0].id' -o tsv 2>/dev/null || true)"
    if [ -n "$acr_id" ]; then
      ensure_role "$AW_SP" "AcrPush" "$acr_id" "app-workflows"
    else
      echo "  later    AcrPush on the ACR (it doesn't exist yet; re-run after Apply Cluster)"
    fi
  fi
fi

section "4. GitHub configuration on $INFRA_REPO"
# set_var <name> <value>: only writes when missing or different
set_var() {
  local cur; cur="$(ghvar "$1")"
  if [ "$cur" = "$2" ]; then ok "variable $1"; return; fi
  if [ "$MODE" = "check" ]; then todo "variable $1 (is '${cur}', want '$2')"; return; fi
  gh variable set "$1" -R "$INFRA_REPO" --body "$2"; made "variable $1"
}
[ -n "$CA_APP" ] && set_var AZURE_CLIENT_ID "$CA_APP"
set_var AZURE_TENANT_ID "$TENANT_ID"
set_var AZURE_SUBSCRIPTION_ID "$SUB_ID"
set_var TF_BACKEND_RESOURCE_GROUP "$TF_RG"
set_var TF_BACKEND_STORAGE_ACCOUNT "$TF_SA"
set_var TF_BACKEND_CONTAINER "$TF_CONTAINER"
set_var APP_TF_STATE_RG "$APP_RG"
set_var APP_TF_STATE_SA "$APP_SA"
set_var APP_TF_STATE_CONTAINER "$APP_CONTAINER"
cur_reader="$(ghvar PLATFORM_KEYVAULT_READER_OBJECT_ID)"; set_var PLATFORM_KEYVAULT_READER_OBJECT_ID "${cur_reader:-$ME}"
set_var GITOPS_REPO_URL "https://github.com/$OWNER/launchpad-gitops.git"
if [ -z "$(ghvar ALLOWED_CIDRS)" ]; then
  set_var ALLOWED_CIDRS "[\"$(curl -4 -fsS https://api.ipify.org)/32\"]"
else
  ok "variable ALLOWED_CIDRS (keep current; ./scripts/allow-my-ip.sh to change)"
fi
# The reusable workflows (wf-*.yml) are called from the generated <app>-src /
# <app>-infra repos; a private repo only allows that from the same owner's
# repos when this is "user".
ensure "Actions access: reusable workflows callable from $OWNER's repos" \
  "[ \"\$(gh api repos/$INFRA_REPO/actions/permissions/access -q .access_level)\" = user ]" \
  "gh api -X PUT repos/$INFRA_REPO/actions/permissions/access -f access_level=user"
if gh secret list -R "$INFRA_REPO" --json name -q '.[].name' | grep -qx CLOUDFLARE_API_TOKEN; then
  ok "secret CLOUDFLARE_API_TOKEN"
elif [ "$MODE" = "check" ]; then
  todo "secret CLOUDFLARE_API_TOKEN (Cloudflare token: Zone:Read + Zone:DNS:Edit on the zone)"
else
  echo "  Paste the Cloudflare API token (input hidden):"
  gh secret set CLOUDFLARE_API_TOKEN -R "$INFRA_REPO"
  made "secret CLOUDFLARE_API_TOKEN"
fi

section "5. GitHub configuration on $OWNER/launchpad-platform-api (its Build and deploy)"
API_REPO="$OWNER/launchpad-platform-api"
api_var() {
  local cur; cur="$(gh variable get "$1" -R "$API_REPO" 2>/dev/null || true)"
  if [ "$cur" = "$2" ]; then ok "variable $1"; return; fi
  if [ "$MODE" = "check" ]; then todo "variable $1 (is '${cur}', want '$2')"; return; fi
  gh variable set "$1" -R "$API_REPO" --body "$2"; made "variable $1"
}
[ -n "$AW_APP" ] && api_var AZURE_CLIENT_ID "$AW_APP"
api_var AZURE_TENANT_ID "$TENANT_ID"
api_var AZURE_SUBSCRIPTION_ID "$SUB_ID"
acr_name="$(az acr list -g "${PREFIX}-rg" --query '[0].name' -o tsv 2>/dev/null || true)"
[ -n "$acr_name" ] && api_var ACR_NAME "$acr_name"
# The gitops-writer app id comes from Key Vault (seeded, prerequisite P7).
gw_id="$(az keyvault secret show --vault-name "$(az keyvault list -g "${PREFIX}-rg" --query "[?starts_with(name, '${PREFIX}-platform-kv')].name | [0]" -o tsv)" -n gitops-writer-app-id --query value -o tsv 2>/dev/null || true)"
if [[ "$gw_id" =~ ^[0-9]+$ ]]; then
  api_var GITOPS_WRITER_APP_ID "$gw_id"
else
  echo "  later    GITOPS_WRITER_APP_ID (seed gitops-writer-app-id first, prerequisite P7; got '${gw_id}')"
fi
if gh secret list -R "$API_REPO" --json name -q '.[].name' | grep -qx GITOPS_WRITER_PRIVATE_KEY; then
  ok "secret GITOPS_WRITER_PRIVATE_KEY"
else
  todo "secret GITOPS_WRITER_PRIVATE_KEY (prerequisite P8: gh secret set ... < the app's .pem)"
fi

if [ "$MODE" = "check" ]; then
  section "Check complete: $missing item(s) missing."
  [ "$missing" -eq 0 ]; exit $?
fi

if [ "$MODE" = "apply" ]; then
  section "6. Apply Cluster Infrastructure"
  gh workflow run apply-cluster.yml -R "$INFRA_REPO" -f confirm=apply
  sleep 8
  run_id="$(gh run list -R "$INFRA_REPO" -w apply-cluster.yml -L 1 --json databaseId -q '.[0].databaseId')"
  gh run watch "$run_id" -R "$INFRA_REPO" --exit-status
  echo "Re-run this script once more so AcrPush is granted on the new ACR (if it was just created)."
fi

cat <<EOF

Remaining by design (one-time, human):
  * Graph admin consent for the orchestrator (deliberate approval gate):
      az ad app permission admin-consent --id \$(az ad app list --display-name ${PREFIX}-orchestrator --query '[0].appId' -o tsv)
  * External secrets into Key Vault: scripts/seed-platform-secrets.sh, or
    the "Seed Platform Secrets" workflow (see docs/secrets.md).
EOF
