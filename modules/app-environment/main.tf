# modules/app-environment: one environment of one app (evolution Phase 2).
# Everything an app environment needs in Azure: resource group, managed
# identity federated to the app's Kubernetes service account, and the
# resource modules the app's descriptor.yaml asks for. Each app's
# infrastructure folder calls this once (module "environment") and is applied
# once per environment with its own state (<app>/<env>.tfstate).
# Provider configuration and the backend stay in the caller.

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

# One managed identity per app instance — this is the identity that gets
# federated to the app's Kubernetes ServiceAccount (Azure Workload Identity)
# and is what modules/storage and modules/keyvault grant RBAC access to.
# Nothing about this identity is shared with any other app.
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

# Each resource type is its own conditional module block (they take
# different inputs). The modules are siblings in this repo, called by relative
# path, so the app's one ?ref= pins this module and all of them together.
# Adding a type: a module under modules/, a block here, an output, the allowed
# list in variables.tf, and the renderer/platform-api resource lists.
module "storage" {
  count  = contains(var.enabled_resources, "storage") ? 1 : 0
  source = "../storage"

  # Storage: 3-24 lowercase letters/digits; the module strips hyphens and
  # appends 6 random characters. 10 (app) + up to 8 (env) + 6 = 24, so the
  # env always stays visible in the name.
  name                = "${substr(replace(var.app_name, "-", ""), 0, 10)}${var.env}"
  resource_group_name = azurerm_resource_group.app.name
  location            = azurerm_resource_group.app.location
  principal_id        = azurerm_user_assigned_identity.app.principal_id
}

module "keyvault" {
  count               = contains(var.enabled_resources, "keyvault") ? 1 : 0
  source              = "../keyvault"
  name                = local.keyvault_base
  resource_group_name = azurerm_resource_group.app.name
  location            = azurerm_resource_group.app.location
  tenant_id           = data.azurerm_client_config.current.tenant_id
  principal_id        = azurerm_user_assigned_identity.app.principal_id
  # Named secrets from descriptor.yaml and platform-api's write access to
  # set their values (Phase 8 item 8.3).
  secret_names          = var.secret_names
  operator_principal_id = var.platform_api_principal_id
}

module "sql" {
  count                       = contains(var.enabled_resources, "sql") ? 1 : 0
  source                      = "../sql"
  name                        = local.instance
  resource_group_name         = azurerm_resource_group.app.name
  location                    = coalesce(var.sql_location, azurerm_resource_group.app.location)
  auto_pause_delay_in_minutes = var.sql_auto_pause_delay_in_minutes
}

module "servicebus" {
  count               = contains(var.enabled_resources, "servicebus") ? 1 : 0
  source              = "../servicebus"
  name                = local.instance
  resource_group_name = azurerm_resource_group.app.name
  location            = azurerm_resource_group.app.location
  principal_id        = azurerm_user_assigned_identity.app.principal_id
  sku                 = var.servicebus_sku
}

module "redis" {
  count                     = contains(var.enabled_resources, "redis") ? 1 : 0
  source                    = "../redis"
  name                      = local.instance
  resource_group_name       = azurerm_resource_group.app.name
  location                  = azurerm_resource_group.app.location
  principal_id              = azurerm_user_assigned_identity.app.principal_id
  sku_name                  = var.redis_sku
  high_availability_enabled = var.redis_high_availability
}
