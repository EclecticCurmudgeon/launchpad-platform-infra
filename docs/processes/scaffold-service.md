# Scaffold a service

> **In one sentence:** one MCP call creates a new app with its repos, its
> first build and its `ci` environment running at its own URL.

## Executive summary

`scaffold_service(appName, resources)` turns a name and a list of Azure
resource types (`storage`, `keyvault`) into a running service. It creates
`<app>-src` (.NET, from a template) and `<app>-infra` (Terraform), sets them
up, and starts the first build. It then creates the app's first environment,
**`ci`**: its own resource group, identity and resources, deployed at
`https://<app>-ci.launchpad.grot.io`. From then on every push to `<app>-src`
redeploys `ci`. The call returns a **job id** at once; [follow it](./jobs.md)
with `get_job` (typically 8–12 minutes).

## Workflow

```mermaid
sequenceDiagram
  participant C as MCP client
  participant API as platform-api
  participant SRC as app-src
  participant INF as app-infra
  participant A as ArgoCD
  C->>API: scaffold_service
  API-->>C: job id
  API->>SRC: create, credential (+60 s), vars/secret, descriptor commit
  SRC->>SRC: Build and deploy (first image)
  API->>INF: create, vars/secrets, credential (+60 s)
  API->>INF: dispatch Create environment (env=ci, image=descriptor commit)
  INF->>INF: wait for image, terraform apply, commit manifests/app/ci
  A->>A: deploy app-ci
```

## Run it

MCP ([connect a client](./connect-mcp-client.md)):
`scaffold_service {"appName":"orders-service","resources":["storage","keyvault"]}`,
then `get_job {"jobId":"…"}`. Names: lowercase, start with a letter,
hyphens allowed, not `launchpad-*`. Optional (v0.8.0): `location` (the
app's Azure region: eastus, eastus2, centralus, westus2, westus3,
canadacentral; SQL stays in centralus) and `secrets` (named secrets, see
[resources](../resources.md#named-secrets)). Portal: **Apps → New app**.

## Automated vs manual

Fully automated. If a run fails part-way, run `scaffold_service` again with
the same name: it **resumes** (reuses the repos it made, re-applies their
settings and credentials, and creates `ci`). A name whose repos and `ci`
all exist is refused; [decommission](./decommission-service.md) it first to
start over.

## Where things live

`launchpad-platform-api/src/orchestrator.ts`; templates
`launchpad-dotnet-app-template`, `launchpad-app-infra-template`; environment
creation: [create an environment](./create-environment.md).

## Troubleshooting

| Symptom | Fix |
|---|---|
| Job failed at a GitHub run | open the run link in `get_job` (or Jobs → Activity); fix; run `scaffold_service` again to resume |
| Login `AADSTS700213` | credential propagation; the API waits 60 s; run `scaffold_service` again to resume |
| "already scaffolded" | the app exists; use `update_service` / `deploy`, or decommission first |
| Module download "Invalid username or token" | `launchpad-module-reader` app/key ([prerequisites](../prerequisites.md) P6) |
