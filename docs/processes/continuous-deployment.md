# Continuous deployment to ci

> **In one sentence:** every push to an app's `main` branch builds one image
> and puts it on the app's `ci` environment automatically.

## Executive summary

Each app's source repo has one workflow, **Build and deploy**. On every push
to `main` it builds the image `<app>-src:<commit>` in ACR, then updates the
`ci` environment's deployment record in `launchpad-gitops`; ArgoCD rolls it
out within a few minutes at `https://<app>-ci.launchpad.grot.io`. That same
image is what you later [promote](./promote.md) to other environments. On a
brand-new app the first build runs before `ci` exists; `ci` is then created
with that image.

If the push changes `descriptor.yaml`'s resource types, the build hands the
deploy to `create-environment ci` instead, so new resources exist before the
code that uses them ([update an app](./update-an-app.md)).

## Workflow

```mermaid
flowchart LR
  A[git push main in app-src] --> B[az acr build app-src:sha]
  B --> C{applications/app/ci exists?}
  C -->|yes| D[gitops-writer bumps the ci image tag]
  C -->|no| E[skip: create-environment ci will use this image]
  D --> F[ArgoCD rolls app-ci]
```

## Run it

Push to `<app>-src` `main`. Watch: `<app>-src` → Actions → **Build and deploy**.

## Automated vs manual

Fully automated. The workflow's settings are set by `scaffold_service`.

## Where things live

`.github/workflows/wf-build-and-deploy.yml`; caller
`launchpad-dotnet-app-template/.github/workflows/build-push.yml`.

## Troubleshooting

| Symptom | Fix |
|---|---|
| Build login `AADSTS700213` | the repo's federated credential (created by scaffold) |
| Deploy job can't push to gitops | `GITOPS_WRITER_*` on `<app>-src`; the app installed on `launchpad-gitops` ([prerequisites](../prerequisites.md) P7) |
| A rare push conflict with a create-environment run | concurrency is per repo; re-run the failed job |
