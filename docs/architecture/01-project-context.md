# Project context: why this exists

## The real problem, at the real organization

This project (internally "Launchpad") is a proof of concept for a much
larger effort: building an agentic internal developer platform for a real
organization running on Azure, GitHub... actually Azure DevOps in
production, with an AI agent (Claude, via MCP tools and skills) as the
primary interface for bootstrapping new applications.

The organization's current reality, established through direct
interrogation of their actual golden path (not assumed):

- Only about **4 applications** exist on the current golden path today,
  with many more planned.
- Bootstrapping a new one takes **months**, not days.
- The root cause is not bad templates — it's the **absence of
  coordination** between three groups who work independently with almost
  no communication: the dev team (owns the source repo), the
  infrastructure DevOps team (owns the infra repo, Terraform, and overall
  pipeline health), and a single DevOps engineer who manually configures
  repo policies (branch/PR policies, permission groups) for every new repo,
  by hand, in the Azure DevOps portal.
- Each new project's repos, pipelines, Helm chart, and Terraform are
  essentially **copy-pasted** from a previous project and "tinkered with
  until something works good enough," so the golden path immediately
  drifts and nothing stays consistent.
- A significant amount of app-specific rendering logic lives inside a
  shared Go `utility` service that has to be rebuilt every time *any* app
  changes, tested only against the app that changed — a real, continuous
  coupling cost, not a hypothetical one.

The actual value proposition of an agentic bootstrap platform, as it
emerged from this interrogation, is **not** "AI writes YAML faster." It's
collapsing three uncoordinated human handoffs into one orchestrated flow.
That reframing drove every architectural decision downstream.

## What was validated vs. corrected in the original design

An initial generic design for an Azure agentic IDP proposed a
Terraform + Crossplane hybrid, reasoning that Terraform state contention
would become a problem at scale for high-frequency per-service resource
requests. Once the organization's actual architecture was understood, this
was explicitly **retracted**: their Terraform already scopes cleanly to
foundational infra plus each app's own resources, and the ArgoCD/Helm
target design (below) already provides per-instance customization via
`values.yaml` + `values-override.yaml` without needing a Kubernetes-native
claims layer. **Terraform + ArgoCD/Helm, as designed, is sufficient** —
this is the one significant correction made to the original design during
this project, and it's why nothing here uses Crossplane.

## The V1 scope decision

With only ~4 existing applications and a golden path not yet consistent
enough for different engineers' implementations to meaningfully converge,
the decision was made to target **new bootstraps only** — the existing 4
apps keep running as-is, and migrating them onto the new pattern is
opportunistic, not a required outcome. This same rule applies to every
phase of the real roadmap (quick wins, the shared chart, the ApplicationSet
migration) and to this POC: nothing here assumes or requires touching an
existing production application.

## From production design to this POC

Once the production-scale target design was validated (see
`02-production-target-architecture.md`), the next question was: how do you
*demonstrate* this pattern without production Azure DevOps access,
without an existing AKS cluster, and without months of lead time? That's
what this repo and its four siblings are — a from-scratch, runnable
proof that the pattern works, built with different tools where the
production stack isn't available (GitHub instead of Azure DevOps, for
instance) but demonstrating the *same* mechanisms: template-based repo
generation, declarative per-app resource composition, a shared generic
Helm chart, and GitOps-driven deployment via an ArgoCD ApplicationSet.

See `03-poc-architecture.md` for exactly how that translation was made,
and what was deliberately simplified vs. what was built for real.
