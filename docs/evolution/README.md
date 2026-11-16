# Platform evolution: Phase 1 discovery and architecture audit

Read-only audit of Launchpad as of 2026-11-16 (platform release **v0.8.1**),
done before any of the evolution brief's structural changes. Nothing deployed
was changed to produce these documents.

**In one paragraph:** Launchpad already centralizes most of its logic: shared
GitHub workflows, Terraform modules and one Helm chart, all pinned per app by
release tag. The remaining duplication is the ~300-line per-app Terraform root
(`main.tf` and friends) copied into every `<app>-infra` repo, plus the thin
workflow callers. The brief's four structural moves (a shared
`app-environment` Terraform module, consolidated per-app repos in Azure
DevOps, App-of-Apps GitOps, and public-release hardening) are all feasible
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

## Decisions needed from the owner

| # | Decision | Recommendation | Blocks |
|---|---|---|---|
| D1 | Close the ingress allowlist (open to `0.0.0.0/0` since the 2026-11-03 dry run) | Restore it now (commands in [05 §S1](./05-public-readiness.md#s1-ingress-allowlist-open-to-the-internet)) | nothing; urgent |
| D2 | Harden Terraform state storage: blob versioning, soft delete, TLS 1.2, delete lock | Yes, before any state migration ([05 §S2](./05-public-readiness.md#s2-terraform-state-storage-has-no-recovery-and-weak-transport-settings)) | Phase 2 migration of existing apps |
| D3 | Consolidate each app's two repos into one | Owner previously said infra is "sourced and tagged separately"; the target keeps that with path-filtered pipelines and separate tag prefixes ([03 §3](./03-target-architecture.md#3-application-repository-consolidation)). Confirm | Phase 3 |
| D4 | Azure DevOps organization, project, service connection names, `shared-templates` location and Terraform's ADO identity | Provide when ready | Phase 3 |
| D5 | Whether the GitOps repo and app repos are candidates for public release, or only the platform repos | Platform repos + templates public; GitOps and generated app repos stay private (they carry tenant-specific identifiers by design) | Phase 6 scope |
| D6 | Commit-author email in history | Accept (switch to the GitHub no-reply address going forward) rather than rewrite history | Phase 6 |

## Assumptions made

* "Existing subscriptions, identities, service connections" means the ones
  Launchpad uses today (one subscription; the identities in `CLAUDE.md`), not
  a separate corporate estate.
* Instances in the App-of-Apps model map one-to-one to today's environments
  (`<app>-<env>`); multiple instances per environment are supported by naming
  (`<app>-<instance>`), with the Terraform state key following the instance.
* Phases 2, 4, 5 and 6 can proceed on GitHub before the Azure DevOps details
  arrive; Phase 3 is designed but not built until D3/D4 are answered.
* The secret scan was pattern-based (no gitleaks binary could be installed
  locally). Phase 6 adds gitleaks in CI as an independent confirmation.
