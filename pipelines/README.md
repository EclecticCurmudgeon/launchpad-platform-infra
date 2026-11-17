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
| `wf-create-environment.yml` | `templates/create-environment.yml` | ported, not yet run |
| `wf-apply-environment-settings.yml` | `templates/apply-environment-settings.yml` | ported, not yet run |
| `wf-promote.yml` | `templates/promote.yml` | ported, not yet run |
| `wf-destroy-environment.yml` | `templates/destroy-environment.yml` | ported, not yet run |

What changed in the port, beyond syntax:

* **No `platform_ref` input.** Tools (`tools/render-values`, `pipelines/scripts`)
  come from `checkout: platform`, which is the template's own tag.
* **No Azure login retries.** One service connection credential for all apps
  replaces the per-repo credential and its propagation race (ledger 58).
* **Terraform 1.10.5** (was 1.9.8): from 1.10 the azurerm backend refreshes
  Azure DevOps' OIDC token (`ARM_ADO_PIPELINE_SERVICE_CONNECTION_ID` with
  `System.AccessToken`/`System.OidcRequestUri`); 1.9.8 only takes a static
  token, which can expire mid-apply. **Cut-over consequence:** once an app's
  state is written by 1.10, its GitHub workflows need 1.10 too for a rollback.
* **No env-dispatcher GitHub App.** build-and-deploy queues
  `<app>-create-environment` with `System.AccessToken`.
* **`infraPath`** parameter for the Terraform root (`.` today,
  `infrastructure` if repos are consolidated, D3).
* Runtime parameters are camelCase (`imageTag`, `secretNames`,
  `confirmRemove`, `imageFrom`); empty optional values are passed as `" "`
  and trimmed by the caller (Azure DevOps rejects empty run parameters).
* sqlcmd signs in with `ActiveDirectoryAzCli` (the AzureCLI task's login).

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
| `ACR_NAME`, `AZURE_CLIENT_ID` (`launchpad-app-workflows`), `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `AZURE_SERVICE_CONNECTION_ID` (id of `launchpad-azure`), `TF_STATE_RG`, `TF_STATE_SA`, `TF_STATE_CONTAINER`, `APP_LOCATION`, `PLATFORM_API_PRINCIPAL_ID`, `AKS_OIDC_ISSUER_URL` | group `launchpad-platform` | Azure / Terraform templates |
| `gitops-writer-app-id`, `gitops-writer-private-key`, `module-reader-app-id`, `module-reader-private-key` | group `launchpad-platform-secrets` (Key Vault) | GitOps writes; private module reads |
| `appName` | template parameter (caller) | all |

Today `APP_LOCATION` is per app (a repo variable set at scaffold). Until the
provisioning adds a per-app variable group, the shared group's value applies;
`environments/<env>.tfvars` and the `location` run parameter still win.

## Open items (resolved in A2, need approval where marked)

* `launchpad-app-workflows` needs **Get/List secrets on the platform Key
  Vault** for the linked variable group: approved 2026-11-17, granted by
  `cluster/keyvault.tf` (`app_workflows_platform_kv_reader`, Key Vault
  Secrets User) on the next cluster apply.
* Pipeline definitions per app (`<app>-build`, `<app>-create-environment`, …),
  environments `<app>-<env>` with exclusive-lock checks, the two variable
  groups and the build identity's Queue builds permission: provisioning
  Terraform.
* Environments `<app>-<env>` for environments created later (qa, prod…):
  Azure DevOps creates an environment on first use **without** checks, so the
  exclusive lock must be added when the platform creates the environment
  (API or provisioning), not only for `ci`.
* To verify on the first live run: `scripts/github-app-token.sh`; the
  Terraform ADO OIDC variables above (backend and provider); `NodeTool@0` and
  `yq` on the hosted image.
