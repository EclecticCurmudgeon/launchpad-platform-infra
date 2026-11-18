# Pattern: layered Terraform for a platform and its per-app environments

> **In one sentence:** a small number of Terraform *roots*, each with its own
> state, its own identity and its own job, plus versioned *modules* that
> hold the logic, so one platform can stamp out isolated, repeatable
> environments for any number of apps without copying infrastructure code
> or sharing secrets.

This page explains the pattern on its own terms, so you can reuse it in
another project, and uses Launchpad as the worked example throughout. Every
"Launchpad:" note points at real files in this workspace. Rules are written
as **Rule**, the reasoning as **Why**, and what goes wrong without them as
**Failure seen**, taken from this project's
[ledger](../architecture/08-claude-code-handoff.md) where one exists.

Contents:

1. [When to use it](#1-when-to-use-it)
2. [The shape](#2-the-shape)
3. [Principles](#3-principles)
4. [Layer 0: bootstrap (not Terraform)](#4-layer-0-bootstrap-not-terraform)
5. [State: layout, backend and access](#5-state-layout-backend-and-access)
6. [Authentication: no keys anywhere](#6-authentication-no-keys-anywhere)
7. [Modules: where the logic lives](#7-modules-where-the-logic-lives)
8. [The instance root: one environment of one app](#8-the-instance-root-one-environment-of-one-app)
9. [Platform roots that manage a SaaS (Azure DevOps)](#9-platform-roots-that-manage-a-saas-azure-devops)
10. [Running Terraform: the pipeline wrapper](#10-running-terraform-the-pipeline-wrapper)
11. [Versioning and releases](#11-versioning-and-releases)
12. [Gotchas (field notes)](#12-gotchas-field-notes)
13. [Known debts and the target](#13-known-debts-and-the-target)
14. [Adopting it in another project](#14-adopting-it-in-another-project)

---

## 1. When to use it

Use this pattern when:

* a **platform team** owns shared infrastructure (a cluster, a registry, a
  vault, DNS, CI identities), and
* **many apps** each need the same kind of infrastructure, per environment
  (dev/qa/prod, or here `ci`, `qa`, ...), chosen from a menu (storage, a
  vault, a database, a queue, a cache), and
* environments are created and destroyed **by automation** (a portal, an
  API, an agent), not by people editing `.tf` files.

Don't use it for a single app with one environment: one root and a
`.tfvars` per environment is simpler.

## 2. The shape

```mermaid
flowchart TB
  subgraph L0["Layer 0: bootstrap (idempotent script, run once by an owner)"]
    B1[state storage accounts + containers, hardened]
    B2[CI identities + federated credentials + role grants]
  end

  subgraph L1["Layer 1: platform root (one state)"]
    C[cluster/ : AKS, ACR, platform Key Vault, ArgoCD, DNS, Entra apps]
  end

  subgraph L2["Layer 2: platform automation roots (one state each)"]
    P[azure-devops/platform : shared variable groups]
    A["azure-devops/app : one app's pipelines (state per app)"]
  end

  subgraph M["Versioned modules (git tag)"]
    M1[modules/storage]
    M2[modules/keyvault]
    M3[modules/sql]
    M4[modules/servicebus]
    M5[modules/redis]
  end

  subgraph L3["Layer 3: instance roots (state per app per environment)"]
    I["&lt;app&gt;-infra : RG + identity + federated credential + chosen modules"]
  end

  L0 --> L1
  C -- "outputs (remote state)" --> P
  C -- "OIDC issuer, ACR, vault names (pipeline variables)" --> I
  P --> A
  I -- "source = git::...//modules/x?ref=vX" --> M
  C -- "local path" --> M2
```

| Layer | What | How many | State key | Runs as |
|---|---|---|---|---|
| 0 | bootstrap script (not Terraform) | 1 | — | a human owner |
| 1 | `cluster/` | 1 | `cluster.tfstate` (container `cluster`) | `launchpad-cluster-apply` |
| 2 | `azure-devops/platform` | 1 | `azure-devops/platform.tfstate` (container `cluster`) | `launchpad-cluster-apply` |
| 2 | `azure-devops/app` | 1 per app | `azure-devops/apps/<app>.tfstate` (container `cluster`) | `launchpad-cluster-apply` |
| 3 | `<app>-infra` root | 1 per app per env | `<app>/<env>.tfstate` (app state account) | `launchpad-app-workflows` |
| — | `modules/*` | 5 | none (modules have no state) | — |

## 3. Principles

Each principle is expanded in the section that applies it.

1. **One state per blast radius.** A state file is the unit of locking,
   of failure and of deletion. The platform has one; each app environment
   has its own. Destroying `orders-service/qa` can't touch `ci` or another
   app, because it's a different state with different resources. (§5)
2. **Roots are thin, modules are thick.** Roots wire things together
   (names, which modules, which identity); modules contain the resources
   and their rules. (§7, §8)
3. **Modules are versioned like software** and consumed by tag. An app
   changes behaviour only when its pin moves. (§11)
4. **Nothing environment-specific in version control.** Backends use
   partial configuration (`backend "azurerm" {}`) filled at `init`;
   identities and IDs come from variables or data sources. (§5)
5. **No secrets and no keys.** State access, cloud access and CI access all
   use Entra tokens from federated (OIDC) identities; storage account keys
   are turned off. (§6)
6. **Identity per layer, least privilege per identity.** The identity that
   applies app environments can't modify the cluster, and vice versa. (§6)
7. **Desired state is data.** What an environment contains comes from a
   descriptor (`descriptor.yaml`: `resources: [storage, keyvault]`), passed
   as a variable list; modules switch on with `count`. Nobody edits
   Terraform to add a database to an app. (§8)
8. **Derive from reality, re-run safely.** Every apply is idempotent. Lists
   such as "which environments exist" are computed from what's really there
   (resource groups) rather than remembered, so a re-run converges. (§9)
9. **Values owned elsewhere are placeholders.** Terraform creates a secret
   with a placeholder and then ignores its value forever; the owner (an
   API, a person) sets the real one. (§7)
10. **Terraform only runs in pipelines**, with a pinned version, with
    plan/approve/apply where it matters, and with its outputs handed on as
    JSON. (§10)

## 4. Layer 0: bootstrap (not Terraform)

**Rule:** what Terraform needs in order to run (its state storage, the
identities it runs as, their role grants and federated credentials) is
created by an **idempotent script**, not by Terraform.

**Why:** a Terraform root can't create its own backend, and the identity
that applies the platform needs permissions (Owner-level, directory roles)
that you don't want it to be able to grant itself. A script that checks
before it creates is safe to re-run, has a `--check` mode, and is easy to
read as documentation of what exists.

Launchpad: [`scripts/bootstrap-platform.sh`](../../scripts/bootstrap-platform.sh)
(`--check`, default create, `--apply`). It ensures:

* state resource group, storage accounts and containers (`cluster` for the
  platform, `tfstate` for apps), with TLS 1.2, blob versioning, blob and
  container soft delete (30 days), a `CanNotDelete` lock, and **shared key
  access off** (Entra only);
* `launchpad-cluster-apply`: app + service principal, GitHub OIDC
  federated credentials for `main` and `develop` of the platform repo,
  Contributor + User Access Administrator on the subscription, Storage Blob
  Data Contributor on the cluster state account, Application Administrator
  in the directory;
* `launchpad-app-workflows`: app + service principal, Contributor + User
  Access Administrator, Storage Blob Data Contributor on the app state
  account;
* the CI variables that tell workflows where state is.

Every manual step outside the script is a numbered prerequisite with a
verification check ([prerequisites.md](../prerequisites.md)).

## 5. State: layout, backend and access

### Layout

| Account (resource group `launchpad-tfstate-rg`) | Container | Keys | Writers |
|---|---|---|---|
| cluster state account | `cluster` | `cluster.tfstate`, `azure-devops/platform.tfstate`, `azure-devops/apps/<app>.tfstate` | `launchpad-cluster-apply` |
| app state account | `tfstate` | `<app>/<env>.tfstate` | `launchpad-app-workflows` |

**Rule:** separate **accounts** (or at least containers with separate
role assignments) for platform state and app state.

**Why:** the app identity can then read and write every app's state but
not the platform's. A compromised app pipeline can't rewrite the cluster's
state.

**Rule:** the key encodes ownership: `<app>/<env>.tfstate`.

**Why:** one container serves every app; a decommission knows exactly
which blobs belong to an app; there is no per-app backend to provision.

### Backend: partial configuration

Every root declares an empty backend:

```hcl
terraform {
  backend "azurerm" {}
}
```

and gets its values at `init`:

```bash
terraform init -input=false \
  -backend-config="resource_group_name=$TF_STATE_RG" \
  -backend-config="storage_account_name=$TF_STATE_SA" \
  -backend-config="container_name=$TF_STATE_CONTAINER" \
  -backend-config="key=$APP/$ENV.tfstate" \
  -backend-config="use_azuread_auth=true"
```

**Why:** the same root code serves every app and every environment; only
the key differs. Locally, a gitignored `backend.hcl` holds the same values
(Launchpad: [`cluster/backend.hcl.example`](../../cluster/backend.hcl.example)).

### Hardening

* `use_azuread_auth=true` on every backend, and **shared key access off**
  on the accounts: there is no key to leak.
* Blob versioning + soft delete: a bad apply or an accidental delete is
  recoverable from a previous version of the state blob.
* A `CanNotDelete` lock on the account.
* Azure blob leases are Terraform's state lock: two applies of the same
  state can't overlap; the second waits or fails with a lock error.

**Failure seen (ledger 64):** turning shared key off broke every new app,
because the template's default branch still pinned an older release whose
backend used an account key. Change state access only together with every
consumer that can still be generated from an old ref.

## 6. Authentication: no keys anywhere

| Who | Authenticates to Azure as | How |
|---|---|---|
| platform apply (GitHub Actions) | `launchpad-cluster-apply` | GitHub OIDC (`azure/login`, `id-token: write`), federated credential per branch |
| app environment apply (GitHub Actions) | `launchpad-app-workflows` | GitHub OIDC, federated credential per app repo |
| app environment apply (Azure DevOps) | `launchpad-app-workflows` | Azure DevOps service connection with workload identity federation |
| the app's pods | the instance's managed identity | AKS workload identity: federated credential for the pod's ServiceAccount |
| platform-api | `launchpad-orchestrator` | AKS workload identity |

Provider and backend settings for OIDC in Azure DevOps (Terraform ≥
1.11.2):

```bash
export ARM_USE_OIDC=true ARM_USE_CLI=false
export ARM_CLIENT_ID=... ARM_TENANT_ID=... ARM_SUBSCRIPTION_ID=...
export ARM_ADO_PIPELINE_SERVICE_CONNECTION_ID=<service connection id>
export ARM_OIDC_REQUEST_TOKEN="$(System.AccessToken)"   # passed in env
```

`storage_use_azuread = true` in the `azurerm` provider makes the
provider's own data-plane calls (for example its check that a new storage
account's blob service is up) use Entra too.

**Rule:** each identity gets exactly the roles its layer needs, and
roles that write data (Key Vault Secrets Officer) are scoped to one
resource, never the subscription.

Launchpad: `modules/keyvault` grants the deploying identity *Key Vault
Secrets Officer* **on that one vault** so it can write placeholders, and
the app's own identity *Key Vault Secrets User* (read) on it.

**Failure seen (ledger 45, 58):** a new federated credential can be
rejected (`AADSTS700213`) for a minute or more after creation, then
accepted. The environment pipelines retry Terraform only on that error
(30/60/90/120 s) rather than waiting a fixed time.

## 7. Modules: where the logic lives

### Anatomy

```
modules/keyvault/
  versions.tf    # required_providers only (no provider blocks, no backend)
  variables.tf   # every input typed and described; defaults only where safe
  main.tf        # resources
  outputs.tf     # everything a caller or renderer needs, described
```

**Rule:** modules never configure providers or backends; they declare
`required_providers` once (`versions.tf`) and inherit configured providers
from the root.

**Failure seen (ledger 6):** more than one `required_providers` block in a
module is an error. Keep exactly one, in `versions.tf`.

### Contract: inputs and outputs

A module is an API. Launchpad's resource modules share one contract so
roots stay uniform:

| Input | Meaning |
|---|---|
| `name` | base name; the module adds a suffix and enforces Azure's rules |
| `resource_group_name`, `location` | where |
| `principal_id` | the identity that gets data-plane access (the app's managed identity) |
| resource-specific options | SKU, HA, auto-pause, ... with safe defaults |

| Output | Meaning |
|---|---|
| `name` | the real (suffixed) name: callers use this, never their input |
| `id` | resource ID |
| endpoint(s) | what the app needs to connect (`uri`, `primary_blob_endpoint`, FQDN, ...) |

### Names: budgets and suffixes

Azure names are global and length-limited. The module owns the rule:

```hcl
resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
}

resource "azurerm_key_vault" "this" {
  name = substr("${var.name}-${random_string.suffix.result}", 0, 24)
  # ...
}
```

and the root budgets the base name so the meaningful part survives
truncation:

```hcl
locals {
  # Key Vault: 3-24 chars, no "--"; the module appends "-<6 random>".
  # 8 (app) + 1 + 8 (env) + 3 = 20 at most before the suffix.
  keyvault_base = "${trimsuffix(substr(var.app_name, 0, 8), "-")}-${var.env}-kv"
}
```

**Why:** a random suffix makes re-creation after a delete possible (soft
deleted vaults keep their name for days), and the name stays readable.

### Access inside the module

The module creates the resource **and** the role assignment that makes it
usable:

```hcl
resource "azurerm_role_assignment" "secrets_user" {
  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = var.principal_id
}
```

**Why:** a resource nobody can use is a bug; callers can't forget the
grant.

### Placeholders for values owned elsewhere

```hcl
resource "time_sleep" "wait_for_deployer_rbac" {
  depends_on      = [azurerm_role_assignment.deployer_secrets_officer]
  create_duration = "30s" # RBAC propagation
}

resource "azurerm_key_vault_secret" "named" {
  for_each     = toset(var.secret_names)
  name         = each.value
  value        = "placeholder-set-a-real-value"
  key_vault_id = azurerm_key_vault.this.id
  tags         = { "launchpad-placeholder" = "true" }
  depends_on   = [time_sleep.wait_for_deployer_rbac]

  lifecycle {
    ignore_changes = [value, tags] # the owner sets the real value later
  }
}
```

**Why:** consumers (the CSI driver mounting secrets) fail if a secret is
missing, so Terraform guarantees it exists; but Terraform must never
overwrite the real value, so it ignores the value after creation. The tag
lets tools show "not set yet".

### Feature flags for shared modules

**Failure seen (ledger 33):** the platform vault uses the same module as
app vaults; an app-only addition (the deployer's Secrets Officer grant)
collided with the platform's own grant (409 `RoleAssignmentExists`). Fix:
a flag with a default matching existing callers
(`create_app_secret_placeholder = true`), which the platform sets to
`false`. New behaviour goes behind a variable whose default keeps old
callers unchanged.

## 8. The instance root: one environment of one app

Launchpad: `launchpad-app-infra-template` → every `<app>-infra` repo.

```hcl
locals {
  instance            = "${var.app_name}-${var.env}"
  namespace           = coalesce(var.namespace, local.instance)
  service_account_sub = "system:serviceaccount:${local.namespace}:${local.instance}-sa"
}

resource "azurerm_resource_group" "app" {
  name     = "${local.instance}-rg"
  location = var.location
}

# The instance's own identity; every module grants it access.
resource "azurerm_user_assigned_identity" "app" {
  name                = "${local.instance}-identity"
  resource_group_name = azurerm_resource_group.app.name
  location            = azurerm_resource_group.app.location
}

# Pods in the instance's namespace sign in as that identity.
resource "azurerm_federated_identity_credential" "app" {
  name                      = "${local.instance}-fic"
  user_assigned_identity_id = azurerm_user_assigned_identity.app.id
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = var.aks_oidc_issuer_url
  subject                   = local.service_account_sub
}

module "storage" {
  count  = contains(var.enabled_resources, "storage") ? 1 : 0
  source = "git::https://github.com/<owner>/<platform-repo>.git//modules/storage?ref=v0.8.2"

  name                = "${substr(replace(var.app_name, "-", ""), 0, 10)}${var.env}"
  resource_group_name = azurerm_resource_group.app.name
  location            = azurerm_resource_group.app.location
  principal_id        = azurerm_user_assigned_identity.app.principal_id
}
# ... one block per resource type, same shape
```

Key decisions:

* **Everything per instance**: resource group, identity, credential,
  resources. Environments never share Azure resources, identity or state.
  Destroying an environment is destroying its resource group
  (`prevent_deletion_if_contains_resources = false` in the provider, POC
  choice).
* **Menu via `count`**: `enabled_resources` is a validated list:

  ```hcl
  variable "enabled_resources" {
    type    = list(string)
    default = []
    validation {
      condition     = alltrue([for r in var.enabled_resources : contains(["storage", "keyvault", "sql", "servicebus", "redis"], r)])
      error_message = "Unknown resource type."
    }
  }
  ```

  One explicit `module` block per type (rather than a generic `for_each`
  dispatcher) because types take different inputs. Adding a type is a
  checklist: module, block, outputs, the allowed list, and the consumers'
  lists.
* **Overrides per environment** in `environments/<env>.tfvars`
  (committed, app-owned, never overwritten by the platform): SKUs, HA,
  region.
* **Outputs are the interface to the next step**: `terraform output -json`
  is rendered into the deployment's values (vault name, identity client id,
  endpoints). Outputs are a contract like module outputs; renaming one
  breaks the renderer.
* **Removal is two-phase** for stateful types: a resource dropped from the
  descriptor is kept (`pendingRemoval`) until someone confirms deleting its
  data; the pipeline then applies without it.

## 9. Platform roots that manage a SaaS (Azure DevOps)

The same pattern manages things that aren't Azure resources. Launchpad's
`azure-devops/platform` (shared variable groups) and `azure-devops/app`
(one app's five pipelines, its environments with exclusive locks, every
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
groups from the app root, an identity's descriptor). A root owns only what
it creates.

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
  for_each    = local.shared_authorizations
  # keys like "build/github", "promote/platform_secrets"
}
```

**Derive the desired set from reality.** The workflow computes the app's
environments from its resource groups (`^<app>-([a-z0-9]{2,8})-rg$`), plus
`ci` always, plus the one being added, and writes them to
`ci.auto.tfvars.json`. A destroyed environment drops out on the next run;
re-running is always safe.

**Failure seen (ledger 62):** the Azure DevOps API keeps one permissions
document per resource; parallel writes collide (`TF400898`). Apply that
root with `-parallelism=1` (`TF_CLI_ARGS_apply=-parallelism=1`). Some APIs
need serial applies; set it per root, not globally.

## 10. Running Terraform: the pipeline wrapper

Terraform never runs from a laptop against shared state (except the
documented bootstrap and break-glass). The wrapper (a GitHub reusable
workflow or an Azure DevOps template) is part of the pattern:

| Responsibility | Launchpad |
|---|---|
| pin the Terraform version | `terraformVersion: 1.11.4` (templates), `1.9.8` (cluster workflow) |
| sign in with OIDC, no secrets | `azure/login` / service connection |
| `init` with partial backend config | §5 |
| validate inputs before Terraform sees them | env name regex, resource list, secret names `^[a-z0-9,-]*$` |
| build `-var` in a defined precedence | explicit input → `environments/<env>.tfvars` → platform default |
| serialize per environment | GitHub `concurrency: env-<app>-<env>`; Azure DevOps exclusive lock on environment `<app>-<env>` |
| plan → approval → apply for the platform | `apply-cluster.yml`: plan artifact, typed confirmation, apply the saved plan |
| hand on outputs | `terraform output -json > tf-outputs.json` → renderer → GitOps commit |
| retry only known-transient errors | `AADSTS700213` after a new federated credential |

**Failure seen (ledger 55):** a `-var` given after `-var-file` wins.
Passing `-var location=eastus` by default silently overrode `location` in
`environments/<env>.tfvars`. Only pass a `-var` when it was explicitly
asked for, and let the file win otherwise.

**Failure seen (ledger 7):** every declared variable without a default
must be passed in CI even with `-target`, or Terraform prompts and the job
hangs. Always `-input=false`.

**Failure seen (ledger 66):** in Azure DevOps, pipeline values whose
*name* contains `SECRET` are treated as secrets and don't reach scripts
(even via `env:`); Terraform then got `Missing expression`. Name variables
for what they are and validate parameters before inlining them.

## 11. Versioning and releases

* Modules (and pipeline templates) are released together as one tag of the
  platform repo (`vX.Y.Z`). Pre-releases (`-rc.N`) for testing.
* Consumers pin: `source = "git::https://github.com/<owner>/<repo>.git//modules/storage?ref=v0.8.2"`.
  Private repo: the pipeline mints a short-lived read token (a GitHub App
  installation token, not a PAT) and rewrites the git URL for `init`.
* All pins in a consumer move together ("keep equal to the other platform
  pins"); a script moves them
  ([`bump-platform-ref.sh`](../../scripts/bump-platform-ref.sh),
  [release process](../processes/release-platform.md)).
* The platform's own root uses modules by **local path**
  (`source = "../modules/keyvault"`), so platform and modules change in one
  commit; apps get the change only when they move their pin.

**Failure seen (ledger 27):** a module fix doesn't reach existing apps
until their pin moves and their environments are re-applied. Releases are
a two-step: tag, then bump each consumer.

**Failure seen (ledger 63–64):** state written by a newer Terraform can't
be read by an older one. When two pipelines (GitHub at 1.9.8, Azure DevOps
at 1.11.4) can apply the same state, everything that touches that state
must use the newer version from the first time the newer one writes it.

## 12. Gotchas (field notes)

| Area | Symptom | Rule |
|---|---|---|
| Modules | duplicate `required_providers` | one block per module, in `versions.tf` (ledger 6) |
| CI | job hangs on a prompt | `-input=false`, pass every variable (ledger 7) |
| Key Vault | `SecretNotFound` mount failures | create placeholders; data-plane writes need Secrets Officer, Contributor isn't enough (ledger 26) |
| Key Vault names | invalid name with `--` | trim trailing `-` before joining (`trimsuffix`) |
| Shared modules | `RoleAssignmentExists` 409 | gate caller-specific resources behind a defaulted flag (ledger 33) |
| Kubernetes providers | auth errors on a from-scratch apply | providers configured from a resource that doesn't exist yet: apply in stages (cluster first) |
| AKS auth switch | Terraform locks itself out | change cluster auth across several applies (ledger 37) |
| Entra | `AADSTS700213` right after a credential is created | retry on that error only (ledger 45, 58) |
| azurerm 4.x | `KeyBasedAuthenticationNotPermitted` creating storage | `storage_use_azuread = true` (ledger 54) |
| Variables | `.tfvars` value ignored | `-var` beats `-var-file` (ledger 55) |
| Backend in Azure DevOps | HTTP 405 `githubAssertion` | Terraform ≥ 1.11.2 for Azure DevOps OIDC (ledger 61) |
| Azure DevOps provider | random `TF400898` | `-parallelism=1` for that root (ledger 62) |
| State versions | older Terraform can't read state | one Terraform version per state, upgrade all writers together (§11) |

## 13. Known debts and the target

* **The instance root is copied, not referenced.** Each `<app>-infra`
  holds ~305 identical lines (`main.tf`, `variables.tf`, `outputs.tf`,
  `providers.tf`), re-copied by every release bump
  ([duplication analysis](../evolution/02-terraform-duplication.md)).
  Target (evolution Phase 2): a versioned `modules/app-environment` holding
  all of it, leaving each app a ~40-line root (providers, backend, one
  module call, and an extension point for app-owned resources) with the
  same state key, so no state migration beyond `moved` blocks
  ([target](../evolution/03-target-architecture.md),
  [migration](../evolution/04-migration-compatibility.md)).
* **Two Terraform versions** while GitHub workflows and Azure DevOps
  pipelines coexist (1.9.8 / 1.11.4); converges at the cut-over.
* **No automated tests of modules** (`terraform test` or plan assertions);
  verification is a throwaway app applied end to end.

## 14. Adopting it in another project

Checklist, in order:

1. **Bootstrap script** (idempotent, `--check`): state account(s) with
   versioning, soft delete, lock, shared key off; one identity per layer
   with federated credentials for your CI; record every manual step as a
   prerequisite with a verification command.
2. **Platform root** with an empty backend, pinned providers, outputs for
   everything consumers need (registry, OIDC issuer, vault names).
3. **Modules**, one per resource type, each with the §7 contract:
   suffixed names, built-in role assignment for `principal_id`,
   placeholders with `ignore_changes` for externally owned values, flags
   with backward-compatible defaults.
4. **Instance root template**: RG + managed identity + federated
   credential + one `count`-gated module block per type, a validated
   `enabled_resources`, per-environment `.tfvars`, outputs as the renderer
   contract. (Better: put this in an `app-environment` module from day
   one; §13.)
5. **State key convention** `<app>/<env>.tfstate` in an app state account
   only the app identity can write.
6. **Pipeline wrapper**: pinned Terraform, OIDC, partial backend init,
   input validation, defined `-var` precedence, per-environment
   serialization, `output -json` handoff, targeted retries.
7. **Release by tag**; consumers pin; a script moves pins; never change
   state access or Terraform versions without moving every consumer.

Minimal skeletons:

```hcl
# platform/providers.tf
terraform {
  required_version = ">= 1.11.2"
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "~> 4.0" }
  }
  backend "azurerm" {}
}
provider "azurerm" {
  features {}
  storage_use_azuread = true
}
```

```hcl
# modules/<type>/versions.tf
terraform {
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = ">= 4.0" }
    random  = { source = "hashicorp/random", version = ">= 3.6" }
  }
}
```

```hcl
# <app>-infra/main.tf (instance root)
locals { instance = "${var.app_name}-${var.env}" }

resource "azurerm_resource_group" "app" {
  name     = "${local.instance}-rg"
  location = var.location
}

resource "azurerm_user_assigned_identity" "app" {
  name                = "${local.instance}-identity"
  resource_group_name = azurerm_resource_group.app.name
  location            = var.location
}

module "storage" {
  count               = contains(var.enabled_resources, "storage") ? 1 : 0
  source              = "git::https://github.com/<owner>/<platform>.git//modules/storage?ref=v1.0.0"
  name                = "${substr(replace(var.app_name, "-", ""), 0, 10)}${var.env}"
  resource_group_name = azurerm_resource_group.app.name
  location            = var.location
  principal_id        = azurerm_user_assigned_identity.app.principal_id
}
```

```bash
# pipeline: one environment
terraform init -input=false \
  -backend-config="resource_group_name=$TF_STATE_RG" \
  -backend-config="storage_account_name=$TF_STATE_SA" \
  -backend-config="container_name=$TF_STATE_CONTAINER" \
  -backend-config="key=$APP/$ENV.tfstate" \
  -backend-config="use_azuread_auth=true"
var_file=(); [ -f "environments/$ENV.tfvars" ] && var_file=(-var-file "environments/$ENV.tfvars")
terraform apply -auto-approve -input=false "${var_file[@]}" \
  -var "app_name=$APP" -var "env=$ENV" \
  -var "enabled_resources=$(jq -cn --arg r "$RESOURCES" '$r | split(",") | map(select(length > 0))')"
terraform output -json > tf-outputs.json
```

---

Where things live in Launchpad: `scripts/bootstrap-platform.sh`,
`cluster/`, `azure-devops/{platform,app}/`, `modules/`,
`launchpad-app-infra-template/` (instance root),
`pipelines/templates/create-environment.yml` and
`.github/workflows/wf-create-environment.yml` (wrappers),
`.github/workflows/apply-cluster.yml`, `provision-pipelines.yml`.
