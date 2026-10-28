# CLAUDE.md — Launchpad workspace (canonical copy)

You are working in **Launchpad**: a proof of concept agentic internal
developer platform on Azure + GitHub. Five sibling repos live under
`/home/grot/code/launchpad/`. This file is the canonical orientation; the
other repos' `CLAUDE.md` files and the workspace-root one point here.

## Read these first (in this order)

1. `launchpad-platform-infra/docs/architecture/08-claude-code-handoff.md` — full state, rules, gotchas, backlog. **Read before doing anything non-trivial.**
2. `launchpad-platform-infra/docs/architecture/07-requester-workflow-mcp-to-cloud.md` — MCP → API → tool calls → workflow.
3. `launchpad-platform-infra/docs/poc-demo-guide.md` — how to run the demo from scratch.
4. `launchpad-platform-infra/docs/architecture/06-build-status-and-handoff.md` — chronological status, kept current.

## The repos

| Repo | What it is |
|---|---|
| `launchpad-platform-infra` | Terraform foundation (AKS, ACR, ArgoCD, Key Vault), shared modules, shared Helm chart, all architecture docs |
| `launchpad-platform-api` | Node/TS MCP server + orchestrator (`scaffold_service`, `get_service_status`) |
| `launchpad-gitops` | ArgoCD ApplicationSet + `manifests/<app>/` folders |
| `launchpad-app-infra-template` | GitHub template → `<app>-infra` (per-app Terraform + `plan-apply.yml`) |
| `launchpad-dotnet-app-template` | GitHub template → `<app>-src` (.NET app + `build-push.yml`) |

## Non-negotiable working rules

* **Never `git push`** unless the user explicitly asks. Commit locally.
* **Automation first.** Prefer Terraform / CI / code over manual `az`/`kubectl`. If a manual step is unavoidable, isolate and document why.
* **User's shell is fish.** Give fish-valid commands (`set -x`, `(cmd)` substitution, no `VAR=x cmd`). Give both bash and fish when unsure.
* **When asking the user to do something, name the exact repo, location, and command.** Never be vague.
* **Document real-world gotchas** in the relevant repo's `docs/` and the ledger in the handoff doc. **Never write secrets** into docs.
* **Verify scripted edits** with `git diff`. Label inferences vs verified facts.
* **Don't expand scope silently.** Surface findings and ask before changing deployed behaviour.

## Quick facts

* GitHub owner: `EclecticCurmudgeon`. Region `eastus`.
* Identities: `launchpad-cluster-apply` (runs `apply-cluster.yml`), `launchpad-app-workflows` (generated repos' CI), `launchpad-orchestrator` (platform-api → Graph; Terraform-managed), `launchpad-platform-api` (resource app), `launchpad-agent-caller` (caller app). Don't mix them up.
* `scaffold_service` is a single long synchronous MCP call (8–27 min). No rollback; not re-runnable for a half-bootstrapped name.
* platform-api commands: `npm install`, `npm run typecheck`, `npm run dev`, `npm test`.
* Terraform gotchas: one `required_providers` per module; every declared var must be passed in CI even with `-target`.

## Current open issues (as of 2026-10-28)

1. ArgoCD Applications not syncing: **root cause found** (`oci://` scheme in the chart `repoURL`; ArgoCD 2.x needs it scheme-less). Fix in `cluster/argocd.tf` + `apply-cluster.yml`, not yet pushed/applied (handoff §9).
2. **Image name mismatch**: `build-push.yml` pushes `<app>-src`, chart pulls `<app>` — unfixed, needs user approval.
3. ACR `anonymous_pull_enabled = true` set in `cluster/main.tf`, not yet pushed/applied.
4. Seed script not confirmed run with real values; `npm install` / lockfile for `@azure/keyvault-secrets` unconfirmed.
5. Stale `.git/index.lock` files may exist (from a sandbox shell that could not delete): remove with `rm .git/index.lock` after confirming no git process is running.
