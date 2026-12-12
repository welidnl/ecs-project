variable "region" {
  type    = string
  default = "eu-west-2"
}

variable "domain_name" {
  type = string
}

variable "project-name" {
  type        = string
  default     = "ecs-project-genea"
  description = "Name of the project used to tag resources"
}

variable "role-arn" {
  type = string
}
