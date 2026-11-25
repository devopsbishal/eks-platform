variable "cluster_name" {
  description = "Name of the EKS cluster. Also prefixes the IAM roles, security groups and the /aws/eks/<name>/cluster log group."
  type        = string
  default     = "eks-platform"
}

variable "kubernetes_version" {
  description = "Kubernetes minor version of the control plane and node group, e.g. \"1.37\". The upgrade policy is STANDARD, so at the end of standard support EKS upgrades the control plane by itself (see README)."
  type        = string
  default     = "1.37"
}

variable "endpoint_public_access_cidrs" {
  description = "Public IPv4 addresses, as /32s, allowed to reach the public API endpoint, e.g. [\"203.0.113.10/32\"]. Personal data: set it in the gitignored terraform.tfvars. Nodes use the private endpoint and don't need an entry."
  type        = list(string)
  nullable    = false

  validation {
    condition     = length(var.endpoint_public_access_cidrs) > 0
    error_message = "At least one CIDR block must be specified for endpoint_public_access_cidrs."
  }

  validation {
    condition     = alltrue([for cidr in var.endpoint_public_access_cidrs : can(cidrnetmask(cidr))])
    error_message = "All CIDR blocks in endpoint_public_access_cidrs must be valid IPv4 CIDR blocks."
  }

  validation {
    condition     = alltrue([for cidr in var.endpoint_public_access_cidrs : try(tonumber(split("/", cidr)[1]) == 32, false)])
    error_message = "All CIDR blocks in endpoint_public_access_cidrs must have a /32 prefix."
  }
}

variable "vpc_id" {
  description = "ID of the VPC the cluster and its security groups are created in."
  type        = string
  nullable    = false
}

variable "subnet_ids" {
  description = "Private subnet IDs, one per AZ, for the control-plane ENIs and the node group."
  type        = list(string)
  nullable    = false
}


variable "cluster_admin_principal_arn" {
  description = "ARN of the one IAM user or role given cluster-admin through an access entry (AmazonEKSClusterAdminPolicy, cluster scope). For an Identity Center role, the role ARN with its path, not the sts assumed-role ARN. Contains the account ID: set it in the gitignored terraform.tfvars."
  type        = string
  nullable    = false
}
