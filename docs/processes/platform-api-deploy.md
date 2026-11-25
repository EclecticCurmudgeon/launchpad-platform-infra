# Deploy platform-api

> **In one sentence:** pushing to `launchpad-platform-api` main ships the new
> API to `https://api.launchpad.grot.io` with no further steps.

## Executive summary

The platform API runs in AKS. A push to `main` runs **Build and deploy**:
tests and typecheck, an image build in ACR tagged with the commit, and a
commit of that tag to `launchpad-gitops/platform/platform-api/` made by the
`launchpad-gitops-writer` app. ArgoCD notices and rolls the pod. The pod
signs in to Key Vault and Microsoft Graph with workload identity, so no
client secret exists in the cluster.

## How it works

```mermaid
flowchart LR
  A[push to main] --> B[test, typecheck,<br/>image build in ACR]
  B --> C[gitops-writer commits<br/>the new image tag]
  C --> D[ArgoCD syncs<br/>platform-api]
  D --> E[rolling update]
```

1. **You push** to `launchpad-platform-api` `main`.
2. **Build and deploy runs** tests and typecheck, then builds
   `launchpad-platform-api:<commit>` in ACR.
3. **It commits the new tag** to `launchpad-gitops/platform/platform-api/`
   as the `launchpad-gitops-writer` app.
4. **ArgoCD rolls the pod.** The pod reads settings from a
   Terraform-written ConfigMap and secrets from Key Vault, signing in with
   workload identity: no client secret in the cluster.

## Run it

```fish
cd ~/code/launchpad/launchpad-platform-api; and git push
gh run watch -R EclecticCurmudgeon/launchpad-platform-api (gh run list -R EclecticCurmudgeon/launchpad-platform-api -w build-deploy.yml -L 1 --json databaseId -q '.[0].databaseId')
```

## Automated vs manual

Automated. One-time manual setup: the gitops-writer app and the repo's
Actions settings ([prerequisites](../prerequisites.md) P7, P8).

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-api` | `Dockerfile`, `.github/workflows/build-deploy.yml` | image and pipeline |
| `launchpad-gitops` | `platform/platform-api/` (`deployment.yaml`, `service.yaml`, `ingress.yaml`, `kustomization.yaml`) | the workload and its image tag |
| `launchpad-platform-infra` | `cluster/platform-api.tf` | namespace, service account (workload identity), ConfigMap, RBAC, ArgoCD Application |

Reference: [`../platform-api-hosting.md`](../platform-api-hosting.md);
the reusable shape: [MCP/API platform service pattern](../patterns/mcp-platform-service.md).

## Troubleshooting

See [`../platform-api-hosting.md`](../platform-api-hosting.md#troubleshooting).
