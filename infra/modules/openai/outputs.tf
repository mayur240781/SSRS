output "endpoint" {
  value = azurerm_cognitive_account.this.endpoint
}

output "name" {
  value = azurerm_cognitive_account.this.name
}

output "deployment_name" {
  value = azurerm_cognitive_deployment.gpt.name
}
