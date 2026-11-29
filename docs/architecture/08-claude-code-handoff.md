# Claude Code handoff

**Audience:** a fresh Claude Code session (or a person) with no memory of
earlier conversations. Read §1–§4, then use the rest as reference. How the
platform works is in [how-launchpad-works.md](../how-launchpad-works.md);
this page is about continuing the work.

Contents: [1 State](#1-state) · [2 Repos](#2-repos) ·
[3 Rules](#3-rules-of-engagement-user-preferences-and-constraints) ·
[4 Quirks](#4-environment-and-tooling-quirks) ·
[5 Names](#5-name-catalog-identities-resources-variables) ·
[6 Secrets](#6-secrets-where-each-one-lives) ·
[7 Branches, releases, testing](#7-branches-releases-and-testing) ·
[10 Backlog](#10-backlog) · [11 Gotcha ledger](#11-consolidated-gotcha-ledger) ·
[12 Verify quickly](#12-how-to-verify-things-quickly) ·
[13 Settled decisions](#13-design-decisions-you-should-not-re-litigate) ·
[15 First 30 minutes](#15-your-first-30-minutes)

(§8, §9 and §14 were retired on 2026-11-23: the document map is
[docs/README.md](../README.md), the October ArgoCD investigation is in
[archive/v1/](../archive/v1/argocd-sync-investigation.md), the glossary is in
[how-launchpad-works.md](../how-launchpad-works.md#glossary). Section
numbers are kept so ledger and backlog references still resolve.)

---

## 1. State

**2026-11-23.** Platform **v0.15.0** is on `main` (platform-infra and both
templates; platform-api and gitops unchanged since v0.14.0) and applied to
the cluster: kubernetes `_v1` resources, app storage soft delete, the old
ApplicationSet hand-off step removed. v0.14.0 brought azurerm 5,
azuread/kubernetes/helm 3 and SqlClient 7 + Redis 3. No apps are deployed.
Publishing the four platform repos is the owner's last step (P13), after
their own testing.

What exists, in one paragraph: platform-api runs in AKS
(`api.launchpad.grot.io`) and serves MCP tools, a portal and chat. Creating
an app makes its repos from the two templates (split or single layout),
its pipelines (Azure DevOps by default, or GitHub Actions), and its `ci`
environment: a resource group, identity and resources from
`modules/app-environment`, and an `application.yaml` in
`launchpad-gitops/applications/<app>/<env>/` that the root ArgoCD
Application deploys with the shared chart. Environments are added,
promoted, re-configured and destroyed through the same tools.

History: [archive/build-log.md](../archive/build-log.md) (chronological) and
the release tags.

---

## 2. Repos

Workspace: `/home/grot/code/launchpad/` on the owner's Linux machine (fish
shell). GitHub owner **EclecticCurmudgeon**.

| Repo | Role | Tech | Key paths |
|---|---|---|---|
| `launchpad-platform-infra` | the platform: cluster Terraform, Azure DevOps Terraform, modules, chart, pipeline templates, scripts, all platform docs | Terraform, Helm, bash, GitHub Actions, Azure Pipelines | `cluster/`, `azure-devops/`, `modules/`, `chart/`, `pipelines/`, `.github/workflows/`, `scripts/`, `docs/` |
| `launchpad-platform-api` | MCP server, REST API, portal, chat | Node, TypeScript, Express, MCP SDK, Octokit, React (portal) | `src/`, `portal/`, `docs/mcp-api/` |
| `launchpad-gitops` | desired state: `applications/<app>/<env>/` (`application.yaml`, `values.yaml`, `instance.yaml`) and `platform/` | YAML | `applications/`, `docs/` |
| `launchpad-app-infra-template` | template for an app's Terraform root and environment pipeline callers | Terraform | `main.tf`, `custom.tf`, `environments/`, `pipelines/`, `.github/workflows/` |
| `launchpad-dotnet-app-template` | template for an app's code | .NET 10, Docker | `src/`, `Dockerfile`, `descriptor.yaml`, `pipelines/`, `.github/workflows/` |

Generated at runtime: `<app>-src` + `<app>-infra` (split) or `<app>`
(single), always private.

---

## 3. Rules of engagement (user preferences and constraints)

These came directly from the user during the project. Treat them as
standing instructions.

1. **Automation first.** Verbatim: *"would rather not put in a shitload of
   work arounds and manual steps, the whole point in all this is to be as
   automated as possible"* and *"where possible we should have secrets
   created automatically in a keyvault in the AKS resource group for the
   workload to pull. none of this manual shit. It's a waste of time and we
   lose track of repeatability."* → Prefer Terraform/CI/code over
   hand-run `az`/`kubectl`. If a manual step is truly unavoidable (e.g.
   Graph admin consent — a deliberate approval gate), isolate it, document
   *why*, and keep it to one place.
2. **Be concrete.** Verbatim: *"You need to give me the damn repo name when
   you need me to do something, don't be vague."* Whenever the user must
   act, name: the exact repo, the exact location (file / Settings page /
   terminal), the exact command.
3. **The user's shell is fish.** Give fish-valid commands (`set -x VAR val`,
   `(cmd)` or `$(cmd)` substitution, no `VAR=$(…) cmd` prefix assignments,
   no heredocs that rely on bash). When unsure, give both bash and fish.
4. **Git: feature branch → PR into `develop` → Claude merges; `develop` →
   `main` only through a PR the owner merges** (since 2026-11-17). Never push
   directly to `develop` or `main`. The owner won't approve every step, so
   do as much as possible before asking; list every PR by repo, number and
   link, and say who merges it.
5. **Docs keep real-world gotchas, generically, with no secrets.** Every
   hard-won lesson goes into the relevant repo's `docs/` (and the ledger in
   §11). Never write tokens, secrets, or client secrets into docs.
6. **Docs are lean and current** (owner, 2026-11-23: "there is a lot of
   bloat that confuses the core pattern"). Each page says what is true now;
   history goes to `docs/archive/`, never into banners on current pages.
   Chat replies: short and outcome-first.
7. **Say what is verified vs inferred.** The user has been burned by
   plausible-but-wrong guidance (wrong identity named; bash given to a fish
   user; a Python line-match bug that duplicated a line). Verify edits with
   a diff or a re-read; label inferences.
8. **No unrequested scope.** Surface findings and ask before changing
   deployed behaviour.
9. **Commit message trailers** (when the harness provides them): follow
   the harness's attribution instruction.
10. **Tear down every test app** (decommission, then delete its ACR images).
11. **Approval needed** for IAM, org-wide permissions, destructive changes,
    visibility changes, force pushes, repository settings, credential
    rotation and anything touching Terraform state by hand.

---

## 4. Environment and tooling quirks


* **Terraform prompts for every declared variable even under `-target`.**
  In CI there is no TTY → hang. Every `-var` for every declared variable
  must be on both apply commands in `apply-cluster.yml`.
* **Only one `required_providers` block per module.**
* **Edit tooling hazard:** a Python line-matching substitution once
  duplicated a `-var` line in `apply-cluster.yml`. After any scripted edit
  to a workflow/Terraform file, `git diff` it.
* **Don't rely on `terraform output` in CI-only setups** — state is remote
  (`cluster` container); `terraform init -backend-config=backend.hcl`
  locally first.
* **Plan Cluster runs from `develop` or `main` only**: the platform
  identity's federated credentials trust those two refs, so a feature branch
  can't get a token.
* **Provider lock files are gitignored**; CI resolves providers fresh. A
  stale local `.terraform.lock.hcl` gives false validate errors: validate
  provider changes in a clean copy.
* **New app repos come from the templates' `main`.** `TEMPLATE_REF` (in
  platform-api and `bump-platform-ref.sh`) changes only the pipeline callers
  (and, for single-layout apps, the Terraform). Test an unreleased template
  change by bumping a test app.
* **`az acr build --no-push`** validates a Dockerfile (e.g. a package
  upgrade) without a local .NET SDK and without storing an image.
* **Mermaid on GitHub:** no HTML entities (`&gt;`, `&quot;` …) and no
  inner quotes in node labels (GitHub decodes them before Mermaid parses,
  which breaks the shape), and no `;` in sequence-diagram messages (it ends
  the statement). Use plain words (`to`, `or`) instead.

## 5. Name catalog: identities, resources, variables

### 5.1 Entra app registrations — never confuse these

| Display name | Purpose | Auth mechanism | Created by | Notes |
|---|---|---|---|---|
| `launchpad-cluster-apply` | The identity the platform's workflows (`plan-cluster.yml`, `apply-cluster.yml`, `provision-pipelines.yml`) log in as | GitHub OIDC federated credentials on `launchpad-platform-infra` `main` and `develop` | `scripts/bootstrap-platform.sh` | Azure RBAC: Contributor + User Access Administrator (subscription), Storage Blob Data Contributor (state SA). **Plus Entra directory role Application Administrator** (Graph ops in `identity.tf`). |
| `launchpad-app-workflows` | Shared identity for every app's pipelines (GitHub Actions and Azure DevOps) | GitHub apps: one OIDC federated credential **per app repo**, created by `scaffold_service`; Azure DevOps: one credential for the service connection | `scripts/bootstrap-platform.sh`; credentials by code | RBAC: AcrPush (ACR), Contributor + User Access Administrator (subscription), Storage Blob Data Contributor (app state SA). Cap: 20 federated credentials. |
| `launchpad-orchestrator` | platform-api's own identity for calling Microsoft Graph | Client secret (in platform Key Vault) | **Terraform** (`cluster/identity.tf`) | Needs admin-consented `Application.ReadWrite.OwnedBy` (manual gate) and is made **owner** of `launchpad-app-workflows` (so `app-workflows` must pre-exist). Secret rotates every 180 days (`time_rotating`). |
| `launchpad-platform-api` | The *resource* (audience) callers get tokens for | n/a (resource app) | by hand | Identifier URI `api://<tenant-id>/launchpad-platform-api` |
| `launchpad-agent-caller` | A *caller* app (the agent/Inspector) | client credentials | by hand | Its appId goes in `PLATFORM_API_ALLOWED_CLIENTS` |

### 5.2 Azure resources (typical names; suffixes vary)

* `launchpad-rg` — resource group for cluster stuff.
* `launchpad-aks` — AKS (2 × Standard_B2s, OIDC issuer + workload identity enabled, Key Vault CSI add-on).
* `launchpadacr<suffix>` (e.g. `launchpadacrk3ms0a`) — ACR, **Standard** SKU; chart at `oci://<login-server>/helm`.
* `launchpad-platform-kv…` — platform Key Vault (RBAC mode).
* `launchpad-tfstate-rg` with **two** state accounts: the platform's (container `cluster`: `cluster.tfstate`, `azure-devops/...`) and the apps' (container `tfstate`: `<app>/<env>.tfstate`). Names: `TF_BACKEND_STORAGE_ACCOUNT` and `APP_TF_STATE_SA` in `gh variable list -R EclecticCurmudgeon/launchpad-platform-infra`.
* Per app environment (created by `modules/app-environment`): resource group `<app>-<env>-rg`, managed identity `<app>-<env>-identity` federated to `system:serviceaccount:<app>-<env>:<app>-<env>-sa`, and the resources its descriptor lists.

### 5.3 GitHub Actions variables

* On `launchpad-platform-infra`: the `AZURE_*` sign-in values, the platform backend (`TF_BACKEND_*`), the app backend (`APP_TF_STATE_*`), `GITOPS_REPO_URL`, `ALLOWED_CIDRS`, `PLATFORM_ADMINS_GROUP_ID`, `PLATFORM_GITHUB_COLLABORATORS`, `PLATFORM_KEYVAULT_READER_OBJECT_ID` (`gh variable list` for the current list).
* On each generated `<app>-src`: `ACR_NAME`, `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` (set by platform-api).
* On each generated `<app>-infra`: `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `TF_STATE_RG`, `TF_STATE_SA`, `TF_STATE_CONTAINER`, `MODULE_READER_APP_ID`; secret `MODULE_READER_PRIVATE_KEY` (set by platform-api; replaced the `PLATFORM_INFRA_READ_TOKEN` PAT secret on 2026-10-29).

### 5.4 Kubernetes

Namespaces: `argocd`, `launchpad-platform` (platform-api, oauth2-proxy), `traefik`, `cert-manager`, and one per app environment (`<app>-<env>`). ArgoCD's root Application `launchpad-apps-root` syncs `launchpad-gitops/applications/`. ArgoCD Secret
`launchpad-gitops-repo` (label `argocd.argoproj.io/secret-type: repository`)
is materialized by the CSI driver from Key Vault via `SecretProviderClass`
`secretObjects`.

---

## 6. Secrets: where each one lives

Full detail: [`../secrets.md`](../secrets.md). Summary:

| Secret | Origin | At rest | Consumer | Human involvement |
|---|---|---|---|---|
| Orchestrator Graph client id/secret | Terraform (`identity.tf`) | Platform KV `orchestrator-azure-client-id` / `-secret` | platform-api at start | none (admin consent once) |
| `github-token` (classic PAT, repo+workflow) | GitHub | KV | platform-api | seed once |
| `module-reader-app-id` / `module-reader-private-key` (GitHub App `launchpad-module-reader`, Contents: Read on platform-infra) | GitHub | KV | platform-api → each `<app>-infra` (variable + secret) → per-run 1-hour token | seed once; key doesn't expire. Replaced the expiring `platform-infra-read-token` PAT |
| `argocd-gitops-repo-url` / `-username` / `-password` | URL from var; user/pass placeholders from Terraform, **real values from seed script** | KV (`lifecycle.ignore_changes = [value]` protects seeded values from Terraform drift) | ArgoCD repo-server via CSI → `launchpad-gitops-repo` | seed once |
| `argocd-auth-token` (optional) | ArgoCD | KV | platform-api live status | optional |
| Caller client secret | Terraform (`identity.tf`) on the existing `launchpad-agent-caller` app | KV `agent-caller-client-id` / `-secret` | `scripts/get-caller-token.sh` | none |

The CSI parameter set for the ArgoCD SPC: `usePodIdentity: "false"`,
`useVMManagedIdentity: "true"`, `userAssignedIdentityID: <kubelet identity client id>`;
`objects` must be a YAML array of YAML **strings** (not nested maps). Three
separate wrong attempts at this are recorded in the git log (ce57840,
fb2dae0).

---

## 7. Branches, releases and testing

* **Branches:** feature branch → PR into `develop` (Claude merges after
  checks pass) → one `develop` → `main` PR per repo for a release (owner
  merges). Commits end with the harness's `Co-Authored-By` line; PR bodies
  with its "Generated with Claude Code" line.
* **Release** ([process](../processes/release-platform.md)): tag
  `vX.Y.Z-rc.N` on platform-infra `develop` → pin both templates' `develop`
  to it → live-test with a local platform-api on `develop`
  (`TEMPLATE_REF=develop PLATFORM_INFRA_REF=develop`, `BASE_DOMAIN` set),
  one app per pipeline system, then decommission them → tag `vX.Y.Z` → pin
  the templates → open the `develop` → `main` PRs and state the merge order.
* **Cluster changes:** `gh workflow run plan-cluster.yml --ref develop`
  previews; after the owner merges to `main`, plan from `main`, the owner
  runs `apply-cluster.yml` with that plan's run id. Expected diffs are in
  the ledger (34, 87, 88).
* **Order when an API change needs a cluster change:** merge infra → apply
  → only then merge the API.

---

## 10. Backlog

**Open**

* **Publish the platform repos** (P13): owner, last step.
* **No-reply commit address** (S5): owner's choice; `git config --global user.email <id>+EclecticCurmudgeon@users.noreply.github.com`.
* **13. Federated-credential cap.** 20 per identity on
  `launchpad-app-workflows` (about 10 GitHub apps); fine for the POC
  (owner, 2026-11-02). Options: flexible federated credentials, more
  identities.
* **More resource types:** not now (cost).
* **App log history:** live only; Container Insights would add history (paid).
* **NetworkPolicy enforcement:** the chart can render policies; the
  cluster has no policy engine.
* **Backups:** none in the POC (owner).
* **Node pool:** 2 small nodes; resize only on scheduling problems.

Done items are in the release notes of each tag and the
[build log](../archive/build-log.md).

---

## 11. Consolidated gotcha ledger

(Earlier numbered list, 8 items, lives in [`06-…md`](../archive/build-log.md#known-issues-already-found-and-fixed-dont-rediscover-these); this ledger adds the infra/CI ones and cross-references.)

| # | Area | Gotcha | Fix |
|---|---|---|---|
| 1 | Entra | Federated credentials need an **exact** `sub` match; wildcards don't work | Per-repo credential created by `ensureFederatedCredentialForRepo` |
| 2 | GitHub OIDC | Some accounts present ID-based subjects `owner@id/repo@id` | Use the subject in the AADSTS700213 error; orchestrator uses ids from the create-repo response |
| 3 | Azure RBAC | Contributor cannot write role assignments | Add User Access Administrator (cluster CI identity **and** `launchpad-app-workflows`) |
| 4 | Entra vs Azure | `azuread` resources are Graph ops, not ARM; RBAC roles don't cover them | Directory role Application Administrator on `launchpad-cluster-apply` |
| 5 | Graph | Declared app permissions aren't granted until admin consent | Manual `az ad app permission admin-consent` (deliberate gate) |
| 6 | Terraform | One `required_providers` block per module | Consolidated in `providers.tf` |
| 7 | Terraform CI | All declared vars prompt even with `-target`; CI hangs | Pass every `-var` on both stage commands |
| 8 | ACR | Anonymous pull requires Standard; Azure validates vs *current* SKU | Two-step apply |
| 9 | ArgoCD | ~~Registered OCI Helm credentials don't reach `helm pull`~~ Misdiagnosis: ArgoCD 2.x needs a **scheme-less** Helm OCI `repoURL` (`<acr>/helm` + `chart:`); `oci://` falls back to `helm pull --repo` → "object required" | Scheme-less repoURL in `cluster/argocd.tf`; anonymous pull so no credential |
| 10 | CSI | Mount fails if referenced KV secrets don't exist | Placeholder secrets with `ignore_changes=[value]` |
| 11 | CSI | `objects` must be array of YAML strings | `yamlencode` each item |
| 12 | CSI | Param is `userAssignedIdentityID`, not `vmManagedIdentityClientId`; multiple identities need explicit id | Fixed in `argocd.tf` |
| 13 | Azure RBAC | New role assignments take a moment to propagate | `time_sleep` |
| 14 | GitHub | Repo from template is async | `waitForRepoReady` |
| 15 | GitHub Actions | Workflow query/dispatch by filename 404s briefly | Retry through 404 |
| 16 | GitHub | Per-run `GITHUB_TOKEN` can't read other repos | GitHub App `launchpad-module-reader` token minted per run (was a PAT secret) |
| 17 | Node | `libsodium-wrappers` ESM entry broken | Load via `createRequire` |
| 18 | MCP SDK | `req.auth` name collision | `req.launchpadAuth` |
| 19 | Shell | `-var 'enabled_resources=["a","b"]'` must be single-quoted | Fixed in `plan-apply.yml` |
| 20 | Helm | `az acr login` needs Docker | `--expose-token` + `helm registry login` |
| 21 | Image naming | Pushed `<app>-src`, pulled `<app>` | Chart pulls `<app>-src`; one `sourceRepoName()` names both (§9) |
| 22 | Tooling | Bridge shell can't delete files → stale `index.lock` | `rm .git/index.lock` in real shell |
| 23 | ArgoCD | `repository` secrets match the repoURL exactly; only `repo-creds` templates match by prefix | Don't rely on a bare-domain `repository` secret for a sub-path repoURL |
| 24 | Helm | argo-cd chart runs `extraObjects` through `tpl`, eating ApplicationSet `{{…}}` | Escape as ``{{`{{.path.basename}}`}}`` |
| 25 | Helm | Helm won't adopt a kubectl-created object | One-time delete step in `apply-cluster.yml` keyed on the `managed-by=Helm` label |
| 26 | CSI | Renderer mounts `db-connection-string` for every keyvault app; nothing created it → `SecretNotFound` | Placeholder in `modules/keyvault` v0.1.1 (needs Secrets Officer for the deployer; data plane isn't covered by Contributor) |
| 27 | Terraform | Generated `<app>-infra` repos pin `?ref=vX`; module fixes don't reach existing apps | Bump `?ref` in each `<app>-infra` and re-run `plan-apply` |
| 28 | Key Vault | Names can't contain `--`; `substr(app, 0, 10)` can end in `-` | `trimsuffix(…, "-")` in the template |
| 29 | Entra | A new federated credential isn't usable for some seconds; immediate OIDC login fails `AADSTS700213` with a matching subject | 60 s wait in `ensureFederatedCredentialForRepo` |
| 30 | GitHub | Fine-grained PATs expire (default 30 days); every `<app>-infra` holds its own copy of `PLATFORM_INFRA_READ_TOKEN` | **Fixed 2026-10-29:** replaced by the `launchpad-module-reader` GitHub App (per-run token from a non-expiring key) |
| 31 | CSI | CSI `secretObjects` won't overwrite a pre-existing, unowned Secret of the same name | Seed the vault with the real values; delete the old Secret only after that |
| 32 | Entra | Hand-made and Terraform-made apps can share a display name | Check `appId`, not name; consent the Terraform one, retire the other |
| 33 | Terraform | `cluster/keyvault.tf` uses the same `modules/keyvault` (local path) as app vaults, so app-only additions hit the platform vault too (409 `RoleAssignmentExists` on a duplicate Secrets Officer grant) | `create_app_secret_placeholder` (default true; platform sets false). Check every caller of a module before changing it |
| 34 | azurerm | AKS `default_node_pool.upgrade_settings` shows a perpetual in-place diff (`max_surge = "10%" -> null`) | Harmless; ignore, or set `upgrade_settings` explicitly later |
| 35 | Graph | Two quick writes to the same application object → `409 Directory_ConcurrencyViolation` ("wait briefly and retry") | `graphRequest` retries 409-concurrency/429/503 with backoff |
| 36 | azurerm 3.x | AKS `azure_active_directory_role_based_access_control.managed` is deprecated but still **defaults to false** (legacy mode) → "you must specify client_app_id and server_app_id…" | Set `managed = true` explicitly until azurerm 4.x |
| 37 | AKS | Turning on Entra sign-in removes the client certificate from the regular `kube_config`; only `kube_admin_config` keeps one (until local accounts are disabled). Switching auth in one apply cuts off Terraform's own connection | Three applies: admin cert → kubelogin with local accounts on → disable local accounts (docs/cluster.md) |
| 38 | Arch Linux | The repo package `kubelogin` is int128's OIDC plugin, not Microsoft's | `az aks install-cli --kubelogin-install-location …` or AUR `azure-kubelogin` |
| 39 | Kubernetes | `runAsNonRoot` + an image `USER` given by name → `CreateContainerConfigError` ("non-numeric user … cannot verify") | Numeric `USER 1000:1000` in the Dockerfile |
| 40 | GitHub Apps | The settings page shows App ID (number) and Client ID (`Iv23…`); they're easy to swap. GitHub accepts either as the JWT issuer (verified), but `create-github-app-token`'s `app-id` documents the number | Use the numeric App ID; verify with `GET /app` signed by the key |
| 41 | GitHub Apps | Creating an app doesn't install it; tokens then fail with no installation | Settings → Install App → pick the repo |
| 42 | GitHub Actions | REST `workflow_dispatch` delivers every input as a string; a caller passing `'8080'` into a reusable workflow's `type: number` input fails before any job runs ("evaluate reusable workflow inputs … Unexpected value '8080'"); the reason is shown only on the run's web page | Reusable-workflow inputs that may come from the API are `type: string`, validated inside the workflow |
| 43 | GitHub Actions | A called workflow can't use more permissions than its caller grants; callers have no `id-token` by default | Callers set `permissions: id-token: write` on the job that `uses:` the workflow |
| 44 | actionlint | No support (through 1.7.12) for the `job.workflow_sha` context, and `github.job_workflow_sha` doesn't exist | Pass the platform ref as an explicit input (`platform_ref`) |
| 45 | Entra | A new federated credential can be accepted by one sign-in and rejected (`AADSTS700213`) by the next ~80 s after creation; a fixed wait isn't enough | `wf-create/destroy-environment` retry Terraform only on AADSTS700213 (30/60/90/120 s); the API still waits 60 s first |
| 46 | GitHub Actions | During an Actions incident, runs sit "queued" for 10+ minutes | Check githubstatus.com before debugging; nothing to fix locally |
| 47 | Azure SQL | This subscription can't create SQL servers in eastus, eastus2 or northcentralus (`ProvisioningDisabled: Provisioning is restricted in this region`, found 2026-10-30 after ~8 min of polling). Redis and Service Bus in eastus were fine | Template variable `sql_location` (default `centralus`); check a region with the capabilities API in `docs/resources.md` first. A support request (Service and subscription limits) could lift it. The failed create leaves the name reserved in eastus (invisible to `az`), so the SQL module's name suffix is keyed on location (v0.4.1) |
| 48 | GitHub Actions | `ubuntu-latest` became Ubuntu 26.04, whose apt sources have no `sqlcmd` package (`E: Unable to locate package sqlcmd`, exit 100) | `wf-create-environment` downloads go-sqlcmd from its GitHub release, version and SHA-256 pinned in the step's `env:` (matches the release asset digest) |
| 49 | .NET | With `<InvariantGlobalization>true</InvariantGlobalization>`, Microsoft.Data.SqlClient fails every connection: `NotSupportedException: Globalization Invariant Mode is not supported.` | The .NET template sets it to `false`; the `aspnet:8.0` image includes ICU |
| 50 | platform-api | `decommission_service` with `dryRun: false` but no `confirm` does **not** delete: it answers like a dry run ("would run"), which is easy to misread as started | Pass `confirm` equal to `appName`; check `get_job` or the destroy run actually exists |
| 51 | GitHub Apps | `gh workflow run -R <repo>` with an app token that has only **Actions: write** fails: "Resource not accessible by integration (repository.defaultBranchRef)", because gh first reads the default branch (needs Contents) | Dispatch via REST: `gh api -X POST repos/<o>/<r>/actions/workflows/<file>/dispatches -f ref=main -f "inputs[k]=v"` |
| 52 | TypeScript | A nested package (platform-api `portal/`) typechecks locally using the **parent** repo's `node_modules/@types` (TypeScript walks up), then fails in the Docker build, which has no parent ("Cannot find name 'process'") | Declare every type package in the nested package itself; test-build it from an isolated copy |
| 53 | oauth2-proxy | With `provider = "oidc"` and an access token for a custom API scope, sign-in fails with HTTP 500: the ID token has no `groups` claim, so oauth2-proxy fetches it from the profile URL (Graph userinfo) with that access token, and Graph rejects it ("Invalid audience") | `skip_claims_from_profile_url = true` (groups unused). Parallel favicon logins then also log harmless `AADSTS501481 Code_Verifier does not match` |
| 54 | azurerm 4.x | Creating a storage account with `shared_access_key_enabled = false` fails after the account exists: the provider's "waiting for the Data Plane … Blob Service" check uses an account key (403 `KeyBasedAuthenticationNotPermitted`); the half-made account is then tainted | Provider `storage_use_azuread = true`, and give the applying identity Storage Blob Data Contributor (plus a short wait) before the account is created (`cluster/chat.tf`) |
| 55 | Terraform | A `-var` given after `-var-file` wins, so `wf-create-environment` passing `-var location=eastus` silently ignored `location` in `environments/<env>.tfvars` (docs offered it as the example override) | Pass `-var location=` only when the workflow input is set (default now empty) |
| 56 | GitHub Actions API | `GET /repos/{o}/{r}/actions/jobs/{id}/logs` returns 404 while the job is **in progress** and the full log once it has finished; there's no API for live log lines | The live view shows step status live and each job's log when it ends (`src/activity.ts`) |
| 57 | actionlint | actionlint 1.7.12 (newest, 2026-03) describes `actions/create-github-app-token@v3` with `app-id` required and no `client-id` (v3.3.0 added `client-id` and deprecated `app-id`), so `client-id:` fails lint ("missing input app-id") | Keep `@v3` (Node 24) with `app-id:` (the numeric App ID; a deprecation notice only) until actionlint learns `client-id` |
| 58 | Entra workload identity | A brand-new repo's federated credential can stay unknown to Entra for well over the API's 60 s propagation wait: 2026-11-03 `event-service-infra`'s first `azure/login` failed with AADSTS700213 90 s after creation, exact subject (a resumed scaffold 5 min later worked). Terraform already retried this; the login step didn't | v0.8.1: the shared `wf-*` workflows log in with a retrying step (OIDC token → `az login --federated-token`, up to 6 tries over ~5 min, only on AADSTS700213) instead of `azure/login` |
| 59 | Azure DevOps sign-in | An organization owned by a personal Microsoft account (Gmail-based), once connected to the Entra tenant, signs the owner out in a loop in the browser, and redirects the owner's `az` token (idp `live.com`, a guest in the tenant) to `/_signout` (HTTP 302) even though the identity is an organization member | Browser: private window, sign in at `aex.dev.azure.com/me` and pick the tenant directory. CLI: run `scripts/setup-azure-devops.sh` with a short-lived `ADO_PAT` (P12), revoke afterwards |
| 60 | Azure DevOps REST | `serviceprincipalentitlements` has no list GET (HTTP 405); a Graph `memberships` PUT with no body gets HTTP 411 (Length Required). The GitHub App install hands you to the new-pipeline wizard, which has no "all repositories" option (that's on GitHub's installation page) and isn't needed: the connection exists by then | List members via `vssps` `graph/serviceprincipals`; send an empty body on PUT; set repository access at `github.com/settings/installations` |
| 61 | Terraform azurerm backend | Terraform 1.10.5's backend treats `ARM_OIDC_REQUEST_URL` as GitHub's and GETs Azure DevOps' `System.OidcRequestUri` (HTTP 405 `githubAssertion`). Azure DevOps OIDC (`ado_pipeline_service_connection_id` / `ARM_ADO_PIPELINE_SERVICE_CONNECTION_ID`) is supported from 1.11.2 | Pipeline templates pin 1.11.4; state written by 1.11 needs ≥ 1.11 to read (rollback to GitHub workflows) |
| 62 | azuredevops provider | Parallel `azuredevops_pipeline_authorization` writes for the same resource (one permissions document per resource) fail at random with `TF400898: An Internal Error Occurred` | `provision-pipelines.yml` applies the app root with `-parallelism=1` |
| 63 | GitHub Actions | `workflow_dispatch` only works for workflow files present on the default branch (HTTP 404 "not found on the default branch"), even with `--ref develop` | Register new workflows on main with a one-file PR; runs then use the develop version and develop's OIDC subject |
| 64 | State storage / templates | Turning shared key off broke scaffolding: new apps are generated from the templates' **main**, which still pinned v0.8.1 (account-key backend) while the v0.8.2 pins were only on develop; first environment failed `KeyBasedAuthenticationNotPermitted` | Template pins that a live setting depends on go to main as a hotfix, not only to develop |
| 65 | Azure DevOps | First run in a new organization: a stage waited ~25 min for a hosted agent (one free parallel job); no check or approval was pending. `ado-pipeline.yml` shows stages, checkpoints and issues as `launchpad-cluster-apply` | Expect queueing on the free tier; inspect with `ado-pipeline.yml run_id=<id>` |
| 66 | Azure DevOps pipelines | Values named `*SECRET*` (`SECRET_NAMES`, set by `task.setvariable`, a `variables:` entry, or even an explicit `env:` mapping on an `AzureCLI@2` step) never reached the script, so Terraform got `Missing expression` for `var.secret_names` and the handover hit `unbound variable`; other names (`EFFECTIVE`, `RESOURCES`) were fine. Exact agent rule not confirmed | Pass such values through a file in `$(Agent.TempDirectory)`, or inline a compile-time parameter after validating it (`create-environment.yml`) |
| 67 | Azure DevOps permissions | Queuing a pipeline with `System.AccessToken` needs, for the project build service on that pipeline, **Queue builds** and, when runtime parameters are passed, **Edit queue build configuration**; both are denied by default and returned as HTTP **500** `TF215106` (not 403). `curl -f` hides the message | `azure-devops/app` grants both on `<app>-create-environment` only; the handover prints Azure DevOps' message |
| 68 | Azure DevOps permissions | platform-api (`launchpad-orchestrator`) got HTTP 500 `TF215106` "needs Edit queue build configuration" queuing `<app>-create-environment` with parameters, although it had Queue/View builds (same rule as 67, for a user identity) | `azure-devops/platform` grants it **ViewBuilds, QueueBuilds and EditPipelineQueueConfigurationPermission** on the project root folder (`azuredevops_build_folder_permissions.platform_api`). Found in the A5 live test, 2026-11-18 |
| 69 | Templates / pins | Azure DevOps callers copied from the templates' `develop` still pinned `v0.8.2`, which has no `pipelines/templates/`: queuing failed with HTTP 400 "Could not find /pipelines/templates/create-environment.yml … GitHub reported Not Found". Hand-pinning the app doesn't stick: a resumed scaffold re-copies the callers | Pin the templates' `develop` at a tag that has the templates (`v0.9.0-rc.7`, template PRs #4); new tags must reach the templates before apps are scaffolded in Azure DevOps mode |
| 70 | Pipeline scripts | `install-terraform.sh` failed intermittently with exit **141**: `terraform version \| head -1` under `pipefail`; `head` exits after one line and `terraform` dies of SIGPIPE if it is still writing. `az … \| grep -qx` checks had the same latent flaw (a found tag reported missing) | Never end a `pipefail` pipe with an early-exit reader: use `sed -n 1p`, or `grep -x … >/dev/null` (reads all input). Fixed in `pipelines/` and `wf-*.yml` |
| 71 | Azure DevOps pipelines | `deploy` (build of a requested commit) failed at *Resolve the commit* with exit 128 `fatal: could not read Username for 'https://github.com'`: the step ran `git fetch origin main`, but `checkout` removes its GitHub credential when it finishes (`persistCredentials` defaults to false) | Don't fetch after checkout; `fetchDepth: 0` already fetches every branch, so `origin/main` exists. If a later step must reach GitHub, set `persistCredentials: true` on that checkout. Found in the A5 live test |
| 72 | Azure DevOps / decommission | After `provision-pipelines destroy`, environment `<app>-ci` existed again (new id, created by `launchpad-cluster-apply`) ~2 s after Terraform deleted it: it had deleted environments **before** pipelines, and the re-creation coincided with deleting `<app>-build`, the only pipeline with a deployment job on ci (qa, not deployed by a build pipeline, stayed gone). Cause inferred from timing | `azuredevops_build_definition.app` `depends_on` the environments, so destroy removes the pipelines first. A first fix had the dependency the wrong way round; it still let `adolive-ci` come back, 2026-11-18. Delete a stray one: Project → Environments → `<app>-ci` → Delete. Found in the A5 live test |
| 73 | Azure DevOps (free tier) | A brand-new app's `<app>-create-environment ci` failed "image … never appeared in ACR" after 17 min: the organization runs **one job at a time**, scaffold had queued the first build and create-environment together, and create-environment got the agent while the build sat `notStarted` (it ran in 2 min once the agent was free). Earlier tests missed it because their image already existed | platform-api scaffold (Azure DevOps mode) waits for the first build before queuing ci. Anything else that queues two dependent runs must serialize them too, or buy parallel jobs. Found in the live cluster test (`adolive`), 2026-11-18 |
| 74 | Azure DevOps / scaffold | A stray environment `replace-me-app-name-ci` appeared while `adolive`'s pipelines were provisioned: `<app>-src` still had the template's unfilled `pipelines/build.yaml` (`appName: replace-me-app-name`), and **defining a pipeline makes Azure DevOps create the environments its YAML names** | platform-api scaffold (Azure DevOps mode) commits the filled callers to both repos before `provision-pipelines`; nothing runs on those pushes because `<app>-build` doesn't exist yet. Delete a stray one: Project → Environments |
| 75 | GitHub App / scaffold (GitHub pipelines) | `scaffold_service` with GitHub pipelines failed "GitHub App 5554586 has no installation on EclecticCurmudgeon (HTTP 404)": `launchpad-env-dispatcher` was installed on selected repos only, and once every one was deleted (all apps decommissioned) **GitHub removed the installation** (its app API listed none) | Owner reinstalled it on `launchpad-app-infra-template`, which is never deleted (P10 updated). Found in the backlog 19 live test, 2026-11-19 |
| 76 | Scaffold / templates | A repo created from a template gets the template's **default branch** (`main`); scaffold only replaced `pipelines/*.yaml` from `TEMPLATE_REF`. Testing the templates' `develop`, a GitHub-pipelines app ran `main`'s (v0.9.0) build, which named the image after the repo (`p2gh1`), and create-environment waited for `p2gh1-src` in vain | platform-api commits the templates' `.github/workflows/*` at `TEMPLATE_REF` too (launchpad-platform-api #13). In the cluster `TEMPLATE_REF` is `main`, so it never showed there. Found in the Phase 2 live test, 2026-11-19 |
| 77 | Release bump / Azure DevOps apps | `bump-platform-ref.sh` copied the templates' GitHub workflows into every app; an Azure DevOps app (no `.github/workflows`) would get them back and its pushes would also start failing GitHub builds. Latent since v0.9.0 (no Azure DevOps app had been bumped). It also replaced every `*.tf`, which would reset the new app-owned `custom.tf` | The script re-syncs GitHub workflows only where the app has them, and never touches `custom.tf` or `environments/` (Phase 2 T7, #56) |
| 78 | Terraform / module refactor | Moving an app's Terraform into `module "environment"` changes every address. `moved` blocks in the calling root (cross-package, Terraform 1.9.8) re-key state, including whole module calls with `count` | Verified on `p2up` (made on v0.9.0, bumped to v0.10.0-rc.2): plan-only showed 13 moves and `0 to add, 0 to change, 0 to destroy`; the apply re-keyed; the next plan said "No changes". Keep the `moved` blocks in the template while any pre-v0.10.0 app may exist |
| 79 | Dependencies / zod 4 | Upgrading zod 3 → 4 (npm advisory) changed the tool schemas the MCP SDK publishes: no top-level `additionalProperties: false`, integers get a `maximum`, a reused nested object is inlined instead of `$ref`. zod 4 also validates UUID version digits, so all-zero placeholder UUIDs fail `loadConfig` | Cosmetic for clients (verified against the live schemas, 2026-11-20). Test configs use v4-shaped UUIDs (`src/testing/config.ts`) |
| 80 | Templates / generated repos | GitHub copies **every** file of a template into a generated repo, so a template's own `.github/dependabot.yml` (target `develop`) or security workflow would land in every new app | platform-api deletes `TEMPLATE_ONLY_FILES` in scaffold's bootstrap commits and never copies `template-*.yml`; `bump-platform-ref.sh` skips them; the template jobs only run when `github.event.repository.is_template` (platform-api #19, verified on n5gh/n5ado) |
| 81 | Security scanning | `aquasecurity/trivy-action` tags were hijacked in March 2026, so a tag-pinned action is not trustworthy. checkov's first run on platform-infra reported 85 findings, mostly cost or network-isolation items for a POC. gitleaks flags `secretProviderClassName:` lines in gitops (the key contains "secret") | Scanners are release binaries checked against their sha256. checkov runs against `.checkov.baseline`, so only new findings fail (verified with a deliberately insecure resource). gitops `.gitleaks.toml` allowlists exactly that key |
| 82 | ArgoCD / App-of-Apps | An automated sync that would leave an Application with **no resources** is refused ("Skipping sync attempt …: auto-sync will wipe out all resources"). With the root app, destroying or decommissioning the **last** app left its Application and workloads running (G4 rehearsal, 2026-11-21; the ApplicationSet never hit this). | `syncPolicy.automated.allowEmpty: true` on `launchpad-apps-root` (`cluster/argocd.tf`). By hand until applied: `kubectl -n argocd delete application <app>-<env>` (its finalizer removes the workloads). |
| 83 | ArgoCD / ApplicationSet removal | Deleting an ApplicationSet normally garbage-collects its Applications, and their resources finalizer deletes the workloads. `kubectl delete applicationset … --cascade=orphan` removes only the owner reference; another manager (the root app) then adopts the Applications by name, keeping their UIDs and pods (G5, 2026-11-21: 5 pod UIDs and 2 Application UIDs unchanged). | Done once in v0.12.0 by an `apply-cluster.yml` step (removed in v0.15.0); reuse the pattern for any future ApplicationSet removal. |
| 84 | Plans vs live state | The evolution plan listed N2 (state storage hardening) as pending for a week after `scripts/bootstrap-platform.sh` had already applied it (2026-11-16): the plan was written as "Terraform, owner applies", but the state account can't be in Terraform (it holds Terraform's own backend), so the bootstrap script became its code. Check the live setting (`az storage account show`, `blob-service-properties show`, `az lock list`) before re-planning an item a plan calls open. |
| 85 | Jobs / concurrent decommission | Two `decommission_service` calls for the same app ran at once: both queued `<app>-destroy-environment` (Azure DevOps runs 91, 92 for `dn10t`); the first finished and deleted the app's pipelines, leaving run 92 stuck cancelling and the second job failed (teardown itself complete). Fixed in platform-api #39: scaffold/decommission refuse to start while any job of the app runs, and vice versa. Also: a `--no-push` `az acr build` validates a Dockerfile change without storing an image. |
| 86 | Key Vault / `ignore_changes = [value]` | Any update to an `azurerm_key_vault_secret` (e.g. adding `content_type` or tags for a checkov finding) writes a **new secret version with the value in state**. For secrets seeded with a placeholder and protected by `ignore_changes = [value]` (ArgoCD's `argocd-gitops-repo-*`, app named secrets, `db-connection-string`), that overwrites the real value with the placeholder. Only touch attributes of secrets whose value Terraform itself manages, or add the attribute to `ignore_changes` as well. |
| 87 | Terraform / helm provider 3 | After the provider upgrade (platform-infra #87) every `helm_release` shows as "update in-place" in the plan: `set`/`set_list`/`set_sensitive`/`postrender` go from empty to null, `upgrade_install = false` appears, and `metadata` becomes known after apply. No chart version and no values change; it is the provider 2 → 3 state format. The first apply runs one `helm upgrade` per release (new revision, identical manifests; oauth2-proxy uses an existing secret and no chart renders random values, so nothing restarts) and the diff then disappears | Applied with v0.14.0 (2026-11-23, Apply Cluster run 45237073722: 0 add, 13 change, 0 destroy); the next plan showed only the AKS drift (ledger 34). A Helm diff from now on is a real change |
| 88 | Terraform / azurerm 5 on AKS | azurerm 5 makes `node_provisioning_profile` required, and fills `default_node_pools = "Auto"` when it is omitted. The live cluster has `mode = Manual` and `defaultNodePools` unset (`az aks show --query nodeProvisioningProfile`). Without care, the first plan shows an AKS update for a field that only matters with node auto-provisioning | `cluster/main.tf` sets `mode = "Manual"` and ignores `node_provisioning_profile[0].default_node_pools` (2026-11-23). The develop plan then shows no azurerm 5 change on AKS |
| 89 | Terraform / kubernetes `_v1` resources | Moving the deprecated `kubernetes_*` resources to `kubernetes_*_v1` without touching the cluster: cross-type `moved` works only where the `_v1` resource implements state moves (namespace, role, role_binding, cluster_role_binding in provider 3.3–3.5); for secret, config_map, service_account and cluster_role Terraform rejects the move. Those use `removed { lifecycle { destroy = false } }` on the old address plus an `import` block at the new one. Import blocks fail a from-scratch apply (the object doesn't exist), so the migration file is deleted after it is applied | `cluster/migrate-kubernetes-v1.tf` (v0.15.0): develop plan run 45241960900: 6 import, 0 add, 11 change, 0 destroy = 7 moved + 6 forgotten + 6 imported, 10 one-time state-only updates (empty `labels`/`annotations` → null on the moved ones, `wait_for_service_account_token = true` on the imported secrets; secret `data` unchanged) and the AKS drift (ledger 34). Applied with v0.15.0 (Apply Cluster run 45306995462: 6 imported, 0 added, 11 changed, 0 destroyed); the file was then deleted |
| 90 | Terraform / AKS auto-upgrade | After AKS's first node upgrade it writes `upgrade_settings` (`max_surge = "10%"`, drain timeout 0, soak 0) onto the default node pool; with the block absent from config, every Plan Cluster then shows the AKS cluster updated in place to remove it | Declare the live values in `default_node_pool.upgrade_settings` (`cluster/main.tf`) |

---

## 12. How to verify things quickly

```fish
# Cluster and platform alive?
az aks get-credentials -g launchpad-rg -n launchpad-aks --overwrite-existing
kubectl get nodes
kubectl -n argocd get applications
kubectl -n launchpad-platform get pods
curl -s https://api.launchpad.grot.io/healthz

# An authenticated MCP call (the token never leaves the script)
# see docs/processes/connect-mcp-client.md; token: scripts/get-caller-token.sh

# What GitOps declares
gh api repos/EclecticCurmudgeon/launchpad-gitops/contents/applications -q '.[].name'

# platform-api locally
cd launchpad-platform-api; npm install; npm run typecheck; npm test

# Federated credentials on the app identity (cap 20)
az ad app federated-credential list --id (az ad app list --display-name launchpad-app-workflows --query '[0].appId' -o tsv) --query "[].name" -o tsv
```

---

## 13. Design decisions you should not re-litigate

* **GitOps with App-of-Apps and one shared chart**: one `application.yaml`
  per app environment, synced by the root Application; the renderer is a
  pure data merge, so no rendering service.
* **Per-app repos, Terraform in one versioned module**
  (`modules/app-environment`); each app pins a release and has its own
  state per environment.
* **Workload identity per app environment**; ArgoCD's repo credential is the
  deliberate exception (kubelet identity).
* **Repos stay on GitHub**; pipelines run in Azure DevOps by default, or
  GitHub Actions per app.
* **No rollback in `scaffold_service`**; resume by running it again, or
  decommission.
* **Manual admin consent and directory roles** are deliberate approval
  gates.
* **The ingress allowlist is open** (owner's decision).

---

## 15. Your first 30 minutes

1. Read `CLAUDE.md` (auto-loaded) and §1–§4 here.
2. `which az terraform kubectl helm gh node npm jq`; `gh auth status`;
   `az account show`.
3. In each repo: `git fetch && git status -sb`; work starts from
   `origin/develop` on a feature branch.
4. Check what's open: `gh pr list` in each repo, and §10.
5. Verify the platform is up (§12) before testing anything.
