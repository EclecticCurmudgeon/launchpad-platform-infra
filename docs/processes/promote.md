# Promote a build

> **In one sentence:** move an environment onto the exact build another
> environment runs, e.g. take what passed in `ci` into `qa`.

## Executive summary

Builds happen once, in `<app>-src`, and land in `ci` automatically.
Promoting copies that exact image (the commit SHA) from one environment to
another, so what you tested is what you release. Only the deployment record
in `launchpad-gitops` changes; ArgoCD rolls the target environment forward
within a few minutes. With the MCP `promote` (or the portal), a target
environment that doesn't exist yet is **created** with that image and that
build's resource types; the GitHub **Promote** button needs both to exist.

If the build's `descriptor.yaml` lists different resource types than the
target has, the MCP `promote` also changes the target's resources first
(additions; removals wait for confirmation), see
[update an app](./update-an-app.md). The GitHub **Promote** button refuses
that case and only moves images.

## Workflow

```mermaid
flowchart LR
  A[promote app ci → qa] --> B[wf-promote reads applications/app/ci image tag]
  B --> C[writes it into applications/app/qa/values.yaml]
  C --> D[ArgoCD rolls app-qa]
```

## Run it

MCP: `promote {"appName":"orders-service","from":"ci","to":"qa"}`, then
`get_job`. Or `<app>-infra` → Actions → **Promote**.

## Automated vs manual

Fully automated. In Phase 3 a promotion moves the **image** only;
resource-type changes travelling with a build arrive in Phase 4b
(design §6.8).

## Where things live

`.github/workflows/wf-promote.yml`; caller
`launchpad-app-infra-template/.github/workflows/promote.yml`.

## Troubleshooting

| Symptom | Fix |
|---|---|
| "<app>-qa doesn't exist" | [create it](./create-environment.md) first |
| "already runs <sha>" | nothing to do |
