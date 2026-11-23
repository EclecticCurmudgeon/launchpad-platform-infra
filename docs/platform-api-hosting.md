# platform-api in AKS

`https://api.launchpad.grot.io` (REST, and MCP at `/mcp`), running in
namespace `launchpad-platform`. Design: [`architecture/09-platform-v2-design.md`](archive/v2-build/09-platform-v2-design.md) §7.

## Who owns what

| Piece | Owner | Where |
|---|---|---|
| Namespace, ServiceAccount `platform-api` (workload identity), ConfigMap `platform-api-config`, ArgoCD Application `platform-api` | Terraform | `cluster/platform-api.tf` |
| Federated credentials: pod → `launchpad-orchestrator`; `launchpad-platform-api` repo CI → `launchpad-app-workflows` | Terraform | `cluster/platform-api.tf` |
| Deployment, Service, Ingress, image tag | GitOps | `launchpad-gitops/platform/platform-api/` |
| Image build + tag bump | CI | `launchpad-platform-api/.github/workflows/build-deploy.yml` |

## How a change ships

Push to `launchpad-platform-api` `main` → **Build and deploy**: tests and
typecheck → `az acr build` → `launchpad-platform-api:<sha>` in ACR → commits
`newTag: "<sha>"` to `launchpad-gitops/platform/platform-api/kustomization.yaml`
(as the `launchpad-gitops-writer` app) → ArgoCD syncs → rollout.

## Identity and secrets

* The pod's ServiceAccount is federated to the Terraform-managed
  **`launchpad-orchestrator`** app, so in AKS there is **no client secret**:
  Microsoft Graph (federated credentials) and Key Vault both get tokens via
  workload identity (`AZURE_FEDERATED_TOKEN_FILE`).
* Non-secret settings: the `platform-api-config` ConfigMap, written by
  Terraform from values it already has.
* Secrets (`github-token`, `module-reader-*`) are read from the platform Key
  Vault at startup; the orchestrator app has Key Vault Secrets User on it.
* Local development is unchanged: `.env` + `npm run dev` uses the
  orchestrator's client secret from Key Vault (`AZURE_KEY_VAULT_URI`).

## Using it from Claude Code (or any MCP client) on your machine

```fish
cd ~/code/launchpad/launchpad-platform-infra
set -x TOKEN (./scripts/get-caller-token.sh)
# MCP endpoint: https://api.launchpad.grot.io/mcp, header "Authorization: Bearer $TOKEN"
```

The edge allowlist applies (`./scripts/allow-my-ip.sh` if your IP changed).

## Troubleshooting

| Symptom | Check |
|---|---|
| Pod `CreateContainerConfigError`: "image has non-numeric user … cannot verify user is non-root" | The image's `USER` must be numeric (`USER 1000:1000`) because the pod sets `runAsNonRoot` (fixed 2026-10-30) |
| ArgoCD app `platform-api` Degraded, `ImagePullBackOff` on `pending-first-build` | No build has run yet: push to `launchpad-platform-api` main or run **Build and deploy** manually |
| Pod crashes with "Invalid/missing environment configuration" | `kubectl get cm platform-api-config -n launchpad-platform -o yaml`; Key Vault secrets present? |
| Graph calls fail `AADSTS70021` / no matching federated identity | `kubectl get sa platform-api -n launchpad-platform -o yaml` (client-id annotation), and the pod label `azure.workload.identity/use: "true"` |
| Build job: Azure login `AADSTS700213` | the repo's federated credential subject (ID-based) in `platform-api.tf` |
| Deploy job: can't push to gitops | `GITOPS_WRITER_APP_ID` variable / `GITOPS_WRITER_PRIVATE_KEY` secret on `launchpad-platform-api`; app installed on `launchpad-gitops` |
