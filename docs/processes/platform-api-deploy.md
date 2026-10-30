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

## Workflow

```mermaid
flowchart LR
  A[git push main] --> B[test + typecheck]
  B --> C[az acr build launchpad-platform-api:sha]
  C --> D[gitops-writer commits newTag]
  D --> E[ArgoCD syncs platform-api]
  E --> F[rolling update in launchpad-platform]
```

## Run it

```fish
cd ~/code/launchpad/launchpad-platform-api; and git push
gh run watch -R EclecticCurmudgeon/launchpad-platform-api (gh run list -R EclecticCurmudgeon/launchpad-platform-api -w build-deploy.yml -L 1 --json databaseId -q '.[0].databaseId')
```

## Automated vs manual

Automated. One-time manual setup: the gitops-writer app and the repo's
Actions settings ([prerequisites](../prerequisites.md) P7, P8).

## Where things live

`launchpad-platform-api/{Dockerfile,.github/workflows/build-deploy.yml}`,
`launchpad-gitops/platform/platform-api/`, `cluster/platform-api.tf`;
reference [`../platform-api-hosting.md`](../platform-api-hosting.md).

## Troubleshooting

See [`../platform-api-hosting.md`](../platform-api-hosting.md#troubleshooting).
