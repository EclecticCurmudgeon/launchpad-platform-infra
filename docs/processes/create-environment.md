# Create an environment

> **In one sentence:** one call gives an app a new, isolated environment
> (e.g. `qa`) running the same build as another, at its own URL.

## Executive summary

Every app can have several environments: `ci` (created with the app), and
any others you add, such as `qa` or `staging`. Each one gets its own
namespace, Azure resource group, identity, Terraform state and storage/vault
(the app's declared resource types), and its own address
`https://<app>-<env>.launchpad.grot.io`. A new environment copies the **exact
image** another environment runs (default `ci`), so a build is tested once
and then promoted, never rebuilt. Running it again on an existing
environment reconciles it.

## Workflow

```mermaid
sequenceDiagram
  participant U as You / agent
  participant API as platform-api
  participant INF as app-infra (Create environment)
  participant WF as wf-create-environment
  participant GO as launchpad-gitops
  participant A as ArgoCD
  U->>API: create_environment(app, env, imageFrom=ci)
  API-->>U: job id
  API->>INF: dispatch create-environment.yml
  INF->>WF: reusable workflow
  WF->>GO: read image tag of applications/app/ci
  WF->>WF: wait for the image in ACR, terraform apply (state app/env)
  WF->>GO: commit applications/app/env/{values,instance}.yaml
  A->>A: deploy app-env (namespace app-env)
  U->>API: get_job → succeeded, url
```

## Run it

MCP: `create_environment {"appName":"orders-service","env":"qa"}`, then
`get_job {"jobId":"…"}`. The image comes from `imageFrom` (default `ci`), or
from an exact build with `imageTag` (a commit of `<app>-src` main, short or
full SHA, that has already been built; `deploy` builds one), e.g.
`create_environment {"appName":"orders-service","env":"ci","imageTag":"4f2a9c1"}`
to re-apply ci on a specific build. Directly: `<app>-infra` → Actions →
**Create environment**, or the `<app>-create-environment` pipeline in Azure
DevOps (inputs `env`, `resources`, and `image_tag` / `imageTag` or
`image_from` / `imageFrom`).

Names: 2–8 lowercase letters/digits starting with a letter (`qa`, `staging`,
`uat2`). Per-environment overrides go in `<app>-infra/environments/<env>.tfvars`
(committed; no secrets).

## Automated vs manual

Fully automated.

## Where things live

`.github/workflows/wf-create-environment.yml`; caller
`launchpad-app-infra-template/.github/workflows/create-environment.yml`;
renderer `tools/render-values/`; design §6 of
[`../architecture/09-platform-v2-design.md`](../archive/v2-build/09-platform-v2-design.md).

## Troubleshooting

| Symptom | Fix |
|---|---|
| "environment 'ci' doesn't exist" | create or check the source env (`get_service_status`) |
| Stuck "waiting for <app>-src:<sha>" | the build failed or hasn't run: check `<app>-src` Actions |
| Pod `CreateContainerConfigError` / CSI mount errors | identity/vault wiring: `launchpad-app-infra-template/docs/identity.md` |
| Site times out | your IP changed ([allowlist](./ingress-allowlist.md)) |
| "could not create the database user" | the SQL step connects as the server's Entra admin through a temporary firewall rule; check the step log (paused DB: retried) |
| `/health/dependencies` shows a resource failing | the check's `error` names the problem (permission vs network vs not yet resumed) |
