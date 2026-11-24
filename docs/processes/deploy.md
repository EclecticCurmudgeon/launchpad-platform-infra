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

## How it works

```mermaid
flowchart LR
  A[deploy app, commit] --> B{commit on main?}
  B -- no --> X[refused]
  B -- yes --> C[build pipeline<br/>commit=SHA]
  C --> D[build only if ACR<br/>lacks the image]
  D --> E[ci image tag = SHA,<br/>or create-environment ci]
  E --> F[ArgoCD rolls app-ci]
```

1. **You pick a commit** of `main` (default: the latest) in the portal or
   with `deploy`.
2. **platform-api checks** it's on `main` and runs the app's build pipeline
   with that commit.
3. **The pipeline reuses the image** if ACR already has it, otherwise
   builds it.
4. **It deploys to `ci`** the same way a push does: a new image tag in
   `launchpad-gitops`, or create-environment ci first if that commit's
   resource types differ.
5. **ArgoCD rolls `ci`** to that build. This is how you roll `ci` back.

## Run it

Portal: **Apps → Deploy to ci** (leave `commit` empty for the latest main).
MCP: `deploy { "appName": "orders-service", "commit": "4638c97" }`, then
`get_job`. By hand: run `{app}-build` (parameter `commit`) in Azure DevOps,
or the code repo → Actions → **Build and deploy** → Run workflow (`commit`).

## Automated vs manual

Automated.

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-api` | `src/environments.ts` (`deploy`) | checks the commit, runs the build pipeline, tracks the job |
| App code repo | `pipelines/build.yaml`, `.github/workflows/build-push.yml` | the build pipeline, run with its `commit` parameter |
| `launchpad-platform-infra` | `pipelines/templates/build-and-deploy.yml`, `.github/workflows/wf-build-and-deploy.yml` | shared steps ([continuous deployment](./continuous-deployment.md)) |
| `launchpad-gitops` | `applications/{app}/ci/values.yaml` | the image tag that changes |

## Troubleshooting

| Symptom | Fix |
|---|---|
| "is not on main" | only commits reachable from `main` |
| GitHub: "predates platform v0.6.0" | `./scripts/bump-platform-ref.sh <current tag> --repo {app}-src --push` |
