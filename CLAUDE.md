# CLAUDE.md — Launchpad workspace (canonical copy)

You are working in **Launchpad**: a proof of concept agentic internal
developer platform on Azure + GitHub. Five sibling repos live under
`/home/grot/code/launchpad/`. This file is the canonical orientation; the
other repos' `CLAUDE.md` files and the workspace-root one point here.

## Read these first (in this order)

0. `launchpad-platform-infra/docs/how-launchpad-works.md` — **the current end-to-end explanation (v2)**: parts, flows, security, glossary.
1. `launchpad-platform-infra/docs/architecture/08-claude-code-handoff.md` — full state, rules, gotchas, backlog. **Read before doing anything non-trivial.**
2. `launchpad-platform-infra/docs/evolution/09-phase6-readiness.md` — **the latest audit (2026-11-22)**: what is closed, what remains before any repo goes public. (The old #2, `architecture/07-requester-workflow-mcp-to-cloud.md`, describes the superseded v1 design; read it only for history.)
3. `launchpad-platform-infra/docs/poc-demo-guide.md` — how to run the demo from scratch.
4. `launchpad-platform-infra/docs/architecture/06-build-status-and-handoff.md` — chronological status, kept current.
5. `launchpad-platform-infra/docs/architecture/09-platform-v2-design.md` — **the accepted v2 design and build plan. Phase 1 (Edge) done 2026-10-30 (`docs/edge.md`); Phases 1–8 done; platform released as v0.9.0 (apps pinned; `docs/processes/release-platform.md`; Phase 4 = SQL/Service Bus/Redis, `11-phase4-plan.md`; Phase 4b = update an app, `12-phase4b-plan.md`; Phase 5 = portal + deploy, `13-phase5-plan.md`; Phase 6 = chat panel, `14-phase6-plan.md`; Phase 7 = live logs, apply gate, tidy-ups, `15-phase7-plan.md`; Phase 8 = app logs, costs, secrets, environment settings, admins group, `16-phase8-plan.md`). Platform at v0.11.0 (2026-11-20: App-of-Apps dual write, evolution Phase 4 G1–G2, `docs/evolution/08-phase4-plan.md`; Platform at **v0.13.0** (2026-11-23: Phase 6/7, API `BASE_DOMAIN`, deps refresh, .NET 10, concurrent-job guard). v0.12.0 (2026-11-21): evolution Phase 4 done, App-of-Apps live (root `launchpad-apps-root` replaced the ApplicationSet with no pod restart; `applications/` only, `manifests/` deleted)). v0.10.1 (2026-11-20): security checks, evolution N3–N5, `docs/processes/security-checks.md`; ledger 79–81. v0.10.0 (2026-11-19): shared environment module and per-app repo layout, evolution Phase 2; ledger 73–78. Phase 5 done 2026-11-20 (platform-api `docs/mcp-api/`, `skills/mcp-service/`). v0.9.0 (2026-11-18): Azure DevOps app pipelines.**
6. `launchpad-platform-infra/docs/evolution/README.md` — **platform evolution (Phase 1 audit, 2026-11-16)**: current state, Terraform duplication, target architecture (shared `app-environment` module, Azure DevOps pipelines with repos staying on GitHub, App-of-Apps), migration, public-readiness report, plan. **All evolution phases done (Phase 6/7 verification 2026-11-22, `09-phase6-readiness.md`).** Phase 3 A1–A3, A5 and A6 done (v0.9.0, 2026-11-18; each new app chooses Azure DevOps or GitHub (`pipelines`), default Azure DevOps: `docs/processes/app-pipelines-default.md`; A4 folded into Phase 2). Phase 2 done (v0.10.0, 2026-11-19): shared `modules/app-environment`, each app chooses its repo layout (`repoLayout`: split = `<app>-src` + `<app>-infra`, single = `<app>` with `infrastructure/`; `docs/processes/app-repo-layout.md`; plan `docs/evolution/07-phase2-plan.md`). No apps are deployed.**

## The repos

| Repo | What it is |
|---|---|
| `launchpad-platform-infra` | Terraform foundation (AKS, ACR, ArgoCD, Key Vault), shared modules, shared Helm chart, all architecture docs |
| `launchpad-platform-api` | The platform's one application: MCP tools (`/mcp`), the portal (`/portal`), chat (`/portal/api`) |
| `launchpad-gitops` | `applications/<app>/<env>/` (App-of-Apps: one `application.yaml` per instance, synced by the root app) + `platform/` |
| `launchpad-app-infra-template` | GitHub template → `<app>-infra` (per-app Terraform + create/promote/destroy environment workflows) |
| `launchpad-dotnet-app-template` | GitHub template → `<app>-src` (.NET app + `build-push.yml`) |

## Non-negotiable working rules

* **Never `git push`** unless the user explicitly asks. Commit locally.
* **Branches (since 2026-11-17):** every repo has a `develop` integration branch.
  Feature branches open PRs **into `develop`**; Claude reviews and merges its own
  PRs there. `main` changes only through one large develop → main PR the owner
  merges. Never push directly to `develop` or `main`. Things that read `main`
  (new apps from the templates, `bump-platform-ref.sh` unless `TEMPLATE_REF` is
  set, ArgoCD and workflow writes to `launchpad-gitops`) don't see `develop`.
* **Automation first.** Prefer Terraform / CI / code over manual `az`/`kubectl`. If a manual step is unavoidable, isolate and document why.
* **User's shell is fish.** Give fish-valid commands (`set -x`, `(cmd)` substitution, no `VAR=x cmd`). Give both bash and fish when unsure.
* **When asking the user to do something, name the exact repo, location, and command.** Never be vague.
* **Document real-world gotchas** in the relevant repo's `docs/` and the ledger in the handoff doc. **Never write secrets** into docs.
* **Verify scripted edits** with `git diff`. Label inferences vs verified facts.
* **Don't expand scope silently.** Surface findings and ask before changing deployed behaviour.
* **Every independent process has its own page in `docs/processes/`**, opening with a
  one-sentence summary, an executive summary (elevator pitch) and a workflow diagram, then
  run / automated-vs-manual / where things live / troubleshooting (template in
  `docs/processes/README.md`). **Anything not automated gets a prerequisite** in
  `docs/prerequisites.md` with exact steps, a verification check, and where the result is stored.

## Quick facts

* GitHub owner: `EclecticCurmudgeon`. Region `eastus`.
* Identities: `launchpad-cluster-apply` (runs `apply-cluster.yml`), `launchpad-app-workflows` (generated repos' CI), `launchpad-orchestrator` (platform-api → Graph; Terraform-managed), `launchpad-platform-api` (resource app), `launchpad-agent-caller` (caller app). Don't mix them up.
* Long operations (`scaffold_service`, environments, promote, deploy, update_service, decommission) return a **job id** at once; follow with `get_job` / `get_job_activity` or the portal Jobs page. Scaffold takes ~10 min; no rollback; not re-runnable for a half-bootstrapped name (decommission it first).
* platform-api commands: `npm install`, `npm run typecheck`, `npm run dev`, `npm test`.
* Terraform gotchas: one `required_providers` per module; every declared var must be passed in CI even with `-target`.

## Current open items (2026-11-23)

The list is in `docs/evolution/09-phase6-readiness.md` → "What remains":
publishing the four platform repos (D5 decided; the owner runs P13 as the very last step, after their own testing, so don't prompt for it), the no-reply commit address (S5, owner),
identifiers as variables (S4/R3), the two `import` blocks in
`cluster/entra-apps.tf` (R2), the Dependabot backlog (R1: don't merge the
major Terraform provider bumps as-is), the unversioned demo kit (R4). The
ingress allowlist is open on purpose (owner's decision); don't raise it.

## Resolved issues (history, as of 2026-10-29)

Resolved and verified 2026-10-28/29: ArgoCD sync, image name, missing
`db-connection-string`, Key Vault name `--`, federated-credential
propagation race, unseeded platform Key Vault, `npm install`. A freshly
scaffolded service deploys healthy end to end. See handoff §9.

Also done 2026-10-29: platform-api runs in **Key Vault mode** (`.env` holds no
secrets); the hand-made duplicate `launchpad-orchestrator` (`3b6cbf1a…`) was
deleted (restorable from Entra's deleted items for 30 days); the stale
`launchpad-acr-helm` secret was removed. An MCP call (`get_service_status`) works in
Key Vault mode.

1. Caller tokens: `scripts/get-caller-token.sh` (Terraform-managed secret in KV). The old
   hand-made caller secret (`be51e0c6…`) is gone (checked 2026-11-01); both API Entra apps
   are Terraform-managed since Phase 7 (`cluster/entra-apps.tf`).
2. `decommission_service` MCP tool: **verified** 2026-10-29 by fully removing `inventory-service` (repos, RG, vault purged, credentials, GitOps folder), including an idempotent re-run after a transient Graph 409.
3. Module-read access moved from the expiring `PLATFORM_INFRA_READ_TOKEN` PAT to the
   `launchpad-module-reader` GitHub App (2026-10-29). platform-api's own `GITHUB_TOKEN`
   is still a classic PAT (no expiry); an app can't reliably create repos in a personal
   account, so that stays until/unless the owner becomes an org.
4. Leftover `.git/objects/*/tmp_obj_*` files from the old sandbox are harmless; `git gc` expires them. (Stale lock files were removed 2026-10-29.)
