# Prerequisites: the one-time manual steps

> **In one sentence:** everything the platform can't do for itself, each done
> once by a person, with exact steps, a check that it worked, and where the
> result lives.

## Executive summary

Almost all of Launchpad is created by code (Terraform, workflows, the
platform API). A short list of things can't be: accounts and rights you must
already hold, credentials that only a website will issue (GitHub, Cloudflare,
Anthropic), and one deliberate approval (Entra admin consent). This page is
that list, in the order you'd do it on a fresh setup. Each item says **why**
it's needed, the **steps**, how to **verify**, **where** the result is stored
and **what** uses it, so nothing depends on memory.

```mermaid
flowchart LR
  P0[P0 accounts & rights] --> P1[P1 workstation tools]
  P1 --> B[[bootstrap-platform.sh<br/>automated]]
  B --> P2[P2 Cloudflare token]
  P2 --> A[[Apply Cluster<br/>automated]]
  A --> P3[P3 Entra API + caller apps]
  A --> P4[P4 admin consent]
  P3 --> P5[P5 GitHub PAT]
  P5 --> P6[P6 module-reader app]
  P6 --> P7[P7 gitops-writer app]
  P7 --> P8[P8 platform-api repo settings]
  P8 --> P10[P10 env-dispatcher app]
  P10 --> P9[P9 Anthropic key, Phase 6]
  P9 --> P11[P11 platform admins group]
```

| # | Item | Status (2026-11-22) |
|---|---|---|
| P0 | Accounts and rights | done |
| P1 | Workstation tools | done |
| P2 | Cloudflare API token | done |
| P3 | Entra apps `launchpad-platform-api` + `launchpad-agent-caller` | done; Terraform-managed since Phase 7 |
| P4 | Graph admin consent for the orchestrator | done |
| P5 | GitHub classic PAT (`github-token`) | done |
| P6 | GitHub App `launchpad-module-reader` | done |
| P7 | GitHub App `launchpad-gitops-writer` | done |
| P8 | `launchpad-platform-api` repo private key secret (variables now automated by bootstrap) | done |
| P9 | Anthropic API key | done (2026-11-01) |
| P10 | GitHub App `launchpad-env-dispatcher` | done (2026-10-31) |
| P11 | Entra group `launchpad-platform-admins` | done (Phase 8, v0.8.0; `PLATFORM_ADMINS_GROUP_ID` set) |
| P12 | Azure DevOps organization connected to Entra, Azure Pipelines GitHub App, service connections, Terraform identity | done 2026-11-16 (GitHub connection `github.com_EclecticCurmudgeon`, Azure connection `launchpad-azure`) |
| P13 | Publish the four platform repos (`scripts/publish-repos.sh --apply`) | **owner runs it as the very last step**, after their own verification and testing (decided 2026-11-23; gitops stays private) |

Values that are **not** secret (ids, names) are fine in chat, docs and
commit messages. Values that **are** secret (tokens, keys, `.pem` files) go
only into a hidden prompt, a file redirect (`< file`), GitHub secrets or Key
Vault, never into chat, docs or a command line.

---

## P0. Accounts and rights

**Why.** Bootstrap creates identities and assigns roles; that needs rights
nothing else can grant.

**You need:**
* An Azure subscription where you are **Owner**.
* In the Entra tenant: rights to create app registrations, assign the
  **Application Administrator** directory role, and grant admin consent
  (Global Administrator or Privileged Role Administrator).
* A GitHub account that owns the repos (`EclecticCurmudgeon`).
* A Cloudflare account holding the DNS zone (`grot.io`).

**Verify:** `az role assignment list --assignee (az ad signed-in-user show --query id -o tsv) --role Owner --scope /subscriptions/(az account show --query id -o tsv) --query "[0].roleDefinitionName" -o tsv` prints `Owner`.

## P1. Workstation tools

**Why.** You run the bootstrap, `kubectl` and a few `gh` commands locally.

