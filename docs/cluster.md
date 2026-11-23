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

## Local apply (alternative — also how you `destroy`)

The steps below run `apply` from your own machine against local state. This is still the right path for a one-off destroy, or if you'd rather not stand up the CI path below. For an apply that doesn't require your own CLI session or credentials, see "CI-driven apply" further down.


The `kubernetes` and `helm` providers in this root module authenticate
using attributes computed from `azurerm_kubernetes_cluster.this` — which
doesn't exist yet on a from-scratch apply. Terraform can sometimes sequence
a single `apply` correctly anyway, but the reliable path is a two-stage
apply:

```bash
cd cluster
cp terraform.tfvars.example terraform.tfvars   # optional — defaults work as-is
cp backend.hcl.example backend.hcl             # fill in the values from the one-time bootstrap below
terraform init -backend-config=backend.hcl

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

## Kubernetes API access (Entra only)

Since 2026-10-30 the cluster accepts **only Entra ID** sign-in for its API
(D1 in [`architecture/09-platform-v2-design.md`](archive/v2-build/09-platform-v2-design.md)
§11): Entra integration with Azure RBAC on, **local accounts disabled**, so
the old client certificates (`az aks get-credentials --admin`) no longer work.
The API server is still publicly reachable; authentication is the gate.

| Who | How | Role |
|---|---|---|
| You (`kubectl`) | `az login`, then the kubeconfig below; Microsoft's `kubelogin` turns your `az` session into a token | Azure Kubernetes Service RBAC Cluster Admin (`main.tf`) |
| CI (`apply-cluster.yml`, `update-allowlist.yml`) | `azure/login` (OIDC) + `azure/use-kubelogin`; Terraform's providers run `kubelogin get-token --login azurecli` (`providers.tf`) | same |
| In-cluster (ArgoCD, apps) | their own ServiceAccounts | unchanged |

One-time `kubectl` setup (fish or bash):

```fish
az aks get-credentials -g launchpad-rg -n launchpad-aks --overwrite-existing
kubelogin convert-kubeconfig -l azurecli
kubectl get nodes
```

Install Microsoft's `kubelogin` with
`az aks install-cli --install-location ~/.local/bin/kubectl --kubelogin-install-location ~/.local/bin/kubelogin`.
On Arch, the repo package named `kubelogin` is a **different** tool (int128's
OIDC plugin); Microsoft's is `azure-kubelogin` in the AUR.

**Break-glass** (Entra access lost, e.g. role assignment deleted): as an
Owner of the subscription,
`az aks update -g launchpad-rg -n launchpad-aks --enable-local-accounts`,
then `az aks get-credentials --admin …` works again. Fix the cause, then let
the next *Apply Cluster Infrastructure* run disable local accounts again.
Entra integration itself can't be turned off (an Azure restriction).

How it was switched over safely, in three applies: **A** enabled Entra +
granted roles while Terraform used the admin certificate; you and CI each
proved Entra access; **B1** moved Terraform and the workflows to `kubelogin`
with local accounts still on; **B2** disabled local accounts.

## Verify

```bash
az aks get-credentials \
  --resource-group $(terraform output -raw resource_group_name) \
  --name $(terraform output -raw aks_cluster_name)
kubelogin convert-kubeconfig -l azurecli

kubectl get nodes
# expect 2 nodes, STATUS Ready

kubectl get pods -n argocd
# expect argocd-server, argocd-repo-server, argocd-application-controller,
# argocd-redis, argocd-dex-server all Running

