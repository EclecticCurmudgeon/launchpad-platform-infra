output "namespace_name" {
  value = azurerm_servicebus_namespace.this.name
}

output "namespace_fqdn" {
  description = "Fully qualified namespace for Azure.Messaging.ServiceBus (e.g. x.servicebus.windows.net)."
  value       = "${azurerm_servicebus_namespace.this.name}.servicebus.windows.net"
}

output "queue_name" {
  value = azurerm_servicebus_queue.this.name
}
