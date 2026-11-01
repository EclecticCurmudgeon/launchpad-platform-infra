# Launchpad POC — complete demo guide (runnable from anywhere)

**What this document is.** A self-contained, copy-paste-able procedure to
(a) stand up the Launchpad proof of concept from nothing on any machine
with internet access, (b) run the live demo — an agent asks the platform
for a brand-new service and it appears — and (c) tear it down / reset it
between runs. It does not assume you have the original author's laptop,
shell history, or environment. It *does* assume you can reach the five
GitHub repos and have rights in an Azure subscription and Entra tenant.

**Companion documents** (read if you want the "why"; not required to run):

* [`architecture/00-executive-summary.md`](./architecture/00-executive-summary.md) — the pitch.
* [`architecture/07-requester-workflow-mcp-to-cloud.md`](./architecture/07-requester-workflow-mcp-to-cloud.md) — exactly what happens inside the demo call.
* [`architecture/08-claude-code-handoff.md`](./architecture/08-claude-code-handoff.md) — project state, conventions, gotchas.
* [`runbook.md`](./runbook.md) — the original, terser step order (this guide supersedes it where they differ).

---

## 0. Read this first: honest status of the demo

| Capability | Status |
|---|---|
| Foundation (AKS, ACR, ArgoCD, Key Vault, orchestrator identity) applied via GitHub Actions | **Works** (applied; ArgoCD pods healthy) |
| `scaffold_service` end to end (repos, image build, Terraform, GitOps commit) | **Works** (ran for `orders-service`, `catalog-service` through MCP Inspector) |
| Pods for those apps becoming Healthy in the cluster | **NOT working yet.** Open issue — see §3 blockers |
| Live demo from a real MCP-capable agent (not the Inspector) | **Not yet performed** |

**Do not skip §3.** Two known blockers will make the *last* demo step
(`pods Running`) fail until they are fixed. The first half of the demo
(repos appear, image builds, Azure resources get created, GitOps commit
lands) is real and impressive on its own, and you can legitimately stop the
live portion there if the cluster tail is still broken: *"the platform has
declared everything; ArgoCD takes it from here."* Don't claim more than is
true.

**Two tracks:**

* **Track A — foundation already exists** (the author's tenant/subscription,
  repos already pushed). Do §1, §2, §3, §4, then jump to **§7**.
* **Track B — brand-new environment.** Do everything in order: §1–§13.

Time budget: Track B first time ≈ 2–3 hours (mostly waiting on Azure and
Actions). Track A ≈ 20 min prep + 15–20 min demo.

---

## 1. Prerequisites

### 1.1 Accounts and rights

| Need | Why |
|---|---|
| Azure subscription, **Owner** (or Contributor + User Access Administrator) | Create AKS/ACR/Key Vault, assign roles |
| Entra tenant rights to: create app registrations; **grant admin consent**; assign a **directory role** (Privileged Role Administrator or Global Administrator for that one step) | The orchestrator app needs `Application.ReadWrite.OwnedBy`; the CI identity needs Application Administrator |
| GitHub account/org that owns all five repos | Repos are created *inside* this owner |
| GitHub **classic PAT** with `repo` + `workflow` (add `delete_repo` if you want CLI cleanup) | platform-api creates repos, sets variables/secrets, dispatches workflows |
| GitHub **fine-grained PAT**, repo `launchpad-platform-infra` only, Contents: Read-only | Lets generated `<app>-infra` workflows clone shared Terraform modules |
| GitHub PAT able to **read `launchpad-gitops`** (can be the classic PAT) | ArgoCD reads the GitOps repo |

### 1.2 Tools on the machine you run from

| Tool | Version | Check |
|---|---|---|
| Azure CLI | recent | `az version` |
| Terraform | ≥ 1.5 (CI uses 1.9.8) | `terraform version` |
| kubectl | any recent | `kubectl version --client` |
| Helm | 3.8+ (OCI support) | `helm version` |
| Node.js + npm | Node ≥ 20 | `node -v` |
| git | any | `git --version` |
| GitHub CLI (`gh`) | recommended | `gh --version` |
| curl, jq | any | `jq --version` |

Optional: Docker is **not** needed (image builds run in ACR Tasks; the
chart publish has a Docker-free path).

> Network note for locked-down machines: you need outbound HTTPS to
> `login.microsoftonline.com`, `graph.microsoft.com`, `management.azure.com`,
> `*.azurecr.io`, `*.vault.azure.net`, `api.github.com`, `github.com`,
> `registry.npmjs.org`. The original author's sandbox blocked npm and SSH —
> use HTTPS git remotes and a normal network for the install steps.

### 1.3 Log in

```text
az login
az account set --subscription "<subscription id or name>"
gh auth login
```

---

## 2. The values sheet (fill this in once, reuse everywhere)

Commands in this guide reference environment variables so they work in
bash, zsh **and** fish. Set them once per terminal session. Replace the
`<…>` placeholders.

**bash / zsh**

```bash
export GH_OWNER="<your GitHub user or org>"
export SUB_ID="$(az account show --query id -o tsv)"
export TENANT_ID="$(az account show --query tenantId -o tsv)"
export LOCATION="eastus"
export TFSTATE_RG="launchpad-tfstate-rg"
export TFSTATE_SA="<globally unique, 3-24 lowercase letters/digits, e.g. launchpadtfstate4821>"
```

**fish**

```fish
set -x GH_OWNER "<your GitHub user or org>"
set -x SUB_ID (az account show --query id -o tsv)
set -x TENANT_ID (az account show --query tenantId -o tsv)
set -x LOCATION eastus
set -x TFSTATE_RG launchpad-tfstate-rg
set -x TFSTATE_SA "<globally unique, 3-24 lowercase letters/digits, e.g. launchpadtfstate4821>"
```

