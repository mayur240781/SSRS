module "bootstrap" {
  source               = "../../modules/bootstrap"
  environment          = "prod"
  location             = "centralindia"
  resource_group_name  = "BandhanQACoE-PROD"
  storage_account_name = "bandhanqacoeprodst"
}

output "resource_group_name" {
  value = module.bootstrap.resource_group_name
}

output "storage_account_name" {
  value = module.bootstrap.storage_account_name
}
