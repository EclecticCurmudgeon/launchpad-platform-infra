# App pattern 1: shared environment module (CURRENT)

> **Status: CURRENT.** Every Launchpad app works this way today (since
> v0.10.0). The alternatives are [own full `main.tf`](./app-own-main-tf.md)
> and a [generated `main.tf`](./app-generated.md).

> **In one sentence:** each app's Terraform file is a single short call to
> one platform-owned recipe, the `app-environment` module, which builds the
> whole environment from the list of resources the app asked for.

Part of the [Terraform patterns](./README.md).

## The idea

Think of a set menu at a restaurant. The kitchen (the platform) owns the
recipe for "an app environment": a resource group, an identity for the app,
and any of five dishes (storage, Key Vault, SQL, Service Bus, Redis). The
app only hands in its order (`descriptor.yaml`). The app's own Terraform
file holds nothing but "cook the platform's recipe, version v0.15.0, with
this order".

So every app is built the same way, and a better recipe reaches all apps
by changing one version number.

## How it works

```mermaid
flowchart LR
  A[descriptor.yaml:<br/>storage, sql] --> B[Environment pipeline]
  B --> C[App's main.tf:<br/>one call to<br/>app-environment v0.15.0]
  C --> D[Platform recipe builds:<br/>resource group, identity,<br/>storage, sql]
  D --> E[Results go to the<br/>deployment settings]
```

1. **The app says what it needs** in `descriptor.yaml`, next to its code.
2. **A pipeline runs** when an environment is created, promoted with a
   resource change, or removed.
3. **The app's `main.tf` is one call** to the platform's `app-environment`
   module, pinned to a release, passing the order through.
4. **The module builds the environment**: resource group
   `<app>-<env>-rg`, the app's own identity, and only the listed
   resources.
5. **Terraform keeps one record per environment**, so environments never
   affect each other.
6. **The results** (names, addresses, the identity) are written into the
   app's deployment settings for ArgoCD.

## What the app team owns, and what the platform owns

| The platform owns | The app team owns |
|---|---|
| The recipe (`app-environment`) and the five resource modules | The order: `descriptor.yaml` |
| The app's `main.tf`, `variables.tf`, `outputs.tf`, `providers.tf` (rewritten by each platform release) | `custom.tf` for anything extra the app needs |
| | `environments/<env>.tfvars` for per-environment values |

## What it is good at, and what it costs

| Good at | Costs |
|---|---|
| Every app is identical; no copy can drift | To see exactly what gets built you have to open the module in the platform repo |
| A platform improvement reaches an app by changing one version number | Every app gets the same shape; a one-off difference needs `custom.tf` or a module change |
| The app's file has nothing worth editing, so nothing gets lost when a release rewrites it | The module can build all five types, even though an app may use one |
| Fewest moving parts of the three patterns | |

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| App infra repo (`<app>-infra`, or `infrastructure/` in a single-repo app), created from `launchpad-app-infra-template` | `main.tf`, `variables.tf`, `outputs.tf`, `providers.tf` | the thin, platform-owned Terraform folder |
| | `custom.tf`, `environments/<env>.tfvars` | the app's own additions and values (never overwritten) |
| App code repo | `descriptor.yaml` | the order |
| `launchpad-platform-infra` | `modules/app-environment/` | the recipe for one environment |
| | `modules/storage/`, `keyvault/`, `sql/`, `servicebus/`, `redis/` | the resource menu |
| | `pipelines/templates/`, `.github/workflows/wf-*.yml` | the environment pipelines |
| | `tools/render-values/` | turns the results into deployment settings |
| | `scripts/bump-platform-ref.sh` | moves an app to a new release |
| `launchpad-gitops` | `applications/<app>/<env>/` | the deployment settings ArgoCD reads |

## Technical detail

For engineers. The first group is specific to this pattern; the second
applies to **every** app pattern (the alternatives refer here). Each
section opens on click.