Later sections tell you when to set more variables (`CI_APP_ID`,
`APPWF_APP_ID`, `ACR_NAME`, …) with the same two syntaxes. Keep a scratch
file of every value — several are needed again in `.env`.

---

## 3. Known blockers — fix BEFORE the demo

These come from the open issue and from reading the code. Do them in this
order. Track A users: check each; they may already be done.

### B1. ACR anonymous pull (two-step apply, step 2 pending)

ArgoCD cannot authenticate to an OCI Helm registry (upstream bug), so the
chart registry is made anonymously readable. Azure validates the setting
against the registry's *current* SKU, so it takes two applies:

1. Step 1 — `sku = "Standard"`, `anonymous_pull_enabled = false`. **Done** in `cluster/main.tf`.
2. Step 2 — edit `launchpad-platform-infra/cluster/main.tf`: change
   `anonymous_pull_enabled = false` → `true`, commit, push, run the
   **Apply Cluster Infrastructure** workflow (§6.6).

Verify:

```text
az acr show --name $ACR_NAME --query "{sku:sku.name, anon:anonymousPullEnabled}" -o json
```

Expect `{"sku":"Standard","anon":true}`.

### B2. Image name (fixed 2026-10-28)

The build workflow pushes the image under the source repo's name,
`<app>-src`. The chart used to pull `<ACR>/<app>`, so pods went
`ImagePullBackOff`. Now platform-api's renderer pulls `<ACR>/<app>-src`
(`sourceRepoName()` in `src/gitops/renderer.ts` names both), so nothing
needs to be done here. If you see `ImagePullBackOff`, compare:

```text
az acr repository list --name $ACR_NAME -o tsv                 # expect <app>-src
grep -A2 'image:' launchpad-gitops/manifests/<app>/values.yaml  # expect <ACR>/<app>-src
```

### B3. platform-api dependencies

```text
cd launchpad-platform-api
npm install
npm run typecheck
```

`@azure/keyvault-secrets` was added to `package.json` but `npm install`
had not completed anywhere; the lockfile may need updating. Commit the
updated `package-lock.json`.

### B4. Seed the platform Key Vault with REAL values

The Terraform apply seeds *placeholder* ArgoCD git credentials so the
repo-server can start. Until `scripts/seed-platform-secrets.sh` is run with
real values, ArgoCD cannot read `launchpad-gitops` and Applications stay
`Unknown`. See §6.9. This is the single most likely cause of "Applications
not syncing" after B1.

---

## 4. What you are about to build (60-second map)

```mermaid
flowchart LR
    subgraph YOU["You / the agent"]
      AG["MCP client"]
    end
    subgraph LOCAL["Your machine"]
      API["launchpad-platform-api<br/>npm run dev on :3000"]
    end
    subgraph GH["GitHub"]
      T1["dotnet-app-template"]
      T2["app-infra-template"]
      GO["launchpad-gitops"]
      GEN["generated: app-src, app-infra"]
    end
    subgraph AZ["Azure"]
      ENT["Entra ID"]
      ACR["ACR"]
      KV["Platform Key Vault"]
      AKS["AKS + ArgoCD"]
      APPRES["per-app RG, identity,<br/>storage, key vault"]
    end
    AG -- "Bearer token" --> API
    AG -. "token" .- ENT
    API --> GH
    API -- "Graph" --> ENT
    API -- "secrets at start" --> KV
    GEN -- "OIDC" --> AZ
    GEN --> ACR
    GO --> AKS
    ACR --> AKS
```

---

## 5. Track B step 1 — repositories and templates

1. Get the five repos under `$GH_OWNER` on GitHub (fork or push copies):
   `launchpad-platform-infra`, `launchpad-platform-api`, `launchpad-gitops`,
   `launchpad-app-infra-template`, `launchpad-dotnet-app-template`.
2. On GitHub, mark the two **template** repos as templates:
   *Settings → General → ☑ Template repository* for
   `launchpad-app-infra-template` **and** `launchpad-dotnet-app-template`.
   (Without this, `createUsingTemplate` fails.)
3. `launchpad-gitops` must have a `main` branch with `manifests/.gitkeep`.
4. Make all five repos **private** (as the original) or public — either
   works; private is why the cross-repo read PAT exists.
5. Search-and-replace the original owner name where it is hard-coded:
   `grep -rn EclecticCurmudgeon launchpad-*/` (excluding `node_modules`).
   Known places: `launchpad-platform-api/.env.example`, the federated
   credential `subject` examples in `docs/cluster.md`, doc examples.
   The code reads the owner from `GITHUB_OWNER`; the Terraform reads
   `gitops_repo_url` from a variable.
6. Clone locally, side by side:

```text
mkdir launchpad
cd launchpad
git clone https://github.com/$GH_OWNER/launchpad-platform-infra.git
git clone https://github.com/$GH_OWNER/launchpad-platform-api.git
git clone https://github.com/$GH_OWNER/launchpad-gitops.git
git clone https://github.com/$GH_OWNER/launchpad-app-infra-template.git
git clone https://github.com/$GH_OWNER/launchpad-dotnet-app-template.git
```

---

## 6. Track B step 2 — the Azure + Entra + GitHub foundation

### 6.1 Terraform state for the **cluster** (one-time)

