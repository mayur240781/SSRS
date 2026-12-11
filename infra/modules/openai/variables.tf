variable "name" {
  type = string
}

variable "location" {
  type = string
}

variable "resource_group_name" {
  type = string
}

variable "custom_subdomain" {
  type = string
}

variable "deployment_name" {
  type    = string
  default = "gpt-4o-mini"
}

variable "model_name" {
  type    = string
  default = "gpt-4o-mini"
}

variable "model_version" {
  type    = string
  default = "2024-07-18"
}

variable "capacity" {
  type    = number
  default = 10
}

variable "tags" {
  type = map(string)
}
