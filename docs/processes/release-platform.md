# Release the platform (tag and pin)

> **In one sentence:** tag `launchpad-platform-infra`, live-test the tag,
> point the templates and every generated app at it, so platform changes
> reach apps only when you choose.

## Executive summary

Apps use the platform's pipeline steps (Azure DevOps templates
`pipelines/templates/*.yml`, GitHub reusable workflows `wf-*.yml`) and its
Terraform modules, **pinned to a release tag** (`vX.Y.Z`), so nothing an app
runs changes until a release. A release is: tag a release candidate on
`develop`, pin the templates' `develop` to it, live-test it with one app per
pipeline system, tag the final version, pin the templates, open the
`develop` → `main` pull requests (the owner merges; cluster changes are
applied in between), then move existing apps with `bump-platform-ref.sh`.
New apps get the release from the templates' `main`.

The bump re-syncs every template-owned file of an app (the thin `main.tf`
calling `modules/app-environment`, `variables.tf`, `outputs.tf`,
`providers.tf`, docs, callers) in both repo layouts. Never touched:
`custom.tf`, `environments/`, and the app's code (only its build callers).
GitHub workflows are re-synced only for apps on GitHub Actions; an Azure
DevOps app keeps none. One tag pins pipeline steps and modules together.

## How it works

```mermaid
flowchart LR
  A[changes on<br/>develop] --> B[tag rc,<br/>pin templates]
  B --> C[live test: one app<br/>per pipeline system]
  C --> D[tag vX.Y.Z,<br/>pin templates]
  D --> E[develop to main PRs,<br/>cluster apply]
  E --> F[bump existing apps]
```

1. **Work is merged into `develop`** in `launchpad-platform-infra` (and
   the templates).
2. **A release candidate is tagged** (`vX.Y.Z-rc.N`) and both templates'
   `develop` are pinned to it.
3. **It's live-tested** with a local platform-api reading `develop`: one
   Azure DevOps app and one GitHub app, including one created on the
   previous release and bumped. Then both are decommissioned.
4. **The final tag is cut** and the templates pinned to it.
5. **The develop → main PRs are merged** by the owner: platform-infra
   first, then the cluster apply, then platform-api and the templates. New
   apps get the release from the templates' `main`.
6. **Existing apps move when you choose** with `bump-platform-ref.sh`,
   which re-syncs their template-owned files to the new tag.

<details><summary>Detailed flow</summary>

```mermaid
flowchart TD
  A[work merged into platform-infra develop] --> B[tag vX.Y.Z-rc.N on develop]
  B --> C[pin both templates' develop to the rc]
  C --> D[live test: local platform-api on develop,<br/>one Azure DevOps app and one GitHub app]
  D -->|fails| A
  D -->|passes| E[decommission the test apps, tag vX.Y.Z]
  E --> F[pin both templates' develop to vX.Y.Z]
  F --> G[develop to main PRs: owner merges,<br/>platform-infra first, cluster apply, then platform-api]
  G --> H[bump-platform-ref.sh vX.Y.Z for existing apps]
```

</details>

## Run it

```fish
cd ~/code/launchpad/launchpad-platform-infra
git tag -a v0.15.0-rc.1 -m "v0.15.0 release candidate 1" origin/develop
git push origin v0.15.0-rc.1
# templates: change every pin (@…, platform_ref:, ?ref=, refs/tags/…) on a branch, PR into develop

# live test against develop (from launchpad-platform-api), then decommission the apps
set -x TEMPLATE_REF develop; set -x PLATFORM_INFRA_REF develop; set -x BASE_DOMAIN launchpad.grot.io
npx tsx src/index.ts

# existing apps, after the templates' main has the release
./scripts/bump-platform-ref.sh v0.15.0          # prepare + show diffs
./scripts/bump-platform-ref.sh v0.15.0 --push   # push them
```

Before the templates' `main` has the new pins, read them from `develop`:
`set -x TEMPLATE_REF develop` before `bump-platform-ref.sh`. A bump changes
only the app's repos; an environment picks up a module change (and, for a
provider major upgrade such as azurerm 4 → 5 in v0.14.0, its state format)
on its next apply. To apply it now without changing what runs, re-run
create-environment for each environment with that environment's current
image: `create_environment {"appName":"<app>","env":"<env>","imageTag":"<tag>"}`,
the tag from `launchpad-gitops/applications/<app>/<env>/values.yaml`
(without `imageTag` it copies `ci`'s image, and `ci` itself refuses). The
live test covers this by bumping an app created on the previous release.

## Automated vs manual

The bump is scripted; tagging, the live test and the merge order are
deliberate steps. Merging to `main` and applying cluster changes are the
owner's. Pushing generated repos needs a `gh` login.

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-infra` | git tags `vX.Y.Z` | the release: pipeline steps and modules together |
| | `pipelines/templates/*.yml`, `.github/workflows/wf-*.yml`, `modules/` | what a tag pins |
| | `scripts/bump-platform-ref.sh` | moves existing apps to a tag |
| `launchpad-app-infra-template` | `main.tf` (`?ref=`), `.github/workflows/*.yml` (`@`, `platform_ref:`), `pipelines/*.yaml` (`ref: refs/tags/…`) | its pins |
| `launchpad-dotnet-app-template` | `.github/workflows/build-push.yml`, `pipelines/build.yaml` | its pins |
| `launchpad-platform-api` | local run with `TEMPLATE_REF=develop`, `PLATFORM_INFRA_REF=develop` | the live test |
| Existing app repos | template-owned files (never `custom.tf`, `environments/`, the code) | re-synced by the bump |

Branch and merge rules: [handoff §7](../architecture/08-claude-code-handoff.md#7-branches-releases-and-testing).

## Troubleshooting

| Symptom | Fix |
|---|---|
| "… doesn't pin vX yet" while the pin PR is merged into `develop` | `set -x TEMPLATE_REF develop` (the script reads the templates' `main` by default) |
| "Tag … doesn't exist" | push the tag first |
| A caller fails "workflow was not found" or "template not found" after a bump | the tag lacks that `wf-*.yml` / template; release from a commit that has it |
| `uses:` and `platform_ref` differ | re-run the script; it sets both |
| After a bump, Terraform plans to destroy and re-create an app's resources | the app predates v0.10.0 and its `main.tf` lost the `moved` blocks: restore them from the template; check first with create-environment `plan_only` |
| The new platform-api pod doesn't start after its main merge | the cluster apply that adds its settings hasn't run; apply, then it starts |
