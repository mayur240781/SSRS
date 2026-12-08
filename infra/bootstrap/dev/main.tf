module "bootstrap" {
  source               = "../../modules/bootstrap"
  environment          = "dev"
  location             = "centralindia"
  resource_group_name  = "BandhanQACoE-DEV"
  storage_account_name = "bandhanqacoedevst"
}

output "resource_group_name" {
  value = module.bootstrap.resource_group_name
}

output "storage_account_name" {
  value = module.bootstrap.storage_account_name
}
