# How Launchpad works (end to end)

> **In one sentence:** Launchpad is an internal developer platform on Azure,
> GitHub and Azure DevOps where a person (in a web portal) or an AI agent (over MCP)
> asks for an app, and the platform creates its repos, its Azure resources
> per environment, and its deployment, then keeps it running, promoted and
> updated, with every step automated, versioned and audited.

Current as of platform **v0.14.0** (2026-11-23). Each process has its own
page in [`processes/`](./processes/README.md); this page is the map.

## Executive summary (the elevator pitch)

Getting a new service to production used to take weeks of handoffs between
developers, infrastructure and access admins. With Launchpad you ask once
("create orders-service with a database") and in about ten minutes there
is a source repo with a working .NET app, an infrastructure repo, an Azure
environment with only the resources it asked for, a deployment at
`https://orders-service-ci.launchpad.grot.io`, and continuous deployment on
every push. Its code always lives on GitHub; its pipelines run in **Azure
DevOps** (the default) or **GitHub Actions**, chosen per app. More
environments (qa, staging) get the **same build** by
promotion. Resources can be added or removed later, safely. Nobody handles
a password: apps reach their database, queues and cache with their own
Azure identity, pipelines sign in with short-lived tokens, and people sign
in with Entra. It's operated from a portal (forms, live status, app logs,
costs, a live view of every operation, and a chat that drafts operations
for you to run) or by agents through the same MCP tools.

## The big picture

```mermaid
flowchart TB
  subgraph People and agents
    U[You: browser]
    AG[AI agent: MCP client]
  end
  subgraph AKS cluster
    T[Traefik ingress<br/>static IP + IP allowlist + TLS]
    O[oauth2-proxy<br/>Entra sign-in]
    API[platform-api<br/>MCP tools + portal + chat]
    CD[ArgoCD]
    APPS[App environments<br/>namespace per app-env]
  end
  subgraph GitHub
    SRC[app-src repo<br/>code + descriptor.yaml]
    INF[app-infra repo<br/>Terraform + pipeline callers]
    GO[launchpad-gitops<br/>what runs where]
    PI[launchpad-platform-infra<br/>pipeline templates, modules, chart]
  end
  subgraph Pipelines[Pipelines: one system per app]
    ADO[Azure DevOps<br/>default]
    GHA[GitHub Actions]
  end
  subgraph Azure
    ACR[Container registry]
    ENV[Per app-env resource group<br/>identity, storage, Key Vault, SQL, Service Bus, Redis]
    KV[Platform Key Vault]
  end
  CL[Claude API]
  U --> T --> O --> API
  AG --> T --> API
  API -- creates repos --> SRC & INF
  API -- starts pipelines --> Pipelines
  API -- chat turns --> CL
  SRC & INF -- push / callers --> Pipelines
  Pipelines -- templates from --> PI
  Pipelines -- build --> ACR
  Pipelines -- Terraform --> ENV
  Pipelines -- deployment values --> GO
  GO --> CD --> APPS
  APPS -- passwordless, own identity --> ENV
  API -- secrets at startup --> KV
```

**The key idea:** nobody deploys by hand. Git is the record of what should
exist: the app's code and resource list in `<app>-src`, its infrastructure
code in `<app>-infra`, and what runs where in `launchpad-gitops`. Pipelines
make Azure match the infra code; ArgoCD makes the cluster match gitops.

**Pipelines, per app.** Each app's pipelines (build, create / promote /
destroy environment, apply settings) run in one system: Azure DevOps or
GitHub Actions. Both run the same shared steps from `launchpad-platform-infra`
(Azure DevOps templates in `pipelines/`, GitHub reusable workflows `wf-*.yml`)
pinned to the same release. You pick when creating the app (`pipelines`);
otherwise the platform default applies (Azure DevOps).
platform-api works out each existing app's system by itself, so every tool
works the same for both. [Choose pipelines](./processes/app-pipelines-default.md),
[Azure DevOps pipelines for an app](./processes/provision-pipelines.md)

## The parts

### Repositories

