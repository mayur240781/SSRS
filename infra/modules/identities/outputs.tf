output "app_client_id" {
  value = azurerm_user_assigned_identity.app.client_id
}

output "flux_client_id" {
  value = azurerm_user_assigned_identity.flux.client_id
}
