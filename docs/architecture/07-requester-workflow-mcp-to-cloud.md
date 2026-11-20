# The requester's workflow: MCP → API → tool calls → running service

> **Superseded: this describes the v1 design (Sept-Oct 2026: laptop-hosted API, one long synchronous scaffold, ci only).** The current end-to-end explanation (platform v2, v0.7.0) is
> [`how-launchpad-works.md`](../how-launchpad-works.md); one page per process in
> [`processes/`](../processes/README.md). Kept for history.

**Audience:** anyone who needs to understand — or debug, or extend — what
happens between *"someone asks for a new service"* and *"a service is
running in the cluster"*. This is the focused, end-to-end walkthrough of
that one path. It is deliberately long and literal. For the one-minute
version read [`00-executive-summary.md`](./00-executive-summary.md); for the
non-technical picture read [`00-system-overview.md`](./00-system-overview.md).

Everything in this document was derived by reading the actual source in
`launchpad-platform-api` (`src/orchestrator.ts`, `src/mcp/**`,
`src/http/app.ts`, `src/auth/entraAuth.ts`, `src/github/templates.ts`,
`src/azure/federatedCredentials.ts`, `src/gitops/**`) and the two template
repos' workflows. File names and constants below are real; where something
is inferred rather than read from code it is marked **(inferred)**.

