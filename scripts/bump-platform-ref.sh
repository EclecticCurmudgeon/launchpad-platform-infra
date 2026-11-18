#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# bump-platform-ref.sh
#
# Moves generated app repos onto a platform release.
#   <app>-infra: re-synced from launchpad-app-infra-template (its *.tf,
#     .github/workflows/, README.md, docs/ and environments/README.md; the
#     repo is entirely template-owned except the environments/*.tfvars
#     overrides, which are never touched), so it also gets new resource
#     types, provider upgrades and current docs.
#   <app>-src: only .github/workflows/build-push.yml and pipelines/ are
#     re-synced from launchpad-dotnet-app-template; the app's own code is
#     never touched.
#   pipelines/*.yaml (Azure DevOps callers) get the app's name in place of
#     the templates' replace-me-app-name.
# Templates must already point at <tag> (uses @<tag>, platform_ref, ?ref=)
# on the branch read: main, or TEMPLATE_REF (e.g. develop, while platform work
# is integrated there before the big merge to main).
# Process page: docs/processes/release-platform.md.
#
#   ./scripts/bump-platform-ref.sh v0.3.0            # prepare commits, show diffs
#   ./scripts/bump-platform-ref.sh v0.3.0 --push     # ...and push them
#   ./scripts/bump-platform-ref.sh v0.3.0 --repo orders-service-infra
#   TEMPLATE_REF=develop ./scripts/bump-platform-ref.sh v0.3.0   # templates' develop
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
TEMPLATE_REF="${TEMPLATE_REF:-main}"

gh api "repos/$OWNER/launchpad-platform-infra/git/ref/tags/$TAG" >/dev/null 2>&1 \
  || { echo "Tag $TAG doesn't exist on $OWNER/launchpad-platform-infra; create and push it first." >&2; exit 1; }

# The templates at TEMPLATE_REF (default main), which must already pin <tag>.
for t in launchpad-app-infra-template launchpad-dotnet-app-template; do
  rm -rf "$WORK/.template-$t"
  gh repo clone "$OWNER/$t" "$WORK/.template-$t" -- -q --branch "$TEMPLATE_REF"
  grep -rqs -- "@$TAG" "$WORK/.template-$t/.github/workflows" \
    || { echo "$t ($TEMPLATE_REF) doesn't pin $TAG yet; update and push the template first." >&2; exit 1; }
done
INFRA_T="$WORK/.template-launchpad-app-infra-template"
SRC_T="$WORK/.template-launchpad-dotnet-app-template"

if [ -n "$ONLY" ]; then
  repos="$ONLY"
else
  # Generated repos: <app>-src / <app>-infra, excluding the platform's own.
  repos="$(gh repo list "$OWNER" --limit 500 --json name -q '.[].name' | grep -E -- '-(src|infra)$' | grep -v '^launchpad-' || true)"
fi
[ -z "$repos" ] && { echo "No generated repos found."; exit 0; }

# sync_pipelines <template-dir> <repo-dir> <app>: Azure DevOps callers.
sync_pipelines() {
  [ -d "$1/pipelines" ] || return 0
  rm -rf "$2/pipelines"; cp -r "$1/pipelines" "$2/pipelines"
  find "$2/pipelines" -type f -name '*.yaml' -exec sed -i "s/replace-me-app-name/$3/g" {} +
}

changed=0
for repo in $repos; do
  dir="$WORK/$repo"
  rm -rf "$dir"
  gh repo clone "$OWNER/$repo" "$dir" -- -q
  case "$repo" in
    *-infra)
      # Template-owned files: replace them; per-app environments/ stays.
      rm -f "$dir"/*.tf
      cp "$INFRA_T"/*.tf "$dir"/
      rm -rf "$dir/.github/workflows"; mkdir -p "$dir/.github/workflows"
      cp "$INFRA_T"/.github/workflows/*.yml "$dir/.github/workflows/"
      cp "$INFRA_T/.gitignore" "$dir/.gitignore"
      # Docs too, so they describe the release the repo is on.
      cp "$INFRA_T/README.md" "$dir/README.md"
      rm -rf "$dir/docs"; cp -r "$INFRA_T/docs" "$dir/docs"
      mkdir -p "$dir/environments"; cp "$INFRA_T/environments/README.md" "$dir/environments/README.md"
      sync_pipelines "$INFRA_T" "$dir" "${repo%-infra}"
      ;;
    *-src)
      mkdir -p "$dir/.github/workflows"
      cp "$SRC_T/.github/workflows/build-push.yml" "$dir/.github/workflows/build-push.yml"
      sync_pipelines "$SRC_T" "$dir" "${repo%-src}"
      ;;
  esac
  if [ -z "$(git -C "$dir" status --porcelain)" ]; then
    echo "= $repo already on $TAG"
    continue
  fi
  git -C "$dir" add -A
  git -C "$dir" commit -q -m "Use platform $TAG (re-synced from the templates)"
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
