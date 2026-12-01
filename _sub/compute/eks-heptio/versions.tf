
terraform {
  required_version = ">= 1.10.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.23.0"
    }
    local = {
      source  = "hashicorp/local"
      version = ">= 2.6.0"
    }
    # Required to read legacy state when moving null_resource instances.
    # tflint-ignore: terraform_unused_required_providers
    null = {
      source  = "hashicorp/null"
      version = ">= 3.2.1"
    }
  }
}