> **Status honesty box.** The whole `scaffold_service` pipeline has run
> successfully end to end for `orders-service` and `catalog-service`
> (through the MCP Inspector). What has **not** been confirmed is the last
> mile *after* the tool returns: ArgoCD syncing those two apps into healthy
> pods. Writing this document also surfaced a **confirmed image-name
> mismatch** (`<app>-src` pushed vs `<app>` pulled) — see section 6.2.
> **Update 2026-10-28:** sync, the image name and a missing Key Vault
> secret are all fixed and verified; the existing apps run healthy. See
> `08-claude-code-handoff.md` §9. See [section 12](#12-what-is-not-working-yet-open-issue) and
> [`06-build-status-and-handoff.md`](./06-build-status-and-handoff.md).

---

## Contents

1. [The cast](#1-the-cast)
2. [The requester's journey, in one picture](#2-the-requesters-journey-in-one-picture)
3. [Layer 1 — MCP transport and session lifecycle](#3-layer-1--mcp-transport-and-session-lifecycle)
4. [Layer 2 — Authentication and authorization](#4-layer-2--authentication-and-authorization)
5. [Layer 3 — The two tools and their contracts](#5-layer-3--the-two-tools-and-their-contracts)
6. [Layer 4 — `scaffold_service`, step by step](#6-layer-4--scaffold_service-step-by-step)
7. [Data lineage: where every value comes from](#7-data-lineage-where-every-value-comes-from)
8. [Waiting, polling and timeouts](#8-waiting-polling-and-timeouts)
9. [After the tool returns: the asynchronous tail](#9-after-the-tool-returns-the-asynchronous-tail)
10. [`get_service_status`](#10-get_service_status)
11. [Failure modes, recovery and cleanup](#11-failure-modes-recovery-and-cleanup)
12. [What is not working yet (open issue)](#12-what-is-not-working-yet-open-issue)
13. [Known design limits and where they bite](#13-known-design-limits-and-where-they-bite)
14. [Worked example: `orders-service`](#14-worked-example-orders-service)

---

## 1. The cast

| Actor | What it is | Role in this flow |
|---|---|---|
| **Requester** | A human (developer, team lead) | Says, in plain language, "I need a service called X that needs storage and a key vault." Never touches Azure, GitHub or Kubernetes. |
| **MCP client / agent** | Claude, or any MCP-capable agent; today the **MCP Inspector** | Translates the request into a `tools/call` with structured arguments. Holds the Entra token. |
| **Microsoft Entra ID** | Identity provider for the tenant | (a) Issues the caller's bearer token. (b) Hosts the app registrations the pipeline uses. (c) Is the target of Graph calls that create federated credentials. |
| **`launchpad-platform-api`** | Node/TypeScript, Express + MCP SDK. The orchestrator. | Validates the token, runs `scaffold_service` / `get_service_status`. Runs on the operator's machine today (`npm run dev`); not yet containerized. |
| **GitHub** | Repos, Actions, REST API | Hosts template repos, generated repos, the GitOps repo; runs the build and Terraform workflows. |
| **GitHub Actions runners** | Ephemeral Ubuntu VMs | Run `build-push.yml` (in `<app>-src`) and `plan-apply.yml` (in `<app>-infra`). Log in to Azure by OIDC. |
| **Azure Container Registry (ACR)** | `launchpadacr…` | Stores the app image (`az acr build`) and the shared Helm chart (OCI). |
| **Azure Resource Manager** | Azure control plane | Terraform in `<app>-infra` creates the app's resource group, managed identity, storage, key vault. |
| **`launchpad-gitops`** | Git repo | The only place "what is deployed" is declared. `manifests/<app>/{values,instance}.yaml`. |
| **ArgoCD** | In the AKS cluster | Watches `launchpad-gitops`; the ApplicationSet turns each `manifests/<app>/` folder into an Application that renders the shared chart with that folder's `values.yaml`. |
| **AKS** | Kubernetes | Runs the app. Workload Identity + Secrets Store CSI mount Key Vault secrets. |

Five repos are involved. The two **template** repos are copied per service;
the **gitops** repo is appended to; **platform-api** is the code that does
the copying/appending; **platform-infra** is the foundation underneath
everything. See [`04-repository-map.md`](./04-repository-map.md).

---

## 2. The requester's journey, in one picture

```mermaid
flowchart TD
    R["Requester says:<br/>I need orders-service with storage and keyvault"]
    A["MCP client / agent<br/>turns that into a tools/call"]
    AUTH["Entra ID<br/>issues bearer token"]
    API["launchpad-platform-api<br/>POST /mcp"]
    S1["Step A<br/>Create orders-service-src<br/>build container image"]
    S2["Step B<br/>Create orders-service-infra<br/>run Terraform apply"]
    S3["Step C<br/>Render values.yaml + instance.yaml<br/>commit to launchpad-gitops"]
    RET["Tool returns a JSON summary<br/>to the agent"]
    SAY["Agent tells requester:<br/>repos, namespace, commit link"]
    ARGO["ArgoCD notices the new folder<br/>deploys the chart"]
    LIVE["Pods running in AKS namespace orders-service"]

    R --> A
    A -- "client credentials" --> AUTH
    AUTH -- "JWT" --> A
    A -- "Bearer JWT" --> API
    API --> S1 --> S2 --> S3 --> RET --> SAY
    S3 -. "git commit is the deploy trigger" .-> ARGO --> LIVE
```

Two things this picture makes visible:

* **The requester only ever sees three artifacts:** the source repo, the
  infra repo, and the GitOps commit. Everything else (identities, state,
  federated credentials, Helm rendering) is the platform's problem.
* **The tool returns *before* the app is running.** The dotted arrow is
  asynchronous. A successful `scaffold_service` means "everything is
  declared and committed", **not** "pods are healthy". See
  [section 9](#9-after-the-tool-returns-the-asynchronous-tail).

Expected wall-clock time (observed in the real runs, rounded): repo creation
and credential steps are seconds; the image build is a few minutes; the
Terraform apply is a few minutes; the whole call is roughly **8–20 minutes**.
Hard ceilings in code: 10 min waiting on the build, 15 min waiting on the
Terraform apply (section 8).

---

## 3. Layer 1 — MCP transport and session lifecycle

**Transport:** MCP *Streamable HTTP*, implemented with
`StreamableHTTPServerTransport` from `@modelcontextprotocol/sdk`. One HTTP
endpoint, `/mcp`:

| Verb | Path | Auth | Purpose |
|---|---|---|---|
| `GET` | `/healthz` | **none** | Liveness. Returns `{"status":"ok"}`. Used by humans and (later) probes. |
| `POST` | `/mcp` | Entra bearer | JSON-RPC requests from client to server (initialize, tools/list, tools/call). |
| `GET` | `/mcp` | Entra bearer | Server→client SSE stream for an existing session. |

(`src/http/app.ts`. There is no `DELETE /mcp` handling beyond what the SDK
transport provides **(inferred — not read in the app wiring)**.)

**Session model.** The server keeps an in-memory `Map` from
`mcp-session-id` to a transport. On the first `initialize` request the
server creates a **new `McpServer`** (via `createLaunchpadMcpServer`) and a
new transport, generates a session id, and returns it in the
`mcp-session-id` response header. Every later request must send that header.
Consequences:

* Sessions are **per process and in memory** — restart `npm run dev` and
  every client must re-`initialize`.
* There is no shared state between sessions; two clients get two server
  objects.
* `McpServer` is created with `name: "launchpad-platform-api"`,
  `version: "0.1.0"`.

```mermaid
sequenceDiagram
    autonumber
    participant C as MCP client
    participant E as Express app
    participant M as entraAuth middleware
    participant T as StreamableHTTPServerTransport
    participant S as McpServer (per session)

    C->>E: POST /mcp  initialize  (Authorization Bearer)
    E->>M: run middleware
    M-->>E: ok (req.launchpadAuth set)
    E->>S: create new McpServer, register 2 tools
    E->>T: create transport, new session id
    T-->>C: 200 result + header mcp-session-id
    C->>E: POST /mcp  notifications/initialized  (+ session id)
    C->>E: POST /mcp  tools/list  (+ session id)
    E->>T: look up transport by session id
    T->>S: dispatch
    S-->>C: scaffold_service, get_service_status
    C->>E: POST /mcp  tools/call scaffold_service  (+ session id)
    Note over E,S: request stays open for the whole orchestration, many minutes
    S-->>C: result content = JSON text
```

**Important operational fact:** `tools/call scaffold_service` is a single
*synchronous* request/response. The HTTP request is held open for the whole
orchestration. Any client, proxy or load balancer between the agent and the
API must tolerate a multi-minute (up to ~26 min worst case) request. The
server code as read does **not** emit MCP progress notifications
**(inferred from the tool handler — it just awaits `scaffoldService` and
returns)**. Practical effect: the MCP Inspector's *request timeout* must be
raised (Inspector → Configuration → Request Timeout; the default is short —
set it to something like `1800000` ms). If a client times out, the server
keeps running the orchestration to completion anyway; the client simply
never sees the result. Use `get_service_status` or the GitOps repo to find
out what happened.

---

## 4. Layer 2 — Authentication and authorization

Service-to-service only (OAuth2 *client credentials*). There is no human
sign-in in the MVP (deferred; see `launchpad-platform-api/docs/auth.md`).

```mermaid
sequenceDiagram
    autonumber
    participant C as Caller (agent / Inspector)
    participant EID as Entra ID
    participant API as platform-api (entraAuth.ts)
    participant JWKS as Entra JWKS endpoint

    C->>EID: POST /oauth2/v2.0/token<br/>client_id, client_secret,<br/>scope api://TENANT/launchpad-platform-api/.default,<br/>grant_type client_credentials
    EID-->>C: access_token (JWT)
    C->>API: POST /mcp  Authorization: Bearer JWT
    API->>API: no header? → 401 missing_bearer_token
    API->>JWKS: fetch signing keys (cached by jose createRemoteJWKSet)
    API->>API: jwtVerify: signature, audience, issuer
    API->>API: read azp (v2) or appid (v1) claim
    API->>API: azp/appid in PLATFORM_API_ALLOWED_CLIENTS ?
    alt not on allow-list
        API-->>C: 403 caller_not_authorized
    else bad/expired/unverifiable token
        API-->>C: 401 invalid_token
    else ok
        API->>API: req.launchpadAuth = { sub, appId }
        API-->>C: proceed to MCP handler
    end
```

What `src/auth/entraAuth.ts` checks, exactly:

| Check | Value | Failure |
|---|---|---|
| `Authorization: Bearer …` present | — | `401 missing_bearer_token` |
| Signature | JWKS `https://login.microsoftonline.com/<tenant>/discovery/v2.0/keys` | `401 invalid_token` |
| `aud` | equals `PLATFORM_API_AUDIENCE` (e.g. `api://<tenant-id>/launchpad-platform-api`) | `401 invalid_token` |
| `iss` | `https://sts.windows.net/<tenant>/` **or** `https://login.microsoftonline.com/<tenant>/v2.0` | `401 invalid_token` |
| caller identity | `azp` (v2 tokens) or `appid` (v1 tokens) ∈ `PLATFORM_API_ALLOWED_CLIENTS` (comma-separated) | `403 caller_not_authorized` |

Why both issuers: which one Entra stamps depends on the resource app's
`accessTokenAcceptedVersion`; the code accepts either rather than guess.

**Three different identities, three different jobs — do not conflate them:**

| Identity | App registration | Used by | Authenticates how |
|---|---|---|---|
| *Caller* | `launchpad-agent-caller` | The agent calling `/mcp` | client id + secret → token (this section) |
| *Orchestrator* | `launchpad-orchestrator` | platform-api calling **Microsoft Graph** (to add federated credentials) | client secret, kept in Key Vault; `Application.ReadWrite.OwnedBy` |
| *App workflows* | `launchpad-app-workflows` | Every generated repo's GitHub Actions (OIDC → Azure) | **no secret**: a per-repo federated credential the orchestrator creates |

(And a fourth, outside this flow: `launchpad-cluster-apply`, which runs
`apply-cluster.yml` for the platform foundation.)

---

## 5. Layer 3 — The two tools and their contracts

Both are registered in `src/mcp/server.ts` and implemented in
`src/mcp/tools/`.

### 5.1 `scaffold_service`

Input schema (`src/mcp/tools/scaffoldService.ts`, validated with Zod):

| Field | Type | Rules | Default |
|---|---|---|---|
| `appName` | string | must match `^[a-z][a-z0-9-]*$` (lowercase, starts with a letter, digits/hyphens allowed) | required |
| `resources` | array of enum | each ∈ `KNOWN_RESOURCES` = `["storage", "keyvault"]` (`src/types.ts`) | `[]` |
| `port` | integer | optional, positive | `8080` |

Wire example (what the client sends after initialize):

```json
{
  "jsonrpc": "2.0",
  "id": 3,
  "method": "tools/call",
  "params": {
    "name": "scaffold_service",
    "arguments": {
      "appName": "orders-service",
      "resources": ["storage", "keyvault"]
    }
  }
}
```

Result: one `text` content item whose text is JSON of `ScaffoldServiceResult`:

```json
{
  "appName": "orders-service",
  "sourceRepoUrl": "https://github.com/<owner>/orders-service-src",
  "infraRepoUrl":  "https://github.com/<owner>/orders-service-infra",
  "imageTag": "<40-char commit sha of the descriptor commit>",
  "namespace": "orders-service",
  "resourcesProvisioned": ["storage", "keyvault"],
  "gitopsCommitUrl": "https://github.com/<owner>/launchpad-gitops/commit/<sha>",
  "summary": "<human-readable sentence the agent can relay>"
}
```

The `appName` regex is enforced **twice**: by the tool's Zod schema and by
`validateAppName` inside the orchestrator (defence in depth, since the
orchestrator is also callable from code).

Why the `appName` rules matter: the name becomes a GitHub repo name
(`<app>-src`, `<app>-infra`), a Kubernetes namespace, an ACR image
repository, a Terraform state key (`<app>.tfstate`), an Azure resource-group
prefix and a Key Vault/Storage-account name seed. All of those have
stricter-than-obvious length/charset limits, so **keep names short**
(Azure storage account and Key Vault names have tight global length limits;
check `launchpad-app-infra-template/docs/terraform.md` for how the module
derives them).

### 5.2 `get_service_status`

Input: `{ "appName": string }`. Output: JSON text with what the GitOps repo
says is desired (`instance.yaml`, `values.yaml`) and, **only if** ArgoCD is
configured on the API (`ARGOCD_SERVER_URL` + `ARGOCD_AUTH_TOKEN`), the
live sync/health from ArgoCD. Details in [section 10](#10-get_service_status).

---

## 6. Layer 4 — `scaffold_service`, step by step

Source of truth: `scaffoldService(config, input)` in
`launchpad-platform-api/src/orchestrator.ts`.

**Derived names**

```
descriptor  = { app: appName, resources, port: input.port ?? 8080 }
sourceRepo  = "<appName>-src"      (copied from SOURCE_TEMPLATE_REPO = launchpad-dotnet-app-template)
infraRepo   = "<appName>-infra"    (copied from INFRA_TEMPLATE_REPO  = launchpad-app-infra-template)
```

### 6.0 The whole thing as one sequence

```mermaid
sequenceDiagram
    autonumber
    participant API as platform-api (orchestrator.ts)
    participant GH as GitHub REST API
    participant GR as Graph (Entra)
    participant SR as orders-service-src Actions
    participant ACR as ACR
    participant IR as orders-service-infra Actions
    participant AZ as Azure ARM
    participant GO as launchpad-gitops repo

    rect rgb(235,245,255)
    Note over API,ACR: PHASE 1 — source repo and container image
    API->>GH: generate repo orders-service-src from template
    API->>GH: poll branch until it exists (waitForRepoReady)
    API->>GR: ensure federated credential for orders-service-src
    API->>GH: set repo variables ACR_NAME AZURE_CLIENT_ID AZURE_TENANT_ID AZURE_SUBSCRIPTION_ID
    API->>GH: PUT descriptor.yaml on main (commit SHA = image tag)
    GH->>SR: push to main triggers build-push.yml
    SR->>ACR: az acr build, tag SHA and latest
    API->>GH: poll runs until one matches the commit SHA
    API->>GH: poll that run until completed
    end

    rect rgb(240,255,240)
    Note over API,AZ: PHASE 2 — infra repo and Terraform apply
    API->>GH: generate repo orders-service-infra from template
    API->>GH: poll branch until it exists
    API->>GH: set secret PLATFORM_INFRA_READ_TOKEN (sealed box)
    API->>GR: ensure federated credential for orders-service-infra
    API->>GH: set repo variables AZURE_* and TF_STATE_*
    API->>GH: dispatch plan-apply.yml with inputs, apply=true
    GH->>IR: workflow_dispatch
    IR->>AZ: terraform init plan apply (OIDC login)
    IR->>GH: upload artifact tf-outputs
    API->>GH: poll for dispatched run id, then until completed
    API->>GH: download artifact tf-outputs (zip), parse JSON
    end

    rect rgb(255,248,235)
    Note over API,GO: PHASE 3 — render and commit
    API->>API: buildChartValues + buildInstanceMetadata (pure functions)
    API->>GO: PUT manifests/orders-service/values.yaml
    API->>GO: PUT manifests/orders-service/instance.yaml
    end
    API-->>API: return ScaffoldServiceResult
```

### 6.1 Phase 1 — source repo and image (orchestrator steps 1–2)

| # | Action | Code | Detail |
|---|---|---|---|
| 1a | Create `<app>-src` | `createRepoFromTemplate` → Octokit `repos.createUsingTemplate` | Template repo **must be flagged "Template repository"** on GitHub. Response gives the new repo's numeric `id` and the owner's `id` — needed for the OIDC subject. |
| 1b | Wait until usable | `waitForRepoReady` | Polls `GET /repos/{o}/{r}/branches/main` every 1 s for up to 30 s. Needed because template generation is asynchronous and writing too early causes a misleading `Reference already exists` error. |
| 1c | Trust this repo's OIDC tokens | `ensureFederatedCredentialForRepo` | Graph call on app `launchpad-app-workflows` (object id `APP_WORKFLOWS_OBJECT_ID`). Subject `repo:<owner>@<ownerId>/<repo>@<repoId>:ref:refs/heads/main`, issuer `https://token.actions.githubusercontent.com`, audience `api://AzureADTokenExchange`. Credential name `gh-<owner>-<repo>`. **Idempotent**: unchanged → no-op; subject differs (repo recreated, new id) → PATCH; absent → POST. |
| 1d | Give the repo its config | `setRepoVariable` ×4 | `ACR_NAME`, `AZURE_CLIENT_ID` (= `APP_AZURE_CLIENT_ID`), `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`. These are Actions *variables*, not secrets (none are secret). |
| 1e | Commit the real descriptor | `putFileContents` | Writes `descriptor.yaml` (`app`, `resources`, `port`) to `main`. The **commit SHA returned becomes `imageTag`**. This push is also what triggers the build. |

Why the federated credential cannot be created ahead of time: Entra
requires an *exact* match on the token `sub`; wildcards (`repo:owner/*`) are
not supported, and on this account the subject embeds numeric ids that only
exist once the repo does. That is the reason this step lives inside the
tool, per repo.

### 6.2 Phase 1b — wait for the build (orchestrator step 2)

| Action | Code | Detail |
|---|---|---|
| Find the run for *our* commit | `waitForRunMatchingCommit` | Lists runs of `build-push.yml` filtered to branch `main`, matching `head_sha === imageTag`. Polls up to ~60 s. **Swallows 404s** because the Actions API can lag behind a freshly created workflow file. |
| Wait for it to finish | `waitForWorkflowRun` (default 5 s interval, **10 min** timeout) | Throws if the final `conclusion` is not `success`, with the run URL. |

What the workflow does (`launchpad-dotnet-app-template/.github/workflows/build-push.yml`):
`azure/login@v2` (OIDC, using the variables set in 1d) → `az acr build
--registry $ACR_NAME --image <repo>:<sha> --image <repo>:latest .`. Note it
builds inside ACR Tasks, so **no Docker is needed on the runner**. The image
repository name is the *GitHub repo name*: `IMAGE_NAME` is
`${{ github.event.repository.name }}`, which for a generated repo is
`orders-service-src`. So the image lands in ACR as
`<acr>.azurecr.io/orders-service-src:<sha>`.

> **CONFIRMED BUG (found while writing this document, not yet fixed).**
> `buildChartValues` renders `image.repository` as
> `<ACR_LOGIN_SERVER>/<appName>` — i.e. `…/orders-service`, **without** the
> `-src` suffix — and `launchpad-dotnet-app-template/docs/descriptor.md`
> also promises the image name equals `<app>`. The two disagree, so the
> chart asks for an image that was never pushed (`ImagePullBackOff` once
> the Application does sync). Fix (pick one, then rebuild the affected
> services):
> 1. In `launchpad-dotnet-app-template/.github/workflows/build-push.yml`
>    derive the image name from the repo name minus the `-src` suffix
>    (e.g. `IMAGE_NAME: ${{ vars.APP_NAME }}`, with the orchestrator
>    setting an `APP_NAME` repo variable, or strip the suffix in a shell
>    step), **or**
> 2. in `src/gitops/renderer.ts` render `${acrLoginServer}/${descriptor.app}-src`.
>
> Option 1 matches the documented contract. Already-generated repos
> (`orders-service-src`, `catalog-service-src`) carry their own *copy* of
> the old workflow, so they must be deleted and re-scaffolded (or have the
> workflow patched in place and re-run) after the template is fixed.
> Verify before fixing: `az acr repository list --name $ACR_NAME -o tsv`
> should show `orders-service-src`, not `orders-service`.

### 6.3 Phase 2 — infra repo and Terraform (orchestrator steps 3–4)

| # | Action | Code | Detail |
|---|---|---|---|
| 2a | Create `<app>-infra` | `createRepoFromTemplate` | From `launchpad-app-infra-template`. |
| 2b | Wait ready | `waitForRepoReady` | Same as 1b. |
| 2c | Cross-repo read token | `setRepoSecret("PLATFORM_INFRA_READ_TOKEN")` | Encrypts with the repo's public key using libsodium sealed box (loaded through `createRequire`, because the package's ESM build is broken under plain Node) and PUTs it as an Actions *secret*. The infra workflow needs it to `git clone` the shared `storage`/`keyvault` modules from the (private) `launchpad-platform-infra` repo — the per-run `GITHUB_TOKEN` can't reach other repos. |
| 2d | Federated credential | `ensureFederatedCredentialForRepo` | Same mechanism as 1c, for `<app>-infra`. |
| 2e | Repo variables | `setRepoVariable` | `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `TF_STATE_RG`, `TF_STATE_SA`, `TF_STATE_CONTAINER`. |
| 2f | Kick off Terraform | `dispatchWorkflowAndGetRunId("plan-apply.yml", …)` | `workflow_dispatch` inputs: `app_name`, `enabled_resources` (comma-joined, e.g. `storage,keyvault`), `aks_oidc_issuer_url` (= `AKS_OIDC_ISSUER_URL`), `location: "eastus"`, `apply: "true"`. Retries through 404s (up to 30 s, 2 s interval), then locates the new run id (up to 60 s, 3 s interval) — `createWorkflowDispatch` returns no run id, so the code finds it by listing recent `workflow_dispatch` runs. |
| 2g | Wait | `waitForWorkflowRun` (**15 min**) | Throws with the run URL if not `success`. |

What `plan-apply.yml` does: `setup-terraform` 1.9.8 → git rewrite so
`https://github.com/` uses `PLATFORM_INFRA_READ_TOKEN` → turn the CSV into a
Terraform list literal (`["storage","keyvault"]`) → `terraform init` with
`-backend-config` for `resource_group_name`, `storage_account_name`,
`container_name` and **`key=<app_name>.tfstate`** → `terraform plan` →
(`if apply`) `terraform apply -auto-approve tfplan` → `terraform output
-json > tf-outputs.json` → upload artifact **`tf-outputs`** (retention 7
days).

What the Terraform creates (per app, in `launchpad-app-infra-template`): a
resource group, a user-assigned managed identity, a federated identity
credential tying that identity to the Kubernetes ServiceAccount in the app's
namespace via the AKS OIDC issuer, and — conditionally — the shared
`storage` and `keyvault` modules, with RBAC (Key Vault Secrets User, Storage
Blob Data Contributor) for the app identity. Granting those roles requires
the shared `launchpad-app-workflows` identity to hold **User Access
Administrator**, not just Contributor.

### 6.4 Phase 2b — read the outputs (orchestrator step 4)

`downloadJsonArtifact(owner, infraRepo, runId, "tf-outputs")` fetches the
artifact zip via the Actions API, unzips it with `jszip`, parses
`tf-outputs.json`. `flattenTerraformOutputs` converts Terraform's
`{ "name": { "value": … } }` shape into the flat `TerraformOutputs`:

```
resource_group_name, namespace, identity_client_id, identity_principal_id,
storage_account_name, storage_primary_blob_endpoint,   (null if storage not requested)
keyvault_name, keyvault_uri                            (null if keyvault not requested)
```

If the artifact is missing, the infra repo's workflow is out of date
relative to what the API expects (the upload step is the contract).

### 6.5 Phase 3 — render and commit (orchestrator step 5)

Both renderers are **pure functions** in `src/gitops/renderer.ts` (no I/O,
unit-testable, liftable into their own package):

`buildChartValues(descriptor, tfOutputs, imageTag, ACR_LOGIN_SERVER, AZURE_TENANT_ID)` produces:

```yaml
components:
  - name: web
    image: { repository: <ACR_LOGIN_SERVER>/<app>, tag: <imageTag> }
    port: <descriptor.port>
    replicas: 1
    secretProviderClassName: <app>-secrets        # only if keyvault requested
    secretMountPath: /mnt/secrets                 # only if keyvault requested
workloadIdentity:
  clientId: <tfOutputs.identity_client_id>
secretProviderClass:
  enabled: true|false
  name: <app>-secrets
  keyvaultName: <tfOutputs.keyvault_name>
  tenantId: <AZURE_TENANT_ID>
  secrets: [ { objectName: db-connection-string } ]   # MVP: one conventional secret
extraManifests: []
```

`buildInstanceMetadata` produces `{app, resources, namespace, bootstrappedAt}`.

`commitInstanceToGitops` (`src/gitops/commit.ts`) dumps both with `js-yaml`
and writes **two commits** to `GITOPS_REPO` on `main`:
`manifests/<app>/values.yaml` ("Bootstrap <app>: add rendered values.yaml")
then `manifests/<app>/instance.yaml` (“…add instance metadata”). The returned
`gitopsCommitUrl` links to the *second* commit. Because the ApplicationSet's
git generator keys on **directories**, the folder appearing is the entire
"deploy" operation — nothing calls ArgoCD.

---

## 7. Data lineage: where every value comes from

```mermaid
flowchart LR
    subgraph IN["Requester input"]
      N["appName"]
      RES["resources"]
      P["port"]
    end
    subgraph CFG["platform-api config (env or Key Vault)"]
      ACRN["ACR_NAME / ACR_LOGIN_SERVER"]
      TEN["AZURE_TENANT_ID / SUBSCRIPTION_ID"]
      APPID["APP_AZURE_CLIENT_ID"]
      OIDC["AKS_OIDC_ISSUER_URL"]
      TFS["TF_STATE_RG / SA / CONTAINER"]
      CV["CHART_VERSION"]
    end
    subgraph GEN["Generated at run time"]
      SHA["imageTag = descriptor commit SHA"]
      RID["repo ids (owner id, repo id)"]
      TFO["tf-outputs artifact"]
    end
    N --> SRC["orders-service-src / -infra repo names"]
    RES --> DESC["descriptor.yaml"]
    P --> DESC
    N --> DESC
    DESC -- "commit" --> SHA
    RID --> FC["federated credential subject"]
    ACRN --> VARS1["src repo variables"]
    TEN --> VARS1
    APPID --> VARS1
    TEN --> VARS2["infra repo variables"]
    TFS --> VARS2
    OIDC --> DISP["plan-apply.yml inputs"]
    RES --> DISP
    N --> DISP
    DISP --> TFO
    TFO --> VALS["values.yaml"]
    SHA --> VALS
    ACRN --> VALS
    TEN --> VALS
    DESC --> VALS
    TFO --> INST["instance.yaml"]
```

Note `CHART_VERSION` is **not** used by `scaffold_service` at all — the
chart version is baked into the ApplicationSet (`targetRevision`) when it is
applied once by hand. Changing `CHART_VERSION` in `.env` has no effect on
what gets deployed **(verified by reading `orchestrator.ts`/`renderer.ts`;
the variable exists in `.env.example` for historical reasons)**.

---

## 8. Waiting, polling and timeouts

All polling goes through a small helper in `src/github/templates.ts`
(`pollUntil`-style, with `intervalMs`/`timeoutMs`/`label`).

| What is awaited | Function | Interval | Timeout | On timeout |
|---|---|---|---|---|
| New repo's default branch exists | `waitForRepoReady` | 1 s | 30 s | throws |
| Workflow dispatch accepted (retry through 404) | `dispatchWorkflowAndGetRunId` | 2 s | 30 s | throws |
| Locate the dispatched run id | `dispatchWorkflowAndGetRunId` | 3 s | 60 s | throws |
| Find the build run for our commit | `waitForRunMatchingCommit` | (own loop) | ≈60 s | throws |
| Build run completes | `waitForWorkflowRun` | 5 s default | **10 min** | throws |
| Terraform run completes | `waitForWorkflowRun` | 5 s default | **15 min** | throws |

Worst case ≈ 30 s + 60 s + 10 min + 30 s + 60 s + 15 min ≈ 27 min.
When a timeout throws, the **workflow run is not cancelled** — it may well
finish successfully later. That matters for recovery (section 11).

---

## 9. After the tool returns: the asynchronous tail

`scaffold_service` ends at the GitOps commit. What happens next is ArgoCD's
job, on its own schedule:

```mermaid
sequenceDiagram
    autonumber
    participant GO as launchpad-gitops (git)
    participant AS as ApplicationSet controller
    participant AC as Application controller
    participant RS as repo-server
    participant ACR as ACR (OCI chart, anonymous pull)
    participant K as Kubernetes API

    Note over GO,AS: git generator polls the repo (default every ~3 min, not instant)
    AS->>GO: list directories matching manifests/*
    AS->>AS: new directory orders-service → create Application orders-service
    AC->>RS: render Application (multi-source)
    RS->>ACR: helm pull oci://ACR/helm/launchpad-app-chart version CHART_VERSION
    RS->>GO: fetch manifests/orders-service/values.yaml via $values ref
    RS->>RS: helm template with those values
    RS-->>AC: manifests
    AC->>K: create namespace (CreateNamespace=true), apply Deployment Service ServiceAccount SecretProviderClass
    K->>K: pod starts, workload identity token exchanged, CSI mounts Key Vault secret
```

Key properties of the ApplicationSet (`launchpad-platform-infra/cluster/argocd.tf`, `local.launchpad_apps_applicationset`):

* `generators: git` → `directories: manifests/*` on `main`; Application name
  = directory basename; destination namespace = directory basename.
* **Two sources**: (1) the OCI chart `oci://<ACR_LOGIN_SERVER>/helm`,
  chart `launchpad-app-chart`, `targetRevision: <CHART_VERSION>`, with
  `helm.valueFiles: [$values/manifests/<app>/values.yaml]`; (2) the gitops
  repo itself with `ref: values`.
* `syncPolicy.automated {prune: true, selfHeal: true}`, `CreateNamespace=true`.
* Because of `prune: true`, **deleting a `manifests/<app>/` folder deletes
  the app's Kubernetes objects** — but not its Azure resources.

So there are three distinct "done" states a requester might care about:

| State | Meaning | How to observe |
|---|---|---|
| **Declared** | repos exist, image built, infra applied, GitOps commit made | `scaffold_service` returned success |
| **Synced** | ArgoCD rendered and applied the chart | `kubectl get applications -n argocd` → `Synced` |
| **Healthy** | pods Running, workload identity & CSI mount OK | `kubectl get pods -n <app>`; `curl /secret-check` |

The tool only guarantees the first.

---

## 10. `get_service_status`

`getServiceStatus(config, appName)`:

1. `validateAppName`.
2. Read `manifests/<app>/instance.yaml` and `manifests/<app>/values.yaml`
   from `GITOPS_REPO` via the GitHub Contents API (404 → "no such app").
3. If `config.argocd` is set (both `ARGOCD_SERVER_URL` and
   `ARGOCD_AUTH_TOKEN`), call `GET <ARGOCD_SERVER_URL>/api/v1/applications/<app>`
   and include live `sync.status` / `health.status`.
4. Return JSON text.

Without ArgoCD configured the answer is **desired state only** — useful to
confirm a bootstrap committed, not to confirm anything is running. ArgoCD
live status is the missing piece for an agent to answer "is it up?" and is
the natural next feature (needs the ArgoCD server reachable from wherever
platform-api runs, plus a token seeded in Key Vault as `argocd-auth-token`).

---

## 11. Failure modes, recovery and cleanup

**There is no rollback and no resume.** A failed call leaves exactly what
it created. Steps 1a and 2a fail if the repo already exists, so the call is
**not re-runnable** for a half-bootstrapped name. The MVP recovery recipe is
delete-and-retry (below).

### 11.1 Failure table

| Step | Typical symptom (what the client sees) | Likely cause | First thing to check |
|---|---|---|---|
| Auth | HTTP 401 `missing_bearer_token` / `invalid_token` | No/expired token, wrong audience | Decode the JWT: `aud` must equal `PLATFORM_API_AUDIENCE`; scope must end in `/.default` |
| Auth | HTTP 403 `caller_not_authorized` | Caller `appid`/`azp` not in `PLATFORM_API_ALLOWED_CLIENTS` | Add the caller's client id, restart the API |
| 1a | `Not Found` / `Resource not accessible` creating repo | Template repo not marked "Template repository", or PAT lacks `repo` scope / org permission | GitHub → template repo → Settings → "Template repository" |
| 1a/2a | `name already exists on this account` | Previous (partial) run left `<app>-src`/`-infra` | Cleanup recipe |
| 1b | timeout waiting for branch | GitHub slow / generation failed | Look at the repo in the UI; delete and retry |
| 1c/2d | `Microsoft Graph POST … returned 403` | Orchestrator lacks admin-consented `Application.ReadWrite.OwnedBy`, or is not an *owner* of `launchpad-app-workflows` | `docs/secrets.md` admin-consent step; `az ad app owner list` |
| 1c/2d | Failed to acquire Graph token | `ORCHESTRATOR_AZURE_CLIENT_SECRET` expired/blank, Key Vault not hydrated | Check `AZURE_KEY_VAULT_URI`, secret names, `az login` |
| 1e | `Reference already exists` | Template generation race (should be handled by 1b) | Re-run after deleting repo |
| 2 (wait) | `Workflow run … concluded failure` | Build failed: Dockerfile, missing `AcrPush`, OIDC subject mismatch (`AADSTS700213`) | The run URL in the error; the repo's Actions log |
| 2c | Infra workflow later fails at `terraform init` with `could not read Username for 'https://github.com'` | `PLATFORM_INFRA_READ_TOKEN` blank/invalid in platform config | Seed it; check the secret exists on the infra repo |
| 2g | Run concludes failure | Terraform error: missing User Access Administrator on `launchpad-app-workflows`; name collisions; quota; wrong `-var` quoting | Infra repo's Actions log; `launchpad-app-infra-template/docs/identity.md` |
| 2g | timeout (15 min) | Slow apply | The run may still succeed — check before deleting anything |
| 4 | Artifact `tf-outputs` not found | Infra workflow out of date, or apply skipped | Workflow file in `<app>-infra` |
| 5 | GitOps commit 409/422/403 | PAT cannot write `launchpad-gitops`, or file already exists with different SHA | Token scopes; `manifests/<app>/` existing? |

### 11.2 The delete-and-retry recipe (partial run)

Do these in order for app name `<app>`:

1. **Check whether Terraform applied.** Look at `<app>-infra` → Actions →
   last `plan-apply.yml` run. If it applied, Azure resources exist
   (resource group, identity, storage/keyvault) and state lives in the
   state container under key `<app>.tfstate`.
2. **If Azure resources exist and you want a clean slate**, destroy them
   *before* deleting the infra repo (the repo's workflow has no destroy
   mode today). From a machine with Azure access:
   ```bash
   cd launchpad-app-infra-template   # or a clone of <app>-infra
   terraform init \
     -backend-config="resource_group_name=$TF_STATE_RG" \
     -backend-config="storage_account_name=$TF_STATE_SA" \
     -backend-config="container_name=$TF_STATE_CONTAINER" \
     -backend-config="key=<app>.tfstate"
   terraform destroy \
     -var "app_name=<app>" \
     -var 'enabled_resources=["storage","keyvault"]' \
     -var "aks_oidc_issuer_url=$AKS_OIDC_ISSUER_URL"
   ```
   (Adjust `enabled_resources` to what the app used.) If you skip the
   destroy and simply re-run the pipeline for the same name, Terraform will
   find the existing state and reconcile rather than duplicate **(inferred
   from the fixed `<app>.tfstate` key)** — often the fastest path when the
   failure was *after* the apply.
3. **Remove the GitOps folder** if it was committed:
   `launchpad-gitops/manifests/<app>/` (delete + commit + push). ArgoCD's
   `prune: true` removes the Kubernetes objects. Do this *after* step 2.
4. **Delete the GitHub repos** `<app>-src` and `<app>-infra`
   (Settings → Danger Zone, or `gh repo delete <owner>/<app>-src --yes`).
   The `delete_repo` PAT scope is required for the CLI path.
5. **Federated credentials**: stale `gh-<owner>-<app>-src` / `-infra`
   credentials on `launchpad-app-workflows` are harmless — a recreated repo
   gets a new numeric id and `ensureFederatedCredentialForRepo` PATCHes the
   same-named credential. Clean them up occasionally
   (`az ad app federated-credential list --id $APP_AZURE_CLIENT_ID`);
   Entra limits an app to **20 federated credentials**, which is a real
   scaling ceiling — each service consumes two.
6. Re-run `scaffold_service`.

### 11.3 When the client timed out but the server did not

The orchestration continues. Before retrying, check `launchpad-gitops` for
`manifests/<app>/`. If it exists, the call actually succeeded — use
`get_service_status` instead of re-running (re-running would fail at 1a).

---

## 12. What is not working yet (open issue)

As of the last live observation, for `orders-service` and
`catalog-service`: the pipeline reaches the GitOps commit, the
ApplicationSet creates the Applications, but the Applications do **not**
reach `Synced/Healthy` and no pods appear. This has been tabled, not solved.

Already resolved on the way (so do not chase them again):

* ArgoCD had no credential for `launchpad-gitops` → now supplied by Key
  Vault via the Secrets Store CSI driver (`cluster/argocd.tf`).
* ArgoCD can't use registered OCI Helm credentials (upstream bugs
  argo-cd #19086/#10823) → worked around with **anonymous pull** on a
  Standard-SKU ACR. The Terraform change is a **two-step apply**: step 1
  (SKU Standard, `anonymous_pull_enabled = false`) is applied; **step 2
  (`anonymous_pull_enabled = true`) is committed-pending/not yet applied.**
  Until step 2 is applied, the chart cannot be pulled anonymously, so
  Applications will fail to render. **This alone may explain the symptom.**

Other hypotheses to test, cheapest first (details and exact commands are in
[`08-claude-code-handoff.md`](./08-claude-code-handoff.md#9-the-open-issue-argocd-applications-not-syncing)):

1. ACR anonymous pull not yet enabled (above).
2. The seed script was run with placeholder or wrong values, so ArgoCD's
   gitops credential is still the placeholder → repo-server cannot read
   `launchpad-gitops` (`authentication required`).
3. **Image repository name mismatch (fixed 2026-10-28):** workflow pushes
   `<app>-src`, chart pulled `<ACR>/<app>`. The renderer now pulls
   `<app>-src`.
4. `CHART_VERSION` in the ApplicationSet doesn't match what was pushed.
5. Chart references a ServiceAccount/SecretProviderClass shape the cluster
   rejects.

Diagnostic commands are in the handoff doc; the key one is
`kubectl describe application <app> -n argocd` and reading
`status.conditions`.

---

## 13. Known design limits and where they bite

| Limit | Why | Consequence | Likely fix |
|---|---|---|---|
| Single synchronous call, ~8–27 min | Simplicity | Client/proxy timeouts; no progress feedback | Async job + `get_job_status`, or MCP progress notifications |
| Not idempotent / no rollback | MVP | Manual cleanup between failed attempts | Detect-and-skip per step; compensating actions |
| In-memory MCP sessions | MVP | Restart loses sessions | Stateless transport or external store |
| Runs on an operator laptop | MVP | Not reachable by a remote agent; secrets via `az login` | Containerize, deploy to AKS with workload identity |
| Service-to-service auth only | MVP | Audit says "the agent", not "Alice" | Auth-code/device-code flow, pass user identity through |
| Two federated credentials per service | Entra exact-subject rule | Hard cap of 20 per app registration → ~10 services | Per-environment/branch strategy, or reusable workflows with environment-scoped credentials, or Azure-native alternatives |
| One secret per keyvault app (`db-connection-string`) | MVP | Cannot declare arbitrary secrets | Descriptor schema for secret names |
| Only `storage`, `keyvault` | MVP | New resource = new Terraform module + enum + chart/renderer support | See `modules.md` |
| `location` hard-coded `eastus` in dispatch | MVP | No region choice | Add to tool input |
| GitOps commit is two separate commits | Simplicity | Brief window where ApplicationSet could see `values.yaml` before `instance.yaml` (harmless today: only the directory matters) | Single tree commit |
| PAT-based GitHub auth | MVP | Broad token, tied to a person | GitHub App |

---

## 14. Worked example: `orders-service`

Requester says: *"Spin up orders-service. It needs blob storage and a key
vault for its connection string."*

1. Agent calls `scaffold_service {appName:"orders-service", resources:["storage","keyvault"]}`.
2. API creates `orders-service-src` (id e.g. 11…), credential
   `gh-<owner>-orders-service-src`, sets 4 variables, commits
   `descriptor.yaml` → SHA `abc123…`; build pushes
   `<acr>.azurecr.io/<repo>:abc123…` and `:latest`.
3. API creates `orders-service-infra`, sets secret + 6 variables,
   dispatches `plan-apply.yml` with
   `app_name=orders-service, enabled_resources=storage,keyvault, aks_oidc_issuer_url=…, location=eastus, apply=true`.
4. Terraform creates RG, managed identity (+ federated identity credential
   for `system:serviceaccount:orders-service:…`), storage account, key
   vault, role assignments. Uploads `tf-outputs`.
5. API renders values (`secretProviderClass.enabled: true`,
   `keyvaultName`, `clientId`) and commits
   `manifests/orders-service/values.yaml` + `instance.yaml`.
6. API returns the JSON summary; agent tells the requester the two repo
   URLs, the namespace `orders-service`, and the commit link.
7. ArgoCD (minutes later) creates Application `orders-service`, renders the
   chart, creates namespace + workload. *(This is where the open issue
   currently bites.)*
8. Requester (or agent) calls `get_service_status {appName:"orders-service"}`.

For `catalog-service` with `resources:["storage"]` the difference is
visible in the result: no `keyvault` outputs, `secretProviderClass.enabled:
false`, no `SecretProviderClass` object in its namespace.
