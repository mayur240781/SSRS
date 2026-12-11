output "namespace_id" {
  value = azurerm_servicebus_namespace.this.id
}

output "namespace_fqdn" {
  value = "${azurerm_servicebus_namespace.this.name}.servicebus.windows.net"
}

output "queue_id" {
  value = azurerm_servicebus_queue.events.id
}

output "queue_name" {
  value = azurerm_servicebus_queue.events.name
}
