# App pattern 2: own full `main.tf` (ALTERNATIVE)

> **Status: ALTERNATIVE, available, not in use.** Documented and ready to
> adopt; Launchpad worked this way before v0.10.0. Today's pattern is the
> [shared environment module](./app-shared-module.md).

> **In one sentence:** each app's repo carries the complete recipe for its
> environment in its own `main.tf`, with a block for every resource type
> that switches on only when the app asks for it, while the resource
> building blocks themselves stay shared and versioned.

Part of the [Terraform patterns](./README.md).

## The idea

Same restaurant, different arrangement: instead of the kitchen keeping the
recipe, **every app gets a printed copy of the full recipe** in its own
repo. It lists the resource group, the app's identity, and all five
dishes. Each dish is only cooked if the app ordered it.

The ingredients (the five resource building blocks) still come from the
platform at a fixed version, so a fix to, say, the storage block still
reaches every app. What's different is that anyone can open the app's repo
and read the whole recipe top to bottom, without going to the platform
repo.

## How it works

```mermaid
flowchart LR
  A[descriptor.yaml:<br/>storage, sql] --> B[Environment pipeline]
  B --> C[App's own main.tf:<br/>resource group, identity,<br/>5 switchable blocks]
  C --> D[Shared building blocks<br/>storage, sql at v0.15.0]
  D --> E[Results go to the<br/>deployment settings]
```

1. **The app says what it needs** in `descriptor.yaml`, as today.
2. **A pipeline runs**, as today, and passes the list in.
3. **The app's own `main.tf` builds the environment**: the resource group,
   the identity, and each resource block that is switched on.
4. **Each block calls a shared building block** from the platform, pinned
   to the same release.
5. **Records and results** work exactly as in the current pattern.

## How it differs from the current pattern

| | Pattern 1: shared module (CURRENT) | Pattern 2: own `main.tf` (this page) |
|---|---|---|
| The app's `main.tf` | one short call | the full recipe, about 110 lines |
| Where you read what gets built | the platform repo | the app's own repo |
| Version numbers the app pins | 1 | 5 (one per building block, always moved together) |
| How a recipe change reaches apps | a new platform release; the app changes one number | a template change, then a script rewrites every app's `main.tf` |
| If someone edits the app's `main.tf` | little reason to; nothing in it | their edit is silently overwritten by the next release, unless you decide apps own the file |
| Pipelines, records, identities, deployment settings | same | same |

## When to pick it

* Teams want to **see and review the full environment in their own repo**.
* You expect apps to **drift from the standard** over time. Then make
  `main.tf` app-owned: releases stop overwriting it, and each platform
  change becomes a pull request per app.

Launchpad moved away from it in v0.10.0 because, with many apps, every
recipe change meant rewriting every app's file.

## Switching to it

The Azure resources don't change; only Terraform's internal names for
them move. Small "moved" notes in the file tell Terraform that, so the
switch creates and deletes nothing. The exact steps are in the technical
detail below.

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| App infra repo (`<app>-infra`, or `infrastructure/` in a single-repo app) | `main.tf` | the full recipe, platform-owned, rewritten by each release |
| | `variables.tf`, `outputs.tf`, `providers.tf` | inputs, results, connection settings |
| | `custom.tf`, `environments/<env>.tfvars` | the app's own additions and values (never overwritten) |
| App code repo | `descriptor.yaml` | the order |
| `launchpad-platform-infra` | `modules/storage/`, `keyvault/`, `sql/`, `servicebus/`, `redis/` | the shared building blocks |
| | `scripts/bump-platform-ref.sh` | copies the new `main.tf` into every app on release |
| | pipelines, `tools/render-values/` | unchanged from the current pattern |

## Technical detail

