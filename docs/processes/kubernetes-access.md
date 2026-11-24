# Access: kubectl and ArgoCD

> **In one sentence:** you reach the cluster and ArgoCD by signing in with
> Entra; there are no shared passwords or certificates.

## Executive summary

The Kubernetes API accepts only Entra sign-in (local accounts are disabled),
and ArgoCD's UI accepts only "Log in via Entra ID". Your account holds the
admin role on both; the CI identity holds the cluster admin role so Terraform
can run. Setting up `kubectl` is three commands once; ArgoCD needs only a
browser. Break-glass steps exist for both if Entra access is ever lost.

## How it works

```mermaid
flowchart LR
  A[az login] --> B[kubelogin:<br/>Entra tokens for kubectl]
  B --> C[kubectl,<br/>Azure RBAC]
  D[browser] --> E[ArgoCD:<br/>Log in via Entra ID]
  E --> F[ArgoCD admin<br/>for your account]
```

1. **kubectl**: sign in with `az login`, fetch the kubeconfig, and let
   `kubelogin` get Entra tokens. Local accounts are disabled; Azure RBAC
   decides what you can do (you and the platform admins group are cluster
   admins).
2. **ArgoCD**: open `https://argocd.launchpad.grot.io` and use **Log in via
   Entra ID**. Only assigned users get in; your account (and the group)
   maps to the ArgoCD admin role.
3. **Break-glass** steps exist on this page if Entra access is ever lost.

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

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-infra` | `cluster/main.tf` | AKS with Entra-only sign-in, Azure RBAC role assignments |
| | `cluster/identity.tf`, `cluster/argocd.tf` | ArgoCD's Entra app and its role mapping |
| | `scripts/add-platform-admin.sh` | add someone ([platform admins](./platform-admins.md)) |

Reference: [`../cluster.md`](../cluster.md), [`../edge.md`](../edge.md).

## Troubleshooting

| Symptom | Fix |
|---|---|
| `kubectl`: "exec: kubelogin not found" | `fish_add_path ~/.local/bin` (or reinstall, P1) |
| `kubectl`: Forbidden right after a role change | Azure RBAC takes up to ~5 minutes |
| ArgoCD `AADSTS50105` | your user isn't assigned to `launchpad-argocd` |
| ArgoCD read-only | the RBAC policy maps your object id (`oid` claim) to admin; check `argocd-rbac-cm` |
