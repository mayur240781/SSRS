output "resource_group_name" {
  value = data.azurerm_resource_group.this.name
}

output "aks_name" {
  value = module.aks.name
}

output "acr_name" {
  value = module.acr.name
}

output "acr_login_server" {
  value = module.acr.login_server
}

output "key_vault_name" {
  value = module.keyvault.name
}

output "node_resource_group" {
  value = module.aks.node_resource_group
}

output "service_bus_namespace" {
  value = module.servicebus.namespace_fqdn
}

output "app_client_id" {
  value = module.identities.app_client_id
}

output "openai_endpoint" {
  value = try(module.openai[0].endpoint, null)
}
