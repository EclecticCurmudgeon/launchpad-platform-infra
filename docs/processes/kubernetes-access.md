# Access: kubectl and ArgoCD

> **In one sentence:** you reach the cluster and ArgoCD by signing in with
> Entra; there are no shared passwords or certificates.

## Executive summary

The Kubernetes API accepts only Entra sign-in (local accounts are disabled),
and ArgoCD's UI accepts only "Log in via Entra ID". Your account holds the
admin role on both; the CI identity holds the cluster admin role so Terraform
can run. Setting up `kubectl` is three commands once; ArgoCD needs only a
browser. Break-glass steps exist for both if Entra access is ever lost.

## Workflow

```mermaid
flowchart LR
  A[az login] --> B[kubelogin converts the kubeconfig]
  B --> C[kubectl: Entra token, Azure RBAC]
  A2[Browser] --> D[argocd.launchpad.grot.io]
  D --> E[Entra sign-in, assigned users only]
  E --> F[ArgoCD admin for your object id]
```

## Run it

```fish
az aks get-credentials -g launchpad-rg -n launchpad-aks --overwrite-existing
kubelogin convert-kubeconfig -l azurecli
kubectl get nodes
```

ArgoCD: open https://argocd.launchpad.grot.io → **Log in via Entra ID**.

## Automated vs manual

Roles, the Entra app for ArgoCD and its sign-in config are Terraform-managed.
Manual: installing Microsoft's `kubelogin` ([prerequisites](../prerequisites.md) P1)
and being on the allowlist for ArgoCD ([update the allowlist](./ingress-allowlist.md)).

## Break-glass

* Kubernetes: `az aks update -g launchpad-rg -n launchpad-aks --enable-local-accounts`
  (an Owner, no cluster access needed), then `az aks get-credentials --admin`.
* ArgoCD: set `argocd_admin_enabled = true`, run *Apply Cluster*, then
  `kubectl port-forward svc/argocd-server -n argocd 8080:80`.

## Where things live

`cluster/main.tf` (AKS auth, roles), `cluster/identity.tf` + `cluster/argocd.tf`
(ArgoCD SSO); reference [`../cluster.md`](../cluster.md), [`../edge.md`](../edge.md).

## Troubleshooting

| Symptom | Fix |
|---|---|
| `kubectl`: "exec: kubelogin not found" | `fish_add_path ~/.local/bin` (or reinstall, P1) |
| `kubectl`: Forbidden right after a role change | Azure RBAC takes up to ~5 minutes |
| ArgoCD `AADSTS50105` | your user isn't assigned to `launchpad-argocd` |
| ArgoCD read-only | the RBAC policy maps your object id (`oid` claim) to admin; check `argocd-rbac-cm` |