| Tool | Install / note |
|---|---|
| `az` | Azure CLI; then `az login` |
| `gh` | GitHub CLI; then `gh auth login` |
| `kubectl` + Microsoft `kubelogin` | `az aks install-cli --install-location ~/.local/bin/kubectl --kubelogin-install-location ~/.local/bin/kubelogin`; fish: `fish_add_path ~/.local/bin`. On Arch the repo package `kubelogin` is a **different** tool. |
| `terraform`, `helm`, `jq`, `curl`, Node 22 | for local runs and scripts |

**Verify:** `kubelogin --version` prints a `v0.2.x` git hash; `gh auth status` and `az account show` succeed.

Then run [platform bootstrap](./processes/platform-bootstrap.md) (automated).

## P2. Cloudflare API token

**Why.** Terraform creates the `*.launchpad.grot.io` DNS record; cert-manager
proves domain ownership to Let's Encrypt (DNS-01). Only Cloudflare can issue
the token.

**Steps:**
1. https://dash.cloudflare.com/profile/api-tokens → **Create Token** →
   template **Edit zone DNS** → **Use template**.
2. Permissions: **Zone · DNS · Edit**, then **+ Add more**: **Zone · Zone · Read**.
3. Zone Resources: **Include · Specific zone · `grot.io`**. Leave IP
   filtering empty (GitHub runners have changing IPs). **Create Token**, copy it.
4. `gh secret set CLOUDFLARE_API_TOKEN -R EclecticCurmudgeon/launchpad-platform-infra`
   and paste at the hidden prompt.

**Verify:** after *Apply Cluster*, `kubectl get certificate -n traefik` shows `wildcard` `READY True`.
**Stored:** GitHub secret `CLOUDFLARE_API_TOKEN`; Terraform copies it to Key Vault `cloudflare-api-token` and Secret `cert-manager/cloudflare-api-token`.
**Rotate:** create a new token, repeat step 4, run *Apply Cluster*, delete the old token.

## P3. Entra apps for the API's own auth (Terraform-managed since Phase 7)

**Why.** Callers (agents, the portal) get an Entra token **for** the API
(`launchpad-platform-api`, the resource) as a known client
(`launchpad-agent-caller`). These two were created by hand in 2026-09;
since Phase 7 (2026-11-01) both apps and their service principals are
Terraform resources (`cluster/entra-apps.tf`, imported, not recreated), as
is the caller's secret (since 2026-10-29). The old hand-made caller secret
(`be51e0c6…`) no longer exists (checked 2026-11-01: the caller app has only
the `terraform-managed` secret).

