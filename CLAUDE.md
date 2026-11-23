# CLAUDE.md — Launchpad workspace (canonical copy)

You are working in **Launchpad**: a proof of concept agentic internal
developer platform on Azure + GitHub. Five sibling repos live under
`/home/grot/code/launchpad/`. This file is the canonical orientation; the
other repos' `CLAUDE.md` files and the workspace-root one point here.

## Read these first (in this order)

1. `docs/how-launchpad-works.md`: how Launchpad works today (parts, flows, security, glossary).
2. `docs/architecture/08-claude-code-handoff.md`: current state, rules, quirks, backlog and the gotcha ledger. **Read before doing anything non-trivial.**
3. `docs/README.md`: the map of everything else (processes, patterns, reference). History (v1, the v2 build plans, the evolution audit, the build log) is in `docs/archive/`; read it only for background.

Paths are relative to `launchpad-platform-infra/`.

## Current state (2026-11-23)

* **v0.14.0 is live on `main`** in every repo and applied to the cluster (azurerm 5, azuread/kubernetes/helm 3, checkov fixes, SqlClient 7 + Redis 3 in the .NET template).
* **v0.15.0 is tagged and live-tested** (kubernetes `_v1` resources, app storage soft delete, ApplicationSet hand-off step removed); it reaches `main` through the open develop → main PRs.
* No apps are deployed.
* Release history: `docs/processes/release-platform.md` and the git tags.

## The repos

| Repo | What it is |
|---|---|
| `launchpad-platform-infra` | Terraform foundation (AKS, ACR, ArgoCD, Key Vault), shared modules, shared Helm chart, all architecture docs |
| `launchpad-platform-api` | The platform's one application: MCP tools (`/mcp`), the portal (`/portal`), chat (`/portal/api`) |
| `launchpad-gitops` | `applications/<app>/<env>/` (App-of-Apps: one `application.yaml` per instance, synced by the root app) + `platform/` |
| `launchpad-app-infra-template` | GitHub template → the app's Terraform root (calls `modules/app-environment`) and its environment pipeline callers; `<app>-infra` (split layout) or `infrastructure/` in `<app>` (single) |
| `launchpad-dotnet-app-template` | GitHub template → the app's code: .NET app, Dockerfile, build pipeline callers; `<app>-src` (split) or `<app>` (single) |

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

## Open items

The backlog is handoff §10. Standing owner decisions:

* **Publishing the four platform repos (P13) is the owner's very last step**, after their own verification and testing. Don't prompt for it.
* The ingress allowlist is open on purpose. Don't raise it.
* platform-api's `GITHUB_TOKEN` is a classic PAT on purpose (a GitHub App can't reliably create repos in a personal account).
