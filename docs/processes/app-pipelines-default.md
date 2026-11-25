# Choose where new apps' pipelines run (Azure DevOps or GitHub)

> **In one sentence:** each new app can choose Azure DevOps or GitHub Actions
> pipelines when it's created; one Terraform variable sets the default for
> apps that don't choose (Azure DevOps). Existing apps keep whatever they have.

## Executive summary

Every app's repos live on GitHub. Its pipelines (build, create, promote and
destroy environments, apply settings) run in **Azure DevOps** or in **GitHub
Actions**. platform-api works out which one for each existing app on its own:
an app is on Azure DevOps when its infra repo (`{app}-infra`, or `{app}` in
the single layout) has a filled-in `pipelines/create-environment.yaml` and
the `{app}-create-environment` pipeline exists in Azure DevOps. Which
pipeline or workflow runs each operation:
[where an app's operations run](./README.md#where-an-apps-operations-run). So the only real choice is where **new** apps go:

* **Per app:** `scaffold_service` takes `pipelines: azure-devops | github`; in the
  portal it's the **pipelines** dropdown on the New app form. Both kinds run side
  by side on the same platform-api.
* **Default**, for an app created without that choice: the `new_app_pipelines`
  variable in `cluster/variables.tf`:

* `"azure-devops"` (current default, chosen 2026-11-18)
* `"github"`

Changing it takes a few minutes, needs no code change, and doesn't touch any
existing app.

## How it works

```mermaid
flowchart LR
  A[scaffold_service<br/>pipelines?] -->|given| B[that system]
  A -->|not given| C[platform default<br/>NEW_APP_PIPELINES]
  B --> D[Azure DevOps or<br/>GitHub Actions pipelines]
  C --> D
```

1. **Each new app picks a pipeline system** at scaffold: `azure-devops` or
   `github`. Both work side by side on one platform.
2. **Without a choice, the platform default applies**: the
   `new_app_pipelines` variable in `cluster/variables.tf`, which Terraform
   writes into platform-api's ConfigMap as `NEW_APP_PIPELINES`.
3. **For existing apps nothing is stored**: platform-api detects the system
   from the app's infra repo (a filled-in `pipelines/create-environment.yaml`)
   and the `{app}-create-environment` pipeline in Azure DevOps.
4. **Changing the default** is a cluster change: PR into `develop`, release
   to `main`, plan and apply, restart platform-api. Existing apps don't
   move.

## Run it

### Choose for one app

Ask for it when creating the app, for example (MCP, through Claude or the portal):

```json
{ "appName": "my-app", "resources": ["keyvault"], "pipelines": "github" }
```

The job's first steps say which was used ("pipelines: GitHub Actions"), and
`list_apps`, `get_service_status` and the portal's app card show it
afterwards. A scaffold that stopped partway and is run again keeps the
earlier choice if it was Azure DevOps (its GitHub workflows are already gone).

### Switch the default to GitHub Actions

1. In `launchpad-platform-infra`, edit `cluster/variables.tf`, variable
   `new_app_pipelines`:

   ```hcl
   default = "github"
   ```

   Open a PR into `develop` and merge it; it reaches `main` with the next
   `develop` → `main` PR.

2. Once it's on `main`: plan, review, apply and restart (fish):

   ```fish
   cd ~/code/launchpad/launchpad-platform-infra
   gh workflow run plan-cluster.yml --ref main
   # open the run; its plan must show the ConfigMap change
   #   kubernetes_config_map_v1.platform_api  ~ "NEW_APP_PIPELINES" = "azure-devops" -> "github"
   #   plus only the expected AKS drift (ledger 34)
   gh workflow run apply-cluster.yml --ref main -f confirm=apply -f plan_run_id=<plan run id>
   kubectl rollout restart deploy/platform-api -n launchpad-platform
   ```

   ([cluster apply](./cluster-apply.md); applies run from `main` only.)

3. Check:

   ```fish
   kubectl -n launchpad-platform get configmap platform-api-config -o jsonpath='{.data.NEW_APP_PIPELINES}'
   # github
   ```

### Switch the default back to Azure DevOps

Do the same steps with `default = "azure-devops"`.

### Turn Azure DevOps off completely

Set `azure_devops_org_url` to `""` in the same file, then plan, apply and
restart as above. platform-api then works with GitHub only. Any app whose
pipelines are in Azure DevOps stops working through platform-api, so do this
only when no such apps exist.

## Automated vs manual

Plan and apply are automated, behind the review gate (`cluster-apply.md`). The
manual parts:
* choosing the value;
* reviewing the plan;
* restarting the pod: platform-api reads its settings at start, and Terraform
  doesn't restart it.

Azure DevOps mode also needs prerequisite P12 (organization, service connections,
platform-api's identity in the organization). P12 is done.

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-infra` | `cluster/variables.tf` (`new_app_pipelines`, `azure_devops_org_url`, `azure_devops_project`) | the platform default |
| | `cluster/platform-api.tf` (ConfigMap `platform-api-config`: `NEW_APP_PIPELINES`, `AZURE_DEVOPS_*`) | how the default reaches platform-api |
| | `azure-devops/app/` | an Azure DevOps app's pipelines ([provision pipelines](./provision-pipelines.md)) |
| `launchpad-platform-api` | `src/mcp/tools/scaffoldService.ts` (input `pipelines`), `src/appPipelines.ts` | the per-app choice; detecting an existing app's system |
| | `docs/azure-devops.md` | how platform-api runs operations in Azure DevOps |
| App infra repo | `pipelines/*.yaml` (Azure DevOps) or `.github/workflows/*.yml` (GitHub) | the callers the app keeps |

## Troubleshooting

| Symptom | Fix |
|---|---|
| A new app got the wrong kind of pipelines | pass `pipelines` explicitly; if you changed the default, the pod wasn't restarted: `kubectl rollout restart deploy/platform-api -n launchpad-platform` |
| An Azure DevOps operation fails with HTTP 203/401 or `TF215106` | platform-api's access in Azure DevOps (P12, ledger 68): see `provision-pipelines.md` and launchpad-platform-api `docs/azure-devops.md` |
