# Pattern: Terraform for the core platform

> **In one sentence:** the shared platform (cluster, registry, vault, DNS,
> identities, CI automation) is a few Terraform roots with one state each,
> applied by one privileged identity through a plan → review → apply
> pipeline, and it releases the versioned modules apps are built from.

This page covers **only the platform's own infrastructure**: what exists
once, regardless of how many apps there are. The Terraform for **apps**
(one state per environment of each app, the `app-environment` module, the
resource modules) is a separate pattern:
[Terraform for app environments](./terraform-apps.md). The
[overview](./terraform.md) shows how the two fit together.

## At a glance

**In plain words:** everything that exists once for the whole platform is
Terraform in `launchpad-platform-infra`, in a few roots with one state file
each. A small bootstrap script first creates what Terraform can't create
for itself (the state storage and the identity that runs Terraform). After
that, every change goes the same way: merge to `main`, **Plan Cluster**
shows the change, a person reviews it, **Apply Cluster** applies exactly
that plan. The same repo also releases the versioned modules and pipeline
steps apps are built from, as git tags.

```mermaid
flowchart LR
  A[bootstrap script:<br/>state storage, identities] --> B[cluster/ root:<br/>AKS, ACR, Key Vault,<br/>ArgoCD, edge, Entra apps]
  A --> C[azure-devops/ roots:<br/>variable groups,<br/>per-app pipelines]
  B --> D[Plan Cluster, review,<br/>Apply Cluster]
  E[modules/ and pipeline<br/>templates] --> F[release tag vX.Y.Z<br/>consumed by apps]
```

1. **Bootstrap once** (`scripts/bootstrap-platform.sh`): Terraform state
   storage, the `launchpad-cluster-apply` identity with OIDC trust for
   `main` and `develop`, the shared app identity, GitHub settings.
2. **The platform root `cluster/`** holds the shared infrastructure: AKS,
   ACR, the platform Key Vault, ArgoCD, Traefik and certificates, the Entra
   apps, and platform-api's identity and settings. State: `cluster.tfstate`.
3. **Changes are reviewed plans**: Plan Cluster from `main`, a person reads
   it, Apply Cluster applies only that plan ([cluster
   apply](../processes/cluster-apply.md)).
4. **Azure DevOps is configured by Terraform too**: `azure-devops/platform`
   (variable groups, once) and `azure-devops/app` (each Azure DevOps app's
   pipelines, one state per app), run by the provision-pipelines workflow.
5. **Releases hand modules to apps**: a tag `vX.Y.Z` pins `modules/` and the
   pipeline templates together; apps move to it when bumped. Apps never
   read platform state; they get platform values as pipeline variables.

