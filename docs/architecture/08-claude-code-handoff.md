# Claude Code handoff — everything needed to continue without the original chat

**Written:** 2026-10-28, at the point the work moved from a Cowork chat
session to Claude Code for faster iteration.
**Audience:** a fresh Claude Code session (or a human) with *no memory of the
chat that produced this project*. It is intentionally verbose. Skim the
table of contents, read §1–§4 fully, then use the rest as reference.

If you read only one thing: §1 (state in 90 seconds), §3 (rules of
engagement) and §9 (the open issue).

---

## Contents

1. [State in 90 seconds](#1-state-in-90-seconds)
2. [Workspace layout and the five repos](#2-workspace-layout-and-the-five-repos)
3. [Rules of engagement (user preferences and constraints)](#3-rules-of-engagement-user-preferences-and-constraints)
4. [Environment and tooling quirks](#4-environment-and-tooling-quirks)
5. [Name catalog: identities, resources, variables](#5-name-catalog-identities-resources-variables)
6. [Secrets: where each one lives](#6-secrets-where-each-one-lives)
7. [Git state and what to push](#7-git-state-and-what-to-push)
8. [Document map](#8-document-map)
9. [The open issue: ArgoCD Applications not syncing](#9-the-open-issue-argocd-applications-not-syncing)
10. [Prioritized backlog](#10-prioritized-backlog)
11. [Consolidated gotcha ledger](#11-consolidated-gotcha-ledger)
12. [How to verify things quickly](#12-how-to-verify-things-quickly)
13. [Design decisions you should not re-litigate](#13-design-decisions-you-should-not-re-litigate)
14. [Glossary](#14-glossary)
15. [Your first 30 minutes in Claude Code](#15-your-first-30-minutes-in-claude-code)

---

## 1. State in 90 seconds

> **Current (2026-11-23): platform v0.13.0 on `main` (Phase 6/7, API `BASE_DOMAIN`, deps refresh, .NET 10, job guard), every evolution phase done.** Publishing the repos (P13) is the owner's last step, after their own testing.
> ArgoCD deploys apps through the root Application `launchpad-apps-root`, which
> syncs `launchpad-gitops/applications/<app>/<env>/application.yaml`
> (App-of-Apps; the ApplicationSet and `manifests/` are gone; ledger 82–83).
> Phase 6/7 re-ran the security audit: no secrets in any ref, state storage
> hardened, 0 npm advisories. What remains (identifiers, commit address,
> Dependabot backlog, two `import` blocks, the unversioned demo kit) is in
> [`../evolution/09-phase6-readiness.md`](../evolution/09-phase6-readiness.md). No apps are deployed.
>
> **Earlier (2026-11-19): platform v0.10.0 (evolution Phase 2).** Every app
> environment's Terraform is the shared `modules/app-environment`; an app's
> infrastructure folder is a thin `main.tf`, an app-owned `custom.tf` and
> `environments/`. Each app chooses its repo layout (`split` = `<app>-src` +
> `<app>-infra`, default; `single` = `<app>` with `infrastructure/`;
> [`../processes/app-repo-layout.md`](../processes/app-repo-layout.md)) and its
> pipelines (Azure DevOps default, or GitHub Actions). Gotchas: ledger 73–78.
> Plan and live results: [`../evolution/07-phase2-plan.md`](../evolution/07-phase2-plan.md).
>
> **Earlier (2026-11-18): platform v0.9.0.** Apps pin the tag and the templates' `main`
> pins it. v0.9.0 adds Azure DevOps app pipelines with repos staying on GitHub
> (evolution Phase 3 A1–A3 and A5; [`../evolution/06-implementation-plan.md`](../evolution/06-implementation-plan.md)).
> platform-api in the cluster has the Azure DevOps settings (`cluster/platform-api.tf`),
> and new apps get Azure DevOps pipelines by default; switching to GitHub:
> [`../processes/app-pipelines-default.md`](../processes/app-pipelines-default.md). No apps are deployed: event-service and
> orders-service were moved to v0.9.0, verified healthy, then decommissioned.
> Recent gotchas are ledger 61–72 (§11). The rest of this section is the original
> 2026-10-28 snapshot.

**What this is.** "Launchpad": a proof of concept of an *agentic internal
developer platform* on Azure + GitHub. An MCP-capable agent calls one tool,
`scaffold_service`, with an app name and the Azure resources it needs
(`storage`, `keyvault`), and the platform creates: a source repo (from a .NET
template) with an image built into ACR; an infra repo (from a Terraform
template) whose pipeline provisions a per-app resource group, managed
identity, and the requested resources; and a GitOps commit that makes
ArgoCD deploy the app via one shared Helm chart. Auth to the platform is
Entra ID service-to-service. Real-world context and rationale:
[`01-project-context.md`](./01-project-context.md); one-minute pitch:
[`00-executive-summary.md`](./00-executive-summary.md).

**What works (proven against real Azure/GitHub):**

* Foundation applied by GitHub Actions: AKS, ACR (Standard), ArgoCD (Helm),
  Secrets Store CSI driver, platform Key Vault, Terraform-managed
  `launchpad-orchestrator` app + secret, CSI-sourced ArgoCD git credential.
  ArgoCD pods are healthy.
* Shared Helm chart published to ACR (`launchpad-app-chart:0.1.0`).
* `scaffold_service` ran end to end twice (`orders-service` with
  storage+keyvault; `catalog-service` with storage) via MCP Inspector.
* `platform-api` can hydrate its secrets from Key Vault (code written;
  end-to-end start in KV mode is **unverified**).

**What does not work / is unverified:**

* ~~ArgoCD Applications do not reach Synced/Healthy~~ **Fixed and
  verified 2026-10-28** (plus the image-name and missing-secret bugs it
  uncovered) — §9.
* ~~Image name mismatch~~ (workflow pushes `<app>-src`, chart pulled
  `<app>`) — **fixed 2026-10-28**: the chart now pulls `<app>-src` (§9).
* ACR `anonymous_pull_enabled = true` — **applied 2026-10-28**.
* `seed-platform-secrets.sh` has not been confirmed run with real values.
* Live demo via a real agent (not Inspector): not done.
* `npm install` of `@azure/keyvault-secrets` / lockfile: not confirmed.

**What was just produced** (docs only, this session): executive summary,
system overview, requester-workflow doc (07), standalone POC demo guide
(`../poc-demo-guide.md`), this handoff, and `CLAUDE.md` files.

---

## 2. Workspace layout and the five repos

On the user's machine (Linux, **fish** shell): `/home/grot/code/launchpad/`
containing five sibling git repos. (From the old Cowork device bridge the
same folder is `~/mnt/code/launchpad/`.) GitHub owner: **EclecticCurmudgeon**.

| Repo | Role | Language / tech | Key paths |
|---|---|---|---|
| `launchpad-platform-infra` | Foundation. AKS + ACR + ArgoCD + Key Vault + orchestrator identity; shared Terraform modules; shared Helm chart; **all architecture docs** | Terraform (azurerm, azuread, kubernetes, helm, time, random), Helm, bash, GitHub Actions | `cluster/*.tf`, `modules/{storage,keyvault}`, `chart/`, `scripts/seed-platform-secrets.sh`, `.github/workflows/apply-cluster.yml`, `docs/` |
| `launchpad-platform-api` | The orchestrator + MCP server (the "brain") | Node ≥20, TypeScript ESM, Express, `@modelcontextprotocol/sdk`, Octokit, jose, zod, libsodium, js-yaml, jszip, `@azure/identity`, `@azure/keyvault-secrets` | `src/orchestrator.ts`, `src/mcp/**`, `src/auth/entraAuth.ts`, `src/github/templates.ts`, `src/azure/*`, `src/gitops/*`, `src/config.ts` |
| `launchpad-gitops` | Desired state: `manifests/<app>/{values,instance}.yaml` (the ApplicationSet that watches it is in `cluster/argocd.tf`) | YAML | `manifests/`, `platform/`, `docs/` |
| `launchpad-app-infra-template` | GitHub *template repo* copied to `<app>-infra`: per-app Terraform + `plan-apply.yml` | Terraform, Actions | `main.tf`, `.github/workflows/plan-apply.yml`, `docs/` |
| `launchpad-dotnet-app-template` | GitHub *template repo* copied to `<app>-src`: minimal .NET app, Dockerfile, `descriptor.yaml`, `build-push.yml` | .NET, Docker, Actions | `src/`, `Dockerfile`, `descriptor.yaml`, `.github/workflows/build-push.yml` |

Data flow between them: [`04-repository-map.md`](./04-repository-map.md) and
[`07-…md`](./07-requester-workflow-mcp-to-cloud.md).

Generated at runtime (not in the workspace unless cloned): `<app>-src`,
`<app>-infra` under the same GitHub owner.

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
4. **Git: commit locally; never push unless explicitly asked.** The user
   pushes from their own terminal. Do not run `git push`.
5. **Docs keep real-world gotchas, generically, with no secrets.** Every
   hard-won lesson goes into the relevant repo's `docs/` (and the ledger in
   §11). Never write tokens, secrets, or client secrets into docs.
6. **Verbose is fine for documentation** (the user asked for "extremely
   verbose" handoff material). For chat replies, be short and outcome-first.
7. **Say what is verified vs inferred.** The user has been burned by
   plausible-but-wrong guidance (wrong identity named; bash given to a fish
   user; a Python line-match bug that duplicated a line). Verify edits with
   a diff or a re-read; label inferences.
8. **No unrequested scope.** The user tabled the ArgoCD sync issue to do
   docs first; don't silently expand scope. Surface findings (like the
   image-name mismatch) and ask before changing deployed behaviour.
9. **Commit message trailers** (when the harness provides them) — follow
   the harness's attribution instruction.

---

## 4. Environment and tooling quirks

### 4.1 The old Cowork device bridge (why the project is moving)

The previous session ran in a cloud sandbox with a *bridge shell*
(`mcp__remote-devices__device_bash`) into the user's computer. Limits found:

* **No `gh`, `kubectl`, `az`, `terraform` in the bridge shell.** The user
  ran those from their own terminal and pasted output. In Claude Code on
  the user's real machine, those tools should exist — **check with
  `which az terraform kubectl helm gh node npm`**.
* **Outbound blocks:** npm registry returned 403 and SSH (port 22) was
  blocked from the bridge. In a normal Claude Code session these should not
  apply; if `npm install` fails, that's the cause of the original
  "`npm install` not done" note.
* **File deletion was disabled** in the bridge by default. Side effect:
  `git status` (which takes `.git/index.lock` briefly) left stale
  zero-byte `index.lock` files that it could not unlink. As of 2026-10-28
  these exist in `launchpad-platform-api`, `launchpad-platform-infra`,
  `launchpad-app-infra-template` (`.git/index.lock`). **First action in any
  repo before committing:** if `git commit` complains about
  `index.lock`, confirm no git process is running and `rm .git/index.lock`.
  Prefer `git --no-optional-locks status` going forward.
* A **stray `launchpad-app-chart-0.1.0.tgz`** sits untracked in
  `launchpad-app-infra-template/` (a `helm package` output in the wrong
  directory). The real one belongs to `launchpad-platform-infra/chart/`.
  Delete it from the template repo; never commit it.

### 4.2 Things that bit us repeatedly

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

---

## 5. Name catalog: identities, resources, variables

### 5.1 Entra app registrations — never confuse these

| Display name | Purpose | Auth mechanism | Created by | Notes |
|---|---|---|---|---|
| `launchpad-cluster-apply` | The identity `apply-cluster.yml` logs in as | GitHub OIDC federated credential on `launchpad-platform-infra` `main` | by hand (one-time) | Azure RBAC: Contributor + User Access Administrator (subscription), Storage Blob Data Contributor (state SA). **Plus Entra directory role Application Administrator** (Graph ops in `identity.tf`). I (the earlier assistant) once named `launchpad-app-workflows` here by mistake — wrong. |
| `launchpad-app-workflows` | Shared identity for every generated repo's CI (`build-push.yml`, `plan-apply.yml`) | One OIDC federated credential **per generated repo**, created by `scaffold_service` via Graph | by hand (one-time); credentials by code | RBAC: AcrPush (ACR), Contributor + User Access Administrator (subscription), Storage Blob Data Contributor (app state SA). Cap: 20 federated credentials. |
| `launchpad-orchestrator` | platform-api's own identity for calling Microsoft Graph | Client secret (in platform Key Vault) | **Terraform** (`cluster/identity.tf`) | Needs admin-consented `Application.ReadWrite.OwnedBy` (manual gate) and is made **owner** of `launchpad-app-workflows` (so `app-workflows` must pre-exist). Secret rotates every 180 days (`time_rotating`). |
| `launchpad-platform-api` | The *resource* (audience) callers get tokens for | n/a (resource app) | by hand | Identifier URI `api://<tenant-id>/launchpad-platform-api` |
| `launchpad-agent-caller` | A *caller* app (the agent/Inspector) | client credentials | by hand | Its appId goes in `PLATFORM_API_ALLOWED_CLIENTS` |

### 5.2 Azure resources (typical names; suffixes vary)

* `launchpad-rg` — resource group for cluster stuff.
* `launchpad-aks` — AKS (2 × Standard_B2s, OIDC issuer + workload identity enabled, Key Vault CSI add-on).
* `launchpadacr<suffix>` (e.g. `launchpadacrk3ms0a`) — ACR, **Standard** SKU; chart at `oci://<login-server>/helm`.
* `launchpad-platform-kv…` — platform Key Vault (RBAC mode).
* `launchpad-tfstate-rg` + a storage account (`launchpadtfstate…`) with containers `cluster` (platform state) and `tfstate` (per-app state `<app>.tfstate`). The cluster and app state may live in different accounts in the user's tenant — check `gh variable list -R EclecticCurmudgeon/launchpad-platform-infra`.
* Per app (created by `<app>-infra`): a resource group, a user-assigned managed identity with a federated identity credential for `system:serviceaccount:<ns>:<sa>`, optional storage account and Key Vault with RBAC for the identity.

### 5.3 GitHub Actions variables

* On `launchpad-platform-infra` (8): `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `TF_BACKEND_RESOURCE_GROUP`, `TF_BACKEND_STORAGE_ACCOUNT`, `TF_BACKEND_CONTAINER`, `PLATFORM_KEYVAULT_READER_OBJECT_ID`, `GITOPS_REPO_URL`.
* On each generated `<app>-src`: `ACR_NAME`, `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` (set by platform-api).
* On each generated `<app>-infra`: `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `TF_STATE_RG`, `TF_STATE_SA`, `TF_STATE_CONTAINER`, `MODULE_READER_APP_ID`; secret `MODULE_READER_PRIVATE_KEY` (set by platform-api; replaced the `PLATFORM_INFRA_READ_TOKEN` PAT secret on 2026-10-29).

### 5.4 Kubernetes

Namespaces: `argocd`, one per app (= app name). ArgoCD Secret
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

## 7. Git state and what to push

State after the 2026-10-28 documentation session (verify with
`git --no-optional-locks status -sb` in each repo). All commits below are
**local only — nothing was pushed**:

| Repo | Branch status | Notes |
|---|---|---|
| `launchpad-platform-infra` | ahead 1 (`85d3d47`) | New docs: 07, 08, `poc-demo-guide.md`, `CLAUDE.md`, README/06/runbook updates. Earlier commits (through `57a2100`) were already pushed. |
| `launchpad-platform-api` | **ahead 8** | Includes Key Vault hydration (`b68dffb`) + `CLAUDE.md`. Needs `package-lock.json` refresh after `npm install`. |
| `launchpad-gitops` | **ahead 8** | Docs updates (`99d0562` etc.) + `CLAUDE.md`. |
| `launchpad-app-infra-template` | **ahead 2** | Includes the `enabled_resources` quoting fix and the RBAC doc; the quoting fix **must be pushed** for generated repos to pick it up if not already. Stray untracked `launchpad-app-chart-0.1.0.tgz` — delete it. |
| `launchpad-dotnet-app-template` | ahead 1 | `CLAUDE.md` only. |

Stale lock files: the old sandbox shell could not delete files, so git left
`index.lock`, `HEAD.lock` and `objects/maintenance.lock` behind. They were
**renamed** to `*.stale-<timestamp>` inside each repo's `.git/` (harmless,
safe to delete) so your own git commands work. Some zero-byte
`.git/objects/*/tmp_obj_*` files may also remain; `git gc` or manual
deletion cleans them. If any git command still reports a lock, confirm no
git process is running and remove that lock file.

Pushing is the user's call (§3.4). Ask before pushing; the user may say
"push everything".

---

## 8. Document map

Inside `launchpad-platform-infra/docs/`:

| Doc | Read when |
|---|---|
| `architecture/00-executive-summary.md` | Explaining the project in a minute |
| `architecture/00-system-overview.md` | Non-technical walkthrough with diagrams |
| `architecture/01-project-context.md` | Why this exists (real org problem) |
| `architecture/02-production-target-architecture.md` | What the real thing looks like at scale |
| `architecture/03-poc-architecture.md` | What was simplified for the POC |
| `architecture/04-repository-map.md` | Repo ownership & data flow |
| `architecture/05-identity-and-security.md` | Workload Identity + Entra auth chain |
| `architecture/06-build-status-and-handoff.md` | Chronological build status & known issues (kept updated) |
| `architecture/07-requester-workflow-mcp-to-cloud.md` | **MCP → API → tool calls → workflow in depth, with diagrams** |
| `architecture/08-claude-code-handoff.md` | This file |
| `architecture/09-platform-v2-design.md` | **Accepted v2 design (2026-10-29):** hosted platform, Traefik + Cloudflare ingress, multi-environment apps, update-an-app, SQL/Service Bus/Redis, portal + chat; phased build plan |
| `poc-demo-guide.md` | **Run the demo from scratch, from anywhere** |
| `runbook.md` | Older terse order of operations (superseded by the demo guide where they differ) |
| `cluster.md`, `modules.md`, `chart.md`, `secrets.md` | Component references |

Other repos' `docs/`: platform-api (`architecture, auth, local-dev, scaffold`),
gitops (`applicationset, bootstrap, instance-metadata`), app-infra-template
(`architecture, identity, terraform, workflow`), dotnet template
(`descriptor, local-dev, workflow`). The Claude *project* "Agentic Platform
Engineering" also holds five design docs (production target design, master
roadmap, golden-path scope, ArgoCD/Helm rendering design, POC/MVP demo plan).

---

## 9. The open issue: ArgoCD Applications not syncing

**Symptom (user's words: "still fucked"):** after `scaffold_service`, the
ApplicationSet produces Applications for `orders-service`/`catalog-service`
but they never become Synced/Healthy and no pods exist in those namespaces.
User explicitly tabled it; they will want it solved once docs/handoff are
done.

**Already fixed on the way (don't redo):** ArgoCD git credential (now
CSI-from-KV); OCI Helm credential bug (workaround: anonymous ACR pull);
CSI SPC shape/param bugs; missing placeholder KV secrets; Terraform
provider/variable bugs.

### Diagnosis (2026-10-28, from a live run of the sequence below)

**Root cause (verified):** the chart source's `repoURL` was
`oci://<acr>/helm`. ArgoCD is **v2.12.6**, which only uses OCI mode when
the repo has `enableOCI` or the repoURL has **no scheme**
(`reposerver/repository/repository.go`:
`repo.EnableOCI || helm.IsHelmOciRepo(repo.Repo)`). So repo-server ran
`helm pull --repo oci://… launchpad-app-chart` (classic mode) and Helm
failed with "not a valid chart repository … object required". The
hand-made `launchpad-acr-helm` secret (url = bare domain) never matched,
because `repository` secrets match exactly; only `repo-creds` match by
prefix. The earlier "upstream ArgoCD credentials bug" conclusion was a
misdiagnosis.

Hypothesis results: **H1 confirmed** (anon pull off; anonymous pull → 401).
**H2 ruled out** (git generator works, `GetGitDirectories OK`). **H3
confirmed** (ACR has only `*-src` image repos). H4/H5 untestable until the
pull works. H6 fine. Also found: a third app `my-service`, and the stale
`launchpad-acr-helm` secret that `launchpad-gitops/docs/bootstrap.md` said
was removed.

**Fix (local, uncommitted at time of writing):**
`cluster/argocd.tf` now owns the ApplicationSet (`extraObjects` on the ArgoCD
Helm release, scheme-less `repoURL: <acr>/helm` + `chart:`, new var
`app_chart_version`); `cluster/main.tf` sets `anonymous_pull_enabled = true`;
`apply-cluster.yml` deletes the old hand-applied `launchpad-apps` once
(only if not labelled `managed-by=Helm`) before stage 2. `launchpad-gitops`'s
`applicationset.yaml` became a reference copy (removed 2026-11-20) and `docs/bootstrap.md`
documents the real cause. H3 still needs its own fix (§10 P0.3).

**Result (verified live after the apply, same day):** the migration step
deleted the old object, Helm recreated it, repo-server switched to
`helm pull oci://…/helm/launchpad-app-chart` (succeeds), and all three
Applications went **Synced**. Pods then exposed two app-level bugs:

* **H3 confirmed:** `catalog-service` `ImagePullBackOff` on
  `<acr>/catalog-service:<sha>`. Every tag the values ask for exists under
  `<app>-src`. **Fix:** the platform side now pulls `<app>-src`. A new
  `sourceRepoName()` in `launchpad-platform-api/src/gitops/renderer.ts` names
  both the source repo and the image, with a unit test
  (`renderer.test.ts`). The three `launchpad-gitops/manifests/*/values.yaml`
  were corrected. The template contract (`build-push.yml`) is unchanged.
* **H7 (new):** `orders-service`/`my-service` stuck `ContainerCreating`,
  `FailedMount` → `SecretNotFound` for `db-connection-string`. The vault
  answered 404, not 403, so workload identity + RBAC work. The renderer
  always mounts that one secret (MVP), but nothing created it. **Fix:**
  `modules/keyvault` (tag **v0.1.1**) creates a placeholder with
  `ignore_changes = [value]`, after granting the deploying identity
  (`launchpad-app-workflows`) Key Vault Secrets Officer on that vault plus
  a 30 s `time_sleep`. `launchpad-app-infra-template` pins v0.1.1 and
  declares the `time` provider. Existing `orders-service-infra` and
  `my-service-infra` need the same bump and a `plan-apply` re-run
  (`apply=true`, same inputs as their last run).

**Final state (verified live, 2026-10-28):** both infra repos bumped to
v0.1.1 and re-applied (`3 added, 0 changed, 0 destroyed` each). All three
Applications are **Synced / Healthy**, with pods Running/ready on
`<app>-src` images, and `db-connection-string` mounted in the keyvault apps.
**§9 is closed.** Still to do: scaffold a new service to prove the fixed
scaffold path end to end, and remove the unused hand-made
`launchpad-acr-helm` secret.

### Re-scaffold verification (2026-10-29)

A brand-new `inventory-service` (storage + keyvault) was scaffolded through
MCP to prove the fixed path. It took four attempts. Each failure was a new,
real bug, fixed before the next attempt; leftovers were torn down each time
(repos, RG, federated credentials, state blob):

1. **Key Vault name `inventory--kv-…` → `VaultNameNotValid`.** The template
   built `${substr(app_name, 0, 10)}-kv`, and a hyphen at position 10 gives
   `--`. Fixed with `trimsuffix(…, "-")` in
   `launchpad-app-infra-template/main.tf` (existing apps' names unchanged).
2. **First build's Azure login failed `AADSTS700213`** although the
   credential's subject matched exactly: created 15 s before the login, not
   yet propagated. Fixed: `ensureFederatedCredentialForRepo` waits 60 s
   after creating/updating a credential
   (`launchpad-platform-api/src/azure/federatedCredentials.ts`).
3. **Module download failed: "Invalid username or token".** The
   `PLATFORM_INFRA_READ_TOKEN` fine-grained PAT expired mid-session (it
   worked at 00:17 UTC, 401 at 00:31). Regenerated; updated in `.env`, the
   platform Key Vault, and the Actions secret of every existing
   `<app>-infra` repo (each holds its own copy).
4. **Success** in ~8 min: `inventory-service` Synced/Healthy, pod Running on
   `inventory-service-src:<sha>`, vault `inventory-kv-<suffix>`,
   `db-connection-string` mounted.

Also found and fixed during this work:

* **ArgoCD's live gitops credential was the old hand-made Secret**
  (`launchpad-gitops-repo`, created 2026-09-29, has a `type` key and no CSI
  owner reference). The vault still held placeholders, so a CSI resync
  after that Secret was deleted would have broken git access. The vault is
  now seeded with the same working values.
* **The vault was never seeded** (`github-token`, `platform-infra-read-token`
  missing). Now seeded from the working `.env` values, via a temporary
  Key Vault Secrets Officer grant that was removed afterwards.
* **Two Entra apps both named `launchpad-orchestrator`.** The hand-made one
  (`3b6cbf1a…`, in `.env`) had admin consent; the Terraform-managed one
  (`1fc6dd62…`, in the vault) did not. Consent is now granted for the
  Terraform one too. Both own `launchpad-app-workflows`. The hand-made one
  should be deleted once platform-api runs in Key Vault mode.
* `npm install` done; `package-lock.json` now includes
  `@azure/keyvault-secrets`.
* Afterwards: platform-api switched to **Key Vault mode** (`AZURE_KEY_VAULT_URI`
  set, secret fields blank) and starts cleanly; the old orchestrator app and the
  stale `launchpad-acr-helm` secret were deleted. Gotcha: `.env` had **no**
  `AZURE_KEY_VAULT_URI=` line at all, so a `sed` replace silently did nothing;
  append the line if it's missing.

### Hypotheses (original list, kept for reference)

* **H1 — ACR anonymous pull not enabled.** `cluster/main.tf` still has
  `anonymous_pull_enabled = false` (step 1 of 2). Fix: set `true`, commit,
  push, run *Apply Cluster Infrastructure*. Verify:
  `az acr show -n $ACR_NAME --query "{sku:sku.name,anon:anonymousPullEnabled}"`.
* **H2 — ArgoCD git credential still the placeholder.** The seed script
  needs real values for `argocd-gitops-repo-username/password`. Verify:
  `kubectl describe applicationset launchpad-apps -n argocd` → `Status.Conditions`
  contains `authentication required`? Or
  `kubectl logs -n argocd deploy/argocd-repo-server | tail`.
* **H3 — Image name mismatch (certain, but a later failure).** Workflow
  `IMAGE_NAME = github.event.repository.name` → `orders-service-src`;
  `buildChartValues` uses `<ACR>/<app>` → `orders-service`. Pods will
  `ImagePullBackOff`. Verify: `az acr repository list -n $ACR_NAME -o tsv`.
  Fix proposal: make `build-push.yml` strip the `-src` suffix (or use an
  `APP_NAME` repo variable set by `setRepoVariable`), then re-scaffold. Needs
  user approval since it changes the template contract and invalidates
  existing generated repos.
* **H4 — Chart version/location.** ApplicationSet `targetRevision` must
  equal a pushed chart tag; `repoURL` shape `oci://<login-server>/helm` with
  `chart: launchpad-app-chart` (not `path:`). Verify:
  `helm pull oci://$ACR_LOGIN_SERVER/helm/launchpad-app-chart --version 0.1.0`
  works **after** `helm registry logout`.
* **H5 — Chart template errors with the rendered values** (e.g. missing
  ServiceAccount annotation values, SPC `objects`). Verify:
  `helm template x oci://… -f <values.yaml from gitops>` locally.
* **H6 — ApplicationSet/`goTemplate` issues** (`missingkey=error`): verify
  `kubectl get applicationset launchpad-apps -n argocd -o yaml` events.

### Diagnostic sequence (fish-safe)

```fish
kubectl get applicationset,applications -n argocd
kubectl describe applicationset launchpad-apps -n argocd | tail -40
kubectl describe application orders-service -n argocd | tail -60
kubectl logs -n argocd deploy/argocd-repo-server --tail=100
kubectl logs -n argocd deploy/argocd-applicationset-controller --tail=100
kubectl get secret launchpad-gitops-repo -n argocd -o jsonpath='{.data.url}' | base64 -d; echo
kubectl get pods -n orders-service
kubectl get events -n orders-service --sort-by=.lastTimestamp | tail -20
```

Interpretation: `authentication required` / `repository not found` → H2.
`failed to pull chart` / `unauthorized` / `not found` → H1/H4. Application
`Synced` but pod `ImagePullBackOff` / `ErrImagePull` → H3. Pod
`ContainerCreating` with a CSI mount error → app identity / Key Vault RBAC
(see `launchpad-app-infra-template/docs/identity.md` debugging checklist).

---

## 10. Backlog (rewritten 2026-11-02, Phase 8)

The original numbered items keep their numbers so older references still
resolve.

**Open**

* **13. Federated-credential cap.** Each app repo needs a credential on
  `launchpad-app-workflows`; Azure allows 20, so about 10 apps (two repos
  each). Owner (2026-11-02): fine for the POC. Options when needed:
  pattern-matching ("flexible") federated credentials, or several identities.
* **14 (part). More resource types.** Owner (2026-11-02): not now, to keep
  testing costs down.
* **App log history.** Logs are live-only (decision G1); Azure Container
  Insights would add searchable history (paid).
* **NetworkPolicy enforcement.** The chart can render default-deny policies,
  but the cluster runs no policy engine (decision N1 of Phase 2); needs
  Cilium/Calico.
* **Backups.** None in the POC (owner, Phase 4b).
* **Node pool size.** 2 small nodes (owner: resize only on scheduling
  problems); settings caps (3 pods, 1 CPU / 1Gi) reflect it.
* **19. Choose pipelines per app: done 2026-11-19** (launchpad-platform-api #8).
  `scaffold_service` takes `pipelines` (`azure-devops` | `github`), the portal's New
  app form shows it, and `new_app_pipelines` is only the default. `list_apps`,
  `get_service_status` and the portal show each app's pipelines. Live-tested
  with one app of each kind, both torn down (the GitHub one found ledger 75).
* **20. `create_environment` targets an exact build: done 2026-11-19**
  (launchpad-platform-api, `imageTag`: a commit of `<app>-src` main, checked
  and expanded to the full SHA like `deploy`'s `commit`).

**Done** (where)

| # | Item | Done in |
|---|---|---|
| 1-5 | Demo unblockers (ACR pull, seeding, image name, ArgoCD sync, npm install) | 2026-10-28/29, §9 |
| 6 | Real agent demo: `scripts/get-caller-token.sh`, MCP over `api.launchpad.grot.io` | Phase 2 |
| 7 | Live ArgoCD status | Phase 4b (in-cluster read) |
| 8 | Async jobs for long operations (`get_job`) | Phase 3 |
| 9 | Scaffold resume (run `scaffold_service` again) | Phase 8 |
| 10 | platform-api in AKS with workload identity | Phase 2 |
| 11 | GitHub Apps where possible; PAT stays (personal account) | Phase 3, decided Phase 7 |
| 12 | Per-user sign-in (portal, Entra, user token checked by the API) | Phase 5 |
| 14 | Named secrets; region at scaffold | Phase 8 |
| 15 | Apply Cluster gate (apply only the reviewed plan) | Phase 7 |
| 16 | Update an app (resources follow `descriptor.yaml`) | Phase 4b |
| 17 | Deploy a version to ci on demand | Phase 5 |
| 18 | Promote creates a missing target | Phase 5 |
| — | Live operation view; namespaces deleted with environments; Entra apps in Terraform | Phase 7 |
| — | App logs, cost view, environment Kubernetes settings, GitHub Actions on Node 24 | Phase 8 |

---

## 11. Consolidated gotcha ledger

(Earlier numbered list, 8 items, lives in [`06-…md`](./06-build-status-and-handoff.md#known-issues-already-found-and-fixed-dont-rediscover-these); this ledger adds the infra/CI ones and cross-references.)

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
| 83 | ArgoCD / ApplicationSet removal | Deleting an ApplicationSet normally garbage-collects its Applications, and their resources finalizer deletes the workloads. `kubectl delete applicationset … --cascade=orphan` removes only the owner reference; another manager (the root app) then adopts the Applications by name, keeping their UIDs and pods (G5, 2026-11-21: 5 pod UIDs and 2 Application UIDs unchanged). | `apply-cluster.yml` hand-off step. |
| 84 | Plans vs live state | The evolution plan listed N2 (state storage hardening) as pending for a week after `scripts/bootstrap-platform.sh` had already applied it (2026-11-16): the plan was written as "Terraform, owner applies", but the state account can't be in Terraform (it holds Terraform's own backend), so the bootstrap script became its code. Check the live setting (`az storage account show`, `blob-service-properties show`, `az lock list`) before re-planning an item a plan calls open. |
| 85 | Jobs / concurrent decommission | Two `decommission_service` calls for the same app ran at once: both queued `<app>-destroy-environment` (Azure DevOps runs 91, 92 for `dn10t`); the first finished and deleted the app's pipelines, leaving run 92 stuck cancelling and the second job failed (teardown itself complete). Fixed in platform-api #39: scaffold/decommission refuse to start while any job of the app runs, and vice versa. Also: a `--no-push` `az acr build` validates a Dockerfile change without storing an image. |
| 86 | Key Vault / `ignore_changes = [value]` | Any update to an `azurerm_key_vault_secret` (e.g. adding `content_type` or tags for a checkov finding) writes a **new secret version with the value in state**. For secrets seeded with a placeholder and protected by `ignore_changes = [value]` (ArgoCD's `argocd-gitops-repo-*`, app named secrets, `db-connection-string`), that overwrites the real value with the placeholder. Only touch attributes of secrets whose value Terraform itself manages, or add the attribute to `ignore_changes` as well. |
| 87 | Terraform / helm provider 3 | After the provider upgrade (platform-infra #87) every `helm_release` shows as "update in-place" in the plan: `set`/`set_list`/`set_sensitive`/`postrender` go from empty to null, `upgrade_install = false` appears, and `metadata` becomes known after apply. No chart version and no values change; it is the provider 2 → 3 state format. The first apply runs one `helm upgrade` per release (new revision, identical manifests; oauth2-proxy uses an existing secret and no chart renders random values, so nothing restarts) and the diff then disappears | Expected once in the first cluster apply after #87 reaches main (develop plan run 45186430671, 2026-11-23: 0 add, 14 change, 0 destroy = 5 Helm releases, 6 Key Vault `content_type` (#88, ledger 86), chat storage soft delete, ConfigMap `BASE_DOMAIN` until v0.13.0 is applied, AKS drift (ledger 34)). Anything beyond that in a Helm diff is a real change |
| 88 | Terraform / azurerm 5 on AKS | azurerm 5 makes `node_provisioning_profile` required, and fills `default_node_pools = "Auto"` when it is omitted. The live cluster has `mode = Manual` and `defaultNodePools` unset (`az aks show --query nodeProvisioningProfile`). Without care, the first plan shows an AKS update for a field that only matters with node auto-provisioning | `cluster/main.tf` sets `mode = "Manual"` and ignores `node_provisioning_profile[0].default_node_pools` (2026-11-23). The develop plan then shows no azurerm 5 change on AKS |

---

## 12. How to verify things quickly

```fish
# Is the foundation alive?
az aks get-credentials -g launchpad-rg -n launchpad-aks --overwrite-existing
kubectl get nodes
kubectl get pods -n argocd
kubectl get pods -n kube-system -l app=secrets-store-csi-driver

# Is the chart pullable anonymously?
helm registry logout <acr-login-server>
helm pull oci://<acr-login-server>/helm/launchpad-app-chart --version 0.1.0

# Can the API start and auth?
cd launchpad-platform-api; npm run typecheck; npm run dev
curl -s http://localhost:3000/healthz

# What did the GitOps repo declare?
git -C ../launchpad-gitops pull; ls ../launchpad-gitops/manifests

# What federated credentials exist (20 cap)?
az ad app federated-credential list --id <APP_AZURE_CLIENT_ID> --query "[].name" -o tsv
```

Unit-level: `npm test` in platform-api (Node test runner, `src/**/*.test.ts`;
at the time of writing there are few or no tests — the renderer is pure and
the best first target).

---

## 13. Design decisions you should not re-litigate

(Rationale lives in `01`–`05`; stated briefly so you don't waste time.)

* **GitOps via ApplicationSet + one shared chart** instead of per-app charts
  or a rendering service: the renderer is pure data-merge, so no service is
  needed. Chart per component list (`components[]`) covers
  frontend/middleware/backend shapes.
* **Per-app Terraform in a generated infra repo** (not a central monolith):
  isolation, ownership, and the pipeline-as-product story.
* **Workload Identity per app** (not shared kubelet identity): per-app
  isolation was the promise of the design; ArgoCD is the sole exception
  (shared cluster infra) and uses kubelet identity deliberately.
* **Service-to-service auth only for the MVP.**
* **A stored client secret for the orchestrator** is a deliberate,
  documented exception, to be removed by hosting platform-api in AKS.
* **No rollback in `scaffold_service`** is a deliberate MVP simplification.
* **Manual admin consent / directory role** are deliberate approval gates.

---

## 14. Glossary

* **MCP** — Model Context Protocol. Standard for agents to call tools.
* **Streamable HTTP** — MCP transport over HTTP POST/GET with an
  `mcp-session-id` header.
* **IDP** — internal developer platform.
* **Golden path** — the paved, supported way to build/deploy a service.
* **Descriptor** — `descriptor.yaml` in `<app>-src`: `app`, `resources`, `port`.
* **Instance** — one deployed app, = a `manifests/<app>/` folder.
* **ApplicationSet** — ArgoCD generator that creates one Application per
  GitOps folder.
* **Workload Identity** — AKS feature: pod's ServiceAccount token exchanged
  for an Azure AD token via federated credential.
* **CSI Secrets Store** — mounts Key Vault secrets as files / syncs to K8s Secrets.
* **OIDC federation (GitHub→Azure)** — Actions job presents a signed token;
  Entra trusts it by exact `sub`; no stored secret.

---

## 15. Your first 30 minutes in Claude Code

1. `cd /home/grot/code/launchpad` and read `CLAUDE.md` (auto-loaded).
2. `which az terraform kubectl helm gh node npm jq` — note what's missing.
3. For each repo: `git --no-optional-locks status -sb`; clear stale `.git/index.lock`
   only if no git process is running.
4. Read this file's §3 again. Then ask the user which to do first:
   the P0 list (§10) is the proposed order.
5. If asked to fix the image-name bug (H3): change
   `launchpad-dotnet-app-template/.github/workflows/build-push.yml` so the
   image is named `<app>` (strip `-src`), update that repo's
   `docs/workflow.md`/`descriptor.md`, add a note to the gotcha ledger and
   `06-…md`, commit locally in that repo, tell the user to push it and to
   delete/re-scaffold existing services.
6. Keep `06-build-status-and-handoff.md` updated as the live status
   document; keep this file for stable facts.
