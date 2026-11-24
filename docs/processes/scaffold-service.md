# Scaffold a service

> **In one sentence:** one request creates a new app: its repos, its
> pipelines, its first build and its `ci` environment running at its own URL.

## Executive summary

`scaffold_service` turns an app name and a list of Azure resource types
(`storage`, `keyvault`, `sql`, `servicebus`, `redis`) into a running service.
Two choices per app, each with a platform default:

* **where its pipelines run** (`pipelines`): `azure-devops` (default) or
  `github` ([choose pipelines](./app-pipelines-default.md));
* **its repo layout** (`repoLayout`): `split` (default) = `{app}-src` (code)
  and `{app}-infra` (Terraform), or `single` = one repo `{app}` with the
  Terraform in `infrastructure/` ([repo layout](./app-repo-layout.md)).

It creates the repos from the two templates, sets up the pipelines, builds
the first image and creates **`ci`**: its own resource group, identity and
resources, deployed at `https://{app}-ci.launchpad.grot.io`. From then on
every push to the code repo's `main` redeploys `ci`. The call returns a
**job id** at once; [follow it](./jobs.md) with `get_job` (typically 8–15
minutes; Azure SQL and Redis add a few).

## How it works

```mermaid
flowchart LR
  A[scaffold_service<br/>name, resources] --> B[repos from<br/>the templates]
  B --> C[pipelines:<br/>Azure DevOps or GitHub]
  C --> D[first build:<br/>image app-src:sha]
  D --> E[create-environment ci:<br/>Terraform]
  E --> F[gitops commit,<br/>ArgoCD deploys app-ci]
```

1. **You ask** in the portal (**Apps → New app**) or over MCP, with a name,
   resource types and optionally the pipeline system and repo layout.
2. **platform-api creates the repos** from the two templates
   (`{app}-src` + `{app}-infra`, or one repo `{app}`) and writes the app's
   name and resources into `descriptor.yaml`.
3. **It sets up the pipelines.** Azure DevOps: Terraform creates the app's
   five pipelines and its `ci` environment ([provision
   pipelines](./provision-pipelines.md)). GitHub: repo settings and a
   federated credential per repo.
4. **The first build runs** and pushes `{app}-src:<commit>` to ACR.
5. **`ci` is created** with that image: Terraform makes its resource group,
   identity and resources, then commits `applications/{app}/ci/` to
   `launchpad-gitops`.
6. **ArgoCD deploys it** at `https://{app}-ci.launchpad.grot.io`. The job
   reports success with the URL.

On Azure DevOps the pipelines must exist before the first push, so steps 3
and 4 swap order compared with GitHub; the result is the same.

<details><summary>Detailed flow</summary>

```mermaid
flowchart TD
  A[scaffold_service] --> R[create repos from the templates<br/>split: app-src + app-infra, single: app]
  R --> P{pipelines}
  P -- github --> G1[repo variables and secrets,<br/>a federated credential per repo]
  G1 --> G2[commit descriptor: first build starts]
  G2 --> G3[pipeline callers committed]
  P -- azure-devops --> D1[pipeline callers committed,<br/>GitHub workflows removed]
  D1 --> D2[provision pipelines: app-build, app-create-environment, ...<br/>and environment app-ci]
  D2 --> D3[commit descriptor: app-build runs, scaffold waits for it]
  G3 --> C[create-environment ci with that image]
  D3 --> C
  C --> T[terraform apply, state app/ci]
  T --> W[commit applications/app/ci in launchpad-gitops]
  W --> K[ArgoCD deploys app-ci]
```

</details>

## Run it

Portal: **Apps → New app** (name, resources, pipelines, layout, region,
secrets). MCP ([connect a client](./connect-mcp-client.md)):

```text
scaffold_service { "appName": "orders-service", "resources": ["storage", "keyvault"] }
scaffold_service { "appName": "shop", "resources": ["sql"], "pipelines": "github", "repoLayout": "single" }
get_job          { "jobId": "…" }
```

Names: lowercase, start with a letter, hyphens allowed, not `launchpad-*`.
Optional: `location` (eastus, eastus2, centralus, westus2, westus3,
canadacentral; SQL stays in centralus), `secrets` (named secrets, see
[resources](../resources.md#named-secrets)), `pipelines`, `repoLayout`. The
job's first steps say which pipelines and layout were used.

## Automated vs manual

Fully automated. If a run fails part-way, run `scaffold_service` again with
the same name: it **resumes** (reuses the repos it made, re-applies their
settings and credentials, creates `ci`), keeping its earlier pipelines and
layout. A name whose repos and `ci` all exist is refused;
[decommission](./decommission-service.md) it first to start over. Only one
scaffold or decommission runs per app at a time.

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-api` | `src/orchestrator.ts` (`scaffoldService`), `src/repoLayout.ts`, `src/appPipelines.ts`, `src/github/templates.ts`, `src/azure/federatedCredentials.ts` | runs the steps; picks repos and pipeline system; GitHub and Entra calls |
| `launchpad-dotnet-app-template` | `descriptor.yaml`, `src/`, `Dockerfile`, `pipelines/build.yaml`, `.github/workflows/build-push.yml` | becomes the code repo (`{app}-src` or `{app}`) |
| `launchpad-app-infra-template` | `main.tf`, `variables.tf`, `pipelines/*.yaml`, `.github/workflows/*.yml` | becomes the Terraform and environment pipelines (`{app}-infra` or `{app}/infrastructure/`) |
| `launchpad-platform-infra` | `azure-devops/app/`, `.github/workflows/provision-pipelines.yml` | creates an Azure DevOps app's pipelines ([provision pipelines](./provision-pipelines.md)) |
| | `pipelines/templates/`, `.github/workflows/wf-*.yml`, `modules/app-environment/` | the shared build and environment steps and Terraform the app pins |
| `launchpad-gitops` | `applications/{app}/ci/` | written by create-environment; ArgoCD deploys it |

Which pipeline does what: [where an app's operations run](./README.md#where-an-apps-operations-run).

## Troubleshooting

| Symptom | Fix |
|---|---|
| Job failed at a pipeline run | open the run link in `get_job` (or Jobs → Activity), fix, run `scaffold_service` again to resume |
| GitHub: login `AADSTS700213` | credential propagation; the API waits 60 s; run `scaffold_service` again |
| Azure DevOps: "Azure DevOps isn't configured on this platform" | platform-api lacks `AZURE_DEVOPS_ORG_URL` / `AZURE_DEVOPS_PROJECT`; use `pipelines: github` or set them ([prerequisite P12](../prerequisites.md)) |
| Azure DevOps: resuming with `pipelines: github` refused | the earlier run already moved the app to Azure DevOps; resume with `azure-devops`, or decommission first |
| "already scaffolded" | use `update_service` / `deploy`, or decommission first |
| "A repo named … already exists and isn't a Launchpad app" | `single` needs a free repo name `{app}`: choose another name or `split` |
| GitHub: module download "Invalid username or token" | the `launchpad-module-reader` app/key ([prerequisites](../prerequisites.md) P6) |
| "already has a running scaffold_service job" | wait for it (`get_job`), then retry |
