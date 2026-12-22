variable "project" {
  type = string
}

variable "environment" {
  type = string
}

variable "table_hash_key" {
  type    = string
  default = "id"
}