### Repos and files involved

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-infra` | `scripts/bootstrap-platform.sh` | layer 0: state storage, CI identities, GitHub settings |
| | `cluster/*.tf` (`main.tf`, `keyvault.tf`, `argocd.tf`, `edge.tf`, `identity.tf`, `entra-apps.tf`, `portal.tf`, `platform-api.tf`, `chat.tf`, `providers.tf`, `variables.tf`) | the platform root |
| | `azure-devops/platform/`, `azure-devops/app/` | Terraform roots for Azure DevOps |
| | `.github/workflows/plan-cluster.yml`, `apply-cluster.yml`, `provision-pipelines.yml`, `update-allowlist.yml` | how the roots run |
| | `modules/`, `pipelines/templates/`, `.github/workflows/wf-*.yml`, git tags | what is released to apps |
| `launchpad-gitops` | `platform/` | platform workloads ArgoCD deploys (platform-api) |
| Azure | `launchpad-tfstate-rg`: cluster state account, container `cluster` (`cluster.tfstate`, `azure-devops/platform.tfstate`, `azure-devops/apps/<app>.tfstate`) | state, written only by `launchpad-cluster-apply` |

Launchpad is the worked example throughout; every "Launchpad:" note points
at real files in this workspace. Rules are written as **Rule**, the
reasoning as **Why**, and what went wrong without them as **Failure seen**,
from the [ledger](../architecture/08-claude-code-handoff.md).

Contents:

* [At a glance](#at-a-glance)
1. [When to use it](#1-when-to-use-it)
2. [The shape](#2-the-shape)
3. [Principles](#3-principles)
4. [Layer 0: bootstrap (not Terraform)](#4-layer-0-bootstrap-not-terraform)
5. [State](#5-state)
6. [Identity and authentication](#6-identity-and-authentication)
7. [The platform root (`cluster/`)](#7-the-platform-root-cluster)
8. [Platform roots that manage a SaaS (Azure DevOps)](#8-platform-roots-that-manage-a-saas-azure-devops)
9. [Running it: plan → review → apply](#9-running-it-plan--review--apply)
10. [Releasing modules to apps](#10-releasing-modules-to-apps)
11. [What the platform hands to apps](#11-what-the-platform-hands-to-apps)
12. [Gotchas (field notes)](#12-gotchas-field-notes)
13. [Adopting it in another project](#13-adopting-it-in-another-project)

---

## 1. When to use it

Use this pattern when a **platform team** owns infrastructure that is
shared by every app and changes rarely and deliberately: a Kubernetes
cluster, a container registry, a platform secret store, DNS and
certificates, the identities CI runs as, and the CI system's own
configuration.

The defining traits: there is **one** of each thing; a mistake affects
**every** app; changes are **reviewed** before they're applied; and the
identity that applies it holds broad rights nobody else should have.

## 2. The shape

```mermaid
flowchart TB
  subgraph L0["Layer 0: bootstrap (idempotent script, run by an owner)"]
    B1[state storage accounts + containers, hardened]
    B2[CI identities + federated credentials + role grants]
  end

  subgraph L1["Layer 1: platform root (one state)"]
    C["cluster/ : AKS, ACR, platform Key Vault, ArgoCD, Traefik,<br/>cert-manager, DNS, Entra apps, platform-api config"]
  end

  subgraph L2["Layer 2: platform automation roots"]
    P["azure-devops/platform : shared variable groups (one state)"]
    A["azure-devops/app : one app's pipelines (one state per app,<br/>applied by the platform identity)"]
  end

  subgraph R["Released to apps (git tag vX.Y.Z)"]
    M["modules/* and pipeline templates"]
  end

  L0 --> L1
  C -- "outputs (remote state)" --> P
  P --> A
  C -- "local path: ../modules/keyvault" --> M
  M -. "consumed by tag:<br/>see the app pattern" .-> APPS[(app environments)]
```

| Layer | What | How many | State key | Runs as |
|---|---|---|---|---|
| 0 | bootstrap script (not Terraform) | 1 | — | a human owner |
| 1 | `cluster/` | 1 | `cluster.tfstate` (container `cluster`) | `launchpad-cluster-apply` |
| 2 | `azure-devops/platform` | 1 | `azure-devops/platform.tfstate` (container `cluster`) | `launchpad-cluster-apply` |
| 2 | `azure-devops/app` | 1 per app | `azure-devops/apps/<app>.tfstate` (container `cluster`) | `launchpad-cluster-apply` |

`azure-devops/app` is per app but belongs here: it configures the shared CI
system (pipelines, environments, authorizations), runs as the platform
identity and keeps its state with the platform's. The app's own Azure
resources are not in it.

## 3. Principles

1. **One state per platform concern.** The cluster, the shared CI
   configuration and each app's CI configuration are separate states, so a
   failed Azure DevOps apply can't lock or corrupt the cluster's state.
2. **Bootstrap outside Terraform.** What Terraform needs in order to run
   (its backend, its identity, that identity's rights) is made by a script.
   (§4)
3. **No keys.** State, cloud and CI access use Entra tokens from federated
   identities; storage account keys are off. (§5, §6)
4. **One privileged identity, used only by the reviewed pipeline.** (§6, §9)
5. **Nothing environment-specific in version control.** Empty backends
   filled at `init`; tenant, subscription and object IDs come from variables
   or data sources. (§5)
6. **Plan, review, apply the reviewed plan.** The apply runs the saved plan
   someone looked at, not a fresh one. (§9)
7. **Values owned elsewhere are placeholders.** Terraform creates a secret
   so consumers can mount it, then ignores its value; the owner (a person, a
   script) sets the real one. (§7)
8. **The platform is the producer of app building blocks.** It uses its own
   modules by local path and releases them by tag; apps only see a change
   when they move their pin. (§10)

## 4. Layer 0: bootstrap (not Terraform)

**Rule:** state storage, the identities Terraform runs as, their role
grants and their federated credentials are created by an **idempotent
script**, not by Terraform.

**Why:** a root can't create its own backend, and the platform identity
needs rights (Owner-level role grants, a directory role) you don't want it
able to grant itself. A script that checks before it creates is safe to
re-run, has a check mode, and documents what exists.

Launchpad: [`scripts/bootstrap-platform.sh`](../../scripts/bootstrap-platform.sh)
(`--check`, default create, `--apply`). It ensures:

* the state resource group, the **two** state accounts (`cluster` container
  for the platform, `tfstate` container for apps) with TLS 1.2, blob
  versioning, blob and container soft delete (30 days), a `CanNotDelete`
  lock, and **shared key access off**;
* `launchpad-cluster-apply`: GitHub OIDC federated credentials for `main`
  and `develop` of the platform repo, Contributor + User Access
  Administrator on the subscription, Storage Blob Data Contributor on the
  cluster state account, Application Administrator in the directory;
* `launchpad-app-workflows` (the identity apps run as) with its rights on
  the **app** state account only;
* the CI variables that tell workflows where state is.

Every manual step outside the script is a numbered prerequisite with a
verification check ([prerequisites.md](../prerequisites.md)).

## 5. State

| Account (resource group `launchpad-tfstate-rg`) | Container | Keys | Writer |
|---|---|---|---|
| cluster state account | `cluster` | `cluster.tfstate`, `azure-devops/platform.tfstate`, `azure-devops/apps/<app>.tfstate` | `launchpad-cluster-apply` |

**Rule:** the platform's state lives in its **own account**, separate from
app state.

**Why:** the app identity can read and write every app's state but not the
platform's, so a compromised app pipeline can't rewrite the cluster.

**Backend: partial configuration.** Every root declares
`backend "azurerm" {}` and gets its values at `init`
(`-backend-config=...`, `use_azuread_auth=true`). Locally a gitignored
`backend.hcl` holds them
([`cluster/backend.hcl.example`](../../cluster/backend.hcl.example)).

**Hardening:** Entra-only access (shared key off), blob versioning and soft
delete (a bad apply is recoverable from a previous state version), a delete
lock, and blob leases as Terraform's state lock.

**Rule:** lock files (`.terraform.lock.hcl`) are not committed here; CI
resolves providers fresh within the pinned constraints.

**Failure seen (2026-11-22):** a stale local, gitignored lock file pinned
old provider versions and made a local `validate` fail falsely. Validate
provider changes in a clean copy.

## 6. Identity and authentication

| Who | Authenticates as | How |
|---|---|---|
| platform plan/apply (GitHub Actions) | `launchpad-cluster-apply` | GitHub OIDC (`azure/login`, `id-token: write`); the federated credential trusts only `main` and `develop` |
| Azure DevOps roots (`provision-pipelines.yml`) | `launchpad-cluster-apply` | same |
| platform-api (in the cluster) | `launchpad-orchestrator` | AKS workload identity (created by `cluster/`) |

**Rule:** the platform identity is used **only** by the platform's own
pipelines, from protected branches. Feature branches can't get a token (the
federated credential doesn't trust them), so a plan runs from `develop` or
`main` only.

**Rule:** identities the platform creates for others get exactly what
their job needs, scoped to one resource where they write data.

## 7. The platform root (`cluster/`)

Launchpad: [`cluster/`](../../cluster) — `main.tf` (resource group, AKS,
ACR), `keyvault.tf`, `argocd.tf`, `edge.tf` (Traefik, cert-manager,
Cloudflare DNS), `entra-apps.tf`, `identity.tf`, `platform-api.tf`,
`portal.tf`, `chat.tf`. Process page: [cluster apply](../processes/cluster-apply.md);
background: [cluster.md](../cluster.md).

Techniques specific to a platform root:

**Providers configured from resources in the same root.** The Kubernetes
and Helm providers authenticate to the AKS cluster this root creates. On a
brand-new cluster the first apply must be staged (cluster first, then the
rest); the workflow's `bootstrap=true` does that. After that one root works.

**Uses its own modules by local path.** `source = "../modules/keyvault"`:
the platform and the module change in one commit, and the platform always
runs the module version in the same commit.

**Hand-seeded secrets: placeholder + `ignore_changes = [value]`.** Some
platform secrets are set by a person or a script (an API token, a client
secret created outside Terraform). Terraform creates them so mounts work
and never overwrites them.

**Failure seen (ledger 86):** any update to such a secret (even adding
`content_type`) makes the provider write a new version, and with
`ignore_changes = [value]` the value written is the placeholder in the
code, which overwrites the real secret. Change hand-seeded secrets' other
attributes only by hand, or not at all; Terraform-generated values are
safe to touch.

**State the live value when a provider makes a field required.**
azurerm 5 requires `node_provisioning_profile` on AKS. Set it to what the
cluster has (`mode = "Manual"`), and ignore fields the provider fills with
a default the cluster doesn't have (`default_node_pools`, ledger 88), so the
upgrade plans as no change.

**Known drift you accept, documented.** AKS reports `upgrade_settings` that
Terraform wants to remove on every plan (ledger 34). It's listed in the
ledger so a reviewer knows it's expected; anything else in an AKS diff is
real.

**`import` blocks are temporary.** They brought existing resources under
Terraform once; after that they were removed (evolution R2) because they
break a from-scratch apply in another tenant.

## 8. Platform roots that manage a SaaS (Azure DevOps)

The same pattern manages things that aren't Azure resources.
`azure-devops/platform` (shared variable groups) and `azure-devops/app` (one
app's pipelines, its environments with exclusive locks, every
authorization) show four techniques.

**Read other roots through their outputs, not by copying values:**

```hcl
data "terraform_remote_state" "cluster" {
  backend = "azurerm"
  config = merge(var.cluster_state, {
    key              = "cluster.tfstate"
    use_azuread_auth = true
  })
}
locals { cluster = data.terraform_remote_state.cluster.outputs }
# ACR_NAME = local.cluster.acr_name, ...
```

**Look up what something else created, by name, with data sources**
(service connections made by the setup script, the platform's variable
groups from `azure-devops/app`). A root owns only what it creates.

**Expand to stable maps for `for_each`** so plans don't churn when a list
changes order:

```hcl
locals {
  shared_authorizations = merge([
    for p in keys(local.pipelines) : {
      for r, res in local.shared_resources : "${p}/${r}" => merge(res, { pipeline = p })
    }
  ]...)
}
resource "azuredevops_pipeline_authorization" "shared" {
  for_each = local.shared_authorizations
  # keys like "build/github", "promote/platform_secrets"
}
```

**Derive the desired set from reality.** `provision-pipelines.yml` computes
the app's environments from its resource groups
(`^<app>-([a-z0-9]{2,8})-rg$`), plus `ci` always, plus the one being added,
and writes them to `ci.auto.tfvars.json`. A destroyed environment drops out
on the next run; re-running is always safe.

**Failure seen (ledger 62):** the Azure DevOps API keeps one permissions
document per resource; parallel writes collide (`TF400898`). Apply that
root with `-parallelism=1`, set per root, not globally.

## 9. Running it: plan → review → apply

Terraform for the platform never runs from a laptop against shared state
(except the documented bootstrap and break-glass).

| Step | Launchpad |
|---|---|
| plan | `plan-cluster.yml` (`gh workflow run plan-cluster.yml --ref develop` or `main`): saves the plan as an artifact and prints the summary |
| review | a person reads the plan; the [ledger](../architecture/08-claude-code-handoff.md) lists the diffs that are expected (34, 87, 88) |
| apply | `apply-cluster.yml` from `main` only: typed confirmation `apply`, the reviewed plan's run id, applies **that** saved plan |
| serialize | `concurrency: cluster-terraform`, shared with every workflow that writes the cluster state |
| pin Terraform | `terraform_version: "1.9.8"` in the cluster workflows |

**Rule:** a platform change is merged first, planned from the branch it
will be applied from, reviewed, then applied. A plan from `develop` is a
preview; the apply always uses a plan made from `main`.

**Rule:** when a release has both a platform apply and an app that depends
on it (for example a new setting the API requires), the order is merge the
platform → apply → only then merge the consumer.

**Failure seen (ledger 7):** every declared variable without a default must
be passed in CI even with `-target`, or Terraform prompts and the job hangs.
Always `-input=false`.

## 10. Releasing modules to apps

The platform repo is also where app building blocks are made. The platform
side of releasing them:

* `modules/*` and the pipeline templates are released together as **one
  tag** of the platform repo (`vX.Y.Z`); release candidates (`-rc.N`) are
  live-tested on both pipeline systems before the final tag.
* Provider major upgrades in modules are breaking for apps: the app Terraform folder's
  own `required_providers` must move in the same release (azurerm 4 → 5
  moved the modules and the app template together in v0.14.0).
* A module change used by the platform itself (local path) reaches the
  cluster on the next cluster apply; it reaches apps only when they move
  their pin.

How apps consume a release is in the app pattern:
[versioning and upgrades](./terraform-apps.md#9-consuming-platform-releases).
Process page: [release-platform.md](../processes/release-platform.md).

## 11. What the platform hands to apps

The contract between the two patterns. Apps depend on these and nothing
else from the platform:

| Handed over | How | Used by apps for |
|---|---|---|
| AKS OIDC issuer URL | cluster output → pipeline variable `aks_oidc_issuer_url` | the app identity's federated credential |
| app state account | bootstrap → CI variables | each environment's backend |
| `launchpad-app-workflows` identity | bootstrap | running app environment Terraform |
| ACR, platform variable groups | cluster outputs → `azure-devops/platform` | build and deploy |
| platform-api's principal id | cluster output → pipeline variable | write access to app Key Vault secrets |
| modules and pipeline templates | git tag | everything the app environment contains |

**Rule:** if an app needs something new from the platform, add it to this
contract (an output, a variable group entry, a tag) rather than letting the
app read the platform's state.

## 12. Gotchas (field notes)

| Area | Symptom | Rule |
|---|---|---|
| CI | job hangs on a prompt | `-input=false`, pass every variable (ledger 7) |
| Kubernetes/Helm providers | auth errors on a from-scratch apply | providers configured from a resource that doesn't exist yet: stage the first apply (cluster first) |
| AKS auth switch | Terraform locks itself out | change cluster auth across several applies (ledger 37) |
| AKS | `upgrade_settings` in every plan | known drift, accept (ledger 34) |
| azurerm 5 | `node_provisioning_profile` required; plan sets `default_node_pools` | set `mode = "Manual"`, ignore `default_node_pools` (ledger 88) |
| helm provider 3 | every `helm_release` "updated in-place" once | state format change, no chart or values change; one upgrade per release on the first apply (ledger 87) |
| Key Vault (hand-seeded) | real secret overwritten by the placeholder | never change attributes of a secret with `ignore_changes = [value]` through Terraform (ledger 86) |
| Shared modules | `RoleAssignmentExists` 409 | gate caller-specific resources behind a defaulted flag (ledger 33) |
| Azure DevOps provider | random `TF400898` | `-parallelism=1` for that root (ledger 62) |
| Backend in Azure DevOps | HTTP 405 `githubAssertion` | Terraform ≥ 1.11.2 for Azure DevOps OIDC (ledger 61) |
| Local validate | false provider errors | stale gitignored lock file: validate in a clean copy |

## 13. Adopting it in another project

1. **Bootstrap script** (idempotent, with a check mode): separate state
   accounts for platform and apps, with versioning, soft delete, a lock and
   shared key off; one identity per layer with federated credentials for
   your CI's protected branches; every manual step recorded as a
   prerequisite with a verification command.
2. **Platform root** with an empty backend, pinned providers, and outputs
   for everything apps need (§11).
3. **Plan and apply pipelines**: plan from protected branches, apply only
   from the release branch, applying the reviewed saved plan, serialized.
4. **Separate roots** for anything that configures a SaaS (CI system, DNS
   provider), each with its own state, reading the platform's outputs.
5. **Modules in the same repo**, used by local path by the platform and
   released by tag to apps ([app pattern](./terraform-apps.md)).
6. **A ledger of expected plan diffs**, so reviewers can tell drift from
   real change.

Minimal platform root:

```hcl
# cluster/providers.tf
terraform {
  required_version = ">= 1.9"
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "~> 5.14" }
  }
  backend "azurerm" {}
}
provider "azurerm" {
  features {}
  storage_use_azuread = true
}
```

---

Where things live in Launchpad: `scripts/bootstrap-platform.sh`, `cluster/`,
`azure-devops/{platform,app}/`, `.github/workflows/plan-cluster.yml`,
`apply-cluster.yml`, `provision-pipelines.yml`.