### Specific to this pattern

<details>
<summary><b>The shape</b></summary>

```mermaid
flowchart TB
  D["descriptor.yaml<br/>resources: [keyvault, sql, redis]"] --> W

  subgraph REPO["app repo: {app}-infra (split) or {app}/infrastructure (single)"]
    R["main.tf : module environment (?ref=vX.Y.Z)<br/>custom.tf : the app's own extras<br/>environments/{env}.tfvars : overrides"]
  end

  W["environment pipeline<br/>(GitHub reusable workflow or Azure DevOps template)"] --> R

  subgraph MOD["platform repo, tag vX.Y.Z"]
    AE["modules/app-environment<br/>RG + identity + federated credential"]
    AE --> S[modules/storage]
    AE --> K[modules/keyvault]
    AE --> Q[modules/sql]
    AE --> B[modules/servicebus]
    AE --> X[modules/redis]
  end

  R -- "source = git::...//modules/app-environment?ref=vX.Y.Z" --> AE
  R --> ST[("state: {app}/{env}.tfstate")]
  R -- "terraform output -json" --> G["renderer → GitOps values"]
```

| Piece | How many | State | Runs as | Owned by |
|---|---|---|---|---|
| the app's Terraform folder (`main.tf`, `variables.tf`, `outputs.tf`, `providers.tf`) | 1 per app | — | — | platform (template; rewritten by releases) |
| `custom.tf`, `environments/*.tfvars` | 1 per app | — | — | the app |
| one apply of that root | 1 per app per env | `<app>/<env>.tfstate` (app state account) | `launchpad-app-workflows` | — |
| `modules/app-environment`, `modules/<type>` | 1 each | none | — | platform (released by tag) |

</details>

<details>
<summary><b>The app's Terraform folder: thin, per app repo</b></summary>

(Terraform calls the folder you run `apply` in a *root module*; here that's
the folder in the app's repo. It has no state of its own: each environment's
apply gets its own state; see "State".)

Launchpad: [`launchpad-app-infra-template`](https://github.com/EclecticCurmudgeon/launchpad-app-infra-template)
→ every `<app>-infra` repo (split layout) or `<app>/infrastructure/`
(single layout, [repo layout](../../processes/app-repo-layout.md)).

```hcl
# main.tf (template-owned)
module "environment" {
  source = "git::https://github.com/<owner>/<platform-repo>.git//modules/app-environment?ref=v0.14.0"

  app_name            = var.app_name
  env                 = var.env
  location            = var.location
  enabled_resources   = var.enabled_resources
  aks_oidc_issuer_url = var.aks_oidc_issuer_url
  # ... SKUs and options passed through
}
```

| File | Owner | Releases |
|---|---|---|
| `main.tf`, `variables.tf`, `outputs.tf`, `providers.tf` | platform (template) | rewritten by `bump-platform-ref.sh` |
| `custom.tf` | the app | never touched; applied with every environment, can use `module.environment.*` outputs |
| `environments/<env>.tfvars` | the app | never touched; per-environment overrides (SKUs, HA, region) |

Key decisions:

* **Providers and backend stay in the root**; modules never configure them.
* **Outputs are the interface to the next step**: `terraform output -json`
  is rendered into the deployment's values (vault name, identity client id,
  endpoints). Renaming an output breaks the renderer.
* **Moving logic into a module is a state migration**, done with `moved`
  blocks in the root (v0.10.0 moved everything into `module.environment`
  with no Azure change, ledger 78). Keep those blocks; they're harmless for
  newer apps.
* **Destroying an environment is destroying its resource group**
  (`prevent_deletion_if_contains_resources = false`, a POC choice).

</details>

<details>
<summary><b>The <code>app-environment</code> module</b></summary>

Launchpad: [`modules/app-environment`](../../../modules/app-environment).
Everything one environment needs:

