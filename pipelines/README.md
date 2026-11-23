# Azure DevOps pipeline templates

The Azure DevOps side of an app's pipelines (organization and project
`grot-launchpad`; **every repository stays on GitHub**). These templates are
the counterpart of `.github/workflows/wf-*.yml`: an app's repos keep thin
callers (`pipelines/*.yaml`, from the app templates) that `extends:` a
template here at the release tag the app pins, as GitHub callers
`uses: wf-*@vX.Y.Z`. Each app chooses one system at scaffold
([choose pipelines](../docs/processes/app-pipelines-default.md)); the
pipeline definitions, environments and permissions come from
[provision pipelines](../docs/processes/provision-pipelines.md). Which
pipeline runs which operation:
[where an app's operations run](../docs/processes/README.md#where-an-apps-operations-run).

## Layout

| Path | What |
|---|---|
| `templates/<name>.yml` | One template per shared workflow (table below) |
| `scripts/` | Helpers the templates run from a checkout of this repo (`checkout: platform`), so a template and its scripts always come from the same tag |
| `examples/` | Example app callers (the real callers are in the app templates' `pipelines/`) |

## Templates

| Template | GitHub counterpart | Run by |
|---|---|---|
| `templates/build-and-deploy.yml` | `wf-build-and-deploy.yml` | `{app}-build` (push to main, or `deploy`) |
| `templates/create-environment.yml` | `wf-create-environment.yml` | `{app}-create-environment` |
| `templates/apply-environment-settings.yml` | `wf-apply-environment-settings.yml` | `{app}-apply-settings` (platform-api or by hand; no push trigger) |
| `templates/promote.yml` | `wf-promote.yml` | `{app}-promote` |
| `templates/destroy-environment.yml` | `wf-destroy-environment.yml` | `{app}-destroy-environment` |

Differences from the GitHub workflows, beyond syntax:

* **No `platform_ref` input.** Tools (`tools/render-values`, `pipelines/scripts`)
  come from `checkout: platform`, which is the template's own tag.
* **No Azure login retries.** One service connection credential for all apps
  replaces the per-repo credential and its propagation race (ledger 58).
* **Terraform 1.11.4** (GitHub: 1.9.8): the azurerm backend accepts Azure
  DevOps' OIDC token (`ARM_ADO_PIPELINE_SERVICE_CONNECTION_ID` with
  `System.AccessToken`/`System.OidcRequestUri`) only from 1.11.2 (ledger 61).
  State written by 1.11 can't be read by the GitHub workflows' 1.9.8, so an
  app doesn't switch systems after its first apply.
* **No env-dispatcher GitHub App.** build-and-deploy queues
  `<app>-create-environment` with `System.AccessToken`.
* **The Terraform folder is found** by `scripts/find-infra-dir.sh` (`.` in
  the split layout, `infrastructure` in the single).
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

`APP_LOCATION` is per app (a repo variable set at scaffold, passed to a new
environment's create-environment by platform-api); `environments/<env>.tfvars`
and the `location` run parameter still win.
