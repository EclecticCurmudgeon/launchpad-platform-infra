# Platform evolution: Phase 1 discovery and architecture audit

> **Status 2026-11-22: all phases done.** Phases 2–5 are live (v0.9.0–v0.12.0);
> Phase 6/7 re-ran this audit and refreshed the handoff docs:
> [09 Phase 6 readiness report](./09-phase6-readiness.md). The text below is the
> original 2026-11-16 audit, kept as written.

Read-only audit of Launchpad as of 2026-11-16 (platform release **v0.8.1**),
done before any of the evolution brief's structural changes. Nothing deployed
was changed to produce these documents.

**In one paragraph:** Launchpad already centralizes most of its logic: shared
GitHub workflows, Terraform modules and one Helm chart, all pinned per app by
release tag. The remaining duplication is the ~300-line per-app Terraform root
(`main.tf` and friends) copied into every `<app>-infra` repo, plus the thin
workflow callers. The brief's four structural moves (a shared
`app-environment` Terraform module, Azure DevOps pipelines replacing GitHub
Actions while every repo stays on GitHub, App-of-Apps GitOps, and
public-release hardening) are all feasible
without recreating any Azure resource. The Terraform move is a state-address
migration that `moved` blocks handle; the GitOps move is an ownership hand-over
of existing ArgoCD Applications. No committed secrets were found in any of the
five repos, current tree or history. Two security issues need action now: the
ingress allowlist has been open to the whole internet since 2026-11-03, and the
Terraform state storage has no soft delete, versioning or lock.

## The documents

| # | Document | Brief deliverable |
|---|---|---|
| 1 | [Current state](./01-current-state.md) | Current-state architecture, repository dependency map, existing workflows |
| 2 | [Terraform duplication analysis](./02-terraform-duplication.md) | Terraform duplication analysis |
| 3 | [Target architecture](./03-target-architecture.md) | Proposed target architecture |
| 4 | [Migration and compatibility](./04-migration-compatibility.md) | Migration and compatibility analysis |
| 5 | [Public readiness and security](./05-public-readiness.md) | Public-readiness security report |
| 6 | [Implementation plan](./06-implementation-plan.md) | Prioritized plan, manual-intervention requirements |
| 7 | [Phase 2 plan](./07-phase2-plan.md) | Shared environment module + per-app repo layout (split or single), v0.10.0 |
| 8 | [Phase 4 plan](./08-phase4-plan.md) | GitOps App-of-Apps: per-instance `application.yaml`, dual write, cut-over G4–G6 |
| 9 | [Phase 6 readiness report](./09-phase6-readiness.md) | Verification: audit re-run, gitleaks over every ref, final readiness, what remains |

## Decisions needed from the owner

| # | Decision | Recommendation | Blocks |
|---|---|---|---|
| D1 | Close the ingress allowlist (open to `0.0.0.0/0` since the 2026-11-03 dry run) | Restore it now (commands in [05 §S1](./05-public-readiness.md#s1-ingress-allowlist-open-to-the-internet)). **Decided: stays open on purpose for the POC** | nothing |
| D2 | Harden Terraform state storage: blob versioning, soft delete, TLS 1.2, delete lock | Yes, before any state migration ([05 §S2](./05-public-readiness.md#s2-terraform-state-storage-has-no-recovery-and-weak-transport-settings)) | Phase 2 migration of existing apps. **Done 2026-11-16** by `scripts/bootstrap-platform.sh` (verified 2026-11-22, [09](./09-phase6-readiness.md)) |
| D3 | Consolidate each app's two GitHub repos into one | Optional and independent of the pipeline move (repos stay on GitHub either way). Owner previously said infra is "sourced and tagged separately"; a single repo keeps that with path-filtered pipelines and separate tag prefixes ([03 §3](./03-target-architecture.md#3-application-repositories-stay-on-github)). **Decided 2026-11-19: both**, chosen per app (`repoLayout`: `split` default, or `single`), built in Phase 2 ([07](./07-phase2-plan.md)) | Phase 2 |
| D4 | Azure DevOps details | **Answered 2026-11-16:** all repos stay on GitHub; Azure DevOps runs pipelines only. Organization `grot-launchpad`, project `grot-launchpad`, Azure service connection `launchpad-azure` (workload identity federation, `launchpad-app-workflows`), Terraform's identity `launchpad-cluster-apply`, shared pipeline templates in `launchpad-platform-infra` under `pipelines/templates/` (pinned by release tag). Setup: prerequisite P12 | — |
| D5 | Whether the GitOps repo and app repos are candidates for public release, or only the platform repos | Platform repos + templates public; GitOps and generated app repos stay private (they carry tenant-specific identifiers by design) | **Decided 2026-11-22:** all four platform repos public, gitops private (security); owner runs `scripts/publish-repos.sh --apply` (P13) |
| D6 | Commit-author email in history | Accept (switch to the GitHub no-reply address going forward) rather than rewrite history | publication; **open**: local commits still use the personal address ([09 S5](./09-phase6-readiness.md)) |

## Assumptions made

* "Existing subscriptions, identities, service connections" means the ones
  Launchpad uses today (one subscription; the identities in `CLAUDE.md`), not
  a separate corporate estate.
* Instances in the App-of-Apps model map one-to-one to today's environments
  (`<app>-<env>`); multiple instances per environment are supported by naming
  (`<app>-<instance>`), with the Terraform state key following the instance.
* Phases 2, 4, 5 and 6 can proceed before the Azure DevOps setup (P12) is
  finished; Phase 3 build work starts once it is.
* Repositories (platform, templates, app repos, GitOps) all stay on GitHub
  (owner, 2026-11-16). Only pipeline execution moves from GitHub Actions to
  Azure DevOps Pipelines.
* The secret scan was pattern-based (no gitleaks binary could be installed
  locally). Phase 6 adds gitleaks in CI as an independent confirmation.
