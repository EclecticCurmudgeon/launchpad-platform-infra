# The production target architecture

This is the validated design for the real organization's platform, at
real scale — Launchpad (this POC) is a scaled-down, runnable proof of this
design, not a separate architecture. Anywhere this POC's implementation
differs from what's described here, it's because of a POC-specific
constraint (see `03-poc-architecture.md`), never a change of direction.

## Layered architecture: agent, skills, MCP

Three distinct layers, deliberately not collapsed into each other:

- **MCP (the "what")** — a protocol defining callable, schema-validated,
  policy-gated tools. This is the enforcement boundary: an agent can only
  ever do what an MCP tool explicitly exposes. Agents never get raw
  cloud credentials or shell access to production systems — every action
  goes through a named tool.
- **Skills (the "how")** — packaged procedural and judgment knowledge
  (what questions to ask a requesting team, which golden path fits their
  stack, when to pause for human approval). A skill cannot grant an agent
  any capability it doesn't already have through MCP — it only shapes
  *how* the agent uses the capabilities it has.
- **Agent** — the reasoning loop that combines both, driving an actual
  bootstrap conversation with a requesting team.

This project's MVP (`launchpad-platform-api`) implements the MCP layer
only — two tools, `scaffold_service` and `get_service_status` — with the
skill layer as a named later phase (production roadmap Phase 4), not
something this POC needed to prove the core mechanism.

## The bootstrap orchestration pattern

One MCP tool (`scaffold_service` in production; same name here) creates
the source repo, the infra repo (with Terraform calling versioned shared
modules), and the repo policies together, in one pass — replacing the
three-team, uncoordinated handoff described in `01-project-context.md`
with one orchestrated flow. This is the actual fix for the months-long
lead time; everything else in this architecture exists in service of
making that one flow possible and safe.

## The deployment pattern: shared chart, generic renderer, ApplicationSet

This is the target design that replaces the production `utility` Go
service (see `01-project-context.md`) — validated in detail through direct
interrogation of the org's existing ArgoCD/Helm setup, documented in full
in the `argocd-helm-rendering-target-design.md` companion doc. The
headline findings that shaped this:

- Rendering `values.yaml` is **pure data-merging** — pipeline parameters,
  instance metadata, and Terraform outputs already written into that
  metadata. No live Azure API calls happen at render time. This is what
  makes a generic, codeless (or near-codeless) renderer possible instead
  of a per-app service.
- The ArgoCD `Project`/root `Application` shape is **fixed** across every
  app — namespace, destination cluster, chart path + version, and
  values/values-override references are the only things that vary. This
  is exactly what an ArgoCD **ApplicationSet** with a git generator is
  built to template over.
- Multi-deployment services (frontend/middleware/backend) don't need
  multiple chart templates — a single chart ranging over a
  `values.components[]` list produces one Deployment per component, with
  an `extraManifests` escape hatch for the rare resource that doesn't fit.

Target design, concretely:

1. **One shared, generic Helm chart**, versioned independently (the same
   way Terraform modules already are), built on the component-list
   pattern.
2. **A per-app descriptor** — a small declarative file (not code) stating
   what an app needs: its components, resource references, any
   non-default values.
3. **A generic renderer** — one shared, versioned codepath (replacing
   every per-app fork in the old `utility` service) that merges the
   descriptor with instance metadata to produce `values.yaml`.
4. **An ArgoCD ApplicationSet** with a git generator, replacing the
   pipeline's manual "apply Project + root Application" step entirely.
5. **`values-override.yaml`'s existing behavior stays unchanged** —
   created once, merged last, for manual per-instance overrides.

This exact five-part design is what `launchpad-platform-infra` (chart),
`launchpad-app-infra-template` (the per-app descriptor's Terraform
counterpart), `launchpad-platform-api` (the generic renderer), and
`launchpad-gitops` (the ApplicationSet) each implement one piece of.

## The real organization's roadmap (for context, not something this POC executes)

The production roadmap sequences this work as: Phase 0, four independent
quick wins (Terraform module version automation via Dependabot/Renovate;
fixing a manual release-version-entry pipeline via Azure DevOps pipeline
resources; consolidating container/Helm/ACR-push pipelines into one shared
template; automating repo-policy configuration); Phase 1, the shared chart
and generic renderer in shadow mode against real existing apps; Phase 2,
an ApplicationSet pilot against one non-production instance; Phase 3, the
actual `scaffold_service` MCP tool; Phase 4, the skill layer on top of it;
Phase 5, opportunistic migration of the 4 existing apps (not required).
This POC is essentially a from-scratch proof of Phases 1 through 3,
built where production access doesn't exist, so the pattern can be shown
working end to end before asking the real organization to invest in it.