* a resource group `<app>-<env>-rg`;
* a user-assigned managed identity `<app>-<env>-identity`, federated to the
  ServiceAccount the shared Helm chart creates
  (`system:serviceaccount:<app>-<env>:<app>-<env>-sa`), so pods sign in as
  it;
* one `count`-gated block per resource type, calling the sibling modules by
  relative path (`source = "../keyvault"`), so the app's one `?ref=` pins
  them all together.

```hcl
module "keyvault" {
  count        = contains(var.enabled_resources, "keyvault") ? 1 : 0
  source       = "../keyvault"
  name         = local.keyvault_base
  principal_id = azurerm_user_assigned_identity.app.principal_id
  # ...
}
```

**Menu via `count`.** `enabled_resources` is a validated list:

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

One explicit block per type (not a generic `for_each` dispatcher) because
types take different inputs. Adding a type is a checklist: a module, a
block, outputs, the allowed list, and the renderer's and platform-api's
lists.

**Removal is two-phase** for stateful types: a resource dropped from the
descriptor is kept (`pendingRemoval`) until someone confirms deleting its
data; the pipeline then applies without it.

</details>

### Shared by every app pattern

<details>
<summary><b>When to use it</b></summary>

Use this pattern when:

* **many apps** each need the same kind of infrastructure, per environment
  (here `ci`, `qa`, ...), chosen from a menu (storage, a vault, a database,
  a queue, a cache), and
* environments are created and destroyed **by automation** (a portal, an
  API, an agent), not by people editing `.tf` files, and
* a platform team provides the building blocks and the shared
  infrastructure ([platform pattern](./core-platform.md)).

Don't use it for a single app with one environment: one root and a
`.tfvars` per environment is simpler.

</details>

<details>
<summary><b>Principles</b></summary>

1. **One state per environment.** A state file is the unit of locking, of
   failure and of deletion. Destroying `orders-service/qa` can't touch `ci`
   or another app: different state, different resources.
2. **Everything per environment.** Resource group, managed identity,
   federated credential, resources: environments share nothing in Azure.
3. **Roots are thin, modules are thick.** The app's Terraform folder passes inputs to one
   module call; the logic lives in versioned modules.
4. **Desired state is data.** What an environment contains comes from
   `descriptor.yaml` (`resources: [...]`), passed as a list; modules switch
   on with `count`. Nobody edits Terraform to add a database.
5. **Modules are consumed by tag.** An app changes behaviour only when its
   pin moves.
6. **No keys.** The pipeline signs in with OIDC; the app's pods sign in as
   the environment's managed identity; data-plane access is role
   assignments, not connection strings with passwords.
7. **Re-runs converge.** Every apply is idempotent; the pipeline can run
   again after any failure.
8. **The app can extend, not fork.** App-owned files (`custom.tf`,
   `environments/*.tfvars`) are never touched by platform releases; the
   template-owned files are rewritten by each release.

</details>

<details>
<summary><b>State</b></summary>

**In short: one state file per app environment, and nothing app-wide.**

| State | One per | Contains | Written by |
|---|---|---|---|
| `<app>/<env>.tfstate` (app state account, container `tfstate`) | app + environment | that environment's resource group, managed identity and resources | the app's environment pipeline, as `launchpad-app-workflows` |
| `azure-devops/apps/<app>.tfstate` (**platform** state account) | app, Azure DevOps apps only | the app's Azure DevOps pipelines, environments and permissions; no Azure resources | the platform (`provision-pipelines.yml`), as `launchpad-cluster-apply` ([core platform, "Platform roots that manage a SaaS"](./core-platform.md)) |

Every environment applies the **same Terraform folder** with a different
state key. The app's repos, GitOps folders and GitHub settings aren't in
Terraform; platform-api creates them through the GitHub API.

**Rule:** the key encodes ownership: `<app>/<env>.tfstate`.

**Why:** one container serves every app; a decommission knows exactly
which blobs belong to an app; there is no per-app backend to provision.

