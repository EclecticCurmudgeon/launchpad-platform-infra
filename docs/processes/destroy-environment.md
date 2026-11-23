# Destroy an environment

> **In one sentence:** remove one environment of an app, its deployment and
> its Azure resources, without touching the others.

## Executive summary

Destroying an environment first deletes its folder in `launchpad-gitops`
(ArgoCD removes the running app and its namespace), then destroys its Azure
resources with Terraform from that environment's own state, including any
data. Other environments are untouched. It needs a typed confirmation
(`{app}-{env}`), and `ci`, where every build deploys, also needs `force`. It
runs as the app's destroy pipeline (`{app}-destroy-environment` on Azure
DevOps, **Destroy environment** on GitHub Actions). To remove a whole app,
use [decommission](./decommission-service.md).

## Workflow

```mermaid
flowchart LR
  A[destroy_environment app env confirm] --> P[destroy pipeline]
  P --> B[delete applications/app/env]
  B --> C[ArgoCD prunes app-env and its namespace]
  P --> D[terraform destroy, state app/env]
```

## Run it

Portal: **Run → destroy_environment** (type the name to confirm). MCP:
`destroy_environment {"appName":"orders-service","env":"qa","confirm":"orders-service-qa"}`.
By hand: `{app}-destroy-environment` in Azure DevOps (`env`, `confirm`), or
the infra repo → Actions → **Destroy environment**.

## Automated vs manual

Automated; the confirmation is deliberate. Left behind: the emptied state
blob, and on Azure DevOps the environment `{app}-{env}` in the project
(removed the next time the app's pipelines are provisioned, and with the
app).

## Where things live

| What | Where |
|---|---|
| Shared steps | `pipelines/templates/destroy-environment.yml` (Azure DevOps), `.github/workflows/wf-destroy-environment.yml` (GitHub) |
| Callers | `launchpad-app-infra-template/pipelines/destroy-environment.yaml`, `.github/workflows/destroy-environment.yml` |
| API | `launchpad-platform-api/src/environments.ts` (`destroyEnvironment`) |

## Troubleshooting

| Symptom | Fix |
|---|---|
| "confirm must be exactly …" | pass `{app}-{env}` |
| Terraform destroy fails mid-way | re-run: destroy is idempotent |
