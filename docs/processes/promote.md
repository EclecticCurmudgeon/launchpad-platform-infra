# Promote a build

> **In one sentence:** move an environment onto the exact build another
> environment runs, e.g. take what passed in `ci` into `qa`.

## Executive summary

Builds happen once and land in `ci` automatically. Promoting copies that
exact image (the commit SHA) from one environment to another, so what you
tested is what you release. Normally only the deployment record in
`launchpad-gitops` changes; ArgoCD rolls the target forward within a few
minutes. Through the portal or MCP, promote also:

* **creates** the target environment if it doesn't exist (with that image
  and that build's resource types);
* **changes the target's resources first** when the build's
  `descriptor.yaml` lists different types (additions; removals wait for
  confirmation, see [update an app](./update-an-app.md)).

Run by hand, the app's promote pipeline (`{app}-promote` on Azure DevOps,
**Promote** on GitHub Actions) only moves images between existing
environments and refuses when the resources differ.

## Workflow

```mermaid
flowchart LR
  A[promote app ci to qa] --> X{qa exists?}
  X -- no --> C[create-environment qa with ci's image]
  X -- yes --> R{resources differ?}
  R -- yes --> E[create-environment qa: resources, then image]
  R -- no --> P[promote pipeline: copy ci's image tag to qa]
  P --> D[ArgoCD rolls app-qa]
  E --> D
  C --> D
```

## Run it

Portal: **Promote from here** on the source environment. MCP:
`promote {"appName":"orders-service","from":"ci","to":"qa"}`, then `get_job`.
By hand: `{app}-promote` in Azure DevOps (parameters `from`, `to`), or the
infra repo → Actions → **Promote**.

## Automated vs manual

Fully automated.

## Where things live

| What | Where |
|---|---|
| Shared steps | `pipelines/templates/promote.yml` (Azure DevOps), `.github/workflows/wf-promote.yml` (GitHub) |
| Callers | `launchpad-app-infra-template/pipelines/promote.yaml`, `.github/workflows/promote.yml` |
| API (create or reconcile first) | `launchpad-platform-api/src/environments.ts` (`promote`) |

## Troubleshooting

| Symptom | Fix |
|---|---|
| "already runs <sha>" | nothing to do |
| Pipeline by hand: "{app}-qa doesn't exist" or "resources differ" | use the portal or MCP `promote` |
