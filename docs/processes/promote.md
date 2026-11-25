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

## How it works

```mermaid
flowchart LR
  A[promote app<br/>ci to qa] --> B{qa exists and<br/>same resources?}
  B -- yes --> C[promote pipeline:<br/>copy ci's image tag]
  B -- no --> D[create-environment qa<br/>with ci's image]
  C --> E[ArgoCD rolls app-qa]
  D --> E
```

1. **You choose source and target** (**Promote from here** in the portal,
   or `promote`).
2. **platform-api compares them.** If the target doesn't exist, or the
   build's resource types differ from the target's, it runs
   create-environment for the target with the source's image.
3. **Otherwise the promote pipeline copies the image tag** from the
   source's `values.yaml` to the target's in `launchpad-gitops`.
4. **ArgoCD rolls the target** onto exactly the build you tested.

## Run it

Portal: **Promote from here** on the source environment. MCP:
`promote {"appName":"orders-service","from":"ci","to":"qa"}`, then `get_job`.
By hand: `{app}-promote` in Azure DevOps (parameters `from`, `to`), or the
infra repo → Actions → **Promote**.

## Automated vs manual

Fully automated.

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-api` | `src/environments.ts` (`promote`) | decides promote vs create-environment, tracks the job |
| App infra repo | `pipelines/promote.yaml`, `.github/workflows/promote.yml` | the pipeline caller |
| `launchpad-platform-infra` | `pipelines/templates/promote.yml`, `.github/workflows/wf-promote.yml` | shared steps: copy the image tag |
| `launchpad-gitops` | `applications/{app}/{from}/values.yaml` → `applications/{app}/{to}/values.yaml` | the tag that moves |

## Troubleshooting

| Symptom | Fix |
|---|---|
| "already runs <sha>" | nothing to do |
| Pipeline by hand: "{app}-qa doesn't exist" or "resources differ" | use the portal or MCP `promote` |
