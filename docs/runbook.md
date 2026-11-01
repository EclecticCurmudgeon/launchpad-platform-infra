# End-to-end bootstrap runbook

> **Superseded (v1 manual bootstrap and demo).** The current end-to-end explanation (platform v2, v0.7.0) is
> [`how-launchpad-works.md`](./how-launchpad-works.md); one page per process in
> [`processes/`](./processes/README.md). Kept for history.

> **Superseded for running the demo.** [`poc-demo-guide.md`](./poc-demo-guide.md)
> is the current, complete, from-scratch procedure (it includes the Key Vault
> secrets automation, the ACR anonymous-pull two-step, and the known
> blockers). This runbook is kept for its step-order rationale and the
> repo-to-repo handoffs, but some commands (for example, manual
> `kubectl create secret` and the `.env`-only secret handling) pre-date the
> automation described in [`secrets.md`](./secrets.md).

The full sequence to go from five prestaged, empty-of-real-infra repos to
two running application instances plus a live third-app demo. Each step
links to the fuller documentation for that piece rather than repeating it
— this doc's job is the *order* and the *handoffs* between repos, since
that's the thing no single repo's own docs can capture on its own.

Run the steps in order. Each one names exactly what to carry forward into
the next.

## Prerequisites (once, before step 1)

- Azure CLI, logged in (`az login`), pointed at the subscription this demo
  should bill to.
- Terraform >= 1.5, `kubectl`, `helm`.
- Node >= 20 and npm.
- A GitHub account/org with all 5 repos already pushed:
  `launchpad-platform-infra`, `launchpad-dotnet-app-template`,
  `launchpad-app-infra-template`, `launchpad-gitops`,
  `launchpad-platform-api`.
- A GitHub personal access token with `repo` and `workflow` scopes, for
  `launchpad-platform-api`'s `GITHUB_TOKEN`.

---

## Step 1 — Apply the cluster

Full detail: [`cluster.md`](./cluster.md).

```bash
cd launchpad-platform-infra/cluster
terraform init
terraform apply \
  -target=azurerm_resource_group.this \
  -target=azurerm_container_registry.this \
  -target=azurerm_kubernetes_cluster.this \
  -target=azurerm_role_assignment.aks_acr_pull
terraform apply
```

**Verify:** `kubectl get nodes` shows 2 `Ready` nodes; `kubectl get pods -n
argocd` shows every ArgoCD pod `Running`.

