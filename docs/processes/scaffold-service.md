# Scaffold a service

> **In one sentence:** one MCP call creates a new app's repos, image, Azure
> resources and deployment, ending with a running pod.

## Executive summary

`scaffold_service(appName, resources)` turns a name and a list of Azure
resources (`storage`, `keyvault`) into a running service. It generates
`<app>-src` (.NET) and `<app>-infra` (Terraform) from templates, builds the
image, provisions the app's own resource group, identity and resources,
renders deployment values and commits them to `launchpad-gitops`, where
ArgoCD deploys them. Today it's one long synchronous call (about 8–10
minutes); Phase 3 makes it return a job id at once and adds environments.

## Workflow

```mermaid
sequenceDiagram
  participant C as MCP client
  participant API as platform-api
  participant SRC as <app>-src
  participant INF as <app>-infra
  participant GO as launchpad-gitops
  participant A as ArgoCD
  C->>API: scaffold_service
  API->>SRC: create from template, credential (+60 s), descriptor commit
  SRC->>SRC: build-push.yml → ACR <app>-src:<sha>
  API->>INF: create, secrets/vars, credential (+60 s), dispatch plan-apply
  INF->>INF: terraform apply (RG, identity, storage, vault)
  API->>GO: commit manifests/<app>/
  A->>GO: poll, deploy
  API-->>C: result
```

## Run it

Over MCP (see [connect an MCP client](./connect-mcp-client.md)):
`scaffold_service` with `{"appName":"inventory-service","resources":["storage","keyvault"]}`.
Names: lowercase, start with a letter, hyphens allowed; not `launchpad-*`.

## Automated vs manual

Fully automated. A failed run leaves a half-created app that can't be
re-scaffolded under the same name: clean it up with
[decommission](./decommission-service.md), then retry.

## Where things live

`launchpad-platform-api/src/orchestrator.ts`; templates
`launchpad-dotnet-app-template`, `launchpad-app-infra-template`; details
`launchpad-platform-api/docs/scaffold.md`.

## Troubleshooting

| Symptom | Fix |
|---|---|
| Build or apply login fails `AADSTS700213` | federated-credential propagation; the API waits 60 s, re-run after decommission |
| `VaultNameNotValid` | fixed in the template (hyphen at position 10) |
| Module download "Invalid username or token" | `launchpad-module-reader` app/key ([prerequisites](../prerequisites.md) P6) |
