variable "name" {
  type = string
}

variable "location" {
  type = string
}

variable "resource_group_name" {
  type = string
}

variable "oidc_issuer_url" {
  type = string
}

variable "app_namespace" {
  type    = string
  default = "bandhan-qacoe"
}

variable "app_service_account" {
  type    = string
  default = "bandhan-qacoe"
}

variable "key_vault_id" {
  type = string
}

variable "service_bus_queue_id" {
  type = string
}

variable "app_insights_id" {
  type = string
}

variable "acr_id" {
  type = string
}

variable "tags" {
  type = map(string)
}