```text
az group create --name $TFSTATE_RG --location $LOCATION

az storage account create \
  --name $TFSTATE_SA \
  --resource-group $TFSTATE_RG \
  --sku Standard_LRS \
  --allow-blob-public-access false

az storage container create --name cluster --account-name $TFSTATE_SA --auth-mode login
az storage container create --name tfstate --account-name $TFSTATE_SA --auth-mode login
```

`cluster` holds the platform's state; `tfstate` holds every generated app's
state (one blob per app: `<app>.tfstate`). Using one account for both is
fine for a POC.

### 6.2 The CI identity that applies the cluster: `launchpad-cluster-apply`

**bash / zsh**

```bash
export CI_APP_ID="$(az ad app create --display-name launchpad-cluster-apply --query appId -o tsv)"
az ad sp create --id $CI_APP_ID
```

**fish**

```fish
set -x CI_APP_ID (az ad app create --display-name launchpad-cluster-apply --query appId -o tsv)
az ad sp create --id $CI_APP_ID
```

Azure RBAC for it:

```text
az role assignment create --assignee $CI_APP_ID --role "Contributor" --scope /subscriptions/$SUB_ID
az role assignment create --assignee $CI_APP_ID --role "User Access Administrator" --scope /subscriptions/$SUB_ID
az role assignment create --assignee $CI_APP_ID --role "Storage Blob Data Contributor" \
  --scope $(az storage account show --name $TFSTATE_SA --resource-group $TFSTATE_RG --query id -o tsv)
```

Federated credential trusting the `launchpad-platform-infra` repo's `main`
branch. **Use the ID-based subject form if your account presents it** (see
`cluster.md` "Gotcha: GitHub may present an ID-based subject"). Easiest:
create the plain form first, run the workflow, and if "Log in to Azure"
fails with `AADSTS700213` copy the exact subject from the error into the
credential. Plain form:

```text
az ad app federated-credential create --id $CI_APP_ID --parameters '{"name":"launchpad-platform-infra-main","issuer":"https://token.actions.githubusercontent.com","subject":"repo:<GH_OWNER>/launchpad-platform-infra:ref:refs/heads/main","audiences":["api://AzureADTokenExchange"]}'
```

(Replace `<GH_OWNER>` literally inside the JSON — shell variables are not
expanded inside single quotes.)

### 6.3 Directory role for `launchpad-cluster-apply`

`identity.tf` creates Entra objects through Microsoft Graph; Azure RBAC does
not cover that. Grant the CI service principal the **Application
Administrator** directory role once (needs Privileged Role Administrator /
Global Administrator). Exact script: [`secrets.md`](./secrets.md) → "What
still needs one human action" → item 2. In short it: looks up
`CI_SP_ID`, finds/activates the directory role with template id
`9b895d92-2cd3-44c7-9d02-a6ac2d5ea5c3`, and POSTs the SP as a member.
Symptom if skipped: `Insufficient privileges to complete the operation`
from the `azuread` provider.

### 6.4 The shared generated-app identity: `launchpad-app-workflows`

**Must exist before the cluster apply** — `cluster/identity.tf` looks it up
by display name `launchpad-app-workflows` (data source
`azuread_application.app_workflows`) and makes the orchestrator its owner.

**bash / zsh**

```bash
export APPWF_APP_ID="$(az ad app create --display-name launchpad-app-workflows --query appId -o tsv)"
az ad sp create --id $APPWF_APP_ID
```

**fish**

```fish
set -x APPWF_APP_ID (az ad app create --display-name launchpad-app-workflows --query appId -o tsv)
az ad sp create --id $APPWF_APP_ID
```

RBAC (the ACR role is granted after the ACR exists — §6.8):

```text
az role assignment create --assignee $APPWF_APP_ID --role "Contributor" --scope /subscriptions/$SUB_ID
az role assignment create --assignee $APPWF_APP_ID --role "User Access Administrator" --scope /subscriptions/$SUB_ID
az role assignment create --assignee $APPWF_APP_ID --role "Storage Blob Data Contributor" \
  --scope $(az storage account show --name $TFSTATE_SA --resource-group $TFSTATE_RG --query id -o tsv)
```

No federated credential here on purpose — `scaffold_service` adds one per
generated repo at run time.

### 6.5 GitHub Actions **variables** on `launchpad-platform-infra`

Set on the repo `$GH_OWNER/launchpad-platform-infra` (Settings → Secrets
and variables → Actions → **Variables**), or with `gh`:

```text
gh variable set AZURE_CLIENT_ID                    --body $CI_APP_ID    -R $GH_OWNER/launchpad-platform-infra
gh variable set AZURE_TENANT_ID                    --body $TENANT_ID    -R $GH_OWNER/launchpad-platform-infra
gh variable set AZURE_SUBSCRIPTION_ID              --body $SUB_ID       -R $GH_OWNER/launchpad-platform-infra
gh variable set TF_BACKEND_RESOURCE_GROUP          --body $TFSTATE_RG   -R $GH_OWNER/launchpad-platform-infra
gh variable set TF_BACKEND_STORAGE_ACCOUNT         --body $TFSTATE_SA   -R $GH_OWNER/launchpad-platform-infra
gh variable set TF_BACKEND_CONTAINER               --body cluster       -R $GH_OWNER/launchpad-platform-infra
gh variable set GITOPS_REPO_URL --body https://github.com/$GH_OWNER/launchpad-gitops.git -R $GH_OWNER/launchpad-platform-infra
gh variable set PLATFORM_KEYVAULT_READER_OBJECT_ID --body $(az ad signed-in-user show --query id -o tsv) -R $GH_OWNER/launchpad-platform-infra
```

All eight are required — a missing one makes Terraform prompt for input,
which hangs a non-interactive CI run.

