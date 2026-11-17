#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# setup-azure-devops.sh
#
# One-time Azure DevOps setup for platform evolution Phase 3 (prerequisite
# P12). Repositories stay on GitHub; Azure DevOps only runs pipelines.
# Idempotent: safe to re-run; every step checks before it creates.
#
#   1. Checks the organization accepts your Entra sign-in (it must be
#      connected to the Launchpad tenant; see P12 step 1 if not).
#   2. Checks the project has a GitHub service connection (created by
#      installing the "Azure Pipelines" GitHub App; P12 step 2, browser only).
#   3. Creates an Azure Resource Manager service connection that uses
#      workload identity federation (no secret) with the EXISTING
#      launchpad-app-workflows identity, and adds the matching federated
#      credential to that identity (additive; nothing is rotated or removed).
#   4. Adds the EXISTING launchpad-cluster-apply service principal to the
#      organization and to the project's Project Administrators group, so the
#      platform's Terraform can create each app's pipeline definitions; and
#      the EXISTING launchpad-orchestrator (platform-api) to the organization
#      and the project's Readers group, so platform-api can run app pipelines
#      (step A5; its Queue/View builds permission is Terraform's).
#   5. Prints the values to hand back.
#
# Usage (run as an organization owner, after `az login` to the Launchpad
# tenant and subscription):
#   bash scripts/setup-azure-devops.sh                 # dry run: report only
#   bash scripts/setup-azure-devops.sh --apply         # make the changes
#
# If step 1 reports HTTP 302 although the organization is connected (seen
# with personal Microsoft accounts), use a short-lived personal access token,
# set only in your shell:  set -x ADO_PAT <token>   (fish)
# Overrides: ADO_ORG (default grot-launchpad), ADO_PROJECT (grot-launchpad),
#   ADO_CONNECTION (launchpad-azure), PIPELINE_IDENTITY
#   (launchpad-app-workflows), TERRAFORM_IDENTITY (launchpad-cluster-apply),
#   PLATFORM_API_IDENTITY (launchpad-orchestrator).
# Needs: az (logged in), jq, curl.
# ---------------------------------------------------------------------------
set -euo pipefail

ORG="${ADO_ORG:-grot-launchpad}"
PROJECT="${ADO_PROJECT:-grot-launchpad}"
CONNECTION="${ADO_CONNECTION:-launchpad-azure}"
PIPELINE_IDENTITY="${PIPELINE_IDENTITY:-launchpad-app-workflows}"
TERRAFORM_IDENTITY="${TERRAFORM_IDENTITY:-launchpad-cluster-apply}"
PLATFORM_API_IDENTITY="${PLATFORM_API_IDENTITY:-launchpad-orchestrator}"
APPLY=0; [ "${1:-}" = "--apply" ] && APPLY=1

ADO="https://dev.azure.com/$ORG"
VSAEX="https://vsaex.dev.azure.com/$ORG"
VSSPS="https://vssps.dev.azure.com/$ORG"
ADO_RESOURCE="499b84ac-1321-427f-aa17-267ca6975798" # Azure DevOps (fixed app ID)

say()  { printf '\n== %s\n' "$*"; }
ok()   { printf '   ok: %s\n' "$*"; }
todo() { printf '   %s: %s\n' "$([ $APPLY = 1 ] && echo doing || echo would)" "$*"; }
die()  { printf '\nERROR: %s\n' "$*" >&2; exit 1; }

# Azure DevOps auth: your az sign-in by default. Accounts that Azure DevOps
# won't accept from the CLI (e.g. a personal Microsoft account that is a guest
# in the tenant) can set ADO_PAT in their own shell instead; it is only sent
# as a header and never printed. az is still used for the Entra/Azure steps.
if [ -n "${ADO_PAT:-}" ]; then
  AUTH="Authorization: Basic $(printf ':%s' "$ADO_PAT" | base64 | tr -d '\n')"
else
  AUTH="Authorization: Bearer $(az account get-access-token --resource "$ADO_RESOURCE" --query accessToken -o tsv)"
fi
api() { # api METHOD URL [json-body]  -> body on stdout; fails on HTTP >= 400
  local out code body=()
  out="$(mktemp)"
  # Non-GET calls always carry a body (possibly empty): a PUT without
  # Content-Length gets HTTP 411 from the Graph memberships API.
  [ "$1" = GET ] || body=(--data "${3:-}")
  code="$(curl -sS -o "$out" -w '%{http_code}' -X "$1" "$2" \
    -H "$AUTH" -H 'Content-Type: application/json' "${body[@]}")"
  if [ "$code" -ge 300 ]; then
    echo "HTTP $code from $1 $2" >&2; head -c 600 "$out" >&2; echo >&2; rm -f "$out"; return 1
  fi
  cat "$out"; rm -f "$out"
}

