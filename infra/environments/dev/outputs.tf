output "cluster_name" {
  value = module.eks_platform.cluster_name
}

output "cluster_endpoint" {
  value = module.eks_platform.cluster_endpoint
}

output "github_oidc_role_arn" {
  value = module.eks_platform.github_oidc_role_arn
}