### 6.6 Apply the cluster (CI)

GitHub → `launchpad-platform-infra` → **Actions → Apply Cluster
Infrastructure → Run workflow**, type `apply` in the confirmation box.
This runs a two-stage apply (resource group + ACR + AKS + AcrPull role;
then the CSI-integrated ArgoCD, Key Vault, orchestrator app). Expect
20–30 minutes. Common first-run failures and their fixes are in §13 and
`cluster.md` / `secrets.md`.

If you are doing B1 (anonymous pull) from scratch on a **new** registry
you can set `anonymous_pull_enabled = true` from the start (the two-step
dance is only needed when upgrading an existing Basic registry).

### 6.7 One-time Graph admin consent for the orchestrator

After the first successful apply (needs Entra permission-grant rights):

```text
cd launchpad-platform-infra/cluster
terraform init -backend-config=backend.hcl     # copy backend.hcl.example first; point at container "cluster"
az ad app permission admin-consent --id $(terraform output -raw orchestrator_client_id)
```

(Or read the client id from the Azure portal: Entra → App registrations →
`launchpad-orchestrator`.)

### 6.8 Get cluster access, collect outputs, finish ACR RBAC

```text
cd launchpad-platform-infra/cluster
az aks get-credentials --resource-group $(terraform output -raw resource_group_name) --name $(terraform output -raw aks_cluster_name) --overwrite-existing
kubectl get nodes
kubectl get pods -n argocd
kubectl get pods -n kube-system -l app=secrets-store-csi-driver
```

Expect 2 `Ready` nodes, all ArgoCD pods `Running`, one CSI pod per node.

Set more variables (use the output values):

**bash / zsh**

```bash
export ACR_NAME="$(terraform output -raw acr_name)"
export ACR_LOGIN_SERVER="$(terraform output -raw acr_login_server)"
export AKS_OIDC_ISSUER_URL="$(terraform output -raw oidc_issuer_url)"
export KV_NAME="$(terraform output -raw platform_keyvault_name)"
export KV_URI="$(terraform output -raw platform_keyvault_uri)"
```

**fish**

```fish
set -x ACR_NAME (terraform output -raw acr_name)
set -x ACR_LOGIN_SERVER (terraform output -raw acr_login_server)
set -x AKS_OIDC_ISSUER_URL (terraform output -raw oidc_issuer_url)
set -x KV_NAME (terraform output -raw platform_keyvault_name)
set -x KV_URI (terraform output -raw platform_keyvault_uri)
```

Now the registry push role for the generated-app identity:

```text
az role assignment create --assignee $APPWF_APP_ID --role AcrPush \
  --scope $(az acr show --name $ACR_NAME --query id -o tsv)
```

