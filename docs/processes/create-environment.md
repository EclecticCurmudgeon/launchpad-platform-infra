# Create an environment

> **In one sentence:** one call gives an app a new, isolated environment
> (e.g. `qa`) running the same build as another, at its own URL.

## Executive summary

Every app can have several environments: `ci` (created with the app) and any
others you add, such as `qa` or `staging`. Each one gets its own namespace,
Azure resource group, identity, Terraform state (`{app}/{env}.tfstate`) and
resources, and its own address `https://{app}-{env}.launchpad.grot.io`. A new
environment copies the **exact image** another environment runs (default
`ci`), so a build is tested once and then promoted, never rebuilt. Running
it again on an existing environment reconciles it. It runs as the app's
create-environment pipeline (`{app}-create-environment` on Azure DevOps,
**Create environment** on GitHub Actions); on Azure DevOps the platform
first adds the environment `{app}-{env}` (with its lock) to the app's
pipelines.

## How it works

```mermaid
flowchart LR
  A[create_environment<br/>app, env] --> B[create-environment<br/>pipeline]
  B --> C[Terraform: resource group,<br/>identity, resources]
  C --> D[commit applications/app/env<br/>with ci's image]
  D --> E[ArgoCD deploys<br/>app-env]
```

1. **You ask** for an environment name (e.g. `qa`) in the portal or over
   MCP; by default it copies the image `ci` runs.
2. **platform-api runs the app's create-environment pipeline** (on Azure
   DevOps it first adds the environment `{app}-{env}`, which gives each
   environment its own lock).
3. **The pipeline runs Terraform** in the app's Terraform folder: one call
   to `modules/app-environment` creates the resource group, identity and
   resources, with state in `{app}/{env}.tfstate`.
4. **It writes the deployment record**: `application.yaml`, `values.yaml`
   (image, settings, resource wiring) and `instance.yaml` in
   `launchpad-gitops/applications/{app}/{env}/`.
5. **ArgoCD deploys it** to namespace `{app}-{env}` at
   `https://{app}-{env}.launchpad.grot.io`.

Running it again on an existing environment reconciles it (same steps,
only differences change).

<details><summary>Detailed flow</summary>

```mermaid
sequenceDiagram
  participant U as You / agent
  participant API as platform-api
  participant P as create-environment pipeline
  participant GO as launchpad-gitops
  participant A as ArgoCD
  U->>API: create_environment(app, env, imageFrom=ci)
  API-->>U: job id
  API->>P: run (Azure DevOps: after adding environment app-env)
  P->>GO: read the image tag of applications/app/ci
  P->>P: wait for the image in ACR, terraform apply (state app/env)
  P->>GO: commit applications/app/env/ (application, values, instance)
  A->>A: deploy app-env (namespace app-env)
  U->>API: get_job, succeeded, url
```

</details>

## Run it

Portal: **Run → create_environment**, or **Promote from here** on an
environment with a new target name (it creates the environment with that
build). MCP:
`create_environment {"appName":"orders-service","env":"qa"}`, then
`get_job {"jobId":"…"}`. The image comes from `imageFrom` (default `ci`), or
from an exact build with `imageTag` (a commit of `main`, short or full SHA,
already built; `deploy` builds one), e.g.
`create_environment {"appName":"orders-service","env":"ci","imageTag":"4f2a9c1"}`
to re-apply ci on a specific build. Optional `location` for a new
environment's region.

By hand: `{app}-create-environment` in Azure DevOps (parameters `env`,
`resources`, `imageTag` or `imageFrom`), or the infra repo → Actions →
**Create environment** (`env`, `resources`, `image_tag` or `image_from`).
On Azure DevOps, run it by hand only for an environment that already
exists; a new one needs its Azure DevOps environment first, which the
platform adds.

Names: 2–8 lowercase letters/digits starting with a letter (`qa`, `staging`,
`uat2`). Per-environment Terraform overrides go in `environments/{env}.tfvars`
in the infra repo (`infrastructure/environments/` in the single layout;
committed, no secrets).

## Automated vs manual

Fully automated.

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-api` | `src/environments.ts` (`createEnvironment`), `src/appPipelines.ts` | starts the pipeline (and the Azure DevOps environment), tracks the job |
| App infra repo (`{app}-infra`, or `{app}/infrastructure/`) | `main.tf`, `variables.tf`, `environments/{env}.tfvars`, `pipelines/create-environment.yaml`, `.github/workflows/create-environment.yml` | the app's Terraform and the pipeline caller |
| `launchpad-platform-infra` | `pipelines/templates/create-environment.yml`, `.github/workflows/wf-create-environment.yml` | shared steps |
| | `modules/app-environment/` and the resource modules | what Terraform creates ([app Terraform pattern](../patterns/terraform/app-shared-module.md)) |
| | `tools/render-values/` | renders `values.yaml` from Terraform outputs and settings |
| `launchpad-gitops` | `applications/{app}/{env}/` | the deployment record ArgoCD syncs |
| Terraform state storage | `{app}/{env}.tfstate` | one state per app environment |

## Troubleshooting

| Symptom | Fix |
|---|---|
| "environment 'ci' doesn't exist" | create or check the source env (`get_service_status`) |
| Stuck "waiting for {app}-src:<sha>" | the build failed or hasn't run: check the build pipeline |
| Azure DevOps: run waits for approval or a lock | another run holds environment `{app}-{env}`; it continues when that ends |
| Pod `CreateContainerConfigError` / CSI mount errors | identity/vault wiring: `launchpad-app-infra-template/docs/identity.md` |
| Site times out | your IP changed ([allowlist](./ingress-allowlist.md)) |
| "could not create the database user" | the SQL step connects as the server's Entra admin through a temporary firewall rule; check the step log (a paused DB is retried) |
| `/health/dependencies` shows a resource failing | the check's `detail` names the problem (permission vs network vs not yet resumed) |