kubectl get pods -n kube-system -l app=secrets-store-csi-driver
# expect one pod per node, Running — confirms the CSI driver add-on is live
```

### Reach the ArgoCD UI

Open **https://argocd.launchpad.grot.io** and use **Log in via Entra ID**
(see [`edge.md`](./edge.md)). Password login is disabled; the break-glass
procedure is in `edge.md`.


## CI-driven apply

Running `apply` from GitHub Actions instead of your own CLI session means:
credentials shift from your local `az login` to something CI can use;
state has to live somewhere durable that both a laptop and a fresh runner
can reach (local state no longer works at all, even for the local path
above); the two-stage apply has to be scripted as two explicit steps
instead of relying on Terraform to sequence a single apply; and a
foundational apply like this one usually wants a manual approval gate in
front of it rather than firing on every push. This section covers all
four; the workflow itself is `.github/workflows/apply-cluster.yml`.

**Auth is OIDC federation, not a stored secret.** An Entra app
registration has a federated credential that trusts GitHub's own OIDC
issuer, but only for tokens asserting they came from this exact
repo+branch (or, once the approval gate below is wired up, this exact
Environment). GitHub mints that token fresh for each job run; nothing
long-lived sits in a GitHub secret at all — there's no client secret to
leak, rotate, or accidentally reuse across repos.

### One-time: bootstrap the state storage account

Terraform can't create the backend it's about to store its own state in —
this is a small, separate, one-time step, run once by hand (or you can
mint a tiny separate bootstrap Terraform config for it later; for a demo,
`az cli` is simpler):

```bash
TFSTATE_RG=launchpad-tfstate-rg
TFSTATE_LOCATION=eastus
TFSTATE_SA=launchpadtfstate$RANDOM   # must be globally unique, lowercase, 3-24 chars, no dashes
TFSTATE_CONTAINER=cluster

az group create --name "$TFSTATE_RG" --location "$TFSTATE_LOCATION"

az storage account create \
  --name "$TFSTATE_SA" \
  --resource-group "$TFSTATE_RG" \
  --sku Standard_LRS \
  --allow-blob-public-access false

az storage container create \
  --name "$TFSTATE_CONTAINER" \
  --account-name "$TFSTATE_SA" \
  --auth-mode login

# Let the OIDC app registration you create below read/write state blobs
# here — this is what use_azuread_auth = true relies on instead of a
# separate storage-account-key secret. Run this AFTER step "Create the
# OIDC identity" further down, once you have $APP_ID.
az role assignment create \
  --assignee "$APP_ID" \
  --role "Storage Blob Data Contributor" \
  --scope $(az storage account show --name "$TFSTATE_SA" --resource-group "$TFSTATE_RG" --query id -o tsv)
```

Keep `$TFSTATE_RG`, `$TFSTATE_SA`, and `$TFSTATE_CONTAINER` — they're the
values both `backend.hcl` (local) and the GitHub repo Variables (CI) need
next.

### One-time: create the OIDC identity

This is the one genuinely new piece versus a secret-based login. It's an
app registration (the identity that logs in), a service principal record
for it, the RBAC role assignments a secret-based SP would've needed (plus
one Contributor alone doesn't cover — see the note below), and a
federated credential (the actual OIDC trust relationship).

```bash
APP_NAME="launchpad-cluster-apply"
APP_ID=$(az ad app create --display-name "$APP_NAME" --query appId -o tsv)
az ad sp create --id "$APP_ID"
echo "APP_ID=$APP_ID"   # you'll need this again below and in the storage role assignment above

SUB_ID=$(az account show --query id -o tsv)
TENANT_ID=$(az account show --query tenantId -o tsv)

# Contributor on the subscription — same scope a secret-based SP would need.
# Narrow this to a specific resource group instead if you'd rather.
az role assignment create \
  --assignee "$APP_ID" \
  --role "Contributor" \
  --scope "/subscriptions/$SUB_ID"

# Contributor deliberately excludes Microsoft.Authorization/*/Write — it
# can create resources but can't grant access to them. cluster/main.tf has
# one resource that does exactly that (azurerm_role_assignment.aks_acr_pull,
# granting the AKS kubelet identity AcrPull on the ACR), so the identity
# running `apply` needs this in addition to Contributor, at the same scope:
az role assignment create \
  --assignee "$APP_ID" \
  --role "User Access Administrator" \
  --scope "/subscriptions/$SUB_ID"