**Rule:** the app's Terraform folder declares an empty backend and gets it at `init`:

```bash
terraform init -input=false \
  -backend-config="resource_group_name=$TF_STATE_RG" \
  -backend-config="storage_account_name=$TF_STATE_SA" \
  -backend-config="container_name=$TF_STATE_CONTAINER" \
  -backend-config="key=$APP/$ENV.tfstate" \
  -backend-config="use_azuread_auth=true"
```

**Why:** the same root code serves every app and every environment; only
the key differs.

The account is separate from the platform's (the app identity can't touch
platform state) and is made by the platform's bootstrap
([core platform, "Bootstrap"](./core-platform.md)).

**Failure seen (ledger 64):** turning shared key off broke every new app,
because the template's default branch still pinned an older release whose
backend used an account key. Change state access only together with every
consumer that can still be generated from an old ref.

</details>

<details>
<summary><b>Identity and authentication</b></summary>

| Who | Authenticates as | How |
|---|---|---|
| environment apply (GitHub Actions) | `launchpad-app-workflows` | GitHub OIDC, a federated credential per app repo |
| environment apply (Azure DevOps) | `launchpad-app-workflows` | service connection with workload identity federation |
| the app's pods | the environment's managed identity | AKS workload identity: a federated credential for the pod's ServiceAccount |

Azure DevOps OIDC for the provider and backend (Terraform ≥ 1.11.2):

```bash
export ARM_USE_OIDC=true ARM_USE_CLI=false
export ARM_CLIENT_ID=... ARM_TENANT_ID=... ARM_SUBSCRIPTION_ID=...
export ARM_ADO_PIPELINE_SERVICE_CONNECTION_ID=<service connection id>
export ARM_OIDC_REQUEST_TOKEN="$(System.AccessToken)"   # passed in env
```

**Rule:** roles that write data are scoped to one resource, never the
subscription. `modules/keyvault` grants the deploying identity *Key Vault
Secrets Officer* **on that one vault** (to write placeholders) and the
app's identity *Key Vault Secrets User* (read) on it.

**Failure seen (ledger 45, 58):** a new federated credential can be
rejected (`AADSTS700213`) for a minute or more after creation. The
environment pipelines retry Terraform only on that error (30/60/90/120 s).

</details>

<details>
<summary><b>Resource modules: the menu</b></summary>

### Anatomy

```
modules/keyvault/
  versions.tf    # required_providers only (no provider blocks, no backend)
  variables.tf   # every input typed and described; defaults only where safe
  main.tf        # resources
  outputs.tf     # everything a caller or renderer needs
```

**Failure seen (ledger 6):** more than one `required_providers` block in a
module is an error. Keep exactly one, in `versions.tf`.

### Contract: inputs and outputs