| Repo | Owned by | What's in it |
|---|---|---|
| `launchpad-platform-infra` | platform | The shared cluster (Terraform in `cluster/`), shared Terraform **modules** (`app-environment`, the recipe for one app environment, and the resource types storage, keyvault, sql, servicebus, redis), the shared **Helm chart**, the shared pipeline steps every app runs (Azure DevOps templates in `pipelines/`, GitHub reusable workflows `wf-*.yml`), Azure DevOps setup (`azure-devops/`), scripts, and all docs |
| `launchpad-platform-api` | platform | The platform's one application: MCP tools, the portal (React), the chat |
| `launchpad-gitops` | platform (written by bots) | `applications/<app>/<env>/` (`application.yaml`, `values.yaml`, `instance.yaml`) for every app environment, plus the platform-api's own deployment |
| `launchpad-dotnet-app-template` | platform | Template for every `<app>-src` |
| `launchpad-app-infra-template` | platform | Template for every `<app>-infra` |
| `<app>-src` (split layout) | the app | Code, `descriptor.yaml` (resource types, port, named secrets), and its build caller (`pipelines/build.yaml` or a GitHub workflow) |
| `<app>-infra` (split layout) | the app (template-owned files) | The app's infrastructure folder: a thin `main.tf` calling `modules/app-environment`, `custom.tf` (app-owned extras), `environments/` (overrides and Kubernetes settings), and the create / promote / destroy environment and apply-settings callers. Separate from the code so infra has its own history and access |
| `<app>` (single layout) | the app | Both in one repo: the code at the root, the infrastructure folder in `infrastructure/`, every caller in `pipelines/`. Chosen per app at scaffold ([repo layout](./processes/app-repo-layout.md)) |

### What runs in the cluster

