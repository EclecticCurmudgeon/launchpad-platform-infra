# Launchpad — Architecture & Project Context

This directory is the handoff document. If you're picking this project up
cold — a new computer, a new team member, or just yourself after time
away — read these in order. Together they're meant to be self-contained:
you shouldn't need access to anything outside this git repo (and the four
sibling repos it references by name) to understand what this project is,
why it's built the way it is, and what state it's actually in.

**Start with [`../how-launchpad-works.md`](../how-launchpad-works.md)**: the
current end-to-end explanation (platform v2), with diagrams. The numbered
documents below are the original (v1) context and design; `09`-`15` are the
v2 design and its phase plans with live results; `08` holds the gotcha
ledger.

Not technical, or just need the five-minute version first? Start with
these two instead of the numbered list below:

- **[`00-executive-summary.md`](./00-executive-summary.md)** — the
  elevator pitch: what problem this solves and why it matters, in about
  a minute.
- **[`00-system-overview.md`](./00-system-overview.md)** — what the
  system does and how a new service actually gets created, with
  diagrams, deliberately without the implementation detail the numbered
  docs below get into.

The full technical picture, in order:

1. **[`01-project-context.md`](./01-project-context.md)** — the real
   organizational problem this whole effort exists to solve, and the
   decisions that shaped everything downstream.
2. **[`02-production-target-architecture.md`](./02-production-target-architecture.md)**
   — the validated design for the *actual* organization's platform, at
   real scale. This project (Launchpad) is a proof of concept for this,
   not a separate design.
3. **[`03-poc-architecture.md`](./03-poc-architecture.md)** — how the
   production design was paired down into a runnable demo, and why each
   simplification was judged safe to make.
4. **[`04-repository-map.md`](./04-repository-map.md)** — every repo,
   what it owns, and exactly how data and control flow between them at
   bootstrap time.
5. **[`05-identity-and-security.md`](./05-identity-and-security.md)** —
   the Azure Workload Identity chain and Entra ID auth model end to end,
   pulled together in one place since it spans four different repos.
6. **[`06-build-status-and-handoff.md`](./06-build-status-and-handoff.md)**
   — exactly what's built, what's validated, what's still untested against
   real Azure/GitHub, and what to do next. Read this one last, and read it
   again every time you come back to this project.

## Running it, and continuing the work

* **[`07-requester-workflow-mcp-to-cloud.md`](./07-requester-workflow-mcp-to-cloud.md)**
  — the focused, diagram-heavy walkthrough of one request: MCP transport and
  session, Entra auth, tool contracts, every `scaffold_service` step, polling
  and timeouts, the asynchronous ArgoCD tail, failure modes and cleanup.
* **[`../poc-demo-guide.md`](../poc-demo-guide.md)** — complete, self-contained
  instructions to stand up the POC from scratch on any machine and run the live
  demo (with a talk track), reset it, and tear it down.
* **[`08-claude-code-handoff.md`](./08-claude-code-handoff.md)** — everything a
  fresh Claude Code session (or person) needs: current state, rules of
  engagement, environment quirks, name catalog, secrets map, the open ArgoCD
  issue with a diagnostic plan, prioritized backlog, gotcha ledger.
* Each repo also has a `CLAUDE.md`; the canonical one is
  `launchpad-platform-infra/CLAUDE.md`.

## Where the rest of the documentation lives

This directory is the *map*. The *detail* for any one piece lives beside
the code it describes:

- `launchpad-platform-infra/docs/` (this repo, one level up) — the
  cluster, modules, and chart, plus `runbook.md`, the full step-by-step
  sequence to actually run the demo.
- `launchpad-dotnet-app-template/docs/`, `launchpad-app-infra-template/docs/`
  — the two per-app templates.
- `launchpad-gitops/docs/` — the App-of-Apps layout (`applications/<app>/<env>/`) and instance-metadata shape.
- `launchpad-platform-api/docs/` — the orchestrator and MCP server.

This project also has a set of design documents in the user's Claude
project ("Agentic Platform Engineering") covering the *real* organization's
current golden path and the production-scale target design in more depth
than is reproduced here. If you have access to that project, it's the
canonical source for the production-architecture material this directory
summarizes. If you don't, `02-production-target-architecture.md` carries
enough of that material forward that nothing here depends on it.
