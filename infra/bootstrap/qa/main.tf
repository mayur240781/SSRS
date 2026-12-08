module "bootstrap" {
  source               = "../../modules/bootstrap"
  environment          = "qa"
  location             = "centralindia"
  resource_group_name  = "BandhanQACoE-QA"
  storage_account_name = "bandhanqacoeqast"
}

output "resource_group_name" {
  value = module.bootstrap.resource_group_name
}

output "storage_account_name" {
  value = module.bootstrap.storage_account_name
}
