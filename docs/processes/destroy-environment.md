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

## How it works

```mermaid
flowchart LR
  A[destroy_environment<br/>typed confirm] --> B[destroy pipeline]
  B --> C[delete applications/app/env<br/>in launchpad-gitops]
  C --> D[ArgoCD removes the app<br/>and its namespace]
  B --> E[terraform destroy<br/>state app/env]
```

1. **You ask** to destroy `{app}-{env}` and type that name to confirm
   (`ci` also needs `force`).
2. **platform-api runs the app's destroy pipeline.**
3. **It deletes the environment's folder** in `launchpad-gitops`; ArgoCD
   removes the running app and its namespace.
4. **It runs `terraform destroy`** from that environment's own state,
   deleting its resource group, identity, resources and their data.
5. Other environments are untouched.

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

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-api` | `src/environments.ts` (`destroyEnvironment`) | checks the confirmation, runs the pipeline |
| App infra repo | `pipelines/destroy-environment.yaml`, `.github/workflows/destroy-environment.yml` | the pipeline caller |
| `launchpad-platform-infra` | `pipelines/templates/destroy-environment.yml`, `.github/workflows/wf-destroy-environment.yml` | shared steps |
| `launchpad-gitops` | `applications/{app}/{env}/` | deleted first |
| Terraform state storage | `{app}/{env}.tfstate` | what `terraform destroy` reads (emptied, kept) |

## Troubleshooting

| Symptom | Fix |
|---|---|
| "confirm must be exactly …" | pass `{app}-{env}` |
| Terraform destroy fails mid-way | re-run: destroy is idempotent |
