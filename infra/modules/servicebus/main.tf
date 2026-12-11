resource "azurerm_servicebus_namespace" "this" {
  name                = var.name
  location            = var.location
  resource_group_name = var.resource_group_name
  sku                 = "Basic"
  local_auth_enabled  = false
  minimum_tls_version = "1.2"
  tags                = var.tags
}

resource "azurerm_servicebus_queue" "events" {
  name                                 = var.queue_name
  namespace_id                         = azurerm_servicebus_namespace.this.id
  max_delivery_count                   = 3
  lock_duration                        = "PT30S"
  dead_lettering_on_message_expiration = true
}
