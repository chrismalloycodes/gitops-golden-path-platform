module "eks_platform" {
  source = "../../modules/cluster"

  cluster_name        = var.cluster_name
  node_instance_types = var.node_instance_types
  node_desired_size   = var.node_desired_size
  node_min_size       = 0
  node_max_size       = 2

  tags = {
    Project     = "gitops-golden-path-platform"
    Environment = "dev"
    Owner       = "chrismalloycodes"
    ManagedBy   = "terraform"
  }
}
