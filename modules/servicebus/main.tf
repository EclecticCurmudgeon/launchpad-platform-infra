# Azure Service Bus for one app environment: a namespace with key-based
# (SAS) auth disabled, so access is Entra RBAC only, plus one queue. The
# environment's managed identity can send and receive.
# Tier: Basic by default (queues only, pay per operation, decision D4);
# set sku = "Standard" in the environment's tfvars when topics are needed.

resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
}

resource "azurerm_servicebus_namespace" "this" {
  # 6-50 chars, letters/digits/hyphens, start with a letter; globally unique.
  name                = substr("${var.name}-sb-${random_string.suffix.result}", 0, 50)
  resource_group_name = var.resource_group_name
  location            = var.location
  sku                 = var.sku
  local_auth_enabled  = false
  minimum_tls_version = "1.2"
}

resource "azurerm_servicebus_queue" "this" {
  name         = var.queue_name
  namespace_id = azurerm_servicebus_namespace.this.id
}

resource "azurerm_role_assignment" "sender" {
  scope                = azurerm_servicebus_namespace.this.id
  role_definition_name = "Azure Service Bus Data Sender"
  principal_id         = var.principal_id
}

resource "azurerm_role_assignment" "receiver" {
  scope                = azurerm_servicebus_namespace.this.id
  role_definition_name = "Azure Service Bus Data Receiver"
  principal_id         = var.principal_id
}