| Input | Meaning |
|---|---|
| `name` | base name; the module adds a suffix and enforces Azure's rules |
| `resource_group_name`, `location` | where |
| `principal_id` | the identity that gets data-plane access (the environment's identity) |
| resource-specific options | SKU, HA, auto-pause, ... with safe defaults |

| Output | Meaning |
|---|---|
| `name` | the real (suffixed) name: callers use this, never their input |
| `id` | resource ID |
| endpoint(s) | what the app needs to connect (`uri`, blob endpoint, FQDN, ...) |

### Names: budgets and suffixes

Azure names are global and length-limited. The module appends a random
suffix and truncates:

```hcl
resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
}

resource "azurerm_key_vault" "this" {
  name = substr("${var.name}-${random_string.suffix.result}", 0, 24)
}
```

and the caller budgets the base name so the meaningful part survives:

```hcl
locals {
  # Key Vault: 3-24 chars, no "--"; the module appends "-<6 random>".
  # 8 (app) + 1 + 8 (env) + 3 = 20 at most before the suffix.
  keyvault_base = "${trimsuffix(substr(var.app_name, 0, 8), "-")}-${var.env}-kv"
}
```

**Why:** a random suffix allows re-creation after a delete (soft-deleted
vaults keep their name for days) and the name stays readable.

### Access inside the module

The module creates the resource **and** the role assignment that makes it
usable by `principal_id`. A resource nobody can use is a bug; callers can't
forget the grant.

### Placeholders for values owned elsewhere

```hcl
resource "azurerm_key_vault_secret" "named" {
  for_each     = toset(var.secret_names)
  name         = each.value
  value        = "placeholder-set-a-real-value"
  key_vault_id = azurerm_key_vault.this.id
  tags         = { "launchpad-placeholder" = "true" }
  depends_on   = [time_sleep.wait_for_deployer_rbac] # RBAC propagation

  lifecycle {
    ignore_changes = [value, tags] # the owner sets the real value later
  }
}
```

**Why:** the CSI driver fails if a secret is missing, so Terraform makes
sure it exists; but it must never overwrite the real value. The tag lets
tools show "not set yet".

### Feature flags (modules the platform also uses)

The platform vault uses `modules/keyvault` too (by local path).
**Failure seen (ledger 33):** an app-only addition (the deployer's Secrets
Officer grant) collided with the platform's own grant (409
`RoleAssignmentExists`). New behaviour goes behind a variable whose default
keeps existing callers unchanged (`create_app_secret_placeholder`).

</details>

<details>
<summary><b>Consuming platform releases</b></summary>

* The app pins **one** ref: `modules/app-environment?ref=vX.Y.Z`. The
  pipeline callers pin the same tag (`uses: ...@vX.Y.Z`,
  `platform_ref: vX.Y.Z`). All pins move together.
* Private platform repo: the pipeline mints a short-lived read token (a
  GitHub App installation token, not a PAT) and rewrites the git URL for
  `init`.
* New apps get the template's `main` branch. Existing apps move with
  [`bump-platform-ref.sh`](../../../scripts/bump-platform-ref.sh)
  ([release process](../../processes/release-platform.md)), which rewrites the
  template-owned files and never touches `custom.tf` or `environments/`.
* A release reaches an environment only when that environment is
  re-applied after the bump.

**Failure seen (ledger 27):** a module fix doesn't reach existing apps
until their pin moves and their environments are re-applied.

**Rule:** a provider major upgrade (azurerm 4 → 5 in v0.14.0) changes the
app folder's `required_providers` and the modules in the same release; the
first apply after the bump upgrades the environment's state. Live-test the
bump path on an app created on the previous release, not only fresh apps.

**Failure seen (ledger 63–64):** state written by a newer Terraform can't be
read by an older one. When two pipelines (GitHub at 1.9.8, Azure DevOps at
1.11.4) can apply the same state, everything that touches it must use the
newer version from the first time the newer one writes it.

</details>

<details>
<summary><b>Running it: the environment pipelines</b></summary>

The wrapper is a GitHub reusable workflow (`wf-create-environment.yml`, …)
or an Azure DevOps template (`pipelines/templates/create-environment.yml`,
…), both in the platform repo, called by thin callers in the app repo.

| Responsibility | Launchpad |
|---|---|
| pin the Terraform version | `1.11.4` (Azure DevOps templates), `1.9.8` (GitHub workflows) |
| sign in with OIDC, no secrets | `azure/login` / service connection |
| `init` with partial backend config | "State" above |
| validate inputs before Terraform sees them | env name regex, resource list, secret names `^[a-z0-9,-]*$` |
| build `-var` in a defined precedence | explicit input → `environments/<env>.tfvars` → platform default |
| serialize per environment | GitHub `concurrency: env-<app>-<env>`; Azure DevOps exclusive lock on environment `<app>-<env>` |
| hand on outputs | `terraform output -json > tf-outputs.json` → renderer → GitOps commit |
| retry only known-transient errors | `AADSTS700213` after a new federated credential |