For engineers. Everything not covered here (records per environment,
identities, resource modules, pipelines, releases) is the same as in the
current pattern: see its
[shared technical detail](./app-shared-module.md#shared-by-every-app-pattern).
Each section opens on click.

<details>
<summary><b>The <code>main.tf</code></b></summary>

`variables.tf` is the same as today. Pins are written `vX.Y.Z`.

<details>
<summary>Full <code>main.tf</code> (about 110 lines)</summary>

```hcl
data "azurerm_client_config" "current" {}

locals {
  # One environment instance of the app. Everything below is per instance, so
  # environments never share Azure resources, identity or state.
  instance = "${var.app_name}-${var.env}"

  # The ServiceAccount name here MUST match what the shared Helm chart
  # creates (`<release-name>-sa`, where the release is the ArgoCD Application
  # <app>-<env>), and the namespace must match where ArgoCD deploys it, or
  # the federated credential's `subject` won't match at token-exchange time
  # and secret mounting will fail silently. See docs/identity.md.
  namespace           = coalesce(var.namespace, local.instance)
  service_account_sub = "system:serviceaccount:${local.namespace}:${local.instance}-sa"

  # Key Vault names: 3-24 chars, no "--"; the module appends "-<6 random>".
  # 8 (app) + 1 + 8 (env) + 3 = 20 at most before the suffix.
  keyvault_base = "${trimsuffix(substr(var.app_name, 0, 8), "-")}-${var.env}-kv"
}

resource "azurerm_resource_group" "app" {
  name     = "${local.instance}-rg"
  location = var.location
}

# One managed identity per app instance: the identity federated to the app's
# Kubernetes ServiceAccount (Azure Workload Identity), and the one the
# resource modules grant access to. Nothing about it is shared with any
# other app.
resource "azurerm_user_assigned_identity" "app" {
  name                = "${local.instance}-identity"
  resource_group_name = azurerm_resource_group.app.name
  location            = azurerm_resource_group.app.location
}

resource "azurerm_federated_identity_credential" "app" {
  name                      = "${local.instance}-fic"
  user_assigned_identity_id = azurerm_user_assigned_identity.app.id
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = var.aks_oidc_issuer_url
  subject                   = local.service_account_sub
}

# --- Resources, one block per type, on when descriptor.yaml lists it ---
# Each `source` is pinned to a platform release tag on purpose
# (launchpad-platform-infra docs/processes/release-platform.md); a release
# changes every ?ref= below together.

module "storage" {
  #checkov:skip=CKV_TF_1: platform modules are pinned by release tag, not commit hash
  count  = contains(var.enabled_resources, "storage") ? 1 : 0
  source = "git::https://github.com/<owner>/<platform-repo>.git//modules/storage?ref=vX.Y.Z"

  # Storage: 3-24 lowercase letters/digits; the module strips hyphens and
  # appends 6 random characters. 10 (app) + up to 8 (env) + 6 = 24, so the
  # env always stays visible in the name.
  name                = "${substr(replace(var.app_name, "-", ""), 0, 10)}${var.env}"
  resource_group_name = azurerm_resource_group.app.name
  location            = azurerm_resource_group.app.location
  principal_id        = azurerm_user_assigned_identity.app.principal_id
}

module "keyvault" {
  #checkov:skip=CKV_TF_1: platform modules are pinned by release tag, not commit hash
  count               = contains(var.enabled_resources, "keyvault") ? 1 : 0
  source              = "git::https://github.com/<owner>/<platform-repo>.git//modules/keyvault?ref=vX.Y.Z"
  name                = local.keyvault_base
  resource_group_name = azurerm_resource_group.app.name
  location            = azurerm_resource_group.app.location
  tenant_id           = data.azurerm_client_config.current.tenant_id
  principal_id        = azurerm_user_assigned_identity.app.principal_id
  # Named secrets from descriptor.yaml, and platform-api's write access to
  # set their values (set_secret).
  secret_names          = var.secret_names
  operator_principal_id = var.platform_api_principal_id
}

module "sql" {
  #checkov:skip=CKV_TF_1: platform modules are pinned by release tag, not commit hash
  count                       = contains(var.enabled_resources, "sql") ? 1 : 0
  source                      = "git::https://github.com/<owner>/<platform-repo>.git//modules/sql?ref=vX.Y.Z"
  name                        = local.instance
  resource_group_name         = azurerm_resource_group.app.name
  location                    = coalesce(var.sql_location, azurerm_resource_group.app.location)
  auto_pause_delay_in_minutes = var.sql_auto_pause_delay_in_minutes
}

module "servicebus" {
  #checkov:skip=CKV_TF_1: platform modules are pinned by release tag, not commit hash
  count               = contains(var.enabled_resources, "servicebus") ? 1 : 0
  source              = "git::https://github.com/<owner>/<platform-repo>.git//modules/servicebus?ref=vX.Y.Z"
  name                = local.instance
  resource_group_name = azurerm_resource_group.app.name
  location            = azurerm_resource_group.app.location
  principal_id        = azurerm_user_assigned_identity.app.principal_id
  sku                 = var.servicebus_sku
}

module "redis" {
  #checkov:skip=CKV_TF_1: platform modules are pinned by release tag, not commit hash
  count                     = contains(var.enabled_resources, "redis") ? 1 : 0
  source                    = "git::https://github.com/<owner>/<platform-repo>.git//modules/redis?ref=vX.Y.Z"
  name                      = local.instance
  resource_group_name       = azurerm_resource_group.app.name
  location                  = azurerm_resource_group.app.location
  principal_id              = azurerm_user_assigned_identity.app.principal_id
  sku_name                  = var.redis_sku
  high_availability_enabled = var.redis_high_availability
}

```

</details>

`outputs.tf` reads the same names straight from these resources, for example
`azurerm_user_assigned_identity.app.client_id` and
`try(module.storage[0].name, null)`, so the values renderer sees no change.

</details>

<details>
<summary><b>Rules</b></summary>

* **All five `?ref=` pins move together.** A release that updates some and
  not others mixes module versions in one environment. **Why:** the modules
  are tested together at one tag.
* **`main.tf` is template-owned unless you decide otherwise.** If it is,
  app-specific resources go in `custom.tf` and the bump overwrites
  `main.tf`. If apps may edit it, the bump must stop copying it and each
  platform change becomes a pull request per app.
* **Resource addresses are the state's keys.** Keep the names
  (`azurerm_resource_group.app`, `module.storage`, …) stable; renaming one
  without a `moved` block destroys and re-creates it.
* **Names, identity subject and Key Vault naming budget are identical to
  the module's**, so an environment can move between the two patterns
  without any Azure change.

</details>

<details>
<summary><b>Moving between the two patterns</b></summary>

The resources are the same; only their addresses in state differ. A
`moved` block per resource in the app's `main.tf` re-keys state on the
next apply with no Azure change (proved for the opposite direction in
v0.10.0, handoff ledger 78).

From the shared module to this one:

```hcl
moved {
  from = module.environment.azurerm_resource_group.app
  to   = azurerm_resource_group.app
}
moved {
  from = module.environment.azurerm_user_assigned_identity.app
  to   = azurerm_user_assigned_identity.app
}
moved {
  from = module.environment.azurerm_federated_identity_credential.app
  to   = azurerm_federated_identity_credential.app
}
moved {
  from = module.environment.module.storage
  to   = module.storage
}
# ... and the same for keyvault, sql, servicebus, redis
```

Back again is the reverse (the blocks in today's template `main.tf`).
Check with create-environment `plan_only` first: the plan must show only
moves and `0 to add, 0 to change, 0 to destroy`.

</details>

<details>
<summary><b>Switching Launchpad's template to this pattern</b></summary>

Launchpad's app template uses the shared module today. To make this
pattern the template's default, nothing outside the Terraform folder and
docs changes:

1. **`launchpad-app-infra-template`:** replace `main.tf` with the file
   above (pins at the new release) plus the `moved` blocks; read
   `outputs.tf` from the resources directly; update the examples in
   `custom.tf` and the docs (`README.md`, `docs/terraform.md`,
   `docs/architecture.md`, `docs/identity.md`).
2. **`launchpad-platform-infra`:** delete `modules/app-environment/` (older
   tags keep it, so apps pinned to them still work) and drop it from the
   matrix in `.github/workflows/lint-terraform.yml`; update the docs that
   name it (`docs/modules.md`, the Terraform pattern pages, the processes
   that list it).
3. **Release** as usual ([release the platform](../../processes/release-platform.md)):
   the live test must include bumping an app created on the previous
   release and checking its plan shows only moves.
4. Pipelines, platform-api, the values renderer and `launchpad-gitops` need
   no change: variable and output names stay the same.

</details>