(If you can't run `terraform output` locally — because you don't have
state access — read the same values from the Azure portal or from the
workflow run's logs.)

### 6.9 Seed the platform Key Vault with real secrets (B4)

You need "Key Vault Secrets Officer" on the vault (the CI identity has it;
your own account only if `platform_keyvault_reader_object_id` is yours *and*
you hold a write role — add `az role assignment create --assignee <your oid> --role "Key Vault Secrets Officer" --scope <vault id>` if needed).

```text
cd launchpad-platform-infra
bash scripts/seed-platform-secrets.sh $KV_NAME
```

It prompts (input hidden) for:

| Prompt | Value |
|---|---|
| `PLATFORM_INFRA_READ_TOKEN` | fine-grained PAT, Contents:Read on `launchpad-platform-infra` only |
| `GITHUB_TOKEN` | classic PAT, `repo` + `workflow` |
| `ARGOCD_AUTH_TOKEN` | optional; blank to skip |
| ArgoCD repo URL | `https://github.com/<owner>/launchpad-gitops` |
| ArgoCD username | any non-empty string, e.g. `x-access-token` |
| ArgoCD password | PAT with read access to `launchpad-gitops` |

Then make ArgoCD pick up the credential immediately:

```text
kubectl rollout restart deployment/argocd-repo-server -n argocd
kubectl get secret launchpad-gitops-repo -n argocd
```

The Secret `launchpad-gitops-repo` must exist (created by the CSI driver
from the vault). Check its URL/username without printing the password:

```text
kubectl get secret launchpad-gitops-repo -n argocd -o jsonpath='{.data.url}' | base64 -d
```

### 6.10 Publish the Helm chart to ACR

```text
cd launchpad-platform-infra/chart
```

With Docker:

```text
az acr login --name $ACR_NAME
```

Without Docker (preferred, no daemon needed) — bash/zsh:

```bash
ACR_TOKEN="$(az acr login --name $ACR_NAME --expose-token --output tsv --query accessToken)"
helm registry login $ACR_LOGIN_SERVER --username 00000000-0000-0000-0000-000000000000 --password "$ACR_TOKEN"
```

fish:

```fish
set ACR_TOKEN (az acr login --name $ACR_NAME --expose-token --output tsv --query accessToken)
helm registry login $ACR_LOGIN_SERVER --username 00000000-0000-0000-0000-000000000000 --password $ACR_TOKEN
```

Then:

```text
helm package .
helm push launchpad-app-chart-0.1.0.tgz oci://$ACR_LOGIN_SERVER/helm
```

Expect `Pushed: <login-server>/helm/launchpad-app-chart:0.1.0`. The version
you push here is the `CHART_VERSION` you substitute into the ApplicationSet
next. Verify anonymous pull works (B1) — from a shell with **no** login:

```text
helm registry logout $ACR_LOGIN_SERVER
helm pull oci://$ACR_LOGIN_SERVER/helm/launchpad-app-chart --version 0.1.0
```

### 6.11 Apply the ApplicationSet (once)

**bash / zsh**

```bash
cd launchpad-gitops
sed -e "s|<GITHUB_REPO_URL>|https://github.com/$GH_OWNER/launchpad-gitops.git|g" \
    -e "s|<ACR_LOGIN_SERVER>|$ACR_LOGIN_SERVER|g" \
    -e "s|<CHART_VERSION>|0.1.0|g" \
    applicationset.yaml > /tmp/applicationset.rendered.yaml
kubectl apply -f /tmp/applicationset.rendered.yaml
```

**fish** — identical command (the `sed` and `kubectl` lines contain nothing
shell-specific except `$VAR`, which fish expands the same way).

Verify, **including conditions** (zero Applications looks the same whether
the repo is empty or authentication is failing):

```text
kubectl get applicationset -n argocd
kubectl describe applicationset launchpad-apps -n argocd
```

Look at `Status.Conditions`: an `authentication required` message means
§6.9 was not done or used wrong values.

### 6.12 The platform API's own Entra apps

Resource app + caller app (details: `launchpad-platform-api/docs/auth.md`):

**bash / zsh**

```bash
export API_APP_ID="$(az ad app create --display-name launchpad-platform-api --query appId -o tsv)"
az ad app update --id $API_APP_ID --identifier-uris "api://$TENANT_ID/launchpad-platform-api"
export CALLER_APP_ID="$(az ad app create --display-name launchpad-agent-caller --query appId -o tsv)"
az ad sp create --id $API_APP_ID
az ad sp create --id $CALLER_APP_ID
export CALLER_SECRET="$(az ad app credential reset --id $CALLER_APP_ID --query password -o tsv)"
```

**fish**

```fish
set -x API_APP_ID (az ad app create --display-name launchpad-platform-api --query appId -o tsv)
az ad app update --id $API_APP_ID --identifier-uris "api://$TENANT_ID/launchpad-platform-api"
set -x CALLER_APP_ID (az ad app create --display-name launchpad-agent-caller --query appId -o tsv)
az ad sp create --id $API_APP_ID
az ad sp create --id $CALLER_APP_ID
set -x CALLER_SECRET (az ad app credential reset --id $CALLER_APP_ID --query password -o tsv)
```

`PLATFORM_API_AUDIENCE` = `api://<TENANT_ID>/launchpad-platform-api`.
`PLATFORM_API_ALLOWED_CLIENTS` = `$CALLER_APP_ID`. Store `CALLER_SECRET`
somewhere safe — it is the demo agent's credential and is shown only once.

### 6.13 Terraform state container for generated apps

Already created in §6.1 as container `tfstate`. Values for `.env`:
`TF_STATE_RG=$TFSTATE_RG`, `TF_STATE_SA=$TFSTATE_SA`, `TF_STATE_CONTAINER=tfstate`.

---

## 7. Configure and start `launchpad-platform-api`

```text
cd launchpad-platform-api
cp .env.example .env
```

Edit `.env` (every value is a plain string, no quotes). With Key Vault mode
(recommended) these secret fields stay **blank**: `GITHUB_TOKEN`,
`ORCHESTRATOR_AZURE_CLIENT_ID`, `ORCHESTRATOR_AZURE_CLIENT_SECRET`,
`PLATFORM_INFRA_READ_TOKEN`, `ARGOCD_AUTH_TOKEN`.

| `.env` key | Value |
|---|---|
| `PORT` | `3000` |
| `AZURE_KEY_VAULT_URI` | `$KV_URI` (Key Vault mode) — requires `az login` as someone who can read secrets |
| `GITHUB_OWNER` | `$GH_OWNER` |
| `SOURCE_TEMPLATE_REPO` / `INFRA_TEMPLATE_REPO` / `GITOPS_REPO` | `launchpad-dotnet-app-template` / `launchpad-app-infra-template` / `launchpad-gitops` |
| `ACR_NAME` / `ACR_LOGIN_SERVER` | from §6.8 |
| `AZURE_TENANT_ID` / `AZURE_SUBSCRIPTION_ID` | `$TENANT_ID` / `$SUB_ID` |
| `AKS_OIDC_ISSUER_URL` | `$AKS_OIDC_ISSUER_URL` |
| `CHART_VERSION` | `0.1.0` (not used by scaffold; kept for config completeness) |
| `APP_AZURE_CLIENT_ID` | `$APPWF_APP_ID` |
| `APP_WORKFLOWS_OBJECT_ID` | `az ad app show --id $APPWF_APP_ID --query id -o tsv` (the **object** id, not the app id) |
| `TF_STATE_RG` / `TF_STATE_SA` / `TF_STATE_CONTAINER` | from §6.13 |
| `PLATFORM_API_AUDIENCE` | `api://<TENANT_ID>/launchpad-platform-api` |
| `PLATFORM_API_ALLOWED_CLIENTS` | `$CALLER_APP_ID` |
| `ARGOCD_SERVER_URL` | blank (optional live status; needs a reachable ArgoCD + token) |

Without Key Vault (offline dev): leave `AZURE_KEY_VAULT_URI` blank and fill
the five secret fields directly. The orchestrator client id/secret then
have to be read out of the vault by a human
(`az keyvault secret show --vault-name $KV_NAME --name orchestrator-azure-client-secret --query value -o tsv`).

Start it:

```text
npm install
npm run typecheck
npm run dev
```

In a second terminal:

```text
curl -s http://localhost:3000/healthz
```

Expect `{"status":"ok"}`. If startup logs a Key Vault error, see §13.

---

## 8. Get a bearer token for the caller

**Preferred (2026-10-29+):** Terraform keeps the caller's client secret in
the platform Key Vault, so nobody needs to hold it. From
`launchpad-platform-infra`:

```fish
set -x TOKEN (./scripts/get-caller-token.sh)
```

(bash: `export TOKEN="$(./scripts/get-caller-token.sh)"`). The manual
version below still works if you hold a caller secret yourself.

**bash / zsh**

```bash
export TOKEN="$(curl -s -X POST "https://login.microsoftonline.com/$TENANT_ID/oauth2/v2.0/token" \
  -d "client_id=$CALLER_APP_ID" \
  -d "client_secret=$CALLER_SECRET" \
  -d "scope=api://$TENANT_ID/launchpad-platform-api/.default" \
  -d "grant_type=client_credentials" | jq -r .access_token)"
```

**fish**

```fish
set -x TOKEN (curl -s -X POST "https://login.microsoftonline.com/$TENANT_ID/oauth2/v2.0/token" \
  -d "client_id=$CALLER_APP_ID" \
  -d "client_secret=$CALLER_SECRET" \
  -d "scope=api://$TENANT_ID/launchpad-platform-api/.default" \
  -d "grant_type=client_credentials" | jq -r .access_token)
```

Sanity check (decode payload; no secrets in it): `aud` should equal your
audience; `appid` or `azp` your caller app id. Tokens last about an hour.

```text
echo $TOKEN | cut -d. -f2 | base64 -d 2>/dev/null | jq '{aud, iss, appid, azp, exp}'
```

(`base64 -d` may complain about padding; that's fine for a visual check.)

Token fails with `AADSTS500011` / resource not found → the identifier URI
in §6.12 is wrong or the `az ad sp create --id $API_APP_ID` was skipped.

---

## 9. Connect an MCP client

### 9.1 MCP Inspector (the path that has been proven)

```text
npx @modelcontextprotocol/inspector
```

Open the printed URL. Then:

1. **Transport Type:** `Streamable HTTP`.
2. **URL:** `http://localhost:3000/mcp`.
3. **Authentication:** add a custom header `Authorization` with value
   `Bearer <paste $TOKEN>` (print it with `echo $TOKEN`).
4. **Configuration → Request Timeout:** raise to `1800000` (30 min). The
   default is far too short — a `scaffold_service` call takes minutes.
5. **Connect**. Then **Tools → List Tools**: you should see
   `scaffold_service` and `get_service_status`.

### 9.2 Plain `curl` (works from anywhere, no Inspector)

The Streamable HTTP transport requires an `Accept` header that lists both
`application/json` and `text/event-stream`, and responses may arrive as an
SSE frame (`event: message` / `data: {…}`).

```text
curl -si -X POST http://localhost:3000/mcp \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -H "Accept: application/json, text/event-stream" \
  -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"curl","version":"0"}}}'
```

Copy the `mcp-session-id` response header into `SID`, then:

```text
curl -s -X POST http://localhost:3000/mcp -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -H "Accept: application/json, text/event-stream" -H "mcp-session-id: $SID" -d '{"jsonrpc":"2.0","method":"notifications/initialized"}'

curl -s -X POST http://localhost:3000/mcp -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -H "Accept: application/json, text/event-stream" -H "mcp-session-id: $SID" -d '{"jsonrpc":"2.0","id":2,"method":"tools/list"}'
```

The `protocolVersion` string may need adjusting to what the installed SDK
version accepts; if `initialize` complains, try `2024-11-05`.

### 9.3 A real agent (the actual demo goal)

An MCP-capable agent (e.g. Claude Desktop/Claude Code configured with a
remote MCP server, or any client using the MCP SDK) needs: the URL, and
the ability to send `Authorization: Bearer <token>`. Today the API listens
on localhost; a remote/cloud agent cannot reach it. Options: run the agent
on the same machine; expose `:3000` with a dev tunnel (Cloudflare tunnel,
`ngrok`, `devtunnel`) **only for the demo and keep the Entra auth on**; or
(proper fix, not built) deploy platform-api into the cluster. The agent
also needs a way to obtain/refresh the client-credentials token — most
clients cannot do client-credentials natively, so for the demo mint a
token (§8) and paste it into the client's static header config; it lasts
about an hour.

---

## 10. The demo script

Suggested talk track and exact calls. Total ≈ 15–20 minutes of wall clock,
most of it waiting — fill the waiting time with the narration below and by
showing GitHub/Azure/ArgoCD live.

### Scene 0 — Before you start (do not skip)

* `curl -s http://localhost:3000/healthz`
* `kubectl get applicationset -n argocd` and `kubectl get applications -n argocd` (expect none, or only prior demo apps).
* GitHub: confirm there are no `<demo-app>-src` / `-infra` repos left from a rehearsal (§11).
* Pick the demo name now — short, lowercase: e.g. `inventory-service`.

### Scene 1 — The problem (30 s, no screen needed)

"A team wants a new service. Today that is a ticket, a repo, a pipeline,
cloud resources, secrets, a Kubernetes deployment, identity wiring, and
usually days of waiting. Here it's one request."

### Scene 2 — The request

In the MCP client, call **`scaffold_service`**:

```json
{
  "appName": "inventory-service",
  "resources": ["storage", "keyvault"]
}
```

Narrate while it runs (it will take roughly 8–20 minutes):

1. "It just created a source repo from our golden template." → open GitHub, refresh: `inventory-service-src` appears within seconds.
2. "It trusted that repo for Azure — no stored credentials." → (optional) Entra → `launchpad-app-workflows` → Certificates & secrets → Federated credentials shows `gh-<owner>-inventory-service-src`.
3. "A build is running." → `inventory-service-src` → Actions → `build-push` running; later `az acr repository list` shows the image.
4. "Now the infrastructure repo and Terraform." → `inventory-service-infra` appears → Actions → `Terraform plan/apply` running.
5. "Real Azure resources." → portal: resource group for the app with a managed identity, storage account, key vault.
6. "Finally it declares the deployment in Git." → `launchpad-gitops` → `manifests/inventory-service/{values,instance}.yaml`.

### Scene 3 — The result

The tool returns JSON with the two repo URLs, `namespace`, `imageTag`,
`gitopsCommitUrl` and a `summary` string. Read the summary aloud; click the
GitOps commit link.

### Scene 4 — Cluster side

```text
kubectl get applications -n argocd
kubectl get pods -n inventory-service
kubectl get secretproviderclass -n inventory-service
```

ArgoCD's git generator polls roughly every 3 minutes, so allow time (or
`kubectl rollout restart deployment argocd-applicationset-controller -n argocd`
to speed it up). **Pods Running is only true once B1, B2 and B4 are fixed.**
Prove secrets + identity:

```text
kubectl port-forward -n inventory-service svc/inventory-service-web 8080:80
curl -s http://localhost:8080/secret-check
```

Expect `{"mounted":true, …}` for an app that declared `keyvault`. (Service
name `…-web` and port 80 follow the chart's conventions as used in
`runbook.md`; confirm with `kubectl get svc -n inventory-service`.)

### Scene 5 — Variation (shows it isn't a template trick)

Call `scaffold_service` again with `appName: "reports-service"` and
`resources: ["storage"]` (or reuse `catalog-service`). Point out: no
Key Vault, no `SecretProviderClass` — different request, different
infrastructure.

### Scene 6 — Status via the same interface

Call **`get_service_status`** `{ "appName": "inventory-service" }` and show
the desired-state answer (plus live sync/health if ArgoCD is configured).

### Scene 7 — Close

"The agent never touched Azure, GitHub or Kubernetes. It asked a governed
platform API with a service identity. The repos, pipelines, cloud
resources, identity and deployment all came from one declarative request."
Be upfront about what is POC: service-to-service auth only, API runs on a
laptop, no rollback, two resource types.

### If something goes wrong on stage

Decision tree: tool call errors immediately → §13 table. Tool call hangs →
look at the newest run in the newest generated repo's Actions tab; that is
where the time is going. Client times out → the server is still working;
check `launchpad-gitops` for the folder and don't re-run (§11).

---

## 11. Reset between runs (and full teardown)

### 11.1 Remove one demo service (after a rehearsal or failed run)

**Preferred: the `decommission_service` MCP tool.** Call it once with just
`appName` (a dry run that lists what exists and what would be deleted), then
again with `dryRun: false` and `confirm` set to the app name. It removes the
GitOps folder, runs `terraform destroy` through the app's own
`plan-apply.yml` (`destroy` input), deletes both federated credentials and
both repos, in that order. Every step skips what's already gone, so it also
cleans up a half-bootstrapped name after a failed `scaffold_service`. It
leaves behind, on purpose: the ACR images, the emptied state blob, and the
empty namespace. An infra repo created before 2026-10-29 needs the current
`plan-apply.yml` copied in first; the tool says so if it's missing.

The manual equivalent, for reference:

Order matters (Azure first, then GitOps, then repos):

1. If the infra apply ran, destroy the app's Azure resources:

```text
cd launchpad-app-infra-template
terraform init \
  -backend-config="resource_group_name=$TFSTATE_RG" \
  -backend-config="storage_account_name=$TFSTATE_SA" \
  -backend-config="container_name=tfstate" \
  -backend-config="key=inventory-service.tfstate"
terraform destroy \
  -var "app_name=inventory-service" \
  -var 'enabled_resources=["storage","keyvault"]' \
  -var "aks_oidc_issuer_url=$AKS_OIDC_ISSUER_URL"
```

   (Use `enabled_resources` matching what the app was created with. You
   need `Storage Blob Data Contributor` on the state account and a
   `PLATFORM_INFRA_READ_TOKEN` configured for git module fetch — set the
   same `git config url.<token>@github.com/.insteadOf` trick as the
   workflow, or run the destroy as a one-off workflow.)

2. Remove its GitOps folder (ArgoCD prunes the Kubernetes objects):

```text
cd launchpad-gitops
git pull
git rm -r manifests/inventory-service
git commit -m "Decommission inventory-service"
git push
```

3. Delete the repos (`delete_repo` scope needed for the CLI):

```text
gh repo delete $GH_OWNER/inventory-service-src --yes
gh repo delete $GH_OWNER/inventory-service-infra --yes
```

4. Optional: prune stale federated credentials on `launchpad-app-workflows`
   (Entra caps an app at 20; each service uses 2):

```text
az ad app federated-credential list --id $APPWF_APP_ID --query "[].name" -o tsv
az ad app federated-credential delete --id $APPWF_APP_ID --federated-credential-id <name>
```

### 11.2 Quick-and-dirty rehearsal reset

If you don't care about leaking a little Azure spend, deleting just the two
GitHub repos and the GitOps folder lets you re-run the same name: the next
Terraform run will reuse the surviving state (key `<app>.tfstate`).
**Not** a clean teardown — resources and state remain.

### 11.3 Tear down the whole platform

After every demo app is removed (11.1):

```text
cd launchpad-platform-infra/cluster
terraform init -backend-config=backend.hcl
terraform destroy
```

Then remove the Entra apps (`launchpad-cluster-apply`,
`launchpad-app-workflows`, `launchpad-platform-api`,
`launchpad-agent-caller`; `launchpad-orchestrator` is destroyed by
Terraform) and `az group delete --name $TFSTATE_RG`. Key Vaults are
soft-deleted: if you recreate with the same name you may need to purge.

---

## 12. Cost and cleanup reminder

* AKS: 2 × `Standard_B2s` nodes (free control plane), ACR **Standard**
  (more than the original Basic estimate), Key Vaults, storage, plus the
  Log/egress minor items. Roughly a few dollars per day while up.
* GitHub Actions minutes: generous on free tiers for this volume.
* `terraform destroy` the cluster when you're done for the week.

---

## 13. Troubleshooting matrix

| Where | Symptom | Cause | Fix |
|---|---|---|---|
| `apply-cluster` | `AADSTS700213 … subject '…'` | ID-based OIDC subject | Update federated credential with the exact subject in the error (`cluster.md`) |
| `apply-cluster` stage 1 | 403 on `roleAssignments/write` | CI identity lacks User Access Administrator | §6.2 |
| `apply-cluster` | `Insufficient privileges to complete the operation` (azuread) | Missing Application Administrator directory role | §6.3 |
| `apply-cluster` | hangs / asks for `var.…` | A GitHub variable missing | §6.5 — all eight |
| `apply-cluster` | `Duplicate required providers configuration` | Two `required_providers` blocks | Keep one, in `providers.tf` |
| `apply-cluster` | KV `ForbiddenByRbac` | Role not yet propagated | Re-run; `time_sleep` already added |
| `apply-cluster` | `helm_release.argocd` context deadline exceeded | CSI mount failing on repo-server | `kubectl describe pod -n argocd` events: missing KV secrets / bad `objects` shape / wrong identity param (all fixed in repo) |
| ACR | "Anonymous pull is not supported for SKU Managed_Basic" | Basic→Standard and anon in one apply | Two-step apply (B1) |
| platform-api start | Key Vault 403 | Your identity lacks read on vault | Set `platform_keyvault_reader_object_id` to your oid and re-apply, or add Key Vault Secrets User |
| platform-api start | `ERR_MODULE_NOT_FOUND libsodium…` | libsodium ESM bug | Already worked around via `createRequire`; reinstall deps |
| `/mcp` | 401 `invalid_token` | Wrong audience/issuer/expired | Re-mint token; check `PLATFORM_API_AUDIENCE` |
| `/mcp` | 403 `caller_not_authorized` | `PLATFORM_API_ALLOWED_CLIENTS` missing caller | Add, restart API |
| scaffold | repo already exists | Previous partial run | §11.1 |
| scaffold | Graph 403 | No admin consent / not owner | §6.7; `identity.tf` owner relationship |
| scaffold | build run fails | Dockerfile / `AcrPush` missing / OIDC mismatch | Run's log; §6.8 role |
| scaffold | Terraform `could not read Username for 'https://github.com'` | `PLATFORM_INFRA_READ_TOKEN` empty | Seed (§6.9) and re-run |
| scaffold | Terraform authorization error on role assignment | `launchpad-app-workflows` lacks User Access Administrator | §6.4 |
| ArgoCD | Applications `Unknown`, ApplicationSet shows zero apps | Git credential still placeholder | §6.9 |
| ArgoCD | `Application` ComparisonError pulling chart | Anonymous pull not enabled or wrong version | B1; `helm pull` test §6.10 |
| Pods | `ImagePullBackOff` | Image repo/tag in `values.yaml` not in ACR | B2 |
| Pods | `ContainerCreating` on CSI volume | Workload identity / Key Vault RBAC | `launchpad-app-infra-template/docs/identity.md` debugging checklist |
| MCP client | times out | Request timeout too low | §9.1 step 4; server continues anyway |

---

## 14. Environment variable reference (platform-api)

| Variable | Source | Secret? |
|---|---|---|
| `PORT` | choice | no |
| `AZURE_KEY_VAULT_URI` | `terraform output platform_keyvault_uri` | no |
| `GITHUB_TOKEN` | KV `github-token` | **yes** |
| `GITHUB_OWNER`, `SOURCE_TEMPLATE_REPO`, `INFRA_TEMPLATE_REPO`, `GITOPS_REPO` | your repos | no |
| `ACR_NAME`, `ACR_LOGIN_SERVER` | cluster outputs | no |
| `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` | Azure | no |
| `AKS_OIDC_ISSUER_URL` | cluster output | no |
| `CHART_VERSION` | published chart | no |
| `APP_AZURE_CLIENT_ID` | `launchpad-app-workflows` appId | no |
| `APP_WORKFLOWS_OBJECT_ID` | same app's **object** id | no |
| `ORCHESTRATOR_AZURE_CLIENT_ID` / `_SECRET` | KV `orchestrator-azure-client-id` / `-secret` | **secret** |
| `PLATFORM_INFRA_READ_TOKEN` | KV `platform-infra-read-token` | **yes** |
| `TF_STATE_RG`, `TF_STATE_SA`, `TF_STATE_CONTAINER` | state backend | no |
| `PLATFORM_API_AUDIENCE` | `api://<tenant>/launchpad-platform-api` | no |
| `PLATFORM_API_ALLOWED_CLIENTS` | caller appId(s), comma-separated | no |
| `ARGOCD_SERVER_URL`, `ARGOCD_AUTH_TOKEN` | optional live status; KV `argocd-auth-token` | token **yes** |

Rule in Key Vault mode: an env var that is already set wins over the vault
value; a vault secret that returns 404 is simply left unset.
