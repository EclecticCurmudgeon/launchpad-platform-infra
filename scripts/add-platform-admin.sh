#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# add-platform-admin.sh
#
# Gives another person full platform access:
#   * Entra: adds them to the platform admins group (GitHub variable
#     PLATFORM_ADMINS_GROUP_ID, prerequisite P11). The group carries portal and
#     ArgoCD admin, the API, AKS cluster admin and platform Key Vault read; it
#     takes effect at their next sign-in, no apply needed.
#   * GitHub (optional login): invites them with write access to the platform
#     repos and every existing <app>-src / <app>-infra, and records the login
#     in PLATFORM_GITHUB_COLLABORATORS so platform-api invites them to new app
#     repos too.
# Process page: docs/processes/platform-admins.md.
#
#   ./scripts/add-platform-admin.sh <entra user> [<github login>]
#     <entra user>: object id, user principal name, or email (guests too)
# ---------------------------------------------------------------------------
set -euo pipefail

WHO="${1:?usage: $0 <entra object id | UPN | email> [<github login>]}"
GH_LOGIN="${2:-}"
OWNER="${GITHUB_OWNER:-EclecticCurmudgeon}"
REPO="$OWNER/launchpad-platform-infra"

GROUP="$(gh variable get PLATFORM_ADMINS_GROUP_ID -R "$REPO" 2>/dev/null || true)"
[ -n "$GROUP" ] || { echo "PLATFORM_ADMINS_GROUP_ID isn't set: create the group first (docs/prerequisites.md P11)." >&2; exit 1; }

# --- Entra --------------------------------------------------------------------
if [[ "$WHO" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]]; then
  OID="$WHO"
else
  OID="$(az ad user show --id "$WHO" --query id -o tsv 2>/dev/null || true)"
  if [ -z "$OID" ]; then
    # Guests: their UPN is <email>#EXT#@<tenant>; find them by email.
    OID="$(az ad user list --filter "mail eq '$WHO' or otherMails/any(m:m eq '$WHO')" --query "[0].id" -o tsv 2>/dev/null || true)"
  fi
fi
[ -n "$OID" ] || { echo "No Entra user found for '$WHO' in this tenant." >&2; exit 1; }
echo "Entra user: $(az ad user show --id "$OID" --query displayName -o tsv) ($OID)"
if [ "$(az ad group member check --group "$GROUP" --member-id "$OID" --query value -o tsv)" = "true" ]; then
  echo "  already in the platform admins group"
else
  az ad group member add --group "$GROUP" --member-id "$OID"
  echo "  added to the platform admins group (effective at their next sign-in)"
fi

# --- GitHub ------------------------------------------------------------------
if [ -n "$GH_LOGIN" ]; then
  gh api "users/$GH_LOGIN" --silent || { echo "No GitHub user '$GH_LOGIN'." >&2; exit 1; }
  current="$(gh variable get PLATFORM_GITHUB_COLLABORATORS -R "$REPO" 2>/dev/null || echo '[]')"
  jq -cn --argjson c "$current" --arg v "$GH_LOGIN" '$c + [$v] | unique' | gh variable set PLATFORM_GITHUB_COLLABORATORS -R "$REPO" --body-file -
  repos="$(gh repo list "$OWNER" --limit 500 --json name -q '.[].name' | grep -E '^launchpad-|-(src|infra)$' || true)"
  for r in $repos; do
    gh api -X PUT "repos/$OWNER/$r/collaborators/$GH_LOGIN" -f permission=push --silent && echo "  invited to $r"
  done
  echo "  They accept at https://github.com/notifications (or the invitation emails)."
fi

cat <<EOF

Done. They sign in at https://portal.launchpad.grot.io and https://argocd.launchpad.grot.io
with their Entra account; for kubectl: docs/processes/kubernetes-access.md.
EOF
