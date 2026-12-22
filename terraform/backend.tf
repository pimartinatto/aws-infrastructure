terraform {
  backend "s3" {
    bucket       = "devops-lab-tfstate"
    key          = "app-storage/terraform.tfstate"
    region       = "us-east-1"
    use_lockfile = true
  }
}