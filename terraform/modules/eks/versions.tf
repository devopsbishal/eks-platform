terraform {
  # Minimum Terraform CLI version
  required_version = ">= 1.11"

  # Provider versions
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.59" # Floor only: terraform-aws-modules/eks v21.30.2 needs 6.59+. The calling root sets the ceiling.
    }

    time = {
      source  = "hashicorp/time"
      version = ">= 0.9"
    }

    tls = {
      source  = "hashicorp/tls"
      version = ">= 4.0"
    }
  }
}
