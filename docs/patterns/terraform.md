# Terraform patterns: overview

Launchpad's Terraform is **two separate patterns**, with separate pages.

**In plain words:** the **platform** is a handful of Terraform runs that
exist once (the cluster and everything shared), changed only by a reviewed
plan from `main`. **Apps** are many tiny Terraform runs, one per app
environment, each calling one versioned module, run by pipelines whenever
someone creates, changes or destroys an environment. The platform releases
the module as a git tag; apps pin the tag. Neither reads the other's state.


| | [Core platform](./terraform-platform.md) | [App environments](./terraform-apps.md) |
|---|---|---|
| What | the shared infrastructure: AKS, ACR, platform Key Vault, ArgoCD, edge, Entra apps, CI identities, Azure DevOps configuration | one environment of one app: resource group, managed identity, the resources the app asked for |
| How many | one of each | one per app per environment |
| Code | `cluster/`, `azure-devops/{platform,app}/`, `scripts/bootstrap-platform.sh` | `modules/app-environment`, `modules/<type>`, the app repo's root (from `launchpad-app-infra-template`) |
| State | `cluster` container in the platform state account | `<app>/<env>.tfstate` in the app state account |
| Runs as | `launchpad-cluster-apply` | `launchpad-app-workflows` |
| How it runs | plan → a person reviews → apply the reviewed plan, from `main` | environment pipelines, on request (portal, API, agent) |
| Blast radius | every app | one environment |

## Where they meet

The platform **produces** what apps are built from, and apps **consume** it
through a small contract (details:
[platform §11](./terraform-platform.md#11-what-the-platform-hands-to-apps)):

```mermaid
flowchart LR
  subgraph PLATFORM["Core platform"]
    C["cluster/"]
    B["bootstrap"]
    REL["release tag vX.Y.Z<br/>(modules + pipeline templates)"]
  end
  subgraph APPS["App environments"]
    R["app Terraform folder → modules/app-environment@vX.Y.Z"]
    S[("{app}/{env}.tfstate")]
  end
  C -- "OIDC issuer, ACR, platform-api principal<br/>(pipeline variables)" --> R
  B -- "app state account, app identity" --> S
  REL -- "?ref=vX.Y.Z" --> R
```

* Apps never read the platform's state; they get outputs as pipeline
  variables.
* The modules live in the platform repo, but they are **app** building
  blocks: the platform reuses only `modules/keyvault` (by local path) for
  its own vault.
* A platform change reaches apps only through a release tag and a bump of
  each app.

## Which page do I need?

* Changing the cluster, the platform vault, DNS, Entra apps, CI identities
  or Azure DevOps configuration → [core platform](./terraform-platform.md).
* Changing what an app environment contains, a resource module, the app
  template or the environment pipelines → [app environments](./terraform-apps.md).
* Choosing how an app's Terraform folder is built (thin root calling the
  shared `app-environment` module, or each app owning its full `main.tf`)
  → [own `main.tf` pattern](./terraform-apps-own-root.md#choosing-between-the-two-patterns),
  or the [generated, only-what's-needed design](./terraform-apps-generated-root.md#choosing-between-the-three-app-patterns).
* Releasing a change that touches both → both: platform §10 (releasing)
  and apps §9 (consuming).
