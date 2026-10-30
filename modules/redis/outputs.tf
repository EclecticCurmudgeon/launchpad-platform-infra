output "hostname" {
  value = azurerm_managed_redis.this.hostname
}

output "port" {
  description = "TLS port of the default database (10000 on Azure Managed Redis)."
  value       = azurerm_managed_redis.this.default_database[0].port
}
