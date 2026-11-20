#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# gitops-backfill-applications.sh  (evolution Phase 4, G1)
#
# Copies every launchpad-gitops manifests/<app>/<env>/ that has no
# applications/<app>/<env>/ yet, and generates its application.yaml, in ONE
# commit. Instances created by a platform release with dual write already
# have both; this is for older ones. Safe to re-run (it skips what exists).
# Prints the plan and changes nothing unless --push is given.
#
#   ./scripts/gitops-backfill-applications.sh <acr-name>          # dry run
#   ./scripts/gitops-backfill-applications.sh <acr-name> --push
#
# Needs: git, node >= 20, push access to launchpad-gitops (your gh login).
# Plan: docs/evolution/08-phase4-plan.md
# ---------------------------------------------------------------------------
set -euo pipefail

ACR="${1:?usage: $0 <acr-name> [--push]}"
PUSH="${2:-}"
OWNER="${GITHUB_OWNER:-EclecticCurmudgeon}"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf -- "$WORK"' EXIT

git clone -q "https://github.com/$OWNER/launchpad-gitops.git" "$WORK/gitops"
(cd "$HERE/tools/render-values" && npm ci --no-audit --no-fund --silent)
cd "$WORK/gitops"

todo=()
for dir in manifests/*/*/; do
  [ -f "$dir/values.yaml" ] || continue
  rel="${dir#manifests/}"; rel="${rel%/}"
  app="${rel%%/*}"; env="${rel#*/}"
  [ -f "applications/$app/$env/application.yaml" ] && continue
  todo+=("$app/$env")
done

if [ ${#todo[@]} -eq 0 ]; then echo "Nothing to backfill."; exit 0; fi
printf 'To backfill: %s\n' "${todo[@]}"
[ "$PUSH" = "--push" ] || { echo "Dry run; add --push to commit."; exit 0; }

for ae in "${todo[@]}"; do
  app="${ae%%/*}"; env="${ae#*/}"
  mkdir -p "applications/$app/$env"
  cp "manifests/$app/$env/values.yaml" "applications/$app/$env/"
  [ -f "manifests/$app/$env/instance.yaml" ] && cp "manifests/$app/$env/instance.yaml" "applications/$app/$env/"
  node "$HERE/tools/render-values/application-cli.mjs" --app "$app" --env "$env" \
    --acr-login-server "$ACR.azurecr.io" \
    --gitops-repo-url "https://github.com/$OWNER/launchpad-gitops.git" \
    --out "applications/$app/$env/application.yaml"
done
git add applications
git commit -q -m "Backfill applications/ for ${#todo[@]} instance(s) (App-of-Apps dual write)"
git push -q
echo "Pushed: ${todo[*]}"
