# Azure DevOps pipeline templates

Evolution Phase 3 moves pipeline execution from GitHub Actions to Azure DevOps
Pipelines (organization `grot-launchpad`, project `grot-launchpad`). **All
repositories stay on GitHub.** These templates are the Azure DevOps
counterpart of `.github/workflows/wf-*.yml`: app repos keep only thin caller
files (`pipelines/*.yaml`) that `extends:` a template here at a release tag,
exactly as today's callers `uses: wf-*@vX.Y.Z`.

Status: **A1 + A2 run live end to end on a throwaway app (2026-11-17, `v0.9.0-rc.7`).** The pipeline
definitions, environments and variable groups come from the provisioning
Terraform (step A2). See [evolution plan](../docs/archive/evolution/06-implementation-plan.md).

## Layout

| Path | What |
|---|---|
| `templates/<name>.yml` | One template per shared workflow (table below) |
| `scripts/` | Helpers the templates run from a checkout of this repo (`checkout: platform`), so a template and its scripts always come from the same tag |
| `examples/` | Example app callers (the app templates will ship these in step A3) |

## Port status

| GitHub workflow | Template | Status |
|---|---|---|
| `wf-build-and-deploy.yml` | `templates/build-and-deploy.yml` | run live (adotest, 2026-11-17) |
| `wf-create-environment.yml` | `templates/create-environment.yml` | run live (adotest, 2026-11-17) |
| `wf-apply-environment-settings.yml` | `templates/apply-environment-settings.yml` | run live (adotest, 2026-11-17) |
| `wf-promote.yml` | `templates/promote.yml` | run live (adotest, 2026-11-17) |
| `wf-destroy-environment.yml` | `templates/destroy-environment.yml` | run live (adotest, 2026-11-17) |

What changed in the port, beyond syntax:

* **No `platform_ref` input.** Tools (`tools/render-values`, `pipelines/scripts`)
  come from `checkout: platform`, which is the template's own tag.
* **No Azure login retries.** One service connection credential for all apps
  replaces the per-repo credential and its propagation race (ledger 58).
* **Terraform 1.11.4** (was 1.9.8): the azurerm backend accepts Azure
  DevOps' OIDC token (`ARM_ADO_PIPELINE_SERVICE_CONNECTION_ID` with
  `System.AccessToken`/`System.OidcRequestUri`) only from 1.11.2; 1.10.5
  treated the request URL as GitHub's and failed with HTTP 405 (first live
  run, 2026-11-17). **Cut-over consequence:** once an app's state is written
  by 1.11, its GitHub workflows need 1.11 too for a rollback.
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

## Open items

* Done: Key Vault Secrets User for `launchpad-app-workflows` on the platform
  vault (`cluster/keyvault.tf`, applied 2026-11-17).
* Done (A2, run live 2026-11-17): pipeline definitions, environments
  `<app>-<env>` with exclusive locks (provisioned per environment, including
  ones created later, via `add_env`), the two variable groups, and per-pipeline
  authorizations: `azure-devops/` + `provision-pipelines.yml`
  ([process page](../docs/processes/provision-pipelines.md)).
* Done: Queue builds + Edit queue build configuration for the build service
  on `<app>-create-environment` (`azure-devops/app`, ledger 67).
* GitHub and Azure DevOps both react to a push while both exist: two
  create-environment runs for one state (the state lock serializes them).
  The cut-over (A6) removes the app's GitHub workflows; the test removed
  `build-push.yml` to isolate Azure DevOps.
* Once an app's state is written by Terraform 1.11 (Azure DevOps), the
  GitHub workflows (1.9.8) can't use it. Done in A5: platform-api runs an
  app's operations (including `decommission_service`'s destroys) where its
  pipelines are: Azure DevOps once `<app>-create-environment` exists and
  `<app>-infra` has the filled-in caller.
* `<app>-apply-settings` doesn't yet run on a push that changes
  `environments/*.k8s.yaml` (the GitHub workflow does); needed before the
  cut-over (A6).
* Done in A5: `scaffold_service` writes the callers with the app name filled
  in (from the templates at `TEMPLATE_REF`), in both modes;
  `bump-platform-ref.sh` does it on re-sync.
* Verified live: `scripts/github-app-token.sh`, the Terraform Azure DevOps OIDC
  settings (backend and provider, 1.11.4), `yq`/`UseNode@1` on the hosted image,
  the Key Vault-linked variable group.
