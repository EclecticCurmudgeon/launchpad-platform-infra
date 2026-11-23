# 9. Phase 6: verification and final readiness report

> **In one sentence:** the 2026-11-16 audit re-run against platform v0.12.0
> on 2026-11-22: no secrets in any repo or ref, the high findings are closed
> except the deliberately open allowlist, and what still stands between the
> repos and public release is parameterizing a few personal identifiers and
> clearing the Dependabot backlog.

## Executive summary

Every structural move of the evolution brief is live: the shared
`app-environment` Terraform module and per-app repo layout (v0.10.0), Azure
DevOps pipelines with repos on GitHub (v0.9.0), App-of-Apps GitOps (v0.12.0),
CI security checks in every repo (v0.10.1) and the MCP/API docs and skill.
This re-audit repeats the original checks ([05](05-public-readiness.md)).
gitleaks 8.30.1 over **every ref** of all five repos (698 commits) finds
nothing, and so does each repo's CI scan of `main` and `develop`. Terraform
state storage now has versioning, soft delete, TLS 1.2, no shared-key access
and a delete lock. platform-api and the portal have 0 npm advisories. Nothing
blocks the platform working; publishing any repo still needs the owner's
decision (D5) and the clean-ups in [What remains](#what-remains).

## Method (2026-11-22, read-only)

| Check | How | Result |
|---|---|---|
| Secrets, history | gitleaks 8.30.1 (the CI version, sha256-checked) with `--log-opts=--all` over every ref of the five repos; `gitleaks dir` over the local demo kit folder | 0 findings (infra 261 commits, api 89, gitops 217, infra template 70, .NET template 61) |
| Secrets, CI | latest **Security checks** / **Template security checks** run on `main` and `develop` of each repo (full-history gitleaks, tflint, checkov, actionlint) | all green (main runs after the v0.12.0 merge, 2026-11-21) |
| State storage | `az storage account show`, `blob-service-properties show`, `az lock list` on `launchpad-tfstate-rg` | all targets met (S2) |
| Dependencies | `npm audit --omit=dev` in platform-api and `portal/` | 0 / 0 |
| Identifiers | `git grep` counts on `HEAD` of `develop` for GUIDs, the tenant and subscription IDs, the domain, `/32` addresses, registry, state account and owner names | see S4 |
| Branch protection, visibility | `gh api repos/.../branches/main/protection`, repo `visibility` | still unavailable on private repos; all five private |
| Commit metadata | author address domains, all refs | see S5 |
| Open PRs | `gh pr list` per repo | 24 Dependabot PRs (R1) |
| Docs | grep of living docs for `manifests/`, ApplicationSet, stale versions; prerequisite statuses | fixed in this change (see [Phase 7](#phase-7-handoff-docs)) |

No value is reproduced here; findings name files and settings only.

## Original findings, then and now

| # | Finding (2026-11-16) | Severity then | Now (2026-11-22) |
|---|---|---|---|
| S1 | Ingress allowlist open to `0.0.0.0/0` | High | **Accepted by the owner**: kept open on purpose for the POC. Every surface still requires Entra sign-in or a token, except the demo apps' own endpoints. `scripts/allow-my-ip.sh` narrows it in one step when wanted. |
| S2 | State storage: no versioning or soft delete, TLS 1.0, shared key, no lock | High | **Closed.** Versioning on; blob and container soft delete 30 days; TLS 1.2; shared-key access off; public blob access off; `CanNotDelete` lock `launchpad-state-no-delete`. Enforced by `scripts/bootstrap-platform.sh` (2026-11-16, commit 99edc48), which is the state account's code (Terraform can't create its own backend). This was plan item N2. |
| S3 | 12 npm advisories in platform-api | High | **Closed** (N3, platform-api #15): 0 advisories in the API and the portal. |
| S4 | Tenant-specific identifiers in tracked files | Medium | **Reduced, still open.** Tenant and subscription IDs: 0 occurrences in all repos (they come from variables). The `/32` examples are the documentation range `203.0.113.0/24`. What remains: the domain (platform-infra 89, mostly docs; api 8; gitops 2), the owner name (platform-infra 63, templates 13 + 5: mostly reusable-workflow `uses:` lines and pipeline `resources`, which must be literal), two Entra object IDs in `cluster/entra-apps.tf` `import` blocks (R2). All other GUIDs are Microsoft's fixed IDs (Graph, Azure DevOps, the AKS Entra server, a role template) or placeholders. |
| S5 | Personal email in commit metadata | Medium | **Open, owner action.** Commits made from this workstation still use the personal address (gitops 19 of 217; others 33–181); merges made on GitHub use the no-reply address. D6 recommended switching future commits to the no-reply address and keeping history. |
| S6 | No branch protection, no automated scanning | Medium | **Scanning closed** (N5, v0.10.1): gitleaks, Dependabot, tflint, checkov, Trivy, actionlint ([security checks](../../processes/security-checks.md)); 85 existing checkov findings baselined and triaged. **Branch protection still unavailable** on private repos ("Upgrade to GitHub Pro or make this repository public"); the develop/main split is a convention. |
| S7 | `.gitignore` gaps; classic PAT; stale `applicationset.yaml` | Low | `.gitignore` and the stale file **closed** (N4). The classic PAT is **unchanged** (platform-api's `github-token`; a GitHub App can't create repos in a personal account). |

## New findings

### R1. Dependabot backlog: 24 open major-version PRs

**Medium (maintenance).** Dependabot (added in N5) has opened 24 PRs into
`develop`, all major versions, none merged:

| Repo | PRs | Risk |
|---|---|---|
| platform-infra | 7 Terraform providers (azurerm 4→5 in `cluster`, `azure-devops/platform`, `modules/keyvault`; azuread 2→3, helm 2→3, kubernetes 2→3), js-yaml 4→5 in `tools/render-values` | **High for the providers**: azurerm 5 and helm 3 change resource schemas used by the cluster and every app environment. Each needs its own branch, a Plan Cluster on `main` and the owner's apply, and a module release for apps. Not to be merged as-is. |
| platform-api | 11 (TypeScript 7, React, Vite plugin, jose 6, Octokit 22, `@types/node` 26, node 26-alpine, js-yaml 5, an npm group) | Medium: typecheck, 63 tests, the portal build and a deployed smoke test cover them; can be done in develop PRs. |
| infra template | azurerm 4→5 | High: goes with the platform-infra provider upgrade. |
| .NET template | .NET 8→11 images, SqlClient 7, StackExchange.Redis 3 | Medium: changes every new app's runtime; needs a scaffold live test. |

**Progress (2026-11-22, in develop):**

| Done | Where |
|---|---|
| platform-api and portal: all 11 (incl. TypeScript 7, React 19 + Vite 8, jose 6, Octokit 22, js-yaml 5, node:26-alpine); tests, local smoke test, `--no-push` image build | platform-api #38 |
| renderer js-yaml 5: rendered files byte-identical | platform-infra #84 |
| .NET template: **.NET 10 LTS** (not 11 STS; .NET 8 support ended 2026-11-10), live-tested with sql, servicebus, redis, keyvault on a throwaway app | .NET template #29 |
| Still open: the 7 Terraform provider majors + the infra template's azurerm 5 (each needs a cluster plan and owner apply), SqlClient 7 and StackExchange.Redis 3 (each needs a passwordless-auth live test) | commented on each PR |

Original recommendation: a dedicated "dependency refresh" phase. Do the npm and .NET
ones first (no cluster impact), then the Terraform providers one at a time,
each with a cluster plan the owner applies. Until then, configure Dependabot
to ignore major versions for the Terraform providers, so the list only shows
actionable updates.

### R2. `import` blocks with this tenant's object IDs

**Low (portability).** `cluster/entra-apps.tf` has two `import` blocks that
name the existing `launchpad-platform-api` and `launchpad-agent-caller`
applications by object ID. The imports happened in Phase 7, so the blocks do
nothing on this tenant; on a fresh tenant the plan fails because the objects
don't exist. Removing them changes nothing in this tenant's plan (Terraform
ignores an `import` block once the address is in state). **Fixed** in
platform-infra #82 (develop): the blocks are gone; the next Plan Cluster on
`main` should show no change from it.

### R3. The domain is hard-coded in platform-api's source

**Low (portability, part of S4).** `src/environments.ts` (`BASE_DOMAIN`),
`src/orchestrator.ts`, two MCP tool descriptions and the chat system prompt
spell out `launchpad.<domain>`. Platform-infra already has it as a variable
(`base_domain`, default in `cluster/variables.tf`; pipeline/workflow input
`BASE_DOMAIN`). **Fixed** in develop: platform-api #37 adds a required
`BASE_DOMAIN` setting (no domain left in `src/`; `tools.md` uses
`launchpad.example.com`), and platform-infra passes `var.base_domain` into the
`platform-api-config` ConfigMap. **Deploy order:** the ConfigMap change must be
applied (Plan + Apply Cluster) before platform-api's next develop→main merge
deploys, or the new pod fails its config check (the old one keeps serving).

### R4. The demo kit isn't under version control

**Low.** `~/code/launchpad/launchpad-demo-kit` (presentation, script,
executive brief, user guide; last changed 2026-11-03) is a plain folder, not
a repo, and predates Azure DevOps pipelines, repo layouts, App-of-Apps and the
v2 portal features since v0.7.0. It was scanned (no secrets) but not changed.
The maintained demo procedure is [`poc-demo-guide.md`](../../poc-demo-guide.md),
updated in this change.

## Publication security review (2026-11-22)

Done before D5, for what changes when a repo is public:

| Risk | Finding |
|---|---|
| Fork PRs running workflows with secrets or Azure access | none: every `pull_request` workflow has `permissions: contents: read` and no `secrets.*`; no `pull_request_target`/`workflow_run`; no self-hosted runners |
| OIDC trust reachable from a fork | none: `launchpad-cluster-apply` trusts `refs/heads/main` and `develop`, `launchpad-app-workflows` trusts platform-api `main` and the Azure DevOps service connection, the orchestrator only the cluster service account |
| Personal data in history | no real IP addresses (only `203.0.113.0/24` examples); owner name and personal email only as commit author (S5/D6) |
| Generated app repos | created `private: true` (platform-api `src/github/templates.ts`) |
| Secrets in any ref | none (gitleaks, above) |

## What remains

| Item | Needed for | Who |
|---|---|---|
| D5 **decided 2026-11-22**: platform-infra, platform-api and both templates public; gitops and generated app repos private. Run `scripts/publish-repos.sh --apply` (prerequisite P13: visibility, secret scanning + push protection, branch protection, fork-PR approval) | publication | **owner runs it as the very last step**, after their own verification and testing (2026-11-23). Visibility changes are outward-facing; Claude's tooling refuses them |
| S5: set the no-reply address for future commits on this workstation: `git config --global user.email <id>+EclecticCurmudgeon@users.noreply.github.com` (the ID is shown at github.com/settings/emails) | publication | owner |
| R3 ✅ in develop (API `BASE_DOMAIN`). S4 **accepted 2026-11-22**: the remaining domain/owner values are this deployment's defaults (`cluster/variables.tf`, workflow/pipeline inputs, docs), which a fork overrides; the domain is public DNS and none is a credential | — | — |
| R2: remove the two `import` blocks | fresh-tenant bootstrap | **done in develop** (platform-infra PR after #81); reaches main with the next develop→main PR; Plan Cluster should show no change |
| R1: dependency refresh: npm, renderer and .NET 10 ✅ in develop; Terraform providers, SqlClient 7, Redis 3 remain | staying current | Claude (PRs); owner applies cluster plans |
| After publishing: turn on GitHub secret scanning, push protection and branch protection | public repos | owner (repository settings) |
| Demo kit (R4): refresh it, version it, or retire it in favour of the demo guide | demos | owner decides |
| 85 baselined checkov findings | hardening beyond the POC | owner decides scope ([security checks](../../processes/security-checks.md)) |

### Repository readiness

| Repo | Ready for public? | Blocking items |
|---|---|---|
| `launchpad-platform-infra` | **Yes** | publish with P13; S5 is a privacy choice, not a blocker |
| `launchpad-platform-api` | **Yes** | publish with P13 |
| `launchpad-app-infra-template` | **Yes** (P13) | owner name only in `uses:`/`resources` lines, which point at the public platform repo by design |
| `launchpad-dotnet-app-template` | **Yes** (P13) | as above |
| `launchpad-gitops` | **Keep private** | security: a public map of every app's hostnames, identities and Key Vault names while the ingress allowlist is open |
| generated app repos | **Keep private** | per-app identifiers |

No visibility was changed.

## Phase 7: handoff docs

Updated to the implemented state in the same change: `how-launchpad-works.md`
(v0.12.0, the security-checks layer), `poc-demo-guide.md` (pipeline and repo
layout choices, the App-of-Apps record, prerequisites P0–P12, allowlist note),
`prerequisites.md` (P11 done), `processes/publish-chart.md` and
`processes/portal.md` (chart version and troubleshooting after App-of-Apps),
`architecture/README.md`, the evolution README and plan, `CLAUDE.md`, the
handoff ledger and the build status. In other repos: platform-api `README.md`
and the .NET template's `docs/workflow.md` still named the ApplicationSet.
