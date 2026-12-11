variable "environment" {
  type = string
}

variable "environment_label" {
  type = string
}

variable "location" {
  type    = string
  default = "centralindia"
}

variable "resource_group_name" {
  type = string
}

variable "name" {
  type = string
}

variable "dns_prefix" {
  type = string
}

variable "node_resource_group" {
  type = string
}

variable "acr_name" {
  type = string
}

variable "address_space" {
  type = string
}

variable "subnet_prefix" {
  type = string
}

variable "service_cidr" {
  type = string
}

variable "dns_service_ip" {
  type = string
}

variable "vm_size" {
  type    = string
  default = "Standard_D2s_v5"
}

variable "node_count" {
  type    = number
  default = 1
}

variable "alert_emails" {
  description = "On-call email addresses and the Teams channel email address."
  type        = list(string)
  default     = []
}

variable "gitops_repository_url" {
  type    = string
  default = "https://github.com/akshay-patil8/bandhanbank-qacoe"
}

variable "gitops_branch" {
  type    = string
  default = "main"
}

variable "enable_openai" {
  type    = bool
  default = false
}

variable "openai_model_name" {
  type    = string
  default = "gpt-4o-mini"
}

variable "openai_model_version" {
  type    = string
  default = "2024-07-18"
}
