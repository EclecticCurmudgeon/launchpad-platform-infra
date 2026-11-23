#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# publish-repos.sh
#
# Makes the four platform repos public and turns on the protections GitHub
# only offers public repos on a free plan (evolution Phase 6, decision D5:
# docs/archive/evolution/09-phase6-readiness.md). launchpad-gitops and every
# generated app repo stay private (they map the live deployment).
#
# Per repo, with --apply:
#   1. visibility public
#   2. secret scanning + push protection on
#   3. Dependabot alerts on (security updates already come from dependabot.yml)
#   4. branch protection on main and develop: changes only through a pull
#      request (no required approvals, so the owner and Claude can still merge
#      their own PRs), no force pushes, no deletion
#   5. Actions: workflows from fork PRs of anyone without write access wait
#      for approval
#
# Usage:
#   ./scripts/publish-repos.sh            # check: print each repo's current state
#   ./scripts/publish-repos.sh --apply    # make the changes (asks once)
#
# Needs: gh logged in as the repo owner (admin on each repo), jq.
# Visibility is outward-facing: once public, contents can be cached or
# indexed even if made private again.
# ---------------------------------------------------------------------------
set -euo pipefail

OWNER="EclecticCurmudgeon"
REPOS=(launchpad-platform-infra launchpad-platform-api launchpad-app-infra-template launchpad-dotnet-app-template)
MODE="${1:-check}"

state() {
  local r="$1" v ss pp main dev
  v="$(gh api "repos/$OWNER/$r" -q .visibility)"
  ss="$(gh api "repos/$OWNER/$r" -q '.security_and_analysis.secret_scanning.status // "n/a"')"
  pp="$(gh api "repos/$OWNER/$r" -q '.security_and_analysis.secret_scanning_push_protection.status // "n/a"')"
  main="$(gh api "repos/$OWNER/$r/branches/main" -q .protected 2>/dev/null || echo "?")"
  dev="$(gh api "repos/$OWNER/$r/branches/develop" -q .protected 2>/dev/null || echo "?")"
  printf '%-32s visibility=%-8s secret-scanning=%-9s push-protection=%-9s main-protected=%-5s develop-protected=%s\n' \
    "$r" "$v" "$ss" "$pp" "$main" "$dev"
}

if [ "$MODE" != "--apply" ]; then
  for r in "${REPOS[@]}"; do state "$r"; done
  echo
  echo "Run with --apply to publish and protect these repos."
  exit 0
fi

echo "This makes ${REPOS[*]} PUBLIC (owner $OWNER)."
read -r -p "Type 'publish' to continue: " answer
[ "$answer" = publish ] || { echo "Aborted."; exit 1; }

protection='{
  "required_status_checks": null,
  "enforce_admins": false,
  "required_pull_request_reviews": { "required_approving_review_count": 0, "dismiss_stale_reviews": false, "require_code_owner_reviews": false },
  "restrictions": null,
  "allow_force_pushes": false,
  "allow_deletions": false
}'

for r in "${REPOS[@]}"; do
  echo "== $r"
  gh repo edit "$OWNER/$r" --visibility public --accept-visibility-change-consequences
  gh api -X PATCH "repos/$OWNER/$r" --silent \
    -f 'security_and_analysis[secret_scanning][status]=enabled' \
    -f 'security_and_analysis[secret_scanning_push_protection][status]=enabled'
  gh api -X PUT "repos/$OWNER/$r/vulnerability-alerts" --silent
  for b in main develop; do
    gh api -X PUT "repos/$OWNER/$r/branches/$b/protection" --silent --input - <<<"$protection"
  done
  gh api -X PUT "repos/$OWNER/$r/actions/permissions/fork-pr-contributor-approval" --silent \
    -f approval_policy=all_external_contributors
  state "$r"
done
echo
echo "Done. Verify: ./scripts/publish-repos.sh (every repo public, scanning enabled, main/develop protected)."
