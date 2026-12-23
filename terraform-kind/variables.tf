variable "cluster_name" {
  description = "Name of the kind cluster. kubectl will call the context kind-<name>."
  type        = string
  default     = "lab"
}

variable "kubeconfig_path" {
  description = "Kubeconfig file that kind writes to and Helm reads from."
  type        = string
  default     = "~/.kube/config"
}

variable "repo_url" {
  description = "Git repository that Argo CD watches."
  type        = string
  default     = "https://github.com/pimartinatto/terraform-localstack-lab.git"
}

variable "argocd_chart_version" {
  description = "Version of the argo-cd Helm chart (pinned)."
  type        = string
  default     = "10.20.12"
}

variable "apps_chart_version" {
  description = "Version of the argocd-apps Helm chart (pinned)."
  type        = string
  default     = "2.0.10"
}
