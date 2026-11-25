variable "aws_region" {
  description = "The AWS region to deploy resources in"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "The name of the project"
  type        = string
  default     = "eks-platform"
}

variable "environment" {
  description = "The environment for the deployment (e.g., dev, staging, prod)"
  type        = string
  default     = "dev"
}

variable "cluster_admin_principal_arn" {
  description = "ARN of the one IAM user or role given cluster-admin through an access entry (AmazonEKSClusterAdminPolicy, cluster scope). For an Identity Center role, the role ARN with its path, not the sts assumed-role ARN. Contains the account ID: set it in the gitignored terraform.tfvars."
  type        = string
  nullable    = false
}


variable "endpoint_public_access_cidrs" {
  description = "Public IPv4 addresses, as /32s, allowed to reach the public API endpoint, e.g. [\"203.0.113.10/32\"]. Personal data: set it in the gitignored terraform.tfvars."
  type        = list(string)
  nullable    = false
}
