#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# bump-platform-ref.sh
#
# Points generated app repos (<app>-src, <app>-infra) at a platform release:
# the reusable workflows (`uses: …/wf-*.yml@<tag>`, `platform_ref: <tag>`)
# and the Terraform modules (`//modules/…?ref=<tag>`). Process page:
# docs/processes/release-platform.md.
#
#   ./scripts/bump-platform-ref.sh v0.3.0            # prepare commits, show diffs
#   ./scripts/bump-platform-ref.sh v0.3.0 --push     # ...and push them
#   ./scripts/bump-platform-ref.sh v0.3.0 --repo orders-service-infra
#
# Without --push nothing leaves your machine: each repo is cloned into
# $WORK (default: a temp dir) and committed there. The tag must already
# exist on launchpad-platform-infra.
# ---------------------------------------------------------------------------
set -euo pipefail

TAG="${1:?usage: $0 <tag> [--push] [--repo <name>]}"
shift
PUSH=0; ONLY=""
while [ $# -gt 0 ]; do
  case "$1" in
    --push) PUSH=1 ;;
    --repo) ONLY="$2"; shift ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
  shift
done

OWNER="${GITHUB_OWNER:-EclecticCurmudgeon}"
WORK="${WORK:-$(mktemp -d)}"

gh api "repos/$OWNER/launchpad-platform-infra/git/ref/tags/$TAG" >/dev/null 2>&1 \
  || { echo "Tag $TAG doesn't exist on $OWNER/launchpad-platform-infra; create and push it first." >&2; exit 1; }

if [ -n "$ONLY" ]; then
  repos="$ONLY"
else
  # Generated repos: <app>-src / <app>-infra, excluding the platform's own.
  repos="$(gh repo list "$OWNER" --limit 500 --json name -q '.[].name' | grep -E -- '-(src|infra)$' | grep -v '^launchpad-' || true)"
fi
[ -z "$repos" ] && { echo "No generated repos found."; exit 0; }

changed=0
for repo in $repos; do
  dir="$WORK/$repo"
  rm -rf "$dir"
  gh repo clone "$OWNER/$repo" "$dir" -- -q
  files="$(cd "$dir" && { ls .github/workflows/*.yml main.tf 2>/dev/null || true; })"
  for f in $files; do
    sed -i -E \
      -e "s#(launchpad-platform-infra/\.github/workflows/wf-[a-z-]+\.yml)@[A-Za-z0-9._/-]+#\1@$TAG#" \
      -e "s#(platform_ref:)[[:space:]]+[A-Za-z0-9._/-]+#\1 $TAG#" \
      -e "s#(launchpad-platform-infra\.git//modules/[a-z]+\?ref=)[A-Za-z0-9._-]+#\1$TAG#" \
      "$dir/$f"
  done
  if git -C "$dir" diff --quiet; then
    echo "= $repo already on $TAG"
    continue
  fi
  git -C "$dir" add -A
  git -C "$dir" commit -q -m "Use platform $TAG (workflows and modules)"
  echo "~ $repo -> $TAG"
  git -C "$dir" show --stat --format= HEAD | sed 's/^/    /'
  changed=$((changed + 1))
  if [ "$PUSH" -eq 1 ]; then
    git -C "$dir" push -q && echo "    pushed"
  fi
done

echo
echo "$changed repo(s) changed (workspace: $WORK)."
[ "$PUSH" -eq 0 ] && [ "$changed" -gt 0 ] && echo "Re-run with --push to push them, or push each from $WORK."
exit 0
