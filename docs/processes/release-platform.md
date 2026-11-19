# Release the platform (tag and pin)

> **In one sentence:** tag `launchpad-platform-infra`, point the templates
> and every generated app at the tag, so platform changes reach apps only
> when you choose.

## Executive summary

Generated apps call the platform's reusable workflows (`wf-*.yml`) and
Terraform modules from `launchpad-platform-infra`. They are **pinned to a
release tag** (e.g. `v0.3.0`), so a push to the platform's `main` doesn't
change any app until a release is made. Releasing means: tag the platform,
move the two templates to the tag (new apps get it), and run
`bump-platform-ref.sh` to move existing apps (one commit per repo). It
re-syncs every template-owned file of an app's infrastructure (the thin
`main.tf` that calls `modules/app-environment`, `variables.tf`, `outputs.tf`,
`providers.tf`, docs, callers), in both repo layouts (`<app>-infra`, or
`infrastructure/` of a single repo `<app>`). Never touched: `custom.tf`,
`environments/`, and the app's code (only its build callers are re-synced).
GitHub workflows are re-synced only for apps on GitHub Actions; an Azure
DevOps app keeps none. One tag pins pipeline steps and modules together
(decision D2).

## Workflow

```mermaid
flowchart LR
  A[changes merged to platform-infra main] --> B[git tag vX.Y.Z + push tag]
  B --> C[templates: @vX.Y.Z, platform_ref, ?ref=vX.Y.Z]
  B --> D[bump-platform-ref.sh vX.Y.Z]
  D --> E[review diffs]
  E --> F[bump-platform-ref.sh vX.Y.Z --push]
  F --> G[apps use vX.Y.Z on their next run]
```

## Run it

```fish
cd ~/code/launchpad/launchpad-platform-infra
git tag v0.3.0; and git push origin v0.3.0
# templates: edit @…, platform_ref, ?ref= to the tag, commit, push (both template repos)
./scripts/bump-platform-ref.sh v0.3.0          # prepare + show diffs
./scripts/bump-platform-ref.sh v0.3.0 --push   # push them
```

While platform work is integrated on `develop` (before the big merge to
`main`), the templates' new pins are only on their `develop`; read them from
there (fish):

```fish
set -x TEMPLATE_REF develop
./scripts/bump-platform-ref.sh v0.3.0
```

## Automated vs manual

The bump of existing apps is scripted; choosing and pushing the tag is a
deliberate manual step. Pushing the generated repos needs your `gh` login.

## Where things live

`scripts/bump-platform-ref.sh`; the pins: `launchpad-app-infra-template`
(`main.tf` module source `?ref=`, `.github/workflows/*.yml` `@` and
`platform_ref`, `pipelines/*.yaml` `ref: refs/tags/…`),
`launchpad-dotnet-app-template` (`.github/workflows/build-push.yml`,
`pipelines/build.yaml`).

## Troubleshooting

| Symptom | Fix |
|---|---|
| "… doesn't pin vX yet" while the pin PR is merged into `develop` | set `TEMPLATE_REF=develop` (the script reads the templates' `main` by default) |
| "Tag … doesn't exist" | push the tag first (`git push origin <tag>`) |
| A caller fails "workflow was not found" after a bump | the tag lacks that `wf-*.yml`; release from a commit that has it |
| `uses:` and `platform_ref` differ | re-run the script; it sets both |
| After a bump, Terraform plans to destroy and re-create an app's resources | the app predates v0.10.0 and its `main.tf` lost the `moved` blocks: restore them from the template (they re-key state to `module.environment`); check first with create-environment `plan_only` |
