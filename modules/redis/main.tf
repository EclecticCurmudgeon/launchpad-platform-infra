# Azure Managed Redis for one app environment (Azure Cache for Redis no
# longer accepts new instances as of 2026-10). Smallest SKU, no high
# availability by default (about half the cost; fine outside prod).
# Access keys are disabled: the environment's managed identity
# authenticates with Entra ID through an access policy assignment.

resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
}

resource "azurerm_managed_redis" "this" {
  name                      = substr("${var.name}-redis-${random_string.suffix.result}", 0, 60)
  resource_group_name       = var.resource_group_name
  location                  = var.location
  sku_name                  = var.sku_name
  high_availability_enabled = var.high_availability_enabled

  default_database {
    access_keys_authentication_enabled = false
    client_protocol                    = "Encrypted"
    # One endpoint that looks like a single, non-clustered Redis to clients.
    clustering_policy = "EnterpriseCluster"
    eviction_policy   = "VolatileLRU"
  }
}

resource "azurerm_managed_redis_access_policy_assignment" "app" {
  managed_redis_id = azurerm_managed_redis.this.id
  object_id        = var.principal_id
}