| Component | Job |
|---|---|
| **Traefik** | The single entrance: one static IP, `*.launchpad.grot.io` (Cloudflare DNS), a wildcard TLS certificate (cert-manager, Let's Encrypt), and the **IP allowlist**: only listed IPs reach anything |
| **ArgoCD** | Watches `launchpad-gitops` and deploys: one ArgoCD Application per app environment, each a file in `applications/<app>/<env>/application.yaml` that a root Application syncs (App-of-Apps), all using the shared chart |
| **oauth2-proxy** | Signs people in to the portal with Entra (only assigned users) |
| **platform-api** | One Node.js app with several faces: `/mcp` (the tools, for agents and the portal), `/portal` (the web UI), `/portal/api` (chat). It does the orchestration: create repos, start workflows, track jobs, read live status |
| **App environments** | Namespace `<app>-<env>` with the app's pods, service account (federated to its Azure identity), Ingress at `https://<app>-<env>.launchpad.grot.io` |

### Azure

| Resource group | Contains |
|---|---|
| `launchpad-rg` | AKS, the container registry (ACR: app images and the chart), the platform Key Vault (GitHub App keys, tokens, Anthropic key), the chat conversation storage |
| `<app>-<env>-rg` (one per app environment) | That environment's managed identity and its resources (storage, Key Vault, SQL, Service Bus, Redis as declared), in the app's chosen region |
| Terraform state | One storage account; `cluster.tfstate`, `<app>/<env>.tfstate` per app environment, `azure-devops/apps/<app>.tfstate` per Azure DevOps app |

### How the Terraform fits together

* **Shared, one copy** (`launchpad-platform-infra`, tagged): the cluster
  (`cluster/`), `modules/app-environment` (one app environment: resource
  group, identity, the resource types the app declares) and the resource
  modules. No per-app folders.
* **Per app**: its infrastructure folder (`<app>-infra`, or `infrastructure/`
  of `<app>`): a `main.tf` that calls `app-environment` at a release tag,
  `custom.tf` for the app's own extras, `environments/<env>.tfvars` overrides.
* **Per environment**: no folder; the pipeline applies the app's folder once
  per environment with its own state `<app>/<env>.tfstate`, so ci, qa and
  staging get completely separate Azure resources.

### Azure DevOps

Organization `grot-launchpad`, project `grot-launchpad` (free tier: one
pipeline job at a time). Per Azure DevOps app: five pipelines
`<app>-build`, `<app>-create-environment`, `<app>-promote`,
`<app>-destroy-environment`, `<app>-apply-settings`, and one environment
`<app>-<env>` (with a lock) per app environment. All of it is Terraform
(`azure-devops/`), applied by the `provision-pipelines` workflow, which
platform-api runs when it creates an app or a new environment, and on
decommission. The pipelines read the GitHub repos through the Azure
Pipelines GitHub App and reach Azure through the workload-identity service
connection `launchpad-azure` (no secrets).

## The main flows

### 1. Create an app (scaffold, about 10 min)

```mermaid
sequenceDiagram
  participant Y as You / agent
  participant A as platform-api
  participant G as GitHub
  participant Z as Azure
  participant D as ArgoCD
  participant P as Pipelines (Azure DevOps or GitHub Actions)
  Y->>A: scaffold_service(app, resources, pipelines?)
  A->>G: create app-src and app-infra from the templates, fill in their pipeline callers
  A->>P: Azure DevOps: define the app's pipelines and ci environment (provision-pipelines)
  A->>G: commit descriptor.yaml
  G->>P: that push runs the first build
  P->>Z: image app-src:commit into ACR
  A->>P: run create-environment ci (after the build)
  P->>Z: Terraform: resource group, identity, resources (+ SQL user)
  P->>G: commit deployment values to launchpad-gitops
  D->>D: sees the new folder, deploys app-ci
  A-->>Y: job done: https://app-ci.launchpad.grot.io
```

Options: `repoLayout` (`split` | `single`), `pipelines` (`azure-devops` | `github`), `location` (region),
`secrets` (named secrets the app reads as files). A scaffold that stopped
partway resumes when run again. [Scaffold a service](./processes/scaffold-service.md)

### 2. Ship code: push to main → ci (3-5 min)

Every push to `<app>-src` main builds **one** image (tagged with the commit)
and updates ci's deployment record in gitops; ArgoCD rolls it out. If the
push changed `descriptor.yaml`'s resource types, the build first hands ci to
`create-environment` so new resources exist before the code that needs them.
[Continuous deployment](./processes/continuous-deployment.md)

### 3. Promote: the same build to another environment

`promote ci → qa` copies ci's exact image (no rebuild) to qa. If qa doesn't
exist it's created; if that build needs different resources, qa's resources
change first. [Promote](./processes/promote.md),
[create an environment](./processes/create-environment.md)

### 4. Deploy a specific version to ci

Any commit of `main` (e.g. last week's, to roll back); built only if its
image isn't in the registry yet. [Deploy](./processes/deploy.md)

### 5. Change an app's resources

Change the list (portal, `update_service`, or edit `descriptor.yaml`).
**Additions** are created before the code deploys. **Removals** are never
automatic: each environment shows *pending removal* until you confirm, and
only while it's healthy on code that no longer uses the resource.
[Update an app](./processes/update-an-app.md), [resource types](./resources.md)

### 6. Remove things

`destroy_environment` deletes one environment: its deployment, namespace and
whole resource group (typed confirmation). `decommission_service` removes an
app completely (dry run first). [Destroy](./processes/destroy-environment.md),
[decommission](./processes/decommission-service.md)

### 7. Secrets and environment settings

An app lists the secrets it needs in `descriptor.yaml`; each environment's
Key Vault gets a placeholder and the app reads it as a file
`/mnt/secrets/<name>`. You set a value with `set_secret` or the portal; it's
never shown again. Per-environment settings (replicas, autoscaling, CPU and
memory, environment variables) are a file in `<app>-infra`; changing it
re-applies only that environment.
[Environment settings](./processes/environment-settings.md)

### 8. Watch any of it live

Every long operation returns a **job**. The portal's Jobs page (or the
`get_job_activity` tool) shows live which pipeline job and step is running
(Azure DevOps or GitHub), each job's log as soon as that job finishes, and
for environments the ArgoCD sync and the pods coming up with their events.
Each environment also shows its app's own recent output and restarts
(`get_app_logs`), and the Apps page shows what each environment and the
platform cost yesterday and this month (`get_costs`).
[Jobs](./processes/jobs.md), [app logs](./processes/app-logs.md),
[costs](./processes/costs.md)

### 9. Chat

In the portal's Chat tab you ask in plain language; Claude (Sonnet) drafts
the operation as the usual form; **you** run or skip it; the result goes
back to the chat. It can't act on its own. [Chat](./processes/chat.md)

### 10. Change the platform itself

The shared cluster is Terraform in `launchpad-platform-infra/cluster/`:
**Plan Cluster** shows the change, **Apply Cluster** applies only that
reviewed plan. Changes that affect apps (pipeline steps, modules) are released
as a **tag** (`v0.14.0`): templates point at it, and existing apps move to it
with `scripts/bump-platform-ref.sh`, so a platform change reaches an app
only when you choose. [Cluster apply](./processes/cluster-apply.md),
[release](./processes/release-platform.md)

## Security model (who can do what)

| Layer | How it's protected |
|---|---|
| Network | Everything (portal, API, ArgoCD, apps) sits behind one IP allowlist at the Azure load balancer. [Allowlist](./processes/ingress-allowlist.md) |
| People | Entra sign-in for the portal and ArgoCD; members of the `launchpad-platform-admins` group get access. The API checks your own token and logs your name on every action. AKS: Entra only, no local accounts. [Platform admins](./processes/platform-admins.md) |
| Agents | Their own Entra app (`launchpad-agent-caller`) with a token per session, checked by the API |
| Pipelines | No stored cloud credentials. GitHub Actions: each run's OIDC token is exchanged for Azure access (federated credentials). Azure DevOps: a workload-identity service connection, the same idea. Cross-repo access through narrow GitHub Apps, 1-hour tokens per run |
| Apps | No passwords or connection-string secrets for Azure resources: each environment has its own managed identity, granted only on its own resources |
| Secrets that must exist (GitHub App keys, PAT, Anthropic key, Cloudflare token) | In the platform Key Vault or GitHub secrets, entered at hidden prompts, masked in logs, never in docs or commits. [Secret seeding](./processes/secret-seeding.md) |
| Code and dependencies | Every repo runs gitleaks over its full history, Dependabot, and (Terraform) tflint and checkov; each built image is scanned with Trivy, and a fixable critical finding stops it deploying. [Security checks](./processes/security-checks.md) |
| Destructive actions | Typed confirmations, dry runs, removal only on confirmation, cluster apply only of a reviewed plan |

### Identities at a glance

| Identity | Kind | Used by, for |
|---|---|---|
| `launchpad-cluster-apply` | Entra app (OIDC from GitHub; member of the Azure DevOps organization) | Plan / Apply Cluster: the shared platform; `provision-pipelines` (creates each app's Azure DevOps pipelines) |
| `launchpad-app-workflows` | Entra app (OIDC from GitHub; behind the Azure DevOps service connection `launchpad-azure`) | Every app's pipelines: builds, Terraform for app environments |
| `launchpad-orchestrator` | Entra app (workload identity) | platform-api in the cluster: Key Vault, federated credentials, chat storage, starting Azure DevOps pipelines |
| `launchpad-platform-api` | Entra app (resource) | What callers get tokens for |
| `launchpad-agent-caller` | Entra app (client) | Agents calling the API |
| `launchpad-portal`, `launchpad-argocd` | Entra apps | Portal and ArgoCD sign-in |
| `<app>-<env>-identity` | Managed identity | The app's pods reaching their own resources |
| `launchpad-module-reader`, `launchpad-gitops-writer`, `launchpad-env-dispatcher` | GitHub Apps | Read shared modules; write gitops; start an app's infra workflow from its build (GitHub-pipelines apps) |
| Azure Pipelines | GitHub App | Azure DevOps reading the app and platform repos |
| `github-token` | Classic PAT | platform-api creating and deleting repos (personal account; decision in handoff backlog 11) |

## Glossary

| Term | Meaning |
|---|---|
| App / environment | An app (`orders-service`) has environments (`ci`, `qa`, `staging`), each with its own namespace, Azure resource group and URL |
| Descriptor | `descriptor.yaml` in `<app>-src`: the app's resource types and port; it travels with the code |
| GitOps | Git (`launchpad-gitops`) says what should run; ArgoCD makes the cluster match |
| Promote | Give another environment the exact image an environment runs (build once) |
| Job | A long operation started by the API (minutes); followed with `get_job` / the Jobs page |
| Pipelines (of an app) | Its build and environment operations; they run in Azure DevOps or GitHub Actions, one system per app, chosen at scaffold |
| MCP | Model Context Protocol: how AI agents call the platform's tools |
| Platform release | A tag of `launchpad-platform-infra` that pins workflows and modules together; apps move to it deliberately |
| Workload identity | A pod proving who it is to Azure with a Kubernetes token, no password |

## Where to go next

* Run the demo: [`poc-demo-guide.md`](./poc-demo-guide.md)
* Every process, one page each: [`processes/`](./processes/README.md)
* One-time manual setup: [`prerequisites.md`](./prerequisites.md)
* Why things are the way they are: [`architecture/09-platform-v2-design.md`](archive/v2-build/09-platform-v2-design.md)
  (design), `architecture/10`-`16` (phase plans and live results) and
  [`evolution/`](archive/evolution/README.md) (the Azure DevOps move and what's next)
* Lessons learned (the gotcha ledger): [`architecture/08-claude-code-handoff.md`](./architecture/08-claude-code-handoff.md) §11