TENANT_ID="$(az account show --query tenantId -o tsv)"
SUB_ID="$(az account show --query id -o tsv)"
SUB_NAME="$(az account show --query name -o tsv)"

# --- 1. Organization reachable with an Entra token --------------------------
say "1. Organization $ORG accepts your Entra sign-in"
code="$(curl -s -o /dev/null -w '%{http_code}' -H "$AUTH" "$ADO/_apis/projects?api-version=7.1")"
if [ "$code" != 200 ]; then
  die "Azure DevOps answered HTTP $code (302 = it doesn't accept this sign-in; if the organization is already connected, set ADO_PAT, see the header).
Connect the organization to your Entra tenant first (prerequisite P12 step 1):
  $ADO/_settings/organizationAad  ->  Connect directory  ->  the Launchpad tenant
then sign out of Azure DevOps, sign back in with your Entra account, and re-run."
fi
PROJECT_ID="$(api GET "$ADO/_apis/projects/$PROJECT?api-version=7.1" | jq -r .id)" \
  || die "project '$PROJECT' not found in $ORG"
ok "project $PROJECT ($PROJECT_ID); subscription '$SUB_NAME'"

# --- 2. GitHub service connection (manual: GitHub App install) -------------
say "2. GitHub service connection (pipelines read the GitHub repos through it)"
GH_EP="$(api GET "$ADO/$PROJECT/_apis/serviceendpoint/endpoints?type=github&api-version=7.1" \
  | jq -r '[.value[] | "\(.name) (\(.authorization.scheme))"] | join(", ")')"
if [ -n "$GH_EP" ]; then
  ok "found: $GH_EP"
else
  printf '   missing (browser step, not scripted): install https://github.com/apps/azure-pipelines\n'
  printf '   on EclecticCurmudgeon with access to ALL repositories, then pick\n'
  printf '   organization %s / project %s when GitHub hands you to Azure DevOps.\n' "$ORG" "$PROJECT"
  GH_EP="(missing)"
fi

# --- 3. Service connection (workload identity federation) -------------------
say "3. Service connection $CONNECTION -> $PIPELINE_IDENTITY (workload identity federation)"
PIPE_APP_ID="$(az ad app list --display-name "$PIPELINE_IDENTITY" --query '[0].appId' -o tsv)"
[ -n "$PIPE_APP_ID" ] || die "no app registration named $PIPELINE_IDENTITY"
EP="$(api GET "$ADO/$PROJECT/_apis/serviceendpoint/endpoints?endpointNames=$CONNECTION&api-version=7.1" | jq -c '.value[0] // empty')"
if [ -z "$EP" ]; then
  todo "create service connection $CONNECTION (subscription scope, no secret)"
  if [ $APPLY = 1 ]; then
    body="$(jq -cn --arg n "$CONNECTION" --arg t "$TENANT_ID" --arg a "$PIPE_APP_ID" \
      --arg s "$SUB_ID" --arg sn "$SUB_NAME" --arg p "$PROJECT_ID" --arg pn "$PROJECT" '{
        name:$n, type:"AzureRM", url:"https://management.azure.com/",
        authorization:{scheme:"WorkloadIdentityFederation", parameters:{tenantid:$t, serviceprincipalid:$a}},
        data:{subscriptionId:$s, subscriptionName:$sn, environment:"AzureCloud", scopeLevel:"Subscription", creationMode:"Manual"},
        isShared:false, isReady:true,
        serviceEndpointProjectReferences:[{projectReference:{id:$p, name:$pn}, name:$n}]}')"
    EP="$(api POST "$ADO/_apis/serviceendpoint/endpoints?api-version=7.1" "$body")"
    ok "created"
  fi
else
  ok "exists ($(jq -r .authorization.scheme <<<"$EP"))"
