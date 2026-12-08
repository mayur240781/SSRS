variable "namespace" {
  type    = string
  default = "bandhan-qacoe"
}

variable "environment_label" {
  type = string
}

variable "resource_group_name" {
  type = string
}

variable "image" {
  type = string
}

variable "postgres_password" {
  type      = string
  sensitive = true
}

variable "postgres_user" {
  type    = string
  default = "bandhanqacoe"
}

variable "postgres_db" {
  type    = string
  default = "bandhanqacoe"
}
