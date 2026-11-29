# GitOps patterns: start here

> **In one sentence:** ArgoCD deploys every app environment from records in
> a Git repo; there are two ways to tell ArgoCD which environments exist,
> and one is in use today.

## The idea

"GitOps" means the Git repo `launchpad-gitops` is the list of what should
be running. ArgoCD watches it and makes the cluster match: add an
environment's folder and it gets deployed, delete it and it gets removed.

Each environment in ArgoCD is an **Application** (one deployed thing,
`orders-service-qa`). The two patterns differ in where those Applications
come from.

| | Pattern | Status | Where each environment's Application comes from |
|---|---|---|---|
| 1 | [App-of-Apps](./app-of-apps.md) | **CURRENT**: in use since v0.12.0 | a real file per environment, read by one "root" Application |
| 2 | [ApplicationSet](./applicationset.md) | **ALTERNATIVE**: documented, not in use (Launchpad used it until v0.12.0) | stamped out from one shared template, one per folder |

```mermaid
flowchart LR
  G[(launchpad-gitops<br/>one folder per environment)] --> P{Which pattern?}
  P -- App-of-Apps --> A[Root reads each<br/>environment's own file]
  P -- ApplicationSet --> B[One template stamps<br/>an Application per folder]
  A --> C[ArgoCD deploys<br/>each environment]
  B --> C
```

## How to choose

* **Environments sometimes need to differ** (their own chart version, an
  upgrade rolled out one at a time), or you want each one as a file you
  can read and review? **App-of-Apps.** This is why Launchpad uses it.
* **Every environment is the same shape** and you want the fewest files,
  with one setting that upgrades them all at once? **ApplicationSet.**

## What both share

* The same shared Helm chart (the deployment recipe) from the registry.
* Each environment's settings (`values.yaml`) written by the environment
  pipelines.
* ArgoCD syncing from the `main` branch, removing what's deleted and
  undoing manual changes.
* Azure resources are never touched by ArgoCD; Terraform handles those.
