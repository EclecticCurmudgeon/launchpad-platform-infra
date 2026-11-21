# Destroy an environment

> **In one sentence:** remove one environment of an app, its deployment and
> its Azure resources, without touching the others.

## Executive summary

Destroying an environment first deletes its folder in `launchpad-gitops`
(ArgoCD removes the running app), then destroys its Azure resources with
Terraform from that environment's own state, including any data in its
storage or vault. Other environments are untouched. It needs a typed
confirmation (`<app>-<env>`), and `ci`, where every build deploys, also
needs `force`. To remove a whole app, use [decommission](./decommission-service.md).

## Workflow

```mermaid
flowchart LR
  A[destroy_environment app env confirm] --> B[delete applications/app/env]
  B --> C[ArgoCD prunes app-env]
  B --> D[terraform destroy state app/env]
```

## Run it

MCP: `destroy_environment {"appName":"orders-service","env":"qa","confirm":"orders-service-qa"}`.
Or `<app>-infra` → Actions → **Destroy environment**.

## Automated vs manual

Automated; the confirmation is deliberate. Since chart 0.3.0 the namespace
is deleted with the environment (decision N1). Left behind: the emptied
state blob.

## Where things live

`.github/workflows/wf-destroy-environment.yml`; caller
`launchpad-app-infra-template/.github/workflows/destroy-environment.yml`.

## Troubleshooting

| Symptom | Fix |
|---|---|
| "confirm must be exactly …" | pass `<app>-<env>` |
| Terraform destroy fails mid-way | re-run: destroy is idempotent |
