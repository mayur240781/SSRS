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

module "aks" {
  source              = "../../modules/aks"
  name                = var.name
  location            = var.location
  resource_group_name = data.azurerm_resource_group.this.name
  resource_group_id   = data.azurerm_resource_group.this.id
  dns_prefix          = var.dns_prefix
  node_resource_group = var.node_resource_group
  subnet_id           = module.network.subnet_id
  service_cidr        = var.service_cidr
  dns_service_ip      = var.dns_service_ip
  vm_size             = var.vm_size
  node_count          = var.node_count
  tenant_id           = data.azurerm_client_config.current.tenant_id
  tags                = local.tags
}

module "keyvault" {
  source              = "../../modules/keyvault"
  name                = var.name
  location            = var.location
  resource_group_name = data.azurerm_resource_group.this.name
  tenant_id           = data.azurerm_client_config.current.tenant_id
  tags                = local.tags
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
