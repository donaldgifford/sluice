terraform {
  # mock_provider in `terraform test` needs Terraform 1.7+ / OpenTofu 1.8+.
  required_version = ">= 1.7.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}
