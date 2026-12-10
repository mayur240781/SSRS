variable "name" {
  type = string
}

variable "location" {
  type = string
}

variable "resource_group_name" {
  type = string
}

variable "retention_in_days" {
  type    = number
  default = 30
}

variable "daily_quota_gb" {
  type    = number
  default = 0.15
}

variable "alert_emails" {
  type = list(string)
}

variable "cluster_id" {
  type = string
}

variable "cluster_name" {
  type = string
}

variable "service_bus_namespace_id" {
  type = string
}

variable "app_namespace" {
  type    = string
  default = "bandhan-qacoe"
}

variable "tags" {
  type = map(string)
}
