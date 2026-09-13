# cluster/

Stands up the demo platform: resource group, a small AKS cluster (2 nodes,
`Standard_B2s` by default), an ACR the cluster can pull from without a pull
secret, the Secrets Store CSI Driver + Key Vault provider (via AKS's managed
add-on), and ArgoCD (via Helm).

## Prerequisites

- Terraform >= 1.5
- An Azure subscription and `az login` already done (the `azurerm` provider
  uses your Azure CLI session by default)
- `kubectl` and `helm` installed locally, for the verification steps below

## Apply

Because the `kubernetes` and `helm` providers in this root module authenticate
using the AKS cluster's own credentials, do a **two-stage apply** on a
from-scratch cluster to avoid a provider-auth chicken-and-egg error:

```bash
cp terraform.tfvars.example terraform.tfvars   # optional, defaults work as-is
terraform init

# Stage 1: create the cluster and ACR only
terraform apply \
  -target=azurerm_resource_group.this \
  -target=azurerm_container_registry.this \
  -target=azurerm_kubernetes_cluster.this \
  -target=azurerm_role_assignment.aks_acr_pull

# Stage 2: everything else (namespace + ArgoCD)
terraform apply
```

## Verify

```bash
az aks get-credentials \
  --resource-group $(terraform output -raw resource_group_name) \
  --name $(terraform output -raw aks_cluster_name)

kubectl get nodes
kubectl get pods -n argocd

# ArgoCD UI (demo only — ClusterIP + port-forward, no ingress)
kubectl port-forward svc/argocd-server -n argocd 8080:443
# then open https://localhost:8080
# initial admin password:
kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath="{.data.password}" | base64 -d
```

## Next

Once this is applied and verified, move on to `../modules/` and `../chart/`,
then tag this repo (`git tag v0.1.0 && git push --tags`) before building the
two app templates that consume it.
