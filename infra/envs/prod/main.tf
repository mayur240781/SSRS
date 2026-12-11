data "azurerm_client_config" "current" {}

data "azurerm_resource_group" "this" {
  name = var.resource_group_name
}

locals {
  tags = {
    project     = "BandhanQACoE"
    environment = var.environment
    managed_by  = "terraform"
  }
}

module "network" {
  source              = "../../modules/network"
  name                = var.name
  location            = var.location
  resource_group_name = data.azurerm_resource_group.this.name
  address_space       = var.address_space
  subnet_prefix       = var.subnet_prefix
  tags                = local.tags
}

module "acr" {
  source              = "../../modules/acr"
  name                = var.acr_name
  location            = var.location
  resource_group_name = data.azurerm_resource_group.this.name
  tags                = local.tags
}

module "observability" {
  source                   = "../../modules/observability"
  name                     = var.name
  location                 = var.location
  resource_group_name      = data.azurerm_resource_group.this.name
  alert_emails             = var.alert_emails
  cluster_id               = module.aks.id
  cluster_name             = module.aks.name
  service_bus_namespace_id = module.servicebus.namespace_id
  tags                     = local.tags
}

module "aks" {
  source                     = "../../modules/aks"
  name                       = var.name
  location                   = var.location
  resource_group_name        = data.azurerm_resource_group.this.name
  dns_prefix                 = var.dns_prefix
  node_resource_group        = var.node_resource_group
  subnet_id                  = module.network.subnet_id
  service_cidr               = var.service_cidr
  dns_service_ip             = var.dns_service_ip
  vm_size                    = var.vm_size
  node_count                 = var.node_count
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  log_analytics_workspace_id = module.observability.log_analytics_workspace_id
  tags                       = local.tags
}

module "keyvault" {
  source              = "../../modules/keyvault"
  name                = var.name
  location            = var.location
  resource_group_name = data.azurerm_resource_group.this.name
  tenant_id           = data.azurerm_client_config.current.tenant_id
  tags                = local.tags
}

module "servicebus" {
  source              = "../../modules/servicebus"
  name                = var.name
  location            = var.location
  resource_group_name = data.azurerm_resource_group.this.name
  tags                = local.tags
}

module "identities" {
  source               = "../../modules/identities"
  name                 = var.name
  location             = var.location
  resource_group_name  = data.azurerm_resource_group.this.name
  oidc_issuer_url      = module.aks.oidc_issuer_url
  key_vault_id         = module.keyvault.id
  service_bus_queue_id = module.servicebus.queue_id
  app_insights_id      = module.observability.app_insights_id
  acr_id               = module.acr.id
  tags                 = local.tags
}

module "gitops" {
  source         = "../../modules/gitops"
  cluster_id     = module.aks.id
  environment    = var.environment
  repository_url = var.gitops_repository_url
  branch         = var.gitops_branch
  flux_client_id = module.identities.flux_client_id

  substitutions = {
    ENV_LABEL                     = var.environment_label
    RESOURCE_GROUP                = data.azurerm_resource_group.this.name
    ACR_LOGIN_SERVER              = module.acr.login_server
    TENANT_ID                     = data.azurerm_client_config.current.tenant_id
    APP_CLIENT_ID                 = module.identities.app_client_id
    KEY_VAULT_NAME                = module.keyvault.name
    SERVICE_BUS_FQDN              = module.servicebus.namespace_fqdn
    SERVICE_BUS_QUEUE             = module.servicebus.queue_name
    APPINSIGHTS_CONNECTION_STRING = module.observability.app_insights_connection_string
  }
}

module "openai" {
  count               = var.enable_openai ? 1 : 0
  source              = "../../modules/openai"
  name                = var.name
  location            = var.location
  resource_group_name = data.azurerm_resource_group.this.name
  custom_subdomain    = var.dns_prefix
  deployment_name     = var.openai_model_name
  model_name          = var.openai_model_name
  model_version       = var.openai_model_version
  tags                = local.tags
}

resource "azurerm_role_assignment" "acr_pull" {
  scope                            = module.acr.id
  role_definition_name             = "AcrPull"
  principal_id                     = module.aks.kubelet_object_id
  skip_service_principal_aad_check = true
}