**Steps:** none. Apply Cluster creates both apps on a fresh tenant (the
Phase 7 `import` blocks that pointed at this tenant's object ids were
removed on 2026-11-22, once both apps were in state). The commands below are the
original manual route, kept for reference:
```fish
az ad app create --display-name launchpad-platform-api
az ad app update --id (az ad app list --display-name launchpad-platform-api --query "[0].appId" -o tsv) --identifier-uris "api://(az account show --query tenantId -o tsv)/launchpad-platform-api"
az ad sp create --id (az ad app list --display-name launchpad-platform-api --query "[0].appId" -o tsv)
az ad app create --display-name launchpad-agent-caller
az ad sp create --id (az ad app list --display-name launchpad-agent-caller --query "[0].appId" -o tsv)
```
Then run *Apply Cluster* (Terraform adds the caller's secret to Key Vault).

**Verify:** `set -x TOKEN (./scripts/get-caller-token.sh)` succeeds (see [connect an MCP client](./processes/connect-mcp-client.md)).
**Status:** automated (Phase 7).

## P4. Graph admin consent for the orchestrator (deliberate gate)

**Why.** `launchpad-orchestrator` (Terraform-managed) needs
`Application.ReadWrite.OwnedBy` to create federated credentials when
scaffolding. Granting a directory-wide permission is kept as a human
decision on purpose.

**Steps:**
```fish
az ad app permission admin-consent --id (az ad app list --display-name launchpad-orchestrator --query "[0].appId" -o tsv)
```
**Verify:** a scaffold's "federated credential created" log line, or the `decommission_service` dry run reporting credentials (see [decommission a service](./processes/decommission-service.md)).

## P5. GitHub classic PAT (`github-token`)

**Why.** The platform API creates and deletes repos, sets their variables and
secrets, and dispatches workflows. A GitHub App can't reliably create repos
in a **personal** account, so this stays a classic PAT.

**Steps:**
1. https://github.com/settings/tokens → **Generate new token (classic)**.
2. Scopes: **repo**, **workflow**, **delete_repo**. Expiration: your choice
   (no expiry avoids surprise outages; set a calendar reminder otherwise).
3. Seed it: `gh secret set SEED_GITHUB_TOKEN -R EclecticCurmudgeon/launchpad-platform-infra`
   (hidden prompt), then run **Seed Platform Secrets** (see [secret seeding](./processes/secret-seeding.md)).

**Verify:** `get_service_status` works over MCP.
**Stored:** Key Vault `github-token`; read by platform-api at startup. Restart the API pod after rotating (`kubectl rollout restart deploy/platform-api -n launchpad-platform`).

## P6. GitHub App `launchpad-module-reader`

**Why.** Each `<app>-infra` workflow must `git clone` the Terraform modules
from the private `launchpad-platform-infra`; the per-run `GITHUB_TOKEN` can't
reach another repo. The app mints a 1-hour token per run and its key doesn't
expire (it replaced an expiring PAT).

**Steps:**
1. https://github.com/settings/apps/new. Name `launchpad-module-reader`;
   Homepage `https://github.com/EclecticCurmudgeon/launchpad-platform-infra`;
   Webhook **Active: off**; Repository permissions **Contents: Read-only**;
   **Only on this account** → **Create GitHub App**.
2. Note the **App ID** (the **number** at the top; not the `Iv23…` Client ID).
3. **Private keys → Generate a private key** (downloads a `.pem`).
4. **Install App → Install → Only select repositories → `launchpad-platform-infra`**.
5. Seed: `gh secret set SEED_MODULE_READER_APP_ID -R EclecticCurmudgeon/launchpad-platform-infra --body <number>` and
   `gh secret set SEED_MODULE_READER_PRIVATE_KEY -R EclecticCurmudgeon/launchpad-platform-infra < <file.pem>`,
   then run **Seed Platform Secrets**. Delete the local `.pem`.

**Verify:** a `plan-apply` run in any `<app>-infra` shows "Downloading git::…launchpad-platform-infra.git?ref=…" and init succeeds.
**Stored:** Key Vault `module-reader-app-id` / `module-reader-private-key`; platform-api copies them into each new `<app>-infra` (variable `MODULE_READER_APP_ID`, secret `MODULE_READER_PRIVATE_KEY`).

## P7. GitHub App `launchpad-gitops-writer`

**Why.** Builds must **write** the new image tag into `launchpad-gitops` so
ArgoCD deploys it (platform-api today; every app's `ci` from Phase 3).

**Steps:** as P6, but: name `launchpad-gitops-writer`; Homepage
`https://github.com/EclecticCurmudgeon/launchpad-gitops`; **Contents: Read and write**;
install on **`launchpad-gitops`** only. Seed with `SEED_GITOPS_WRITER_APP_ID`
/ `SEED_GITOPS_WRITER_PRIVATE_KEY`.

**Two traps seen 2026-10-30:** the App ID is the **number** (`Iv23…` is the
Client ID); creating an app does **not** install it, so do step 4.

**Verify:** a **Build and deploy** run in `launchpad-platform-api` ends with a commit by `launchpad-gitops-writer[bot]` in `launchpad-gitops`.
**Stored:** Key Vault `gitops-writer-app-id` / `gitops-writer-private-key`; P8 for the platform-api repo.

## P8. `launchpad-platform-api` repo Actions settings (by hand, 2026-10-30)

**Why.** That repo's **Build and deploy** needs to know which identity, ACR
and gitops-writer app to use.

**Steps:**
```fish
set A EclecticCurmudgeon/launchpad-platform-api
gh variable set AZURE_CLIENT_ID -R $A --body (az ad app list --display-name launchpad-app-workflows --query "[0].appId" -o tsv)
gh variable set AZURE_TENANT_ID -R $A --body (az account show --query tenantId -o tsv)
gh variable set AZURE_SUBSCRIPTION_ID -R $A --body (az account show --query id -o tsv)
gh variable set ACR_NAME -R $A --body (az acr list -g launchpad-rg --query "[0].name" -o tsv)
gh variable set GITOPS_WRITER_APP_ID -R $A --body <P7 App ID number>
gh secret set GITOPS_WRITER_PRIVATE_KEY -R $A < <P7 .pem>
```
**Verify:** `gh variable list -R $A` shows all five; a push to `main` passes all three jobs.
**Now automated (2026-10-30):** `bootstrap-platform.sh` sets the five
variables (the App ID is read from Key Vault). Only the
`GITOPS_WRITER_PRIVATE_KEY` secret stays manual, because the `.pem` only ever
exists on your machine.

## P9. Anthropic API key (Phase 6)

**Why.** The portal's chat panel calls the Claude API; only Anthropic's
console can issue the key. Without it the chat tab is simply hidden.

**Steps:**
1. https://console.anthropic.com → **API Keys → Create Key** (name it
   `launchpad-portal-chat`). Optional but sensible: set a monthly spend
   limit under **Limits**.
2. Seed it (fish; paste at the hidden prompt, not on the command line):
   ```fish
   gh secret set SEED_ANTHROPIC_API_KEY -R EclecticCurmudgeon/launchpad-platform-infra
   gh workflow run seed-platform-secrets.yml -R EclecticCurmudgeon/launchpad-platform-infra
   ```
3. Restart platform-api so it reads the key:
   `kubectl rollout restart deploy/platform-api -n launchpad-platform`.

**Verify:** the portal shows a **Chat** tab; API log line `chat panel off`
no longer appears after the restart.
**Stored:** Key Vault `anthropic-api-key`; read by platform-api at startup
(`ANTHROPIC_API_KEY`). **Rotate:** create a new key, repeat steps 2-3,
delete the old key in the console.

## P10. GitHub App `launchpad-env-dispatcher` (Phase 4b)

**Why.** When a push changes an app's `descriptor.yaml`, the `<app>-src`
build must start `create-environment` in `<app>-infra` (so `ci` gets new
resources before the new code). A repo's own token can't start another
repo's workflow; this app can, and only in the repos it's installed on (app
infra repos, never `launchpad-platform-infra`). See
[update an app](./processes/update-an-app.md).

**Steps:**
1. https://github.com/settings/apps/new. Name `launchpad-env-dispatcher`;
   Homepage `https://github.com/EclecticCurmudgeon/launchpad-platform-infra`;
   Webhook **Active: off**; Repository permissions **Actions: Read and
   write** (nothing else); **Only on this account** → **Create GitHub App**.
2. Note the **App ID** (the number, not the `Iv23…` Client ID).
3. **Private keys → Generate a private key** (downloads a `.pem`).
4. **Install App → Install → Only select repositories →
   `launchpad-app-infra-template`** (GitHub needs at least one; platform-api adds
   every `<app>-infra` itself, with the `github-token` PAT). Use this repo
   because it's never deleted: when every selected repo is gone, GitHub
   removes the installation and GitHub-pipelines scaffolds fail (ledger 75).
5. Seed (fish):
   ```fish
   gh secret set SEED_ENV_DISPATCHER_APP_ID -R EclecticCurmudgeon/launchpad-platform-infra --body <App ID number>
   gh secret set SEED_ENV_DISPATCHER_PRIVATE_KEY -R EclecticCurmudgeon/launchpad-platform-infra < ~/Downloads/<file>.pem
   gh workflow run seed-platform-secrets.yml -R EclecticCurmudgeon/launchpad-platform-infra
   ```
   Then delete the local `.pem`.
6. Restart platform-api so it reads the new values:
   `kubectl rollout restart deploy/platform-api -n launchpad-platform`.

**Verify:** https://github.com/settings/installations lists
`launchpad-env-dispatcher` with `launchpad-app-infra-template` among its repos;
`update_service` on any GitHub-pipelines app logs "env-dispatcher access ensured"
in its job; that app's `<app>-src` has variable `ENV_DISPATCHER_APP_ID`
(`gh variable list -R EclecticCurmudgeon/<app>-src`).
**Stored:** Key Vault `env-dispatcher-app-id` / `env-dispatcher-private-key`;
platform-api copies them into each `<app>-src` (variable
`ENV_DISPATCHER_APP_ID`, secret `ENV_DISPATCHER_PRIVATE_KEY`) at scaffold or
first `update_service`.

## P11. Entra group `launchpad-platform-admins` (Phase 8)

**Why.** Everyone in this group gets full platform access: portal and
ArgoCD (admin), the API, AKS cluster admin, platform Key Vault read. Adding
a person is then just group membership, no apply. Creating a group needs a
directory permission the CI identity deliberately doesn't have, so you
create it once. (Group *assignment* to apps would need Entra ID P1, which
this tenant doesn't have; membership is checked from the sign-in token
instead. See [platform admins](./processes/platform-admins.md).)

**Steps** (fish):
```fish
set G (az ad group create --display-name launchpad-platform-admins --mail-nickname launchpad-platform-admins --description "Full access to the Launchpad platform" --query id -o tsv)
az ad group member add --group $G --member-id (az ad signed-in-user show --query id -o tsv)
gh variable set PLATFORM_ADMINS_GROUP_ID -R EclecticCurmudgeon/launchpad-platform-infra --body $G
```
Then Plan + Apply Cluster ([cluster apply](./processes/cluster-apply.md)).

**Verify:** the plan shows the group's role assignments (AKS, Key Vault) and
the portal/ArgoCD apps' `app_role_assignment_required` becoming `false`;
after the apply, a member who isn't you can sign in to the portal.
**Stored:** the group in Entra; its id in the GitHub variable
`PLATFORM_ADMINS_GROUP_ID` (Terraform `platform_admins_group_id`), the API's
`PLATFORM_API_ALLOWED_GROUPS`, oauth2-proxy `allowed_groups`, ArgoCD's RBAC policy.

## P12. Azure DevOps setup (evolution Phase 3)

**Why.** Phase 3 moves pipeline execution from GitHub Actions to Azure DevOps
Pipelines (`https://dev.azure.com/grot-launchpad`, project `grot-launchpad`).
All repositories stay on GitHub; Azure DevOps reads them through the "Azure
Pipelines" GitHub App and reports results back as GitHub checks. Pipelines sign in
to Azure through a service connection that uses workload identity federation
with the existing `launchpad-app-workflows` identity (no secret), and the
platform's Terraform creates each app's pipeline definitions as the
existing `launchpad-cluster-apply` service principal. Both need the
organization to accept Entra identities from the Launchpad tenant. Connecting
a directory and granting organization access need an organization owner, so
you do this once. See [evolution plan](archive/evolution/06-implementation-plan.md).

**Steps:**
1. Connect the organization to the Launchpad Entra tenant (owner only, UI):
   `https://dev.azure.com/grot-launchpad/_settings/organizationAad` →
   **Connect directory** → the tenant you `az login` to → **Connect**. Then
   sign out of Azure DevOps and sign back in with your Entra account (your
   personal Microsoft account loses access unless it's also invited).
2. Install the GitHub App (GitHub account owner, browser):
   `https://github.com/apps/azure-pipelines` → **Install** (or **Configure**)
   on `EclecticCurmudgeon` → **All repositories** (the platform creates new app
   repos, so a per-repo selection would miss them) → when GitHub hands you to
   Azure DevOps, pick organization `grot-launchpad`, project `grot-launchpad`.
   This creates a GitHub service connection in the project; no token is stored.
3. Dry run, then apply, from `launchpad-platform-infra` (fish and bash):
   ```fish
   bash scripts/setup-azure-devops.sh
   bash scripts/setup-azure-devops.sh --apply
   ```
   If step 1 of the script reports HTTP 302 although the organization is
   connected (Azure DevOps rejects command-line tokens for personal Microsoft
   accounts that are guests in the tenant), create a personal access token at
   `https://dev.azure.com/grot-launchpad/_usersSettings/tokens` with a 1-day
   expiry and the scopes **Project and Team: Read**, **Service Connections:
   Read, query & manage**, **Member Entitlement Management: Read & write** and
   **Graph: Read & manage**, then run the script with it set only in your shell
   (`set -x ADO_PAT …` in fish; `set -e ADO_PAT` afterwards) and revoke the
   token when done. It is never written to a file.
   It checks the GitHub connection from step 2, creates the `launchpad-azure` service
   connection plus its federated credential on `launchpad-app-workflows`
   (additive), and adds `launchpad-cluster-apply` to the organization (Basic)
   and to **Project Administrators**, and `launchpad-orchestrator` (platform-api,
   step A5) to the organization (Basic) and to **Readers**; Terraform
   (`azure-devops/platform`) then grants it only View builds, Queue builds and
   Edit queue build configuration (needed to pass runtime parameters, ledger 68)
   on the project's pipelines. Re-running is safe.

**Verify:** a second `bash scripts/setup-azure-devops.sh` prints only `ok:`
lines (including `found:` for the GitHub connection). In Azure DevOps, Project settings → Service connections →
`launchpad-azure` → **Verify** succeeds.
**Stored:** the directory link and identities in Azure DevOps organization
settings; the GitHub App installation in the GitHub account settings
(Applications); both service connections in project `grot-launchpad`; the federated
credential `ado-grot-launchpad-grot-launchpad-launchpad-azure` on the
`launchpad-app-workflows` app registration.

## P13. Publish the platform repos (evolution Phase 6, D5)

**Why.** The owner decided (2026-11-22) that the repos go public unless there
is a security concern. The audit ([09 Phase 6 readiness](archive/evolution/09-phase6-readiness.md))
found none for the four platform repos: no secrets in any ref, no real IP
addresses, fork pull requests get no secrets or Azure access (every
`pull_request` workflow is `contents: read` and secret-free; the federated
credentials trust only `main`/`develop` refs and the cluster's service
account), and generated app repos are created private. `launchpad-gitops`
stays **private**: it holds no secrets but maps every app's hostnames,
identities and Key Vault names, and the ingress allowlist is open. Changing
visibility is outward-facing, so the owner runs it (Claude's tooling refuses).
Publishing also turns on what GitHub's free plan only offers public repos:
secret scanning with push protection and branch protection.

**When.** Last, after everything else: the owner first does their own
verification and testing of the released platform (decided 2026-11-23). Until
then the repos stay private and nothing else depends on this step.

**Steps** (fish or bash, from `launchpad-platform-infra`):
```fish
./scripts/publish-repos.sh            # check: current visibility and protections
./scripts/publish-repos.sh --apply    # type 'publish' when asked
```
It makes `launchpad-platform-infra`, `launchpad-platform-api`,
`launchpad-app-infra-template` and `launchpad-dotnet-app-template` public, then
per repo: secret scanning + push protection, Dependabot alerts, branch
protection on `main` and `develop` (pull request required, no required
approvals, no force push, no deletion) and approval for workflows from
outside contributors' fork PRs.

**Verify:** `./scripts/publish-repos.sh` prints `visibility=public`,
`secret-scanning=enabled`, `push-protection=enabled` and both branches
protected for all four repos; `gh api repos/EclecticCurmudgeon/launchpad-gitops -q .visibility`
still prints `private`.
**Stored:** GitHub repository settings (visibility, Code security, Branches,
Actions → fork pull request workflows).

Note: commit history keeps the owner's name and personal email as commit
author (decision D6: accept rather than rewrite history; use the no-reply
address for new commits, see the readiness report S5).
