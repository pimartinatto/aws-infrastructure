terraform {
  required_version = ">= 1.5"

  required_providers {
    kind = {
      source  = "tehcyx/kind"
      version = "~> 0.13"
    }
  }
}

provider "kind" {}

# A local Kubernetes cluster that runs inside Docker. Nothing here touches AWS
# or LocalStack, so this folder uses plain `terraform`, not `lstk terraform`.
resource "kind_cluster" "lab" {
  name           = var.cluster_name
  wait_for_ready = true
}
