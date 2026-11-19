# Everything a downstream renderer needs to build this instance's
# values.yaml in launchpad-gitops. launchpad-platform-api reads these via
# `terraform output -json` right after apply — nothing here is meant to be
# read by a human in the normal flow, though it's all safe to inspect.

output "resource_group_name" {
  value = azurerm_resource_group.app.name
}

output "namespace" {
  value = local.namespace
}

output "identity_client_id" {
  description = "Feeds the chart's workloadIdentity.clientId."
  value       = azurerm_user_assigned_identity.app.client_id
}

output "identity_principal_id" {
  value = azurerm_user_assigned_identity.app.principal_id
}

output "storage_account_name" {
  value = try(module.storage[0].name, null)
}

output "storage_primary_blob_endpoint" {
  value = try(module.storage[0].primary_blob_endpoint, null)
}

output "keyvault_name" {
  description = "Feeds the chart's secretProviderClass.keyvaultName."
  value       = try(module.keyvault[0].name, null)
}

output "keyvault_uri" {
  value = try(module.keyvault[0].uri, null)
}

output "identity_name" {
  description = "The environment identity's name: the SQL database user is created with it."
  value       = azurerm_user_assigned_identity.app.name
}

output "sql_server_name" {
  value = try(module.sql[0].server_name, null)
}

output "sql_server_fqdn" {
  value = try(module.sql[0].server_fqdn, null)
}

output "sql_database_name" {
  value = try(module.sql[0].database_name, null)
}

output "servicebus_namespace_fqdn" {
  value = try(module.servicebus[0].namespace_fqdn, null)
}

output "servicebus_queue_name" {
  value = try(module.servicebus[0].queue_name, null)
}

output "redis_hostname" {
  value = try(module.redis[0].hostname, null)
}

output "redis_port" {
  value = try(module.redis[0].port, null)
}