# (Owner covers both Contributor and User Access Administrator in one role,
# if you'd rather grant a single role than two.)

# The federated credential: tells Entra to trust an OIDC token from
# GitHub's issuer, but ONLY one whose subject claim says it came from this
# exact repo, on this exact branch. This is an exact string match — no
# wildcards.
az ad app federated-credential create \
  --id "$APP_ID" \
  --parameters '{
    "name": "launchpad-platform-infra-main",
    "issuer": "https://token.actions.githubusercontent.com",
    "subject": "repo:EclecticCurmudgeon/launchpad-platform-infra:ref:refs/heads/main",
    "audiences": ["api://AzureADTokenExchange"]
  }'
```

If you later wire up the `cluster-apply` Environment approval gate below,
add a **second** federated credential rather than replacing this one — a
`workflow_dispatch` run that has to pass through an Environment presents a
different subject claim (`repo:<owner>/<repo>:environment:cluster-apply`)
than a plain branch-triggered run does:

```bash
az ad app federated-credential create \
  --id "$APP_ID" \
  --parameters '{
    "name": "launchpad-platform-infra-cluster-apply-env",
    "issuer": "https://token.actions.githubusercontent.com",
    "subject": "repo:EclecticCurmudgeon/launchpad-platform-infra:environment:cluster-apply",
    "audiences": ["api://AzureADTokenExchange"]
  }'
```

### Gotcha: GitHub may present an ID-based subject, not a name-based one

The federated credential above assumes GitHub's OIDC token has a subject
like `repo:<owner>/<repo>:ref:refs/heads/<branch>`. That's the common
case, but some accounts/orgs have a setting enabled ("customize the
subject claim" / stable-ID subjects, meant to survive a repo rename or
transfer) that changes the format to include each side's numeric ID:
`repo:<owner-login>@<owner-id>/<repo-name>@<repo-id>:ref:refs/heads/<branch>`.
There isn't a reliable way to know which format applies to a given
account without checking.

**Check ahead of time** (avoids a wasted failed run):

```bash
gh api repos/<owner>/<repo> --jq '{owner_id: .owner.id, repo_id: .id}'
```

If you're not sure whether your account uses the plain or ID-based form,
just try the plain form first (as created above) — if it's wrong, the
next apply-cluster.yml run's "Log in to Azure" step fails fast with a
clear signal:

```
AADSTS700213: No matching federated identity record found for presented
assertion subject '<the exact subject GitHub actually sent>'. ...
```

That error prints the **exact** subject GitHub presented — copy it
verbatim and update the federated credential to match:

```bash
az ad app federated-credential update   --id "$APP_ID"   --federated-credential-id "launchpad-platform-infra-main"   --parameters '{
    "name": "launchpad-platform-infra-main",
    "issuer": "https://token.actions.githubusercontent.com",
    "subject": "<paste the exact subject from the error here>",
    "audiences": ["api://AzureADTokenExchange"]
  }'
