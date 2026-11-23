# Azure SQL Database for one app environment: a logical server (Entra-only
# authentication, no SQL logins or passwords) and one serverless database.
#
# The server's Entra admin is the identity running this Terraform
# (launchpad-app-workflows in the app's CI), so the same CI can then create
# a database user for the environment's managed identity with T-SQL
# (Azure RBAC can't grant database access; wf-create-environment does it).
# The app connects passwordless as that identity.
#
# Serverless + auto-pause keeps an idle database to storage cost only. The
# SQL free offer is not used: azurerm doesn't expose it, and Azure allows it
# on one database per subscription, which doesn't fit one database per
# environment (docs/archive/v2-build/11-phase4-plan.md).

data "azurerm_client_config" "current" {}

resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
  # A new region means a new server (location forces replacement), and the
  # old name can stay reserved in the old region after a failed create
  # (ledger 47), so a new region also gets a new name.
  keepers = {
    location = var.location
  }
}

resource "azurerm_mssql_server" "this" {
  # 1-63 chars, lowercase letters, digits, hyphens; globally unique.
  name                          = substr("${var.name}-sql-${random_string.suffix.result}", 0, 63)
  resource_group_name           = var.resource_group_name
  location                      = var.location
  version                       = "12.0"
  minimum_tls_version           = "1.2"
  public_network_access_enabled = true

  azuread_administrator {
    login_username              = var.admin_login_name
    object_id                   = data.azurerm_client_config.current.object_id
    azuread_authentication_only = true
  }
}

# Lets Azure-hosted clients (the AKS cluster's outbound traffic) reach the
# server. Authentication is Entra-only, so this opens reachability, not
# access. The CI's own runner gets a temporary rule while it creates users.
resource "azurerm_mssql_firewall_rule" "azure_services" {
  name             = "AllowAzureServices"
  server_id        = azurerm_mssql_server.this.id
  start_ip_address = "0.0.0.0"
  end_ip_address   = "0.0.0.0"
}

resource "azurerm_mssql_database" "this" {
  name                        = var.database_name
  server_id                   = azurerm_mssql_server.this.id
  sku_name                    = var.sku_name
  min_capacity                = var.min_capacity
  max_size_gb                 = var.max_size_gb
  auto_pause_delay_in_minutes = var.auto_pause_delay_in_minutes
  storage_account_type        = "Local"
}
