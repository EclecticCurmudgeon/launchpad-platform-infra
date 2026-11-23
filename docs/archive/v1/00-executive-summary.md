# Executive summary

> **The problem statement below is still accurate; the solution description is v1.** The current end-to-end explanation (platform v2, v0.7.0) is
> [`how-launchpad-works.md`](../../how-launchpad-works.md); one page per process in
> [`processes/`](../../processes/README.md). Kept for history.

**Launchpad is a proof-of-concept agentic platform that turns "we need a
new backend service" from a multi-month, three-team coordination problem
into a single automated request that finishes in minutes.**

Today, standing up a new application means waiting on three separate
teams who rarely talk to each other directly: the developers who own the
code, the infrastructure team who owns the Terraform and pipelines, and a
single engineer who manually configures every new repo's permissions and
branch policies by hand in the portal. Because nothing is actually shared
between these handoffs, every new project is copy-pasted from whichever
existing one is closest and tinkered with until it works — so the golden
path drifts a little further from consistent every single time, and
bootstrapping a new service takes months, not days.

Launchpad replaces that chain of manual handoffs with one orchestrated
flow, driven by an AI agent through a single request. Ask for a new
service — name it, say what it needs (a database? a secrets vault?
nothing extra?) — and the platform generates the code repo, generates the
matching infrastructure-as-code, waits for the real cloud resources to
actually provision, and hands the result to a deployment pipeline that
brings it up and keeps it running exactly as declared, with no further
manual steps. Every service gets its own isolated identity and its own
secrets, generated and stored automatically — nothing is ever typed into
a config file or copy-pasted by hand.

This is a working proof of concept, not a demo deck: both demonstration
services built during this project (`orders-service`, `catalog-service`)
have been bootstrapped through the full pipeline against real GitHub and
Azure infrastructure, not simulated. It's built on GitHub and Azure
(rather than the real organization's Azure DevOps) only because that's
what was available to build against during this proof-of-concept phase —
the pattern it proves is the same one the production-scale design
targets.

**The bet this validates:** the bottleneck was never "writing YAML
faster." It was the absence of coordination between teams who don't talk
to each other. Automating the handoff, not the typing, is what collapses
months into minutes.

For the fuller picture: `00-system-overview.md` walks through how it
actually works with diagrams, and `01-project-context.md` onward covers
the full technical design.