**Carry forward** (you'll need all four in later steps — write them down
or keep this shell's `terraform output` handy):

```bash
terraform output -raw resource_group_name
terraform output -raw acr_name
terraform output -raw acr_login_server
terraform output -raw oidc_issuer_url
```

---

## Step 2 — Finish and publish the chart

Full detail: [`chart.md`](./chart.md), [`modules.md`](./modules.md).

The chart and modules delivered in this repo are already complete for the
MVP's two resource types (`storage`, `keyvault`) — this step is mostly
tagging and publishing, not further authoring, unless you're adding a new
resource type first.

```bash
cd ../  # back to launchpad-platform-infra root
git tag v0.1.0
git push --tags

cd chart
az acr login --name <acr_name from step 1>
helm package .
helm push launchpad-app-chart-0.1.0.tgz "oci://<acr_login_server from step 1>/helm"
```

No Docker installed/running? `az acr login` fails with
`DOCKER_COMMAND_ERROR` in that case — see
[`chart.md`](./chart.md#publish-as-an-oci-chart) for the `--expose-token`
/ `helm registry login` alternative, which skips Docker entirely.

**Carry forward:** the chart version you just published (`0.1.0` if you
haven't changed `Chart.yaml`).

---

## Step 3 — One-time Terraform state backend (for generated app infra repos)

Full detail: `launchpad-app-infra-template`'s
[`docs/terraform.md`](../../launchpad-app-infra-template/docs/terraform.md#backend-setup-one-time-shared-across-all-app-instances).

```bash
az group create --name launchpad-tfstate-rg --location eastus
az storage account create \
  --name launchpadtfstatexxxxxx \
  --resource-group launchpad-tfstate-rg \
  --sku Standard_LRS
az storage container create \
  --account-name launchpadtfstatexxxxxx \
  --name tfstate
```

**Carry forward:** the resource group, storage account, and container
names — these become `TF_STATE_RG`, `TF_STATE_SA`, `TF_STATE_CONTAINER` in
`launchpad-platform-api`'s `.env`.

---

## Step 4 — Entra ID app registrations (three, total)

Two are for the *generated* app repos' workflows; one pair is for the
platform API itself. Full detail:
`launchpad-dotnet-app-template`'s and `launchpad-app-infra-template`'s
`docs/workflow.md` (the shared "app workflow identity"), and
`launchpad-platform-api`'s [`docs/auth.md`](../../launchpad-platform-api/docs/auth.md)
(the platform API's own auth).

### 4a. The shared "generated app workflow" identity

One Entra app registration, used by every generated app's GitHub Actions
workflows (both the source repo's build and the infra repo's Terraform
apply reuse it):

```bash
az ad app create --display-name "launchpad-app-workflows"
# note the appId — this is APP_AZURE_CLIENT_ID

az ad sp create --id <appId>
```

**No federated credential is created here, and that's intentional** — the
original plan for this step (a single credential with a wildcard subject
like `repo:<GITHUB_OWNER>/*:ref:refs/heads/main`, covering every future
generated repo at once) doesn't actually work: Entra federated credentials
require an *exact* match against the token's `sub` claim, so a literal `*`
never matches anything. Combined with this account's GitHub OIDC subjects
embedding each repo's numeric ID (see `docs/cluster.md`'s "Gotcha:
GitHub may present an ID-based subject"), a credential can't even be
created correctly until the target repo exists.

Instead, `launchpad-platform-api`'s `scaffold_service` adds this app's
federated credential itself, per repo, right after creating each
`<app>-src`/`<app>-infra` repo and before dispatching that repo's first
workflow run — see `launchpad-platform-api`'s
[`docs/auth.md`](../../launchpad-platform-api/docs/auth.md#federated-credentials-for-generated-repos-scaffold_services-own-graph-auth)
for how, and for the one-time setup that section needs (a new
`launchpad-orchestrator` app registration with `Application.ReadWrite.OwnedBy`
over this one). That doc's one-time setup should be done as part of this
step, in parallel with the role assignments below.

```bash
# AcrPush, so build-push.yml can push images
az role assignment create --assignee <appId> --role AcrPush \
  --scope $(az acr show --name <acr_name from step 1> --query id -o tsv)

# Contributor on the subscription, so plan-apply.yml can create real
# resources per app (a real org would scope this narrower than the whole
# subscription — fine for a single-operator demo)
az role assignment create --assignee <appId> --role Contributor \
  --scope /subscriptions/<AZURE_SUBSCRIPTION_ID>

# Storage Blob Data Contributor on the state backend from step 3
az role assignment create --assignee <appId> --role "Storage Blob Data Contributor" \
  --scope $(az storage account show --name launchpadtfstatexxxxxx --query id -o tsv)
```

### 4b. The platform API's own resource app + caller app

```bash
az ad app create --display-name "launchpad-platform-api" \
  --identifier-uris "api://launchpad-platform-api"

az ad app create --display-name "launchpad-agent-caller"
az ad sp create --id <caller appId>
az ad app credential reset --id <caller appId>   # note the client secret
```

**Carry forward:** `APP_AZURE_CLIENT_ID` (4a's appId), the resource app's
identifier URI (`PLATFORM_API_AUDIENCE`), the caller app's `appId`
(`PLATFORM_API_ALLOWED_CLIENTS`) and client secret (used later to obtain a
bearer token, not stored in `.env` at all).

---

## Step 5 — Apply the GitOps ApplicationSet

Full detail: `launchpad-gitops`'s
[`docs/bootstrap.md`](../../launchpad-gitops/docs/bootstrap.md).

```bash
cd launchpad-gitops
export GITHUB_REPO_URL="https://github.com/<GITHUB_OWNER>/launchpad-gitops.git"
export ACR_LOGIN_SERVER="<from step 1>"
export CHART_VERSION="<from step 2>"

sed \
  -e "s|<GITHUB_REPO_URL>|${GITHUB_REPO_URL}|g" \
  -e "s|<ACR_LOGIN_SERVER>|${ACR_LOGIN_SERVER}|g" \
  -e "s|<CHART_VERSION>|${CHART_VERSION}|g" \
  applicationset.yaml > /tmp/applicationset.rendered.yaml

kubectl apply -f /tmp/applicationset.rendered.yaml
```

**Verify:** `kubectl get applicationset -n argocd` shows `launchpad-apps`
with zero generated `Application`s — correct, since `manifests/` is still
empty.

---

## Step 6 — Configure and start `launchpad-platform-api`

Full detail: [`local-dev.md`](../../launchpad-platform-api/docs/local-dev.md).

```bash
cd launchpad-platform-api
cp .env.example .env
```

Fill in `.env` from everything carried forward so far:

| `.env` field | From |
|---|---|
| `GITHUB_TOKEN`, `GITHUB_OWNER` | Your own PAT and GitHub username/org |
| `ACR_NAME`, `ACR_LOGIN_SERVER` | Step 1 |
| `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` | Your subscription |
| `AKS_OIDC_ISSUER_URL` | Step 1 |
| `CHART_VERSION` | Step 2 |
| `APP_AZURE_CLIENT_ID` | Step 4a |
| `TF_STATE_RG`, `TF_STATE_SA`, `TF_STATE_CONTAINER` | Step 3 |
| `PLATFORM_API_AUDIENCE` | Step 4b |
| `PLATFORM_API_ALLOWED_CLIENTS` | Step 4b (caller appId) |

```bash
npm install
npm run typecheck
npm run dev
```

**Verify:** `curl http://localhost:3000/healthz` returns `{"status":"ok"}`.

---

## Step 7 — Bootstrap `orders-service`

Full detail: `launchpad-platform-api`'s
[`docs/scaffold.md`](../../launchpad-platform-api/docs/scaffold.md) and
[`docs/local-dev.md`](../../launchpad-platform-api/docs/local-dev.md)
(calling the MCP server by hand with the inspector, including obtaining a
bearer token).

Call `scaffold_service` with:
```json
{ "appName": "orders-service", "resources": ["storage", "keyvault"] }
```

This is the longest single step to run (it waits for a real container
build and a real Terraform apply in sequence) — expect several minutes,
not seconds.

**Verify:**
```bash
kubectl get applications -n argocd
# expect: orders-service

kubectl get pods -n orders-service
# expect a Running pod

kubectl port-forward -n orders-service svc/orders-service-web 8080:80
curl http://localhost:8080/secret-check
# expect: {"mounted":true, ...}
```

---

## Step 8 — Bootstrap `catalog-service`

Same call, different resources:
```json
{ "appName": "catalog-service", "resources": ["storage"] }
```

**Verify:** same as step 7, except `/secret-check` should report
`{"mounted":false, ...}` and there should be no `SecretProviderClass` in
the `catalog-service` namespace (`kubectl get secretproviderclass -n
catalog-service` returns nothing) — this is the proof that heterogeneous
resource declarations actually produce different infrastructure, not just
different labels on identical infrastructure.

---

## Step 9 — Live third-app demo

Build order's actual demo moment: an MCP-capable agent (Claude) calls
`scaffold_service` live, for a brand-new app name and resource mix you
choose on the spot — not a rerun of steps 7/8. Connect the agent to
`https://<wherever-you're-running-this>/mcp` with a bearer token obtained
per `docs/auth.md`, and let it call the tool live. Verify the same way as
steps 7/8.

---

## Definition of done

Matches `poc-mvp-demo-plan.md`'s own definition of done: two independently
bootstrapped instances (steps 7–8) plus one live bootstrap (step 9), each
with only the Azure resources it declared, secrets mounted rather than
duplicated, deployed via the ApplicationSet reading the one shared chart,
all three produced by the same `scaffold_service` call with different
parameters, behind Entra ID service-to-service auth.

---

## Troubleshooting map

| Symptom | See |
|---|---|
| `terraform apply` (step 1) fails authenticating the kubernetes/helm provider | `cluster.md` § Apply |
| `helm push` (step 2) fails with an auth error | `chart.md` § Publish as an OCI chart |
| Pod stuck `ContainerCreating` on a CSI volume (steps 7–9) | `chart.md` § Secrets troubleshooting, `launchpad-app-infra-template/docs/identity.md` |
| `scaffold_service` throws partway through (steps 7–9) | `launchpad-platform-api/docs/scaffold.md` — the step-by-step failure table |
| `az acr build` / Terraform apply fails inside a generated repo's Actions run | That repo's own Actions log first, then `launchpad-dotnet-app-template/docs/workflow.md` or `launchpad-app-infra-template/docs/workflow.md` |
| `401`/`403` calling `/mcp` | `launchpad-platform-api/docs/auth.md` |

---

## Tearing it all down (reverse order)

```bash
# For each bootstrapped app, in its own infra repo:
cd <app>-infra
terraform destroy \
  -var "app_name=<app>" -var "enabled_resources=[...]" \
  -var "aks_oidc_issuer_url=<...>"

# Remove its folder from launchpad-gitops (a real commit, since ArgoCD's
# sync policy has prune: true and will delete the Kubernetes resources on
# its next reconcile once the folder is gone)
cd launchpad-gitops
git rm -r manifests/<app>
git commit -m "Decommission <app>"
git push

# Finally, the platform itself
cd launchpad-platform-infra/cluster
terraform destroy
```

Deleting a `manifests/<instance>/` folder from `launchpad-gitops` before
destroying that instance's own Terraform will leave orphaned Azure
resources (the Kubernetes side goes away via ArgoCD's prune, but nothing
tells Terraform state about it) — destroy each instance's Terraform first,
then remove its GitOps folder, in that order, per app.
