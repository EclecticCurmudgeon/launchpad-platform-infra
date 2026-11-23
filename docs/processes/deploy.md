# Deploy a version to ci

> **In one sentence:** put any commit of an app's `main` branch (default:
> the latest) on its `ci` environment without pushing anything.

## Executive summary

Normally `ci` changes only on a push to `main`. **Deploy** runs the app's
build pipeline on demand for a chosen commit (`{app}-build` on Azure DevOps,
**Build and deploy** on GitHub Actions): it builds the image only if ACR
doesn't have that commit yet, then deploys it to `ci`. That makes it the way
to roll `ci` back to a known-good commit, or to redeploy after a failed run.
If that commit's `descriptor.yaml` has different resource types, they're
applied first, as on a push ([update an app](./update-an-app.md)). Only
commits on `main` can be deployed.

## Workflow

```mermaid
flowchart LR
  D[deploy app, commit] --> C{commit on main?}
  C -- no --> X[refused]
  C -- yes --> W[build pipeline with commit=SHA]
  W --> I{image in ACR?}
  I -- yes --> S[skip build]
  I -- no --> BD[build]
  S --> R{resources change?}
  BD --> R
  R -- no --> T[ci image tag = SHA]
  R -- yes --> E[create-environment ci]
```

## Run it

Portal: **Apps → Deploy to ci** (leave `commit` empty for the latest main).
MCP: `deploy { "appName": "orders-service", "commit": "4638c97" }`, then
`get_job`. By hand: run `{app}-build` (parameter `commit`) in Azure DevOps,
or the code repo → Actions → **Build and deploy** → Run workflow (`commit`).

## Automated vs manual

Automated.

## Where things live

| What | Where |
|---|---|
| API | `launchpad-platform-api/src/environments.ts` (`deploy`) |
| Pipeline | the build pipeline's `commit` parameter ([continuous deployment](./continuous-deployment.md#where-things-live)) |

## Troubleshooting

| Symptom | Fix |
|---|---|
| "is not on main" | only commits reachable from `main` |
| GitHub: "predates platform v0.6.0" | `./scripts/bump-platform-ref.sh <current tag> --repo {app}-src --push` |
