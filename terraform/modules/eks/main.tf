module "eks" {
  source = "git::https://github.com/terraform-aws-modules/terraform-aws-eks.git?ref=25c846a384bc66d16cc801d2f851431deb38de5d" # v21.30.2

  name                                     = var.cluster_name
  kubernetes_version                       = var.kubernetes_version
  vpc_id                                   = var.vpc_id
  subnet_ids                               = var.subnet_ids
  service_ipv4_cidr                        = "172.20.0.0/16"
  authentication_mode                      = "API"
  enable_cluster_creator_admin_permissions = false
  enable_irsa                              = false
  encryption_config                        = null
  endpoint_public_access                   = true
  endpoint_public_access_cidrs             = var.endpoint_public_access_cidrs
  enabled_log_types                        = ["audit", "authenticator"]

  upgrade_policy = {
    support_type = "STANDARD"
  }

  access_entries = {
    admin = {
      principal_arn = var.cluster_admin_principal_arn

      policy_associations = {
        amazonEKSClusterAdminPolicy = {
          policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
          access_scope = {
            type = "cluster"
          }
        }
      }
    }
  }

  addons = {
    vpc-cni = {
      before_compute = true
      addon_version  = "v1.23.3-eksbuild.1"
      configuration_values = jsonencode({
        env = {
          ENABLE_PREFIX_DELEGATION = "true"
          WARM_PREFIX_TARGET       = "1"
        }
        enableNetworkPolicy = "true"
      })
    }

    eks-pod-identity-agent = {
      before_compute = true
      addon_version  = "v1.5.0-eksbuild.3"
    }

    kube-proxy = {
      before_compute = false
      addon_version  = "v1.37.0-eksbuild.39"
    }

    coredns = {
      before_compute = false
      addon_version  = "v1.14.7-eksbuild.35"
    }
  }

  eks_managed_node_groups = {
    default = {
      ami_type      = "AL2023_ARM_64_STANDARD"
      capacity_type = "ON_DEMAND"
      desired_size  = 2
      max_size      = 3
      min_size      = 2

      instance_types = ["t4g.large"]

      subnet_ids = var.subnet_ids
    }
  }
}
