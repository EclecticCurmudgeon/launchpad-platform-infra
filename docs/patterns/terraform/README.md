# Terraform patterns: start here

> **In one sentence:** Launchpad uses Terraform in two separate ways: once
> for the **shared platform**, and many times for **apps**, one small run
> per environment of each app. For apps, there are three ways to organise
> the code; one is in use today.

## The two layers

| | Core platform | App environments |
|---|---|---|
| What it builds | everything that exists once: the Kubernetes cluster, the image registry, the platform's secret vault, DNS and certificates, sign-in apps, the identities pipelines use | one environment of one app (for example `orders-service` in `qa`): its own resource group, its own identity, and only the resources it asked for |
| How many | one | one per app, per environment |
| Who changes it | the platform team, rarely | automation, whenever someone creates, changes or removes an environment |
| How a change happens | a plan is produced, a person reviews it, exactly that plan is applied | a pipeline runs it, started from the portal, the API or an agent |
| If it goes wrong | every app is affected | one environment is affected |
| Page | [Core platform](./core-platform.md) | one of the three app patterns below |

The platform **makes** the building blocks; apps **use** them at a version
the platform has released. The two never read each other's internal
records.

```mermaid
flowchart LR
  P[Core platform<br/>built once] --> R[Released building blocks<br/>version vX.Y.Z]
  R --> A1[orders-service ci]
  R --> A2[orders-service qa]
  R --> A3[event-service ci]
```

## App environments: three patterns

Every app pattern does the same job and shares the same plumbing (below).
They differ only in **what the app's own Terraform file looks like**.

| | Pattern | Status | The app's Terraform file is... |
|---|---|---|---|
| 1 | [Shared environment module](./app-shared-module.md) | **CURRENT**: every app uses it | one short call to a platform-owned recipe |
| 2 | [Own full `main.tf`](./app-own-main-tf.md) | **ALTERNATIVE**: documented and ready to adopt, not in use (Launchpad used it before v0.10.0) | the whole recipe, copied into each app, with every resource type switched on or off |
| 3 | [Generated `main.tf`](./app-generated.md) | **ALTERNATIVE**: designed, not built | the recipe for only the resource types that app uses, written by a tool |

### How to choose

* **Want every app identical, with the least to maintain?** Pattern 1.
  This is why Launchpad uses it.
* **Want teams to read the full recipe in their own repo, or expect apps
  to drift from the standard over time?** Pattern 2.
* **Want each app's repo to show exactly what that app has, and nothing
  else, and can accept a pipeline that writes to app repos?** Pattern 3.

### What every app pattern shares

Whichever pattern is used, these stay the same:

* **The app lists what it needs** (storage, Key Vault, SQL database,
  Service Bus queue, Redis cache) in one file, `descriptor.yaml`, kept with
  its code. Nobody writes Terraform to add a database.
* **A menu of resource building blocks**, one per resource type, written
  and versioned by the platform.
* **One Terraform run per environment, with its own record** (its "state
  file"). Removing `qa` can't touch `ci` or any other app.
* **Every environment is fully separate in Azure**: its own resource
  group, its own identity, its own resources.
* **Pipelines run it**, never people: Azure DevOps or GitHub Actions,
  chosen per app.
* **Platform changes reach an app only when it moves to a new release.**

The technical detail for these shared parts lives on the
[current pattern's page](./app-shared-module.md#technical-detail).

### How a new app gets its Terraform

[Scaffolding and generation](./app-scaffolding.md) walks through the whole
path: from the scaffold request to the platform API, through the template
repos and the app's order form (`descriptor.yaml`), to the first pipeline
run that builds the Azure resources. It also shows what a generator tool
(pattern 3) would change.

## Terraform words used on these pages

| Word | Meaning here |
|---|---|
| Terraform | a tool that reads files describing cloud resources and makes Azure match them |
| Root | a folder Terraform runs in; one run creates one set of resources |
| Module | a reusable recipe a root calls, like a function |
| State | Terraform's record of what it created; one per root, per environment |
| Plan / apply | "show me what would change" / "make the change" |
| Release tag | a version number (`v0.15.0`) that pins the platform's building blocks together |
