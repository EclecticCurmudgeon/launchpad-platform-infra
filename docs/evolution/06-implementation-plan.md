# 6. Prioritized implementation plan

Each row is one reviewable pull request (or a small group) on a feature
branch. "Approval" marks steps that touch protected infrastructure, state,
credentials or repository settings and therefore wait for the owner.

## Now (security, independent of everything else)

| # | Work | Repo | Approval |
|---|---|---|---|
| N1 | Close the ingress allowlist (S1) | live setting | **owner runs** `./scripts/allow-my-ip.sh` |
| N2 | State storage hardening as Terraform: versioning, soft delete, TLS 1.2, shared key off, delete lock (S2) | platform-infra (bootstrap) | **yes**: plan reviewed, owner applies. **Done 2026-11-16** in `scripts/bootstrap-platform.sh` (the state account's code; verified live 2026-11-22) |
| N3 | Dependency upgrades and npm advisories (S3) | platform-api | PR review. **Done 2026-11-20:** 12 advisories → 0 (express 5, zod 4; platform-api #15) |
| N4 | `.gitignore` fixes, remove stale `applicationset.yaml` (S7) | all | PR review. **Done 2026-11-20** (gitops #1, platform-infra #59, platform-api #17, templates #14) |
| N5 | CI security checks: gitleaks, Dependabot, tflint/checkov, Trivy (S6) | all | PR review. **Done 2026-11-20, released in v0.10.1** (`docs/processes/security-checks.md`; 85 existing checkov findings baselined and triaged) |

## Phase 2: Terraform centralization and repo layout

**Status (2026-11-19): built and live-tested (T1–T10), released as v0.10.0.**
Replanned 2026-11-19 in [07-phase2-plan.md](./07-phase2-plan.md): the shared
`modules/app-environment`, plus a per-app repo layout (`split` or `single`,
which absorbs A4 / D3), released as v0.10.0. No apps are deployed, so the
old T5/T6 state migrations of event-service and orders-service are gone; a
test app made on v0.9.0 and bumped proves the `moved` blocks instead.

## Phase 4: GitOps App-of-Apps (can run in parallel with Phase 2)

Plan and status: [08-phase4-plan.md](./08-phase4-plan.md). **G1 and G2 done 2026-11-20, released in v0.11.0** (dual write to `applications/`; platform-api reads it first). **Phase 4 done 2026-11-21:** G4/G5 (one cluster apply, no pod restarted; G3 dropped for an orphaning hand-off) and G6 (v0.12.0, `applications/` only).

| # | Work | Repo | Approval |
|---|---|---|---|
| G1 | Layout, conventions and inheritance doc; `application.yaml` generation in the renderer; dual-write `applications/` + `manifests/` | platform-infra, gitops | PR review |
| G2 | API and workflows read the new paths | platform-api, platform-infra | PR review |
| G3 | ~~Cluster release A: `preserveResourcesOnDeletion`~~ dropped 2026-11-20: replaced by the orphaning hand-off in G5 | — | — |
| G4 | Rehearsal on a throwaway app, recording pod UIDs | — | **yes** |
| G5 | Cluster release: root app + dedicated AppProject, ApplicationSet orphaned and removed | platform-infra (cluster) | **yes** |
| G6 | Remove `manifests/` ✅ v0.12.0 | gitops, platform-infra, platform-api | PR review |

## Phase 5: MCP/API documentation and reusable skill (independent)

**Status (2026-11-20): done** (platform-api #20): `docs/mcp-api/`, generated `tools.md`, `skills/mcp-service/` (validated with an unrelated bookmarks service), 63 tests.

| # | Work | Repo |
|---|---|---|
| M1 | Architecture, request lifecycle, auth, contracts, errors, logging, testing, with sequence diagrams | platform-api `docs/mcp-api/` |
| M2 | Walkthroughs: add a tool, endpoint, backend call, tests | platform-api |
| M3 | Project-independent skill (`SKILL.md`, templates, checklist), validated by building a minimal unrelated example from the skill alone | platform-api `skills/` |
| M4 | Tests the docs promise: tool registration, auth/authorization, contract validation | platform-api |

## Phase 3: Azure DevOps Pipelines (repos stay on GitHub)

Blocked on prerequisite P12 (organization connected to Entra, service
connections, Terraform identity in the organization).

| # | Work | Approval | Status (2026-11-18) |
|---|---|---|---|
| A1 | Pipeline templates in `launchpad-platform-infra/pipelines/templates/`, ported from `wf-*` | PR review | done (v0.9.0) |
| A2 | Pipeline provisioning Terraform (pipeline definitions, service connection permissions) + platform workflow, tested on a throwaway app | **yes** (first run against the organization) | done; live test on `adotest` (ledger 61–67) |
| A3 | App templates gain `pipelines/*.yaml` next to the existing workflows | PR review | done (templates pin v0.9.0) |
| A4 | Optional (D3): consolidated app template (`src/`, `infrastructure/`, `pipelines/`) | PR review | moved into Phase 2 as the `single` repo layout ([07](./07-phase2-plan.md)) |
| A5 | API: Azure DevOps client (run pipeline, status, logs, activity); scaffold dispatches pipeline provisioning | PR review | done; live test on `adoa5` (ledger 68–72) |
| A6 | Cut over `event-service`, then `orders-service`; remove their GitHub workflows | **yes** per app (old credential removal) | done differently: both apps were decommissioned 2026-11-18, so there was nothing to cut over. The cluster's platform-api has the Azure DevOps settings, and new apps default to Azure DevOps (switch: `docs/processes/app-pipelines-default.md`) |

## Phase 6 and 7: verification and handoff

Re-run the audit, gitleaks over full history, final readiness report, update
`how-launchpad-works.md`, the handoff doc, the demo kit and the process pages
to the implemented state.

**Done 2026-11-22:** [09-phase6-readiness.md](./09-phase6-readiness.md). gitleaks over
every ref: 0 findings; S2/S3/S6-scanning/S7 closed; S1 accepted; open items are
S4/R3 (identifiers), S5 (commit address, owner), R1 (Dependabot backlog), R2
(`import` blocks), R4 (demo kit, unversioned, not changed).

## Manual intervention requirements

| Item | Why it can't be automated (yet) | Owner action |
|---|---|---|
| Close the allowlist (N1) | changes a protected network boundary | run `allow-my-ip.sh` |
| State hardening apply (N2) | protected infrastructure | approve plan, run apply |
| State migrations (T5, T6) | resource address changes | approve each |
| Cluster release (G5) | shared platform and cluster-level ArgoCD | approve each reviewed plan |
| Azure DevOps setup (P12): Entra connection, GitHub App install, service connections, Terraform identity in the org | needs an organization owner and a GitHub account owner | run `scripts/setup-azure-devops.sh` and the P12 browser steps |
| Repo archive/visibility, history rewrite | irreversible or outward-facing | explicit approval each time |
| Branch protection | not available on private repos on the current plan | upgrade or wait for public repos |

Each new manual step will also be recorded in `docs/prerequisites.md` with a
verification check, per the repo's process standard.

## Suggested order

N1 → N2 → (T1–T4 ‖ G1–G2 ‖ M1–M4 ‖ N3–N5) → T5/T6 → G3–G5 → Phase 3 when
P12 is done → Phase 6/7.
