# `cluster/`: the shared platform

The Terraform root for everything that exists once: the cluster, registry,
platform vault, ArgoCD, the edge, Entra apps and platform-api's
configuration. One state (`cluster.tfstate`), applied by
`launchpad-cluster-apply` through Plan → review → Apply. How it's designed:
[Terraform for the core platform](./patterns/terraform/core-platform.md). How to
run an apply: [cluster apply](./processes/cluster-apply.md). What must exist
first: [platform bootstrap](./processes/platform-bootstrap.md).

## What's in it

| File | Creates |
|---|---|
| `main.tf` | resource group `launchpad-rg`, ACR (anonymous pull for the chart), AKS (2 × `Standard_B2s`, OIDC issuer + workload identity, Key Vault CSI add-on, Entra-only API access), AcrPull for the kubelet identity |
| `keyvault.tf` | the platform Key Vault (via `modules/keyvault`) and its placeholder secrets |
| `argocd.tf` | ArgoCD (Helm), its Entra sign-in, the gitops repo credential (CSI), the root Application `launchpad-apps-root` |
| `edge.tf` | Traefik, the static public IP and allowlist, cert-manager with a Cloudflare wildcard certificate, the DNS record ([edge.md](./edge.md)) |
| `entra-apps.tf` | the platform-api resource app and the agent caller app |
| `identity.tf` | `launchpad-orchestrator` (platform-api → Graph) and its secrets in the vault |
| `platform-api.tf` | platform-api's namespace, workload identity and ConfigMap ([platform-api-hosting.md](./platform-api-hosting.md)) |
| `portal.tf` | oauth2-proxy and the portal's Entra sign-in |
| `chat.tf` | storage for chat history |
| `providers.tf`, `variables.tf`, `outputs.tf` | providers (azurerm, azuread, kubernetes, helm, ...), inputs, outputs apps and other roots consume |

## Applying

Normally through the workflows: `plan-cluster.yml` (from `develop` to
preview, from `main` before an apply), then `apply-cluster.yml` from `main`
with the reviewed plan's run id ([cluster apply](./processes/cluster-apply.md)).
A brand-new cluster uses `bootstrap=true`, which runs the two-stage apply
below.

### Local apply (also how you destroy)

The `kubernetes` and `helm` providers authenticate with attributes of the
AKS cluster this root creates, so a from-scratch apply is two stages:

```bash
cd cluster
cp backend.hcl.example backend.hcl   # values from the bootstrap
terraform init -backend-config=backend.hcl

# Stage 1: cluster + registry
terraform apply \
  -target=azurerm_resource_group.this \
  -target=azurerm_container_registry.this \
  -target=azurerm_kubernetes_cluster.this \
  -target=azurerm_role_assignment.aks_acr_pull

# Stage 2: everything else
terraform apply
```

If stage 2 fails with `connection refused` or a provider auth error, the
cluster isn't ready yet: wait a minute and re-run. `terraform destroy` is
deliberately not a workflow.

## Kubernetes API access (Entra only)

The cluster accepts only Entra ID sign-in (Azure RBAC, local accounts
disabled); the API server is public, authentication is the gate.

| Who | How | Role |
|---|---|---|
| You (`kubectl`) | `az login`, then the kubeconfig below; Microsoft's `kubelogin` turns your `az` session into a token | Azure Kubernetes Service RBAC Cluster Admin |
| CI (`apply-cluster.yml`, `update-allowlist.yml`) | `azure/login` (OIDC) + `azure/use-kubelogin`; the providers run `kubelogin get-token --login azurecli` | same |
| In-cluster (ArgoCD, apps) | their own ServiceAccounts | — |

One-time `kubectl` setup (fish or bash):

```fish
az aks get-credentials -g launchpad-rg -n launchpad-aks --overwrite-existing
kubelogin convert-kubeconfig -l azurecli
kubectl get nodes
```

Install Microsoft's `kubelogin` with
`az aks install-cli --install-location ~/.local/bin/kubectl --kubelogin-install-location ~/.local/bin/kubelogin`.
On Arch, the repo package `kubelogin` is a **different** tool; Microsoft's
is `azure-kubelogin` in the AUR. More: [kubernetes access](./processes/kubernetes-access.md).

**Break-glass** (Entra access lost): as a subscription Owner,
`az aks update -g launchpad-rg -n launchpad-aks --enable-local-accounts`,
then `az aks get-credentials --admin …`. Fix the cause; the next cluster
apply disables local accounts again.

## Verify

```bash
kubectl get nodes                                   # 2 nodes, Ready
kubectl get pods -n argocd                          # all Running
kubectl get application launchpad-apps-root -n argocd   # Synced, Healthy
kubectl get pods -n kube-system -l app=secrets-store-csi-driver   # one per node
kubectl get pods -n launchpad-platform              # platform-api, oauth2-proxy
```

ArgoCD UI: **https://argocd.launchpad.grot.io**, **Log in via Entra ID**
([edge.md](./edge.md)).

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `AADSTS700213 … presented assertion subject '…'` in "Log in to Azure" | the federated credential's subject doesn't match what GitHub sent (some accounts use the ID-based form `repo:<owner>@<id>/<repo>@<id>:ref:…`). Copy the exact subject from the error into the credential (`az ad app federated-credential update`) |
| `403 AuthorizationFailed` on `roleAssignments/write` | the applying identity has Contributor but not User Access Administrator; the bootstrap grants both |
| kubernetes/helm provider can't authenticate on a new cluster | two-stage apply (above), or re-run once the cluster is ready |
| quota or SKU error on AKS | Azure capacity: change `location` or `node_vm_size` |
| ArgoCD pods `Pending` | not enough node capacity: raise `node_count` or `node_vm_size` |
| a plan shows changes nobody made | the expected diffs are in the [ledger](./architecture/08-claude-code-handoff.md#11-consolidated-gotcha-ledger) (34, 87, 88) |

Cost: sized to be cheap to leave running (2 small nodes, free AKS control
plane, Standard ACR); not hardened beyond a demo (no autoscaling, no private
cluster, no Azure Policy).
