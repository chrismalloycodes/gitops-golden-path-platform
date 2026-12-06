variable "aws_region" {
  description = "AWS region for the dev EKS platform"
  type        = string
  default     = "us-east-1"
}

variable "cluster_name" {
  description = "Name of the dev EKS cluster"
  type        = string
  default     = "gitops-golden-path-dev"
}

variable "node_instance_types" {
  description = "EC2 instance types for EKS worker nodes"
  type        = list(string)
  default     = ["t3.medium"]
}

variable "node_desired_size" {
  description = "Desired EKS worker node count"
  type        = number
  default     = 1
}
