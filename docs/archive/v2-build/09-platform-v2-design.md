# 09 — Platform v2 design: hosted, multi-environment, ingress, more resources

**Status:** design accepted 2026-10-29 (decisions D1–D7 in §11); nothing built yet.
**Supersedes, once accepted:** parts of `03-poc-architecture.md` (laptop-hosted
API, one environment per app, no ingress) and the §13 "don't re-litigate"
items in `08-claude-code-handoff.md` that this explicitly revisits.

Labels used below: **[decided]** = settled with the owner on 2026-10-29;
**[proposed]** = my recommendation, open for review; **[verify]** = a fact I
believe but will confirm before building on it.

---

## 0. Decisions recorded

| Topic | Decision |
|---|---|
| Env isolation | **[decided]** Same AKS cluster and shared platform; each environment gets its own namespace **and** its own Azure resource group, managed identity, resources and Terraform state. |
| Code promotion | **[decided]** Build once, promote. Every push to `<app>-src` `main` builds one image; `ci` auto-deploys each build; other envs are pinned and moved by a promote workflow. |
| Env creation | **[decided]** One reusable GitHub Actions workflow does the work; an MCP tool (`create_environment`) only dispatches it. |
| Env resources | **[decided]** Resource *types* are defined once per app (`descriptor.yaml`); per-env overrides may change sizing (SKU, replicas, capacity). |
| Env lifetime | **[decided]** Long-lived named envs only (e.g. `ci`, `qa`, `staging`). Ephemeral per-PR envs are out of scope for now. |
| Ingress | **[decided]** Traefik on the cluster's public IP, routing by hostname. No Application Gateway, no Gateway API add-on. |
| DNS / TLS | **[decided]** `grot.io` stays on Cloudflare, **DNS-only (grey cloud)**. Terraform creates one wildcard record `*.launchpad.grot.io`; cert-manager issues one wildcard Let's Encrypt certificate via Cloudflare DNS-01. |
| Allowlist | **[decided]** Your home IP is dynamic: Entra SSO is the primary gate for platform UIs; the IP allowlist is a second layer you can refresh with one command. |
| Users | **[decided]** Just you for now (via a one-member Entra group, so adding people later is a group change). |
| UI | **[decided]** Schema-driven forms UI **plus** a chat panel backed by the Claude API. |
| App exposure | **[decided]** Apps get public hostnames with TLS, restricted by the IP allowlist, no SSO in front of them. |
| New resource modules | **[decided]** Azure SQL Database (serverless), Azure Service Bus, Azure Managed Redis. |
| Claude API | **[decided]** You have credit and will create a key; it lives in Key Vault. |
| Updating an app | **[decided]** An existing app can gain or lose supported resources; changes travel with the code and removals are confirmed per resource per env (§6.8, D6, D7). |
| AKS API server | **[decided]** Entra-only auth, local accounts disabled (D1). |
| Reusable workflows | **[decided]** In `launchpad-platform-infra/.github/workflows/` (D2). |
| Existing apps | **[decided]** Decommission and re-scaffold (D3). |
| Service Bus tier | **[decided]** Basic per env by default; Standard via tfvars (D4). |
| Node pool | **[decided]** No resize, to save cost; resize only if pods fail to schedule (D5). |

## 1. Requirements check

How each requirement is met, and where in this doc:

| # | Requirement | Met by | § |
|---|---|---|---|
| 1 | Secrets/config generated & provisioned automatically; workflow **and** standalone script; never in logs | Terraform generates everything Azure can; four external values seeded once through either a workflow (from GitHub secrets) or a script; log-hygiene rules enforced in every workflow | 5 |
| 2 | ArgoCD, MCP server, API hosted in Azure; authn/z; IP allowlisting | All in AKS behind Traefik; Entra SSO (ArgoCD native, oauth2-proxy for the portal), Entra bearer tokens for API/MCP; allowlist at the Azure load balancer | 3, 4 |
| 3 | MCP UI like the Inspector demo | Portal: forms generated from tool schemas (dropdowns), jobs view, chat panel | 8 |
| 4 | Ingress provisioned with bootstrapping; apps reachable; DNS, TLS, auth, allowlist defined | Wildcard DNS + wildcard cert mean zero per-app DNS/TLS work; the shared chart renders an Ingress per env | 3, 6.6 |
| 5 | Multiple independent environments; reusable workflow; `ci` automatic; on-demand envs; isolation; documented lifecycle | Environment = parameter, not a repo; central reusable workflows; scaffold creates `ci`; create/promote/destroy workflows | 6, 7 |
| 6 | Architecture validated before building | This doc, plus the open decisions in §11 | 11 |
| 7 | Add or remove a supported resource on an existing app | `descriptor.yaml` change travels with the code: applied to `ci` on push, to other envs on promote; additions before deploy, removals after; removals need explicit confirmation | 6.8 |

## 2. Challenges to the requirements (please read)

