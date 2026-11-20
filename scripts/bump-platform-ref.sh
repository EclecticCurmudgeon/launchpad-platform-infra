#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# bump-platform-ref.sh
#
# Moves generated app repos onto a platform release, in both repo layouts.
#   <app>-infra (split): re-synced from launchpad-app-infra-template (its
#     *.tf, README.md, docs/, environments/README.md, callers). App-owned
#     and never touched: custom.tf and environments/*.tfvars / *.k8s.yaml.
#   <app>-src (split): only its callers (build-push.yml, pipelines/) are
#     re-synced from launchpad-dotnet-app-template; the code is never touched.
#   <app> (single): the same, with the Terraform in infrastructure/ and every
#     caller at the root.
#   GitHub workflows are re-synced only where the app runs on GitHub
#     Actions; an Azure DevOps app has none and keeps none.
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
#   ./scripts/bump-platform-ref.sh v0.3.0 --repo shop     # a single-layout app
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
  # Generated repos: <app>-src / <app>-infra (split layout) and <app> with
  # infrastructure/main.tf (single layout), excluding the platform's own.
  all="$(gh repo list "$OWNER" --limit 500 --json name -q '.[].name' | grep -v '^launchpad-' || true)"
  repos="$(grep -E -- '-(src|infra)$' <<<"$all" || true)"
  for r in $(grep -vE -- '-(src|infra)$' <<<"$all" || true); do
    gh api "repos/$OWNER/$r/contents/infrastructure/main.tf" >/dev/null 2>&1 && repos="$repos"$'\n'"$r"
  done
fi
repos="$(sed '/^$/d' <<<"$repos")"
[ -z "$repos" ] && { echo "No generated repos found."; exit 0; }

# copy_pipelines <template-dir> <repo-dir> <app>: Azure DevOps callers, app name filled in.
copy_pipelines() {
  [ -d "$1/pipelines" ] || return 0
  mkdir -p "$2/pipelines"
  for f in "$1"/pipelines/*.yaml; do
    sed "s/replace-me-app-name/$3/g" "$f" > "$2/pipelines/$(basename "$f")"
  done
}

# sync_terraform <repo-dir> <tf-dir>: the template-owned infrastructure
# files. custom.tf and environments/*.tfvars / *.k8s.yaml belong to the app
# and are never touched (custom.tf is only added when missing).
sync_terraform() {
  local tf="$1/$2"
  mkdir -p "$tf"
  find "$tf" -maxdepth 1 -name '*.tf' ! -name custom.tf -delete
  for f in "$INFRA_T"/*.tf; do
    [ "$(basename "$f")" = custom.tf ] && continue
    cp "$f" "$tf/"
  done
  [ -f "$tf/custom.tf" ] || cp "$INFRA_T/custom.tf" "$tf/custom.tf"
  cp "$INFRA_T/.gitignore" "$tf/.gitignore"
  [ -f "$INFRA_T/terraform.tfvars.example" ] && cp "$INFRA_T/terraform.tfvars.example" "$tf/"
  # Docs too, so they describe the release the repo is on.
  cp "$INFRA_T/README.md" "$tf/README.md"
  rm -rf "$tf/docs"; cp -r "$INFRA_T/docs" "$tf/docs"
  mkdir -p "$tf/environments"; cp "$INFRA_T/environments/README.md" "$tf/environments/README.md"
}

# GitHub workflows are re-synced only in repos that run on GitHub Actions
# (they have .github/workflows/); an app on Azure DevOps has none and keeps
# none, so its pushes don't also start GitHub builds.
uses_github() { [ -n "$(ls -A "$1/.github/workflows" 2>/dev/null)" ]; }

changed=0
for repo in $repos; do
  dir="$WORK/$repo"
  rm -rf "$dir"
  gh repo clone "$OWNER/$repo" "$dir" -- -q
  case "$repo" in
    *-infra)
      app="${repo%-infra}"
      gh_app=0; uses_github "$dir" && gh_app=1
      sync_terraform "$dir" .
      if [ "$gh_app" -eq 1 ]; then
        rm -rf "$dir/.github/workflows"; mkdir -p "$dir/.github/workflows"
        cp "$INFRA_T"/.github/workflows/*.yml "$dir/.github/workflows/"
        rm -f "$dir"/.github/workflows/template-*.yml # the template's own checks
      fi
      rm -rf "$dir/pipelines"; copy_pipelines "$INFRA_T" "$dir" "$app"
      ;;
    *-src)
      app="${repo%-src}"
      if uses_github "$dir"; then
        cp "$SRC_T/.github/workflows/build-push.yml" "$dir/.github/workflows/build-push.yml"
      fi
      rm -rf "$dir/pipelines"; copy_pipelines "$SRC_T" "$dir" "$app"
      ;;
    *)
      # Single layout: one repo <app>, Terraform in infrastructure/, every
      # caller at the root. The app's own code is never touched.
      app="$repo"
      [ -f "$dir/infrastructure/main.tf" ] || { echo "! $repo isn't a Launchpad app (no infrastructure/main.tf); skipped"; continue; }
      gh_app=0; uses_github "$dir" && gh_app=1
      sync_terraform "$dir" infrastructure
      if [ "$gh_app" -eq 1 ]; then
        rm -rf "$dir/.github/workflows"; mkdir -p "$dir/.github/workflows"
        cp "$SRC_T/.github/workflows/build-push.yml" "$dir/.github/workflows/"
        cp "$INFRA_T"/.github/workflows/*.yml "$dir/.github/workflows/"
        rm -f "$dir"/.github/workflows/template-*.yml # the template's own checks
      fi
      rm -rf "$dir/pipelines"
      copy_pipelines "$SRC_T" "$dir" "$app"
      copy_pipelines "$INFRA_T" "$dir" "$app"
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
