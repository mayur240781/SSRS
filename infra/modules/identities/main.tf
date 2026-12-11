# Pods authenticate through workload identity federation, which Azure supports only on user-assigned identities.

resource "azurerm_user_assigned_identity" "app" {
  name                = "${var.name}-app"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

resource "azurerm_federated_identity_credential" "app" {
  name                = "${var.name}-app"
  resource_group_name = var.resource_group_name
  parent_id           = azurerm_user_assigned_identity.app.id
  issuer              = var.oidc_issuer_url
  subject             = "system:serviceaccount:${var.app_namespace}:${var.app_service_account}"
  audience            = ["api://AzureADTokenExchange"]
}

resource "azurerm_role_assignment" "app_key_vault" {
  scope                            = var.key_vault_id
  role_definition_name             = "Key Vault Secrets User"
  principal_id                     = azurerm_user_assigned_identity.app.principal_id
  skip_service_principal_aad_check = true
}

resource "azurerm_role_assignment" "app_queue_send" {
  scope                            = var.service_bus_queue_id
  role_definition_name             = "Azure Service Bus Data Sender"
  principal_id                     = azurerm_user_assigned_identity.app.principal_id
  skip_service_principal_aad_check = true
}

resource "azurerm_role_assignment" "app_queue_receive" {
  scope                            = var.service_bus_queue_id
  role_definition_name             = "Azure Service Bus Data Receiver"
  principal_id                     = azurerm_user_assigned_identity.app.principal_id
  skip_service_principal_aad_check = true
}

resource "azurerm_role_assignment" "app_telemetry" {
  scope                            = var.app_insights_id
  role_definition_name             = "Monitoring Metrics Publisher"
  principal_id                     = azurerm_user_assigned_identity.app.principal_id
  skip_service_principal_aad_check = true
}

resource "azurerm_user_assigned_identity" "flux" {
  name                = "${var.name}-flux"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

resource "azurerm_federated_identity_credential" "flux" {
  name                = "${var.name}-flux"
  resource_group_name = var.resource_group_name
  parent_id           = azurerm_user_assigned_identity.flux.id
  issuer              = var.oidc_issuer_url
  subject             = "system:serviceaccount:flux-system:source-controller"
  audience            = ["api://AzureADTokenExchange"]
}

resource "azurerm_role_assignment" "flux_acr_pull" {
  scope                            = var.acr_id
  role_definition_name             = "AcrPull"
  principal_id                     = azurerm_user_assigned_identity.flux.principal_id
  skip_service_principal_aad_check = true
}