fi
if [ -n "$EP" ]; then
  ISSUER="$(jq -r '.authorization.parameters.workloadIdentityFederationIssuer // empty' <<<"$EP")"
  SUBJECT="$(jq -r '.authorization.parameters.workloadIdentityFederationSubject // empty' <<<"$EP")"
  [ -n "$ISSUER" ] && [ -n "$SUBJECT" ] || die "service connection has no federation issuer/subject (is it workload identity federation?)"
  FIC_NAME="ado-$ORG-$PROJECT-$CONNECTION"
  if az ad app federated-credential list --id "$PIPE_APP_ID" --query "[?subject=='$SUBJECT'] | length(@)" -o tsv | grep -qx 0; then
    todo "add federated credential $FIC_NAME to $PIPELINE_IDENTITY (subject $SUBJECT)"
    [ $APPLY = 1 ] && az ad app federated-credential create --id "$PIPE_APP_ID" --parameters \
      "$(jq -cn --arg n "$FIC_NAME" --arg i "$ISSUER" --arg s "$SUBJECT" \
        '{name:$n, issuer:$i, subject:$s, audiences:["api://AzureADTokenExchange"]}')" -o none && ok "added"
  else
    ok "federated credential for this connection already on $PIPELINE_IDENTITY"
  fi
fi

# --- 4. Platform identities in the organization and project -----------------
# org_member IDENTITY GROUP: adds an existing service principal to the
# organization (Basic access) and to one of the project's groups.
org_member() {
  local name="$1" group_name="$2" oid ent member scope group
  say "4. $name in the organization (Basic) and $PROJECT/$group_name"
  oid="$(az ad sp list --display-name "$name" --query '[0].id' -o tsv)"
  [ -n "$oid" ] || die "no service principal named $name"
  # Membership check via the Graph list (the entitlements API has no list GET).
  ent="$(api GET "$VSSPS/_apis/graph/serviceprincipals?api-version=7.1-preview.1" \
    | jq -c --arg o "$oid" '[.value[]? | select(.originId==$o)][0] // empty')"
  if [ -z "$ent" ]; then
    todo "add $name to the organization with Basic access"
    if [ $APPLY = 1 ]; then
      local raw
      raw="$(api POST "$VSAEX/_apis/serviceprincipalentitlements?api-version=7.1-preview.1" \
        "$(jq -cn --arg o "$oid" '{accessLevel:{accountLicenseType:"express"},
          servicePrincipal:{origin:"aad", originId:$o, subjectKind:"servicePrincipal"}}')")"
      [ "$(jq -r '.isSuccess' <<<"$raw")" != false ] || die "adding $name failed: $(jq -c '.operationResult.errors // .' <<<"$raw")"
      ent="$(jq -c '.servicePrincipalEntitlement // .operationResult.result // .' <<<"$raw")"
      ok "added"
    fi
  else
    ok "already in the organization"
  fi
  [ -n "$ent" ] || return 0
  member="$(jq -r '.servicePrincipal.descriptor // .descriptor // empty' <<<"$ent")"
  scope="$(api GET "$VSSPS/_apis/graph/descriptors/$PROJECT_ID?api-version=7.1-preview.1" | jq -r .value)"
  group="$(api GET "$VSSPS/_apis/graph/groups?scopeDescriptor=$scope&api-version=7.1-preview.1" \
    | jq -r --arg g "$group_name" '.value[] | select(.displayName==$g) | .descriptor')"
  [ -n "$member" ] && [ -n "$group" ] || die "couldn't resolve descriptors for the membership step"
  if curl -s -o /dev/null -w '%{http_code}' -H "$AUTH" \
      "$VSSPS/_apis/graph/memberships/$member/$group?api-version=7.1-preview.1" | grep -qx 200; then
    ok "already in $group_name"
  else
    todo "add $name to $PROJECT/$group_name"
    if [ $APPLY = 1 ]; then
      api PUT "$VSSPS/_apis/graph/memberships/$member/$group?api-version=7.1-preview.1" >/dev/null \
        || die "couldn't add $name to $group_name"
      ok "added"
    fi
  fi
}
# Terraform creates each app's pipeline definitions.
org_member "$TERRAFORM_IDENTITY" "Project Administrators"
# platform-api runs app pipelines and reads their logs (step A5). Readers
# only: Queue/View builds on the pipelines come from Terraform
# (azure-devops/platform, azuredevops_build_folder_permissions.platform_api).
org_member "$PLATFORM_API_IDENTITY" "Readers"

# --- 5. Values to hand back -------------------------------------------------
say "5. Values for the platform (not secrets)"
cat <<EOF
   organization        $ADO
   project             $PROJECT ($PROJECT_ID)
   service connection  $CONNECTION -> $PIPELINE_IDENTITY ($PIPE_APP_ID)
   terraform identity  $TERRAFORM_IDENTITY (Project Administrators)
   platform-api        $PLATFORM_API_IDENTITY (Readers; Queue/View builds via Terraform)
   github connection   $GH_EP
   pipeline templates  launchpad-platform-infra/pipelines/templates (GitHub, by release tag)
EOF
[ $APPLY = 1 ] || printf '\nDry run only. Re-run with --apply to make the changes above.\n'
