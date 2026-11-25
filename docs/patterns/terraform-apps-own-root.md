# Pattern: app environments with their own `main.tf`

> **In one sentence:** instead of a thin `main.tf` that calls one shared
> `app-environment` module, every app's infra repo carries the whole
> environment in its own `main.tf` (resource group, identity, federated
> credential and a block per resource type, switched on by the descriptor),
> and only the resource building blocks (storage, Key Vault, SQL, Service
> Bus, Redis) stay shared, versioned modules.

One of **two available patterns** for an app's Terraform folder. The other
is the [shared `app-environment` module](./terraform-apps.md), which is what
Launchpad's app template uses by default; this one was Launchpad's shape
before v0.10.0 and can be adopted again with the steps below. Everything
else (state per environment, identities, pipelines, releases, rendering
outputs into GitOps) is the same in both; only the app's Terraform folder
differs, so the choice comes down to the comparison below. A variant that
keeps only the types the app uses, generated automatically, is
[designed separately](./terraform-apps-generated-root.md).

## At a glance

**In plain words:** each app's infra repo has a complete `main.tf` you can
read top to bottom: the resource group, the app's managed identity, the
federated credential that lets its pods use that identity, and one block per
resource type. A block only creates something when the app's
`descriptor.yaml` lists that type. The blocks call the platform's shared
resource modules at a release tag, so a fix to, say, the storage module
still reaches every app through a version bump. There is no wrapper module
in between.

```mermaid
flowchart LR
  A[descriptor.yaml:<br/>resource types] --> B[environment pipeline]
  B --> C[app repo main.tf:<br/>RG, identity, credential,<br/>a block per type]
  C --> D[shared resource modules<br/>storage, sql, ... at vX.Y.Z]
  C --> E[(state<br/>app/env.tfstate)]
  D --> F[outputs rendered into<br/>launchpad-gitops values]
```

1. **The app says what it needs** in `descriptor.yaml` (code repo).
2. **An environment pipeline runs** in the app's infra repo and passes the
   list as `enabled_resources`.
3. **The app's own `main.tf` builds the environment**: resource group,
   managed identity, federated credential, and each resource block whose
   `count` is on.
4. **Each resource block calls a shared module** from the platform repo,
   pinned with `?ref=vX.Y.Z` (five pins, all moved together on release).
5. **State is per environment** (`{app}/{env}.tfstate`), exactly as today.
6. **Outputs become deployment values**, exactly as today.

### Repos and files involved

| Repo | Files | Role |
|---|---|---|
| App infra repo (`{app}-infra`, or `{app}/infrastructure/`), from `launchpad-app-infra-template` | `main.tf` | the whole environment, template-owned, rewritten by each platform release |
| | `variables.tf`, `outputs.tf`, `providers.tf` | inputs, outputs (read directly from the resources), providers and backend |
| | `custom.tf`, `environments/{env}.tfvars` | the app's own additions and per-environment values (never overwritten) |
| App code repo | `descriptor.yaml` | the resource types |
| `launchpad-platform-infra` | `modules/storage/`, `keyvault/`, `sql/`, `servicebus/`, `redis/` | the shared resource building blocks |
| | `scripts/bump-platform-ref.sh` | copies the template's new `main.tf` (and pins) into every app on release |
| | pipelines, `tools/render-values/` | unchanged from the current pattern |

## Choosing between the two patterns

| | Shared module: thin root + `app-environment` | Own `main.tf` (this page) |
|---|---|---|
| What the app repo's `main.tf` holds | one `module "environment"` call, inputs passed through | resource group, identity, credential, five resource blocks (~110 lines) |
| Shared modules the app pins | 1 (`app-environment`, which calls the rest by relative path) | 5 (one per resource type), all at the same tag |
| Reading what an environment creates | open the module in the platform repo | open the app's own `main.tf` |
| `custom.tf` references | `module.environment.*` outputs | resources directly: `azurerm_resource_group.app`, `module.storage[0]` |
| A change to the environment's shape (naming, identity, new type) | a module release; app files untouched except the `?ref=` | a template change, then `bump-platform-ref.sh` rewrites every app's `main.tf` |
| Risk of local edits | low: `main.tf` has nothing worth editing | an edit to an app's `main.tf` is silently overwritten by the next bump |
| Pipelines, state, identities, rendering, platform-api | same | same |

**Pick this pattern** when teams want to see and review the full
environment in their own repo, or when you expect apps to diverge from the
standard shape over time (then stop overwriting `main.tf` on release and
treat it as app-owned). **Pick the shared module** when every app should
stay identical and release cost should not grow with the number of apps;
that is why Launchpad's template switched to it in v0.10.0
([evolution: duplication analysis](../archive/evolution/02-terraform-duplication.md)).

## The `main.tf`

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

## Rules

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

## Moving between the two patterns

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

## Switching Launchpad's template to this pattern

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
3. **Release** as usual ([release the platform](../processes/release-platform.md)):
   the live test must include bumping an app created on the previous
   release and checking its plan shows only moves.
4. Pipelines, platform-api, the values renderer and `launchpad-gitops` need
   no change: variable and output names stay the same.
