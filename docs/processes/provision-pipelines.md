# Provision Azure DevOps pipelines

> **In one sentence:** Terraform creates, in Azure DevOps, the shared
> variable groups once and, per app, its five pipelines, one locked
> environment per app environment, and every authorization those pipelines
> need, so a run never waits for a manual "Permit".

## Executive summary

Evolution Phase 3 runs app pipelines in Azure DevOps (organization and
project `grot-launchpad`) while every repository stays on GitHub. The app
repos carry thin callers (`pipelines/*.yaml`, from the app templates) that
`extends:` the platform's `pipelines/templates/` at a release tag.
Something has to create the matching pipeline definitions and the resources
they use: that is this process. Two Terraform roots, both run by the GitHub
workflow **Provision Azure DevOps pipelines** (`provision-pipelines.yml`):

| Root | Creates | State key (cluster state account) |
|---|---|---|
| `azure-devops/platform` | variable groups `launchpad-platform` (values from cluster state and Entra) and `launchpad-platform-secrets` (linked to the platform Key Vault) | `azure-devops/platform.tfstate` |
| `azure-devops/app` | pipelines `<app>-build`, `-create-environment`, `-apply-settings`, `-promote`, `-destroy-environment` (folder `\<app>`); environments `<app>-<env>` with an exclusive lock; authorization of both service connections, both variable groups and the app's environments for each of its pipelines | `azure-devops/apps/<app>.tfstate` |

The app's environments are its resource groups `<app>-<env>-rg` plus
`add_env`, so a re-run is always safe and destroyed environments drop out.

## Workflow

```mermaid
flowchart LR
  A[platform: once, or when a shared value changes] --> B[provision-pipelines target=platform]
  C[new app / new environment] --> D[provision-pipelines target=app app=X add_env=Y]
  D --> E[pipelines + env X-Y with lock + authorizations]
  E --> F[X-create-environment env=Y can run]
  G[decommission] --> H[provision-pipelines target=app action=destroy]
```

## Run it

```fish
cd ~/code/launchpad/launchpad-platform-infra
gh workflow run provision-pipelines.yml -f target=platform -f action=apply
gh workflow run provision-pipelines.yml -f target=app -f app=orders-service -f action=plan
gh workflow run provision-pipelines.yml -f target=app -f app=orders-service -f add_env=qa -f action=apply
gh workflow run provision-pipelines.yml -f target=app -f app=orders-service -f action=destroy
```

The app's repos need the `pipelines/*.yaml` callers (generated from the
templates, or added by `bump-platform-ref.sh`) before its pipelines can run;
the definitions themselves can be created first.

## Automated vs manual

Automated: everything above. Manual, once (prerequisite P12): the
organization's Entra connection, the GitHub App installation, both service
connections, and `launchpad-cluster-apply` in the organization
(`scripts/setup-azure-devops.sh`). platform-api (step A5) runs this workflow
itself: `scaffold_service` with `NEW_APP_PIPELINES=azure-devops` (before the
first push, `add_env=ci`), `create_environment` / `promote` for an
environment Azure DevOps doesn't have yet (`add_env`), and
`decommission_service` (`action=destroy`, after the environments). It
dispatches it at `PLATFORM_INFRA_REF` (default `main`) with its GitHub token.

## Where things live

`azure-devops/platform`, `azure-devops/app`,
`.github/workflows/provision-pipelines.yml`; the callers in
`launchpad-app-infra-template/pipelines/` and
`launchpad-dotnet-app-template/pipelines/`; the templates in
`pipelines/templates/` (contract: `pipelines/README.md`).

## Troubleshooting

| Symptom | Fix |
|---|---|
| Azure login fails `AADSTS700213` (no matching federated identity) | the workflow ran from a branch `launchpad-cluster-apply` doesn't trust; run it from `main` or `develop` (`bootstrap-platform.sh` section 2) |
| A run stops at "This pipeline needs permission to access a resource" | the resource isn't in `shared_resources` / the environment list; re-run target=app (with `add_env` for a new environment) |
| `VS800075` / environment `<app>-<env>` not found | the environment wasn't provisioned: re-run target=app with `add_env=<env>` before create-environment |
| Variable group shows no secrets / "Key Vault access denied" | `launchpad-app-workflows` needs Key Vault Secrets User on the platform vault (`cluster/keyvault.tf`) |
| `<app>-build` can't queue `<app>-create-environment`: HTTP 500 `TF215106 ... needs Queue builds` / `Edit queue build configuration` | the app root grants both to the build service on that pipeline; re-run target=app (ledger 67) |
| `TF400898: An Internal Error Occurred` on `azuredevops_pipeline_authorization` | parallel authorizations of the same resource collide; the workflow applies the app root with `-parallelism=1`. Re-run if it still appears |