Unlike the platform, environment applies don't stop for a review: the
request (portal, API, agent) is the approval, the menu is validated, and
the blast radius is one environment.

**Failure seen (ledger 55):** a `-var` given after `-var-file` wins.
Passing `-var location=eastus` by default silently overrode `location` in
`environments/<env>.tfvars`. Only pass a `-var` when it was explicitly
asked for.

**Failure seen (ledger 66):** in Azure DevOps, pipeline values whose *name*
contains `SECRET` are treated as secrets and don't reach scripts; Terraform
then got `Missing expression`. Name variables for what they are.

</details>

<details>
<summary><b>Gotchas (field notes)</b></summary>

| Area | Symptom | Rule |
|---|---|---|
| Modules | duplicate `required_providers` | one block per module, in `versions.tf` (ledger 6) |
| CI | job hangs on a prompt | `-input=false`, pass every variable (ledger 7) |
| Key Vault | `SecretNotFound` mount failures | create placeholders; data-plane writes need Secrets Officer, Contributor isn't enough (ledger 26) |
| Key Vault names | invalid name with `--` | `trimsuffix` before joining |
| Entra | `AADSTS700213` right after a credential is created | retry on that error only (ledger 45, 58) |
| azurerm 4+ | `KeyBasedAuthenticationNotPermitted` creating storage | Entra data-plane auth for storage (ledger 54) |
| Variables | `.tfvars` value ignored | `-var` beats `-var-file` (ledger 55) |
| Backend in Azure DevOps | HTTP 405 `githubAssertion` | Terraform ≥ 1.11.2 for Azure DevOps OIDC (ledger 61) |
| State versions | older Terraform can't read state | upgrade every writer of a state together |
| Module refactor | every address changes | `moved` blocks in the root (ledger 78) |

</details>

<details>
<summary><b>Known debts</b></summary>

* **Two Terraform versions** while GitHub workflows and Azure DevOps
  pipelines coexist (1.9.8 / 1.11.4).
* **No automated module tests** (`terraform test` or plan assertions);
  verification is a throwaway app applied end to end on both pipeline
  systems for every release candidate.

</details>

<details>
<summary><b>Adopting it in another project</b></summary>

1. **An app state account** only the app identity can write, key
   convention `<app>/<env>.tfstate` (from the platform's bootstrap).
2. **Resource modules**, one per type, each with the contract in "Resource modules: the menu": suffixed
   names, a built-in role assignment for `principal_id`, placeholders with
   `ignore_changes` for externally owned values, flags with
   backward-compatible defaults.
3. **An `app-environment` module**: RG + managed identity + federated
   credential + one `count`-gated block per type, a validated
   `enabled_resources`, outputs as the renderer contract.
4. **An app Terraform folder template**: providers, empty backend, one module call,
   `custom.tf` and `environments/` as app-owned extension points.
5. **Pipeline wrappers**: pinned Terraform, OIDC, partial backend init,
   input validation, defined `-var` precedence, per-environment
   serialization, `output -json` handoff, targeted retries.
6. **Release by tag**; apps pin one ref; a script moves pins; test the bump
   path for every breaking change.

Minimal app Terraform folder and pipeline step:

```hcl
# providers.tf
terraform {
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "~> 5.14" }
  }
  backend "azurerm" {}
}
provider "azurerm" {
  features {}
}

# main.tf
module "environment" {
  source            = "git::https://github.com/<owner>/<platform>.git//modules/app-environment?ref=v1.0.0"
  app_name          = var.app_name
  env               = var.env
  location          = var.location
  enabled_resources = var.enabled_resources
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

Where things live in Launchpad: `modules/app-environment/`, `modules/<type>/`,
`launchpad-app-infra-template/` (the app's Terraform folder), `pipelines/templates/*-environment.yml`
and `.github/workflows/wf-*-environment.yml` (wrappers),
`scripts/bump-platform-ref.sh`.

</details>