1. **"Fully automated bootstrap" has a floor.** Four values come from outside
   Azure and can only be created by you in a browser, once: the GitHub
   classic PAT (or app, §5.4), the `launchpad-module-reader` app key (done),
   a **Cloudflare API token**, and the **Claude API key**. Entra **admin
   consent** for the orchestrator is a deliberate approval gate. And
   something must exist before the first workflow can run (state storage, the
   CI identity, its GitHub variables). The bootstrap script (§5.3) does all
   of that for you, but it needs your `az login` and those few values.
2. **GitHub Actions runners can't reach anything behind the allowlist.**
   GitHub-hosted runner IPs are many and change. So every CI → platform
   interaction must go through **git** (commit to gitops, ArgoCD pulls), never
   through an HTTP call to the API. This shapes §6 and §7 and is a good thing:
   it's what GitOps is for. The one exception is Terraform's Kubernetes/Helm
   providers in `apply-cluster.yml`, which need the AKS API server (§11, D1).
3. **"Isolation" has a cost per environment.** Each env gets its own SQL
   database, Service Bus namespace and Redis instance. Free tiers cover some
   of it (Azure SQL's free offer is 10 databases per subscription), but
   Redis (~$6.50/month per env without HA) and Service Bus Standard
   (~$10/month per env) add up. §9 gives the numbers and cheaper defaults.
4. **The current cluster is too small.** Two `Standard_B2s` nodes (2 vCPU,
   4 GB each) already run ArgoCD; Traefik, cert-manager, oauth2-proxy, the
   API, the portal and N app environments won't fit (§9).

## 3. Target architecture

```mermaid
flowchart LR
  you([You<br/>dynamic home IP]) -->|"*.launchpad.grot.io<br/>(Cloudflare DNS only)"| lb
  agent([Claude Code / MCP client<br/>on your machine]) --> lb
  gha([GitHub Actions runners]) -->|git push only| gh[(GitHub repos)]

  subgraph azure[Azure: launchpad-rg]
    lb[Public IP + Standard LB<br/>NSG: allowlist only]
    subgraph aks[AKS launchpad-aks]
      traefik[Traefik<br/>wildcard TLS]
      o2p[oauth2-proxy<br/>Entra SSO]
      argocd[ArgoCD<br/>Entra SSO]
      api[platform-api<br/>REST /api + MCP /mcp]
      portal[portal<br/>forms + chat]
      certm[cert-manager]
      subgraph envs[One namespace per app env]
        a1[orders-service-ci]
        a2[orders-service-qa]
      end
    end
    kv[(Platform Key Vault)]
    acr[(ACR)]
  end

  subgraph perenv[Per app env: own RG]
    mi[Managed identity]
    res[(SQL / Service Bus / Redis /<br/>Storage / Key Vault)]
  end

  lb --> traefik
  traefik --> argocd
  traefik -->|forwardAuth| o2p
  traefik --> portal
  traefik --> api
  traefik --> envs
  portal --> api
  portal -->|Messages API| claude([Claude API])
  argocd -->|pull| gh
  api -->|repos, dispatch| gh
  certm -->|DNS-01| cf([Cloudflare API])
  envs -->|workload identity| mi --> res
  api -->|workload identity| kv
```

### 3.1 Hostnames [proposed]

| Host | Service | Gate |
|---|---|---|
| `argocd.launchpad.grot.io` | ArgoCD UI/API | allowlist + ArgoCD's own Entra SSO |
| `portal.launchpad.grot.io` | Forms + chat UI | allowlist + oauth2-proxy (Entra) |
| `api.launchpad.grot.io` | REST `/api/*`, MCP `/mcp` | allowlist + Entra bearer token (validated by the API) |
| `<app>-<env>.launchpad.grot.io` | each app environment | allowlist only |

One wildcard DNS record and one wildcard certificate cover every name above,
including future app envs. `<app>-<env>` must stay ≤ 63 characters (DNS
label limit); §6.1 caps names well under that.

### 3.2 Edge components (all Terraform-managed in `cluster/`) [proposed]

* **Traefik** (Helm). Service type `LoadBalancer` on the existing AKS
  Standard Load Balancer (one extra frontend public IP).
  `externalTrafficPolicy: Local` so Traefik sees real client IPs;
  `loadBalancerSourceRanges = var.allowed_cidrs`, which AKS turns into NSG
  rules, so blocked traffic never reaches the cluster. A Traefik `TLSStore`
  makes the wildcard certificate the default, so no Ingress needs its own TLS
  block.
* **cert-manager** (Helm) with a `ClusterIssuer` for Let's Encrypt using the
  **DNS-01** solver against Cloudflare (no inbound HTTP needed, works behind
  the allowlist), and one `Certificate` for `launchpad.grot.io` +
  `*.launchpad.grot.io`. Staging issuer first, production after it works.
* **Cloudflare provider** in Terraform: one `A` record
  `*.launchpad.grot.io` → Traefik's public IP, `proxied = false`. Also
  `launchpad.grot.io` itself if wanted.
* **oauth2-proxy** (Helm), Entra OIDC, restricted to the operators group;
  Traefik `forwardAuth` middleware applied to the portal route.
* **ArgoCD**: existing Helm release gains an Ingress, Entra OIDC config and
  RBAC (`g, <operators-group-object-id>, role:admin`), and the built-in
  `admin` login is disabled once SSO works.

**Allowlist with a dynamic IP.** `allowed_cidrs` is a GitHub Actions variable
on `launchpad-platform-infra`. A small workflow `update-allowlist.yml` applies
only the Traefik Service change (`-target`), taking a minute. A script
`scripts/allow-my-ip.sh` detects your current public IP, updates the variable
with `gh variable set`, and dispatches that workflow. If you're locked out
mid-session, running it from the new location restores access.

## 4. Authentication and authorization

| Service | Who | How | Authorization |
|---|---|---|---|
| ArgoCD | you | Entra OIDC (ArgoCD app registration, Terraform-managed) | ArgoCD RBAC: operators group → admin; default role none |
| Portal | you | oauth2-proxy session (Entra) | operators group only |
| API (from portal) | you, via the portal | portal forwards your Entra **user** access token (scope `api://…/launchpad-platform-api/Platform.Operate`) | API checks the `scp` claim and group; logs the user's name on every action |
| API/MCP (agents) | Claude Code on your machine, other clients | Entra client-credentials token (`scripts/get-caller-token.sh`, as today) | API checks `roles`/allowed client ids (as today) |
| Apps | anyone allowed by the allowlist | none at the platform level | the app's own concern |
| Azure resources | each app env | AKS workload identity → the env's own managed identity | RBAC scoped to that env's resources only |
| platform-api → Graph / Key Vault / GitHub | the API pod | **workload identity**: a federated credential on the Terraform-managed `launchpad-orchestrator` app trusting the API's ServiceAccount, so **no client secret at all**; Key Vault via the same identity; GitHub via the classic PAT read from Key Vault | `Application.ReadWrite.OwnedBy` (Graph), Key Vault Secrets User |

This delivers backlog items 10 (API in AKS with workload identity) and part of
12 (per-user identity for humans) as a side effect.

**MCP clients outside your IP** (e.g. cloud-hosted agents) are blocked by
the allowlist. Allowing one means adding its egress range to
`allowed_cidrs`. Claude's hosted MCP connector calls from Anthropic's cloud,
so it won't reach `/mcp` without that (relevant to §8.2).

## 5. Secrets and configuration

### 5.1 Inventory

| Value | Origin | How it gets into Key Vault | Consumer |
|---|---|---|---|
| ArgoCD OIDC client id/secret | Terraform (`azuread_application` + password) | Terraform | ArgoCD (CSI → Secret) |
| oauth2-proxy client id/secret, cookie secret | Terraform (`azuread_*`, `random_password`) | Terraform | oauth2-proxy (CSI) |
| Caller client id/secret | Terraform (done) | Terraform | `get-caller-token.sh` |
| Orchestrator Graph credential | **eliminated** by workload identity (§4); the secret is kept until the API runs in-cluster | — | — |
| ArgoCD gitops repo credential | GitHub (PAT) → **replace** with the gitops-writer app (§6.4, read side) | seed | repo-server |
| `github-token` (classic PAT) | GitHub UI, once | seed | platform-api |
| `module-reader-*` (GitHub App) | GitHub UI, once (done) | seed (done) | platform-api → infra repos |
| `gitops-writer-*` (GitHub App, new) | GitHub UI, once | seed | `<app>-src` CD, env workflows |
| `cloudflare-api-token` | Cloudflare UI, once (Zone:DNS:Edit + Zone:Read on `grot.io`) | seed | Terraform (DNS record), cert-manager (CSI) |
| `anthropic-api-key` | Anthropic Console, once | seed | portal chat backend |
| SQL credentials | **none**: Entra-only auth; apps use their managed identity | — | — |
| Service Bus / Redis keys | **none**: local/key auth disabled; RBAC + Entra | — | — |

So after this design, the only human-created secrets are the four external
ones above (plus the GitHub Apps' keys), each entered once.

### 5.2 Two equivalent seeding paths [decided: both]

Both write the same Key Vault secret names; use either.

* **Workflow path** (`seed-platform-secrets.yml` in `launchpad-platform-infra`):
  you add the values as GitHub **Actions secrets** once (`gh secret set`),
  and the workflow passes them to Terraform as `sensitive` variables, which
  write them into Key Vault. GitHub masks them; Terraform prints
  `(sensitive value)`.
* **Script path** (`scripts/seed-platform-secrets.sh`, extended): prompts
  with hidden input (or a file path for PEM keys), writes with `az keyvault
  secret set`, granting itself Key Vault Secrets Officer temporarily and
  removing it on exit (`trap`), exactly the procedure used by hand on
  2026-10-29.

### 5.3 Standalone bootstrap script [proposed]

`scripts/bootstrap-platform.sh` (bash; documented fish invocation), idempotent,
safe to re-run. It does what `poc-demo-guide.md` §6 currently asks you to do
by hand:

1. Create the Terraform state storage account and containers if missing.
2. Create the `launchpad-cluster-apply` and `launchpad-app-workflows` app
   registrations, service principals, federated credentials, Azure RBAC and
   the Application Administrator directory role, if missing.
3. Set the GitHub Actions variables on `launchpad-platform-infra`.
4. Dispatch *Apply Cluster Infrastructure* and wait.
5. Seed the external secrets (5.2 script path), and print the one remaining
   manual step: `az ad app permission admin-consent …` (deliberate gate).

### 5.4 Keeping secrets out of logs [proposed: enforced in every workflow]

* Every secret reaches a workflow only as a GitHub secret or a Key Vault read;
  any value read at runtime (e.g. `az keyvault secret show`) is passed through
  `echo "::add-mask::$value"` **before** anything else touches it.
* GitHub masks registered secrets but **not derived values** (base64, JSON
  containing the secret, substrings). Derived values get `::add-mask::` too.
* Terraform: every secret-bearing variable and output is `sensitive = true`;
  workflows never run `terraform output` on sensitive outputs; `tf-outputs.json`
  artifacts contain only non-sensitive outputs (true today; a lint check keeps it so).
* No `set -x` in any step that handles secrets; `az … -o none` for writes.
* Kubernetes: secrets reach pods only through the CSI driver (from Key Vault),
  never as Helm values, so they don't appear in Helm release history or
  ArgoCD diffs.
* A CI check greps workflow files for `set -x`, `terraform output` without
  `-json` on an allowlisted output name, and `echo` of variables named
  `*TOKEN*|*SECRET*|*KEY*`.

## 6. Multi-environment model

### 6.1 Names and identity [proposed]

An **instance** is `<app>-<env>`.

| Thing | Name |
|---|---|
| env name | `^[a-z][a-z0-9]{1,7}$` (e.g. `ci`, `qa`, `staging`); `ci` reserved for the automatic one |
| Kubernetes namespace | `<app>-<env>` |
| ArgoCD Application | `<app>-<env>` |
| Azure resource group | `<app>-<env>-rg` |
| Managed identity | `<app>-<env>-identity`, federated to `system:serviceaccount:<app>-<env>:<app>-sa` |
| Terraform state key | `<app>/<env>.tfstate` |
| Env config file | `<app>-infra/environments/<env>.tfvars` |
| GitOps folder | `launchpad-gitops/manifests/<app>/<env>/{values.yaml,instance.yaml}` |
| Hostname | `<app>-<env>.launchpad.grot.io` |

App names keep today's rule; combined with the env cap, `<app>-<env>` stays
within DNS and most Azure limits. Resources with tight global name limits
(Key Vault 24, storage 24, SQL server 63) keep the existing
truncate-plus-random-suffix pattern.

**Repos stay one pair per app.** Environments are parameters, so there are no
extra repos and **no extra GitHub federated credentials per environment**:
both repos' workflows keep logging in with the branch subject. That's why we
**must not** run Azure-login jobs inside GitHub *Environments*: the OIDC
subject would become `…:environment:<env>`, needing one credential per env
per repo and exhausting the 20-credential cap after a few apps.

### 6.2 What is shared vs per environment

| Shared (platform) | Per app | Per app environment |
|---|---|---|
| AKS, ACR, Traefik, cert-manager, DNS/TLS, ArgoCD, oauth2-proxy, platform-api, portal, platform Key Vault, state storage, GitHub Apps, `launchpad-app-workflows` | `<app>-src`, `<app>-infra`, image repository `<app>-src` in ACR, `descriptor.yaml` | namespace, RG, managed identity, SQL database, Service Bus namespace, Redis, storage, Key Vault, Terraform state, gitops folder, hostname, ArgoCD Application |

Isolation inside the cluster: each env namespace gets a `NetworkPolicy`
(default-deny ingress, allow from the Traefik namespace only) and a
`ResourceQuota`/`LimitRange` sized by the env's tfvars.

### 6.3 Lifecycle

```mermaid
sequenceDiagram
  autonumber
  participant U as You / agent
  participant API as platform-api
  participant SRC as <app>-src
  participant INF as <app>-infra
  participant WF as platform-infra reusable workflows
  participant GO as launchpad-gitops
  participant ARGO as ArgoCD

  U->>API: scaffold_service(app, resources)
  API->>SRC: create from template, set vars
  API->>INF: create from template, set vars/secrets
  API->>INF: dispatch create-environment(env=ci)
  API-->>U: job id (returns in seconds)
  INF->>WF: uses create-environment.yml
  WF->>WF: terraform apply (state <app>/ci)
  WF->>WF: SQL: create user for the env identity
  WF->>GO: commit manifests/<app>/ci/ (image = latest build)
  ARGO->>GO: poll
  ARGO->>ARGO: deploy <app>-ci

  Note over SRC,GO: Later: every push to <app>-src main
  SRC->>WF: uses build-and-deploy.yml
  WF->>WF: build image <app>-src:<sha>
  WF->>GO: bump manifests/<app>/ci image tag
  ARGO->>ARGO: roll out to <app>-ci

  U->>API: create_environment(app, qa)
  API->>INF: dispatch create-environment(env=qa, image=from ci)
  U->>API: promote(app, from=ci, to=qa)
  API->>INF: dispatch promote(ci → qa)
  WF->>GO: copy image tag ci → qa
```

* **create-environment** (`app`, `env`, optional sizing overrides, optional
  `image_from` env or explicit tag): writes `environments/<env>.tfvars` to
  `<app>-infra` if absent; `terraform apply` with state key `<app>/<env>`;
  runs the SQL user step (6.5); renders chart values; commits the gitops
  folder. Idempotent: re-running reconciles.
* **build-and-deploy** (on push to `<app>-src` `main`): builds once, then
  deploys to `ci`. If `descriptor.yaml` changed in that push, it first
  reconciles `ci`'s infrastructure (§6.8). This is the continuous deployment
  that doesn't exist today.
* **promote** (`app`, `from`, `to`): moves the image tag, and reconciles the
  target env's infrastructure to the descriptor *at that image's commit*
  (§6.8). Sizing differences between envs stay in tfvars.
* **destroy-environment** (`app`, `env`): removes the gitops folder (ArgoCD
  prunes), `terraform destroy` for that env's state, deletes the env tfvars.
  Refuses `ci` unless `force`, since `ci` is the build target.
* **decommission_service** (exists): becomes "destroy every env, then delete
  credentials and repos".

### 6.4 Reusable workflows [proposed]

**`launchpad-platform-infra`** holds the real logic as reusable workflows
(`on: workflow_call`) in its `.github/workflows/` (GitHub requires reusable
workflows to live there), next to `apply-cluster.yml`. They share the repo's
version tags with the Terraform modules (`v0.2.0`, …), so one tag pins a
matching set of modules and workflows. Generated repos contain only thin
callers:

```yaml
# <app>-infra/.github/workflows/create-environment.yml (generated)
on:
  workflow_dispatch:
    inputs:
      env: { required: true, type: string }
      image_from: { required: false, type: string }
jobs:
  run:
    uses: EclecticCurmudgeon/launchpad-platform-infra/.github/workflows/create-environment.yml@v0.2.0
    with: { app: ${{ vars.APP_NAME }}, env: ${{ inputs.env }}, image_from: ${{ inputs.image_from }} }
    secrets: inherit
```

This fixes the problem we hit four times on 2026-10-29: a workflow change
had to be copied into every existing generated repo. With central reusable
workflows, a fix is a new tag plus a one-line `@ref` bump in each caller,
which a small `bump-platform-ref.yml` workflow can do across all generated
repos. Trade-off of D2: a platform-infra tag now releases modules and
workflows together, so tag deliberately; `apply-cluster.yml` itself is not
reusable and is unaffected.
[verify] A private repo's reusable workflows can be called from other
private repos **owned by the same personal account** once the repo's
Actions setting "Accessible from repositories owned by the user" is enabled.

The chart-values renderer (today TypeScript inside platform-api) moves to a
small Node CLI in `launchpad-platform-infra/tools/render-values/`, so the workflow and the API share
one renderer and the API never renders values itself.

**GitOps writes** from workflows use a second GitHub App,
**`launchpad-gitops-writer`** (Contents: Read & write on `launchpad-gitops`
only), with the same per-run token pattern as `launchpad-module-reader`.
ArgoCD can read the gitops repo with the same app (ArgoCD supports GitHub App
repo credentials), retiring the PAT-based gitops credential.

### 6.5 Hooking resources to the app

Every resource is reached **passwordless** through the env's managed
identity; the app gets endpoints, never secrets:

| Resource | Terraform (per env) | App receives (env vars via chart values) | .NET client |
|---|---|---|---|
| Azure SQL | server (Entra-only auth) + serverless database | `SQL_SERVER` (FQDN), `SQL_DATABASE` | `Microsoft.Data.SqlClient`, `Authentication=Active Directory Default` |
| Service Bus | namespace (local auth disabled) + optional queues; Data Sender/Receiver for the identity | `SERVICEBUS_NAMESPACE` (FQDN) | `Azure.Messaging.ServiceBus` + `DefaultAzureCredential` |
| Managed Redis | Azure Managed Redis + Entra access policy for the identity | `REDIS_HOST` | `StackExchange.Redis` + `Microsoft.Azure.StackExchangeRedis` |
| Storage, Key Vault | existing modules | existing outputs | existing |
| all | — | `AZURE_CLIENT_ID` (workload identity) | `DefaultAzureCredential` |

**The SQL step.** Azure RBAC can't grant database access; a database user
must be created with T-SQL: `CREATE USER [<identity-name>] FROM EXTERNAL
PROVIDER; ALTER ROLE db_datareader/db_datawriter ADD MEMBER …`. The SQL
server's Entra admin is a group containing `launchpad-app-workflows`, so
create-environment can run that statement with `sqlcmd` and an Entra token.
Its runner IP is added as a temporary server firewall rule and removed in an
`always()` step. The app identity gets data access, not admin.

The .NET template gains a sample `/health/dependencies` endpoint that checks
each configured resource, so a new env proves its wiring on first deploy.

### 6.6 Ingress per environment

The shared chart renders one `Ingress` (Traefik class) for host
`<app>-<env>.launchpad.grot.io`. TLS comes from the default wildcard
certificate, DNS from the wildcard record, the allowlist from the load
balancer. So bootstrapping provisions working ingress with **no per-app DNS,
certificate or allowlist work**.

### 6.7 Migrating the existing apps [proposed]

`orders-service`, `my-service` and `catalog-service` use v1 names
(`orders-service-rg`, namespace `orders-service`, `manifests/orders-service/`).
Rather than write a migration, **decommission and re-scaffold** them with
`decommission_service` (verified 2026-10-29). Their data is disposable.

### 6.8 Changing an app's resources ("update an app")

**Requirement.** An app deployed without, say, a database can add one later,
or drop a resource it no longer uses, without a re-scaffold.

**Model [proposed].** `descriptor.yaml` in `<app>-src` is the single source of
truth for the app's resource *types*, and it versions with the code. An image
tag is a commit SHA, so every image implies a descriptor:
`env infrastructure = descriptor @ the env's image SHA + that env's tfvars`.
Consequences:

* **`ci`** picks up a descriptor change on the same push that changes it.
* **Other envs** pick it up when that build is **promoted** to them, and
  never before. The code that needs the new database and the database arrive
  together; code that stopped using Redis reaches an env before that env's
  Redis is deleted.
* Envs can differ in resource types temporarily (qa still on last week's
  build), which is exactly the version skew promotion already implies. Each
  env's `instance.yaml` records the descriptor SHA and resource list actually
  applied, so status and the portal can show it.

**Ordering within one reconcile (expand, then contract):**

1. **Additions first:** `terraform apply` creates the new resources and
   their RBAC; for SQL, the database-user step runs; the new endpoints are
   rendered into chart values.
2. **Deploy** the image (gitops commit, ArgoCD rollout); wait until the
   Application is Healthy.
3. **Removals last:** only after the new image is healthy, `terraform apply`
   destroys the removed resources and their env vars disappear from values.

If step 2 fails, removals don't run, so nothing a still-running old pod
depends on is deleted.

**Removal safety.** Removing a resource destroys its data. So:

* A removal is never implicit. `update_service` (and the portal) require
  `confirmRemove` to list exactly the resource types being removed; a
  promote that would remove resources in its target env requires the same
  confirmation for that env. Without it, the reconcile stops after step 2 and
  reports the pending removal.
* Per-type recovery after removal [verify each]: **SQL**, a deleted database
  can be restored from automatic backups within its retention window (7 days
  by default), and the reconcile logs the restore command; **Storage**, blob
  soft delete (proposed: 7 days) makes deleted blobs recoverable;
  **Key Vault**, for removals (not full env teardown) the vault is
  soft-deleted rather than purged; **Service Bus / Redis**, messages and
  cache contents are lost, which the confirmation message says explicitly.
* `ci` follows the same rule: a descriptor push that removes a resource
  deploys the new code to `ci` and then waits for the confirmation (from the
  portal or `update_service`) before destroying `ci`'s copy.

**Entry points**, one code path:

* **Edit `descriptor.yaml` directly** (a developer commit or PR in
  `<app>-src`): build-and-deploy sees the change and reconciles `ci`.
* **MCP / portal `update_service(app, resources, confirmRemove?)`:** the API
  validates the new list against `list_resources`, commits the
  `descriptor.yaml` change to `<app>-src` `main` (author: you, as the
  signed-in user), and returns the job. From there it's the same as a
  developer commit.
* **Portal app page:** a multi-select of supported resources showing current
  vs proposed, per-env applied state, and a diff of what each env will gain
  or lose before you confirm.

**Terraform side.** Already shaped for this: each resource module is
`count = contains(var.enabled_resources, "<type>") ? 1 : 0`, so a changed list
plans exactly the additions or destructions. The reconcile splits that into
the two applies above: additions with the removed types still in the list,
then the final list after deploy.

**App code side.** The .NET template reads each resource's env vars only if
present and registers clients conditionally, so an app keeps starting when a
resource is added before its code uses it, or after it's removed.

## 7. platform-api v2

* **Runs in AKS** (backlog 10): a Dockerfile, a build workflow pushing to
  ACR, and deployment by ArgoCD from `launchpad-gitops/platform/` (a separate
  Application, not the app ApplicationSet). Workload identity for Key Vault
  and Graph (§4). The laptop remains a dev option.
* **REST API** under `/api/*` for the portal, and MCP at `/mcp` for agents,
  both thin layers over the same operations.
* **Async jobs** (backlog 8): long operations return a job id within seconds.
  A job is the set of GitHub workflow runs it dispatched; status and logs links
  come from the GitHub API, so the API stays stateless (no database). New MCP
  tool `get_job`. The 8–27-minute synchronous `scaffold_service` call goes
  away, and with it the client-timeout problem.
* **Tools:** `scaffold_service` (now creates repos + dispatches
  `create-environment ci`), `create_environment`, `promote`,
  `destroy_environment`, `get_service_status` (now per env, with live ArgoCD
  sync/health read in-cluster), `get_job`, `decommission_service`,
  `list_resources` (the resource types and their options, for UI dropdowns),
  `update_service` (change an app's resource types, §6.8).

## 8. Portal (forms + chat)

### 8.1 Forms

A small web app (`launchpad-portal`, served from AKS). On load it reads the
API's tool list and JSON schemas and **generates a form per operation**:
enums become dropdowns or multi-selects (resource types, env names, apps),
booleans toggles, required fields enforced. That's the Inspector experience
you liked, limited to platform operations and safe to host. A jobs page shows
running and finished jobs with links to GitHub runs and ArgoCD. An apps page
lists each app's environments, image tags, health, hostnames and applied
resources, with promote/destroy buttons and the resource editor from §6.8. Destructive actions need a typed confirmation, as
`decommission_service` does.

### 8.2 Chat panel

The portal backend calls the Claude API (Messages API; model
`claude-sonnet-5` by default, configurable) with the platform operations as
**tool definitions**, and executes tool calls itself against the API, using
your forwarded user token. It deliberately does **not** use Anthropic's hosted
MCP connector, because that calls `/mcp` from Anthropic's cloud, which the
allowlist blocks. **Chat drafts, you confirm:** when Claude decides to call
a tool, the panel shows the prefilled form, with dropdowns, instead of
executing immediately. You can adjust choices and click Run. This gives the
structured picking of the forms UI inside the conversation, without relying
on client support for MCP elicitation. The API key comes from Key Vault via
CSI.

## 9. Capacity and cost

**Cluster [decided, D5]:** stay on 2 × `Standard_B2s` (2 vCPU, 4 GB each) to
save cost; resize only on scheduling failures. After Phase 1: ~42% memory
used. Rough overhead still to come: oauth2-proxy ~0.1 GB, API + portal
~0.5 GB, plus each app env. Keep requests small in the chart defaults.

**Rough monthly cost per app environment** (eastus, list prices, idle-ish
dev workload) [verify each against the pricing page before building]:

| Resource | Default for non-`prod` envs | ~$/month |
|---|---|---|
| Azure SQL serverless | free offer (first 10 DBs per subscription), auto-pause | 0, then ~$5+ |
| Service Bus | **Basic** by default (queues only); `Standard` via tfvars when topics are needed | ~$0.05 per million operations / ~$10 |
| Azure Managed Redis | B0, **no high availability** | ~$6.50 |
| Storage, Key Vault | as today | < $1 |

Platform: AKS nodes (the bulk), one extra public IP (~$3.65), ACR Standard
(~$20), Log Analytics if added later.

## 10. Phased build plan [proposed]

Each phase ends in something you can see working, and is committed and
pushed before the next starts.

| Phase | Builds | Done when |
|---|---|---|
| **1. Edge** ✅ 2026-10-30 | Cloudflare token seeded; cluster: Traefik (allowlist), cert-manager, wildcard DNS + cert; ArgoCD Ingress + Entra SSO; `allow-my-ip.sh` + `update-allowlist.yml` (node resize moved to Phase 2: 42% memory used) | `https://argocd.launchpad.grot.io` loads with a valid cert, signs you in through Entra, and is unreachable from another IP |
| **2. Platform in AKS** ✅ 2026-10-30 | Done: AKS Entra-only auth with local accounts disabled, Terraform providers via kubelogin (D1); platform-api in AKS with workload identity (`docs/platform-api-hosting.md`); bootstrap script + seed workflow; log-hygiene lint. Originally planned: platform-api image + gitops `platform/` app; workload identity (no orchestrator secret); `api.launchpad.grot.io`; bootstrap + seed workflow/script; log-hygiene checks | `get_service_status` over MCP against `api.launchpad.grot.io` from Claude Code |
| **3. Multi-env core** ✅ 2026-10-30 (v0.3.0) | reusable workflows in `launchpad-platform-infra` + its Actions access setting; gitops-writer app; `manifests/<app>/<env>/` + ApplicationSet change; chart Ingress + NetworkPolicy; create/promote/destroy-environment + CD to `ci`; async jobs + new tools; re-scaffold the three apps | scaffold creates `ci` reachable at `https://<app>-ci.launchpad.grot.io`; a push redeploys it; `create_environment qa` + `promote` work |
| **4. Resource modules** (built 2026-10-30, rollout pending: `11-phase4-plan.md`) | azurerm 3.x → 4.x upgrade (cluster + modules + template) [verify that Managed Redis needs 4.x]; `sql`, `servicebus`, `redis` modules; SQL user step; .NET template wiring (conditional clients) + `/health/dependencies` | a new app with sql+servicebus+redis shows all three healthy |
| **4b. Update an app** | descriptor-driven reconcile (expand → deploy → contract); `update_service` tool; `confirmRemove`; applied state in `instance.yaml`; storage soft delete; per-type removal recovery notes | add SQL to an app that had none: `ci` gets it on push, `qa` only on promote; then remove it with confirmation and see the restore hint |
| **5. Portal (forms)** | `launchpad-portal`; oauth2-proxy; forms from schemas, jobs and apps pages. **Backlog (owner, 2026-10-31):** (a) `deploy` operation (MCP + portal): build and deploy a chosen `<app>-src` commit or branch (default: latest `main`) to `ci` without a push, skipping the build if that image already exists; (b) `promote` to an environment that doesn't exist yet creates it (create-environment with `image_from`) instead of failing | scaffold, create env and promote from the browser; deploy a commit to ci; promote ci → a new env in one step |
| **6. Chat panel** | Claude key seeded; chat backend with draft-and-confirm | "create a qa environment for orders-service" produces a prefilled form that runs |

## 11. Decisions D1–D7 (all decided 2026-10-29)

* **D1. AKS API server: Entra-only auth, local accounts disabled.** The API
  server stays publicly reachable (GitHub runner IPs can't be allowlisted),
  but every caller needs an Entra credential: CI via its OIDC identity and
  kubelogin, you via `az login`. Today the admin client certificate works
  from anywhere, so this is strictly tighter. Implementation notes: AKS
  `azure_active_directory_role_based_access_control` with Azure RBAC,
  `local_account_disabled = true`; the Terraform `kubernetes`/`helm`
  providers switch from `kube_config` client certificates to an `exec`
  block running `kubelogin`; `launchpad-cluster-apply` gets
  "Azure Kubernetes Service RBAC Cluster Admin" on the cluster, and you get
  the same (or Admin) for `kubectl`. The `apply-cluster.yml` migration step
  that uses `az aks get-credentials` switches to `kubelogin convert-kubeconfig -l azurecli`.
* **D2. Reusable workflows live in `launchpad-platform-infra`**, sharing its
  version tags with the modules (§6.4).
* **D3. Existing apps are decommissioned and re-scaffolded** with
  `decommission_service` (§6.7).
* **D4. Service Bus: Basic per env by default**; Standard via tfvars when an
  app needs topics.
* **D5. No node pool resize** (cost). Stay on 2 × `Standard_B2s` and resize
  only when pods fail to schedule (`kubectl get pods -A | grep Pending`,
  `FailedScheduling` events). Revised 2026-10-30.
* **D6. Resource changes roll out with the code:** `ci` on push, other envs
  on promote (§6.8).
* **D7. Removals are confirmed per resource, per env** (§6.8).

## 12. Operations and troubleshooting

| Symptom | Likely cause | Check |
|---|---|---|
| Every `*.launchpad.grot.io` times out | your IP changed (allowlist) | run `scripts/allow-my-ip.sh`; `kubectl get svc -n traefik -o yaml` → `loadBalancerSourceRanges` |
| Allowlist blocks you though your IP is listed | `externalTrafficPolicy` not `Local` (source IP rewritten) | Traefik Service spec |
| Browser certificate warning | cert-manager challenge failing (Cloudflare token scope/expiry) or still on the staging issuer | `kubectl describe certificate -A`; `kubectl logs -n cert-manager deploy/cert-manager` |
| Name doesn't resolve | wildcard record missing, or proxied (orange) by mistake | `dig +short x.launchpad.grot.io` should return Traefik's IP |
| Portal login loops | oauth2-proxy redirect URI or cookie domain mismatch | oauth2-proxy logs; app registration redirect URIs |
| ArgoCD SSO "permission denied" | user not in the operators group, or the group claim is missing from the token | ArgoCD `policy.csv`; token `groups` claim |
| Env created but app can't reach SQL | SQL user step skipped/failed, or wrong identity name | create-environment run log; `SELECT name FROM sys.database_principals` |
| `ci` not updating after a push | CD step failed (gitops-writer token) or ArgoCD hasn't polled | `<app>-src` run log; gitops commit history; ArgoCD app events |
| Workflow can't call a reusable workflow | Actions access setting on `launchpad-platform-infra` ("Accessible from repositories owned by the user"), or the caller's `@ref` tag doesn't exist | repo Settings → Actions → General → Access |
| Secret visible in a log | missing `::add-mask::` on a derived value | rotate the secret first, then fix the step |
| Resource removed from descriptor but still exists in an env | removal awaiting `confirmRemove`, or the env hasn't been promoted to that build yet | `get_service_status` → env's applied descriptor SHA vs proposed |
| New resource added but app can't see it | env vars only render after the addition apply; or the env is on an older build | env's `values.yaml`; `instance.yaml` resource list |

Runbook additions in Phase 1–3: rotate each external secret (one command per
secret, via either seeding path); restore access after an IP change; tear
down an env; full platform teardown order.
