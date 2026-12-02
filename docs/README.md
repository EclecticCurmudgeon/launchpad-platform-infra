# Launchpad documentation

## Start here

1. [**How Launchpad works**](./how-launchpad-works.md): the end-to-end
   explanation (parts, flows, security model, glossary). Read this first.
2. [**Demo guide**](./poc-demo-guide.md): run the demo from scratch. To present it
   to a room (slides, talk track, executive brief): the [demo kit](./demo-kit/README.md).
3. [**Processes**](./processes/README.md): one page per process (create an
   app, promote, deploy, release the platform, ...), each with a summary,
   how it works (a flow and plain steps), how to run it, the repos and files
   involved, and troubleshooting.
4. [**Prerequisites**](./prerequisites.md): every one-time manual step,
   with a verification check.

## Patterns (reusable outside Launchpad)

Each pattern is marked **CURRENT** (how Launchpad works today) or
**ALTERNATIVE** (documented, not in use).

* **Terraform** ([start here](./patterns/terraform/README.md)):
  [core platform](./patterns/terraform/core-platform.md);
  apps: [1. shared environment module](./patterns/terraform/app-shared-module.md) (CURRENT),
  [2. own full `main.tf`](./patterns/terraform/app-own-main-tf.md) (ALTERNATIVE),
  [3. generated `main.tf`](./patterns/terraform/app-generated.md) (ALTERNATIVE, designed, not built);
  [how an app gets its Terraform](./patterns/terraform/app-scaffolding.md) (scaffolding and generation)
* **GitOps** ([start here](./patterns/gitops/README.md)):
  [App-of-Apps](./patterns/gitops/app-of-apps.md) (CURRENT),
  [ApplicationSet](./patterns/gitops/applicationset.md) (ALTERNATIVE)
* [MCP/API platform service and its tooling](./patterns/mcp-platform-service.md): the service behind the portal and MCP tools, as a pattern you can copy for another workload
* [all patterns](./patterns/README.md)

## Reference

| Page | What |
|---|---|
| [resources.md](./resources.md) | the resource types an app environment can have, and how the app connects |
| [modules.md](./modules.md) | the Terraform modules in `modules/` |
| [chart.md](./chart.md) | the shared Helm chart's `values.yaml` |
| [cluster.md](./cluster.md) | the `cluster/` root: what it creates, applying it, Kubernetes access |
| [edge.md](./edge.md) | ingress, DNS, TLS, allowlist |
| [secrets.md](./secrets.md) | every platform secret: who creates it, where it lives |
| [platform-api-hosting.md](./platform-api-hosting.md) | platform-api in AKS |
| [architecture/](./architecture/README.md) | project context, the production target, and the handoff doc (rules, gotcha ledger) |

## History

[archive/](./archive/README.md): the v1 design, the v2 build plans, the
evolution audit and phase plans, and the chronological build log. Accurate
when written; superseded by the pages above.

## Troubleshooting index

| Symptom | See |
|---|---|
| `kubernetes`/`helm` provider auth fails on a from-scratch cluster | [cluster.md § Local apply](./cluster.md#local-apply-also-how-you-destroy) (stage the first apply) |
| Storage account or Key Vault name collision / length error | [modules.md § Naming](./modules.md#naming) |
| Pod stuck `ContainerCreating` waiting on a CSI volume | [chart.md § Secrets troubleshooting](./chart.md#secrets-troubleshooting) |
| A plan shows changes nobody made | the ledger of expected diffs: [handoff §11](./architecture/08-claude-code-handoff.md#11-consolidated-gotcha-ledger) (34, 87, 88) |
| Anything in a process | that process's page in [processes/](./processes/README.md) |
