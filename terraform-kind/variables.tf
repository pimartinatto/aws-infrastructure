variable "cluster_name" {
  description = "Name of the kind cluster. kubectl will call the context kind-<name>."
  type        = string
  default     = "lab"
}
