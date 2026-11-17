# Azure DevOps pipeline templates

Evolution Phase 3 moves pipeline execution from GitHub Actions to Azure DevOps
Pipelines (organization `grot-launchpad`, project `grot-launchpad`). **All
repositories stay on GitHub.** These templates are the Azure DevOps
counterpart of `.github/workflows/wf-*.yml`: app repos keep only thin caller
files (`pipelines/*.yaml`) that `extends:` a template here at a release tag,
exactly as today's callers `uses: wf-*@vX.Y.Z`.

Status: **in progress (step A1).** Nothing here runs yet; the pipeline
definitions, environments and variable groups come from the provisioning
Terraform (step A2). See [evolution plan](../docs/evolution/06-implementation-plan.md).

## Layout

| Path | What |
|---|---|
| `templates/<name>.yml` | One template per shared workflow (table below) |
| `scripts/` | Helpers the templates run from a checkout of this repo (`checkout: platform`), so a template and its scripts always come from the same tag |
| `examples/` | Example app callers (the app templates will ship these in step A3) |

## Port status

| GitHub workflow | Template | Status |
|---|---|---|
| `wf-build-and-deploy.yml` | `templates/build-and-deploy.yml` | ported, not yet run |
| `wf-create-environment.yml` | `templates/create-environment.yml` | to do |
| `wf-apply-environment-settings.yml` | `templates/apply-environment-settings.yml` | to do |
| `wf-promote.yml` | `templates/promote.yml` | to do |
| `wf-destroy-environment.yml` | `templates/destroy-environment.yml` | to do |

## Conventions (how GitHub Actions concepts map)

| GitHub Actions | Azure DevOps here | Notes |
|---|---|---|
| `uses: …/wf-x.yml@vX` | `extends: template: pipelines/templates/x.yml@platform` with `resources.repositories` alias **`platform`** (`type: github`, endpoint `github.com_EclecticCurmudgeon`, `ref: refs/tags/vX`) | The alias name is a contract: templates `checkout: platform` for their scripts |
| Repo variables (`APP_NAME`, …) | Template **parameter** `appName`; shared values from variable group **`launchpad-platform`** | `appName` must be a parameter: environment names are resolved at compile time |
| Repo secrets (`GITOPS_WRITER_PRIVATE_KEY`) | Variable group **`launchpad-platform-secrets`**, linked to the platform Key Vault (`gitops-writer-app-id`, `gitops-writer-private-key`) | Secrets are mapped into a step's `env:` only, never passed as arguments |
| `azure/login` + per-repo federated credential | `AzureCLI@2` with service connection **`launchpad-azure`** (workload identity federation, `launchpad-app-workflows`) | One credential for all apps: no per-repo propagation race (ledger 58) |
| `actions/create-github-app-token` | `scripts/github-app-token.sh` (JWT with `openssl`, installation token for one repo) | Output marked `issecret=true` |
| `concurrency: env-<app>-<env>` | `deployment` job on environment **`<app>-<env>`** with an exclusive-lock check | Environments and checks are created by the provisioning Terraform |
| Env-dispatcher App → `workflow_dispatch` on `<app>-infra` | `POST _apis/pipelines/{id}/runs` with `System.AccessToken` on pipeline **`<app>-<workflow>`** | The build identity gets Queue builds on those pipelines (Terraform) |
| `$GITHUB_STEP_SUMMARY` | Markdown file + `##vso[task.uploadsummary]` | Shown on the run's Extensions tab |
| `::error::` / `::warning::` | `##vso[task.logissue type=error]` / `type=warning` | |
| `${{ github.sha }}` | `$(Build.SourceVersion)` | |

## Variable contract

| Name | Where | Used by |
|---|---|---|
| `ACR_NAME`, `AZURE_SUBSCRIPTION_ID`, `TF_STATE_RG`, `TF_STATE_SA`, `TF_STATE_CONTAINER`, `APP_LOCATION` | group `launchpad-platform` | all |
| `gitops-writer-app-id`, `gitops-writer-private-key` | group `launchpad-platform-secrets` (Key Vault) | any template that writes `launchpad-gitops` |
| `appName` | template parameter (caller) | all |

## Open items (resolved in A2, need approval where marked)

* `launchpad-app-workflows` needs **Get/List secrets on the platform Key
  Vault** for the linked variable group: approved 2026-11-17, granted by
  `cluster/keyvault.tf` (`app_workflows_platform_kv_reader`, Key Vault
  Secrets User) on the next cluster apply.
* Pipeline definitions per app (`<app>-build`, `<app>-create-environment`, …),
  environments `<app>-<env>` with exclusive-lock checks, the two variable
  groups and the build identity's Queue builds permission: provisioning
  Terraform.
* `scripts/github-app-token.sh` has not been exercised live yet; its first
  real run is the first pipeline run.
