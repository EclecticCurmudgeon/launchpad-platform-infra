# Reusable patterns

Patterns developed in Launchpad, written so another project can adopt them.
Each page opens with a plain explanation (the idea, a picture, how it
works, trade-offs); the engineering detail sits in collapsed sections at
the bottom. Each one is marked **CURRENT** (how Launchpad works today) or
**ALTERNATIVE** (documented, not in use).

## Terraform

[Start here](./terraform/README.md): the two layers, and how to choose an
app pattern.

| Page | Status |
|---|---|
| [Core platform](./terraform/core-platform.md): the shared cluster, registry, vault, identities; reviewed plan, then apply | **CURRENT** |
| [App pattern 1: shared environment module](./terraform/app-shared-module.md): each app's file is one call to a platform recipe | **CURRENT** |
| [App pattern 2: own full `main.tf`](./terraform/app-own-main-tf.md): each app carries the whole recipe | **ALTERNATIVE**, available (used before v0.10.0) |
| [App pattern 3: generated `main.tf`](./terraform/app-generated.md): each app's file holds only its own resource types, written by a tool | **ALTERNATIVE**, designed, not built |
| [How an app gets its Terraform](./terraform/app-scaffolding.md): from the scaffold request, through the templates and the order form, to the Azure resources; and what a generator would change | **CURRENT** (generator part: ALTERNATIVE) |

## GitOps

[Start here](./gitops/README.md): how ArgoCD learns which environments
exist.

| Page | Status |
|---|---|
| [App-of-Apps](./gitops/app-of-apps.md): one file per environment, read by a root Application | **CURRENT** (since v0.12.0) |
| [ApplicationSet](./gitops/applicationset.md): one template stamps an Application per folder | **ALTERNATIVE**, available (used until v0.12.0) |

## Platform service

| Page | Status |
|---|---|
| [MCP/API platform service](./mcp-platform-service.md): tools for agents, portal and chat on one implementation; how to duplicate it for another workload (code recipe: `launchpad-platform-api/skills/mcp-service/`) | **CURRENT** |

Candidate, not written yet: pipelines as thin callers of versioned
templates (GitHub reusable workflows, Azure DevOps `extends:`).
