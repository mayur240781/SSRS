variable "cluster_id" {
  type = string
}

variable "environment" {
  type = string
}

variable "repository_url" {
  type = string
}

variable "branch" {
  type = string
}

variable "flux_client_id" {
  type = string
}

variable "substitutions" {
  type = map(string)
}
