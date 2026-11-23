# Continuous deployment to ci

> **In one sentence:** every push to an app's `main` branch builds one image
> and puts it on the app's `ci` environment automatically.

## Executive summary

On every push to `main` of the app's code repo (`{app}-src`, or `{app}` in
the single layout), the app's build pipeline builds the image
`{app}-src:<commit>` in ACR, scans it, then updates the `ci` environment's
deployment record in `launchpad-gitops`; ArgoCD rolls it out within a few
minutes at `https://{app}-ci.launchpad.grot.io`. That same image is what you
later [promote](./promote.md). The build is `{app}-build` on Azure DevOps or
**Build and deploy** on GitHub Actions; both run the same steps. On a
brand-new app the first build runs before `ci` exists; `ci` is then created
with that image.

If the push changes `descriptor.yaml`'s resource types, the build hands the
deploy to create-environment ci instead, so new resources exist before the
code that uses them ([update an app](./update-an-app.md)). In the single
layout, a push that only changes `infrastructure/` doesn't build.

## Workflow

```mermaid
flowchart LR
  A[git push main] --> B[build: az acr build app-src:sha, scan]
  B --> C{applications/app/ci exists?}
  C -- no --> E[skip: create-environment ci will use this image]
  C -- yes --> R{descriptor resources changed?}
  R -- no --> D[bump the ci image tag in launchpad-gitops]
  R -- yes --> H[queue create-environment ci with this image]
  D --> F[ArgoCD rolls app-ci]
  H --> F
```

## Run it

Push to `main`. Watch it: Azure DevOps → Pipelines → `{app}-build`, or the
code repo → Actions → **Build and deploy**. The portal's Jobs page and
`get_service_status` show the result. To deploy a chosen commit without
pushing: [deploy](./deploy.md).

## Automated vs manual

Fully automated; scaffold sets everything up. GitHub apps hand a resource
change to create-environment through the `launchpad-env-dispatcher` GitHub
App ([prerequisite P10](../prerequisites.md#p10-github-app-launchpad-env-dispatcher-phase-4b));
Azure DevOps apps queue the pipeline with the build's own token.

## Where things live

| What | Azure DevOps | GitHub Actions |
|---|---|---|
| Caller in the code repo | `pipelines/build.yaml` | `.github/workflows/build-push.yml` |
| Shared steps | `pipelines/templates/build-and-deploy.yml` | `.github/workflows/wf-build-and-deploy.yml` |
| Writes to gitops with | `gitops-writer` App key from variable group `launchpad-platform-secrets` | `GITOPS_WRITER_*` repo variable and secret |

## Troubleshooting

| Symptom | Fix |
|---|---|
| GitHub: build login `AADSTS700213` | the repo's federated credential (created by scaffold); re-run after a minute |
| Azure DevOps: build waits for an agent | the free tier runs one job at a time; it starts when the running job ends |
| Deploy step can't push to gitops | the `launchpad-gitops-writer` App is installed on `launchpad-gitops` and its key is in the vault ([prerequisites](../prerequisites.md) P7) |
| GitHub: build fails "no ENV_DISPATCHER_APP_ID" on a resource change | P10, then `update_service` once for that app |
| A rare push conflict with a create-environment run | re-run the failed run |
