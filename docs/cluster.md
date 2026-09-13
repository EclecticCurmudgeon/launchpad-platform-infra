# `cluster/` — standing up the demo platform

Creates everything the rest of the Launchpad demo runs on: a resource
group, a small AKS cluster, an ACR, the Secrets Store CSI Driver + Azure
Key Vault provider (as an AKS managed add-on), and ArgoCD (via Helm).

## What gets created, and why

| Resource | Purpose |
|---|---|
| `azurerm_resource_group.this` | Container for everything below. One resource group for the whole demo, kept simple on purpose. |
| `azurerm_container_registry.this` | Where every generated app's container image and the shared Helm chart get pushed. |
| `azurerm_kubernetes_cluster.this` | The demo cluster. 2 nodes / `Standard_B2s` by default — sized for a demo, not a production workload. |
| `azurerm_role_assignment.aks_acr_pull` | Grants the cluster's own (kubelet) managed identity `AcrPull` on the ACR, so pods can pull images with no image-pull secret anywhere in a manifest. |
| `key_vault_secrets_provider` block on the AKS resource | The managed AKS add-on that installs the Secrets Store CSI Driver + Azure Key Vault provider for you — this is what later lets an app's pod mount a Key Vault secret as a volume. |
| `oidc_issuer_enabled` / `workload_identity_enabled` on the AKS resource | Turns on Azure Workload Identity, so each generated app gets federated as its own managed identity rather than every app sharing the cluster's one kubelet identity for Key Vault access. The cluster's `oidc_issuer_url` output feeds directly into each app's `launchpad-app-infra-template` as `aks_oidc_issuer_url`. |
| `kubernetes_namespace.argocd` + `helm_release.argocd` | ArgoCD itself, installed into its own namespace via the upstream `argo/argo-cd` chart. |

## Prerequisites

- Terraform >= 1.5
- Azure CLI, logged in (`az login`) — the `azurerm` provider uses your CLI
  session by default, so make sure `az account show` points at the
  subscription you want the demo billed to.
- `kubectl` and `helm` installed locally, for the verification steps below.
- Quota for at least 2 general-purpose VMs (`Standard_B2s`) in the chosen
  region on your subscription.

## Apply

The `kubernetes` and `helm` providers in this root module authenticate
using attributes computed from `azurerm_kubernetes_cluster.this` — which
doesn't exist yet on a from-scratch apply. Terraform can sometimes sequence
a single `apply` correctly anyway, but the reliable path is a two-stage
apply:

```bash
cd cluster
cp terraform.tfvars.example terraform.tfvars   # optional — defaults work as-is
terraform init

# Stage 1: cluster + registry only
terraform apply \
  -target=azurerm_resource_group.this \
  -target=azurerm_container_registry.this \
  -target=azurerm_kubernetes_cluster.this \
  -target=azurerm_role_assignment.aks_acr_pull

# Stage 2: everything else (namespace + ArgoCD)
terraform apply
```

If stage 1 errors on quota or region availability, that's an Azure-side
constraint (adjust `location` or `node_vm_size` in `terraform.tfvars`), not
a bug in this config.

If stage 2 fails with something like `dial tcp ... connection refused` or a
provider auth error, the cluster from stage 1 likely isn't fully ready yet
— wait a minute and re-run `terraform apply` (it's idempotent; nothing from
stage 1 gets recreated).

## Verify

```bash
az aks get-credentials \
  --resource-group $(terraform output -raw resource_group_name) \
  --name $(terraform output -raw aks_cluster_name)

kubectl get nodes
# expect 2 nodes, STATUS Ready

kubectl get pods -n argocd
# expect argocd-server, argocd-repo-server, argocd-application-controller,
# argocd-redis, argocd-dex-server all Running

kubectl get pods -n kube-system -l app=secrets-store-csi-driver
# expect one pod per node, Running — confirms the CSI driver add-on is live
```

### Reach the ArgoCD UI

```bash
kubectl port-forward svc/argocd-server -n argocd 8080:443
# open https://localhost:8080 (self-signed cert warning is expected)

kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath="{.data.password}" | base64 -d
# username: admin, password: output above
```

## Cost note

This is sized to be cheap to leave running for a demo (2x `Standard_B2s` +
Basic-tier ACR + a small AKS control plane, which is free on AKS). It is
**not** sized or hardened for anything beyond a demo — no autoscaling, no
node pool separation, no private cluster, no Azure Policy. Tear it down
with `terraform destroy` from the `cluster/` directory when you're done.

## Troubleshooting

**`terraform apply` (stage 2) can't authenticate the kubernetes/helm
provider.** See "Apply" above — this is the known chicken-and-egg issue
with provider blocks that depend on a resource's computed attributes.
Re-running `terraform apply` after the cluster settles almost always
resolves it.

**`azurerm_kubernetes_cluster` fails with a quota or SKU-availability
error.** Azure-side capacity constraint in your subscription/region, not a
config bug. Try a different `location` or a different `node_vm_size` in
`terraform.tfvars`.

**ArgoCD pods stuck `Pending`.** Usually insufficient node capacity — bump
`node_count` or `node_vm_size` in `terraform.tfvars` and re-apply.
