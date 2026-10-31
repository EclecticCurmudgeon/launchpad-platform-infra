# Deploy a version to ci

> **In one sentence:** put any commit of an app's `main` branch (default:
> the latest) on its `ci` environment without pushing anything.

## Executive summary

Normally `ci` changes only when someone pushes to `<app>-src` `main`.
**Deploy** runs the same Build and deploy workflow on demand for a chosen
commit: it builds the image only if the registry doesn't have that commit
yet (an older commit usually is there already), then deploys it to `ci`.
That makes it the way to roll `ci` back to a known-good commit, or to
redeploy after a failed run. If that commit's `descriptor.yaml` has
different resource types, they're applied first, exactly as on a push
([update an app](./update-an-app.md)). Only commits on `main` can be
deployed, because each repo's Azure sign-in trusts `main` only.

## Workflow

```mermaid
flowchart LR
  D[deploy appName commit?] --> C{commit on main?}
  C -- no --> X[refused]
  C -- yes --> W[Build and deploy, commit=SHA]
  W --> I{image in ACR?}
  I -- yes --> S[skip build]
  I -- no --> BD[build]
  S --> R{resources change?}
  BD --> R
  R -- no --> T[ci image tag = SHA]
  R -- yes --> E[create-environment ci]
```

## Run it

Portal: **Apps → Deploy to ci** (leave `commit` empty for latest main).
MCP: `deploy { "appName": "orders-service", "commit": "4638c97" }`, then
`get_job`. GitHub: `<app>-src` → Actions → **Build and deploy** → Run
workflow, `commit` input.

## Automated vs manual

Automated. Apps scaffolded before platform v0.6.0 need
`bump-platform-ref.sh v0.6.0` once (their workflow lacks the `commit`
input; `deploy` says so).

## Where things live

| What | Where |
|---|---|
| Workflow | `wf-build-and-deploy.yml` (`commit` input), called by `<app>-src/.github/workflows/build-push.yml` |
| API | `launchpad-platform-api/src/environments.ts` (`deploy`) |

## Troubleshooting

| Symptom | Fix |
|---|---|
| "is not on main" | Only commits reachable from `main` |
| "predates platform v0.6.0" | `./scripts/bump-platform-ref.sh v0.6.0 --repo <app>-src --push` |
