# 6. Prioritized implementation plan

Each row is one reviewable pull request (or a small group) on a feature
branch. "Approval" marks steps that touch protected infrastructure, state,
credentials or repository settings and therefore wait for the owner.

## Now (security, independent of everything else)

| # | Work | Repo | Approval |
|---|---|---|---|
| N1 | Close the ingress allowlist (S1) | live setting | **owner runs** `./scripts/allow-my-ip.sh` |
| N2 | State storage hardening as Terraform: versioning, soft delete, TLS 1.2, shared key off, delete lock (S2) | platform-infra (bootstrap) | **yes**: plan reviewed, owner applies |
| N3 | Dependency upgrades and npm advisories (S3) | platform-api | PR review |
| N4 | `.gitignore` fixes, remove stale `applicationset.yaml` (S7) | all | PR review |
| N5 | CI security checks: gitleaks, Dependabot, tflint/checkov, Trivy (S6) | all | PR review |

## Phase 2: Terraform centralization

| # | Work | Repo | Approval |
|---|---|---|---|
| T1 | `modules/app-environment` (moved verbatim from the template root), module README with inputs/outputs, `terraform validate` + fmt in CI | platform-infra | PR review |
| T2 | Plan-only mode for `wf-create-environment` (input `plan_only`) | platform-infra | PR review |
| T3 | Template root becomes a thin caller + `moved` blocks + `custom.tf` extension point; bump script leaves app-owned files alone | app-infra-template, platform-infra | PR review |
| T4 | Release `v0.9.0` (tag), docs: module architecture, versioning/upgrade, customization, migration procedure | platform-infra | tag push |
| T5 | Migrate a throwaway app: plan-only must show moves only, then apply | — | **yes** (state address change) |
| T6 | Migrate `event-service`, then `orders-service` (one PR each) | app repos | **yes** per app |

## Phase 4: GitOps App-of-Apps (can run in parallel with Phase 2)

| # | Work | Repo | Approval |
|---|---|---|---|
| G1 | Layout, conventions and inheritance doc; `application.yaml` generation in the renderer; dual-write `applications/` + `manifests/` | platform-infra, gitops | PR review |
| G2 | API and workflows read the new paths | platform-api, platform-infra | PR review |
| G3 | Cluster release A: `preserveResourcesOnDeletion` on the ApplicationSet | platform-infra (cluster) | **yes** (cluster apply) |
| G4 | Rehearsal on a throwaway app, recording pod UIDs | — | **yes** |
| G5 | Cluster release B: root app + dedicated AppProject, ApplicationSet removed | platform-infra (cluster) | **yes** |
| G6 | Remove `manifests/` | gitops | PR review |

## Phase 5: MCP/API documentation and reusable skill (independent)

| # | Work | Repo |
|---|---|---|
| M1 | Architecture, request lifecycle, auth, contracts, errors, logging, testing, with sequence diagrams | platform-api `docs/mcp-api/` |
| M2 | Walkthroughs: add a tool, endpoint, backend call, tests | platform-api |
| M3 | Project-independent skill (`SKILL.md`, templates, checklist), validated by building a minimal unrelated example from the skill alone | platform-api `skills/` |
| M4 | Tests the docs promise: tool registration, auth/authorization, contract validation | platform-api |

## Phase 3: Azure DevOps and consolidated repos (blocked on D3, D4)

| # | Work | Approval |
|---|---|---|
| A1 | ADO provisioning Terraform (repo, policies, pipelines, permissions) + platform workflow, against a test project | **yes** (org-level permissions, service connection authorization) |
| A2 | Pipeline templates in `shared-templates` ported from `wf-*` | PR in ADO |
| A3 | Consolidated app template (`src/`, `infrastructure/`, `pipelines/`) | PR review |
| A4 | API: ADO client (provision, run, status, activity) | PR review |
| A5 | Migrate `event-service`, then `orders-service`; archive GitHub repos | **yes** (archive, credential removal) |

## Phase 6 and 7: verification and handoff

Re-run the audit, gitleaks over full history, final readiness report, update
`how-launchpad-works.md`, the handoff doc, the demo kit and the process pages
to the implemented state.

## Manual intervention requirements

| Item | Why it can't be automated (yet) | Owner action |
|---|---|---|
| Close the allowlist (N1) | changes a protected network boundary | run `allow-my-ip.sh` |
| State hardening apply (N2) | protected infrastructure | approve plan, run apply |
| State migrations (T5, T6) | resource address changes | approve each |
| Cluster releases A/B (G3, G5) | shared platform and cluster-level ArgoCD | approve each reviewed plan |
| ADO details (D4), Terraform's ADO identity added to the org | needs org admin | provide names, grant access |
| Repo archive/visibility, history rewrite | irreversible or outward-facing | explicit approval each time |
| Branch protection | not available on private repos on the current plan | upgrade or wait for public repos |

Each new manual step will also be recorded in `docs/prerequisites.md` with a
verification check, per the repo's process standard.

## Suggested order

N1 → N2 → (T1–T4 ‖ G1–G2 ‖ M1–M4 ‖ N3–N5) → T5/T6 → G3–G5 → Phase 3 when
D3/D4 arrive → Phase 6/7.