```

(Older `az` CLI without `federated-credential update`: `az ad app
federated-credential delete --id "$APP_ID" --federated-credential-id
"launchpad-platform-infra-main"`, then re-run the `create` command above
with the corrected `subject`.)

If your account turns out to use the ID-based form, the **second**
(environment-scoped) federated credential a few steps up needs the same
treatment — swap in `<owner-login>@<owner-id>/<repo-name>@<repo-id>` there
too, not just on the branch-scoped one.

### One-time: GitHub variables

Everything below is a repo Variable, not a Secret — a client ID, tenant
ID, and subscription ID aren't sensitive on their own; the federated
credential above is what actually gates access, and only GitHub's own
OIDC token can satisfy it.

```bash
gh variable set AZURE_CLIENT_ID       --body "$APP_ID"                 -R EclecticCurmudgeon/launchpad-platform-infra
gh variable set AZURE_TENANT_ID       --body "$TENANT_ID"              -R EclecticCurmudgeon/launchpad-platform-infra
gh variable set AZURE_SUBSCRIPTION_ID --body "$SUB_ID"                 -R EclecticCurmudgeon/launchpad-platform-infra
gh variable set TF_BACKEND_RESOURCE_GROUP  --body "$TFSTATE_RG"        -R EclecticCurmudgeon/launchpad-platform-infra
gh variable set TF_BACKEND_STORAGE_ACCOUNT --body "$TFSTATE_SA"        -R EclecticCurmudgeon/launchpad-platform-infra
gh variable set TF_BACKEND_CONTAINER       --body "$TFSTATE_CONTAINER" -R EclecticCurmudgeon/launchpad-platform-infra
```

If you'd already created an `AZURE_CREDENTIALS` secret from an earlier
version of this doc, delete it — the workflow no longer reads it:

```bash
gh secret delete AZURE_CREDENTIALS -R EclecticCurmudgeon/launchpad-platform-infra
```

### Optional but recommended: an approval gate

The workflow already requires typing `apply` into a `workflow_dispatch`
input before it will run anything. For a real human-approval gate on top
of that: **Settings → Environments → New environment**, name it
`cluster-apply`, add yourself (or your team) under "Required reviewers",
then uncomment the `environment: cluster-apply` line in
`apply-cluster.yml`. The job will then pause and wait for an approval
click before it touches Azure.

### Running it

**Actions tab → "Apply Cluster Infrastructure" → Run workflow**, type
`apply` into the confirmation box, run. It executes the same two-stage
apply as the local path above (stage 1: resource group + ACR + AKS +
ACR-pull role assignment; stage 2: the ArgoCD namespace and Helm release),
against the same remote state the local path now also uses — so you can
freely switch between running it from CI and running it locally with
`terraform init -backend-config=backend.hcl`, and both see the same state.

`terraform destroy` is not wired up as a workflow on purpose — tearing
down the whole demo platform is exactly the kind of action that should
stay a deliberate local command, not a button in CI.

## Cost note

This is sized to be cheap to leave running for a demo (2x `Standard_B2s` +
Basic-tier ACR + a small AKS control plane, which is free on AKS). It is
**not** sized or hardened for anything beyond a demo — no autoscaling, no
node pool separation, no private cluster, no Azure Policy. Tear it down
with `terraform destroy` from the `cluster/` directory when you're done.

## Troubleshooting

**`Log in to Azure` step fails with `AADSTS700213: No matching federated
identity record found for presented assertion subject '...'`.** The
federated credential's `subject` doesn't match what GitHub actually sent
— almost always the ID-based vs. name-based subject format mismatch. See
"Gotcha: GitHub may present an ID-based subject, not a name-based one"
under "CI-driven apply" above; the fix is to copy the exact subject from
this error into the federated credential.

**Stage 1 fails on `azurerm_role_assignment.aks_acr_pull` with `403
AuthorizationFailed` on `Microsoft.Authorization/roleAssignments/write`.**
The identity running `apply` only has `Contributor`, which deliberately
excludes RBAC-write actions — it can create resources but can't grant
access to them, and this resource does exactly that (AcrPull for the AKS
kubelet identity). Grant it `User Access Administrator` at the same scope
as its `Contributor` grant (see "One-time: create the OIDC identity"
above) and re-run — the resource group, ACR, and AKS cluster created
before the failure are already in state, so the re-run only needs to add
the missing role assignment before moving on.

**`terraform apply` (stage 2) can't authenticate the kubernetes/helm
provider.** See "Local apply" above — this is the known chicken-and-egg
issue with provider blocks that depend on a resource's computed
attributes. Re-running `terraform apply` after the cluster settles almost
always resolves it.

**`azurerm_kubernetes_cluster` fails with a quota or SKU-availability
error.** Azure-side capacity constraint in your subscription/region, not a
config bug. Try a different `location` or a different `node_vm_size` in
`terraform.tfvars`.

**ArgoCD pods stuck `Pending`.** Usually insufficient node capacity — bump
`node_count` or `node_vm_size` in `terraform.tfvars` and re-apply.
