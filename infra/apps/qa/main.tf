data "azurerm_key_vault" "this" {
  name                = var.key_vault_name
  resource_group_name = var.resource_group_name
}

data "azurerm_key_vault_secret" "postgres" {
  name         = "postgres-admin-password"
  key_vault_id = data.azurerm_key_vault.this.id
}

module "workloads" {
  source              = "../../modules/workloads"
  environment_label   = var.environment_label
  resource_group_name = var.resource_group_name
  image               = "${var.acr_login_server}/bandhan-qacoe-api:${var.image_tag}"
  postgres_password   = data.azurerm_key_vault_secret.postgres.value
}
