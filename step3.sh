cat <<'EOF' > infra/modules/cluster/variables.tf
variable "cluster_name" {
  description = "Name of the EKS cluster"
  type        = string
}

variable "cluster_version" {
  description = "Kubernetes version for EKS"
  type        = string
  default     = "1.32"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.42.0.0/16"
}

variable "node_instance_types" {
  description = "Instance types for the EKS managed node group"
  type        = list(string)
  default     = ["t3.medium"]
}

variable "node_desired_size" {
  description = "Desired number of worker nodes"
  type        = number
  default     = 1
}

variable "node_min_size" {
  description = "Minimum number of worker nodes"
  type        = number
  default     = 0
}

variable "node_max_size" {
  description = "Maximum number of worker nodes"
  type        = number
  default     = 2
}

variable "github_org" {
  description = "GitHub organization or username"
  type        = string
  default     = "chrismalloycodes"
}

variable "github_repo" {
  description = "GitHub repository name"
  type        = string
  default     = "gitops-golden-path-platform"
}

variable "tags" {
  description = "Common resource tags"
  type        = map(string)
  default     = {}
}
EOF

cat <<'EOF' > infra/modules/cluster/main.tf
data "aws_availability_zones" "available" {
  state = "available"
}

data "aws_caller_identity" "current" {}

locals {
  azs = slice(data.aws_availability_zones.available.names, 0, 2)
}

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 5.0"

  name = "${var.cluster_name}-vpc"
  cidr = var.vpc_cidr

  azs             = local.azs
  private_subnets = [cidrsubnet(var.vpc_cidr, 4, 0), cidrsubnet(var.vpc_cidr, 4, 1)]
  public_subnets  = [cidrsubnet(var.vpc_cidr, 4, 2), cidrsubnet(var.vpc_cidr, 4, 3)]

  enable_nat_gateway = true
  single_nat_gateway = true
  one_nat_gateway_per_az = false

  public_subnet_tags = {
    "kubernetes.io/role/elb" = 1
  }

  private_subnet_tags = {
    "kubernetes.io/role/internal-elb" = 1
  }

  tags = var.tags
}

module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 21.0"

  name               = var.cluster_name
  kubernetes_version = var.cluster_version

  endpoint_public_access                   = true
  enable_cluster_creator_admin_permissions = true

  vpc_id                   = module.vpc.vpc_id
  subnet_ids               = module.vpc.private_subnets
  control_plane_subnet_ids = module.vpc.private_subnets

  addons = {
    coredns                = { most_recent = true }
    kube-proxy             = { most_recent = true }
    vpc-cni                = { most_recent = true }
    eks-pod-identity-agent = { most_recent = true }
  }

  eks_managed_node_groups = {
    default = {
      instance_types = var.node_instance_types
      capacity_type  = "ON_DEMAND"

      min_size     = var.node_min_size
      max_size     = var.node_max_size
      desired_size = var.node_desired_size

      labels = {
        workload = "platform-demo"
      }
    }
  }

  tags = var.tags
}

resource "aws_iam_openid_connect_provider" "github" {
  url             = "https://token.actions.githubusercontent.com"
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = ["6938fd4d98bab03faadb97b34396831e3780aea1"]
  tags            = var.tags
}

data "aws_iam_policy_document" "github_oidc_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${var.github_org}/${var.github_repo}:*"]
    }
  }
}

resource "aws_iam_role" "github_actions_eks" {
  name               = "${var.cluster_name}-github-oidc-role"
  assume_role_policy = data.aws_iam_policy_document.github_oidc_assume_role.json
  tags               = var.tags
}

resource "aws_iam_role_policy_attachment" "github_actions_eks_admin" {
  role       = aws_iam_role.github_actions_eks.name
  policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
}

resource "aws_eks_access_entry" "github_actions" {
  cluster_name  = module.eks.cluster_name
  principal_arn = aws_iam_role.github_actions_eks.arn
  type          = "STANDARD"
}

resource "aws_eks_access_policy_association" "github_actions_cluster_admin" {
  cluster_name  = module.eks.cluster_name
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
  principal_arn = aws_iam_role.github_actions_eks.arn

  access_scope {
    type = "cluster"
  }
}
EOF

cat <<'EOF' > infra/modules/cluster/outputs.tf
output "cluster_name" {
  description = "EKS cluster name"
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "EKS API server endpoint"
  value       = module.eks.cluster_endpoint
}

output "region" {
  description = "AWS region"
  value       = data.aws_region.current.name
}

output "github_oidc_role_arn" {
  description = "IAM Role ARN assumed by GitHub Actions via OIDC"
  value       = aws_iam_role.github_actions_eks.arn
}

data "aws_region" "current" {}
EOF

cat <<'EOF' > infra/environments/dev/providers.tf
terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}
EOF

cat <<'EOF' > infra/environments/dev/variables.tf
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
EOF

cat <<'EOF' > infra/environments/dev/main.tf
module "eks_platform" {
  source = "../../modules/cluster"

  cluster_name      = var.cluster_name
  node_instance_types = var.node_instance_types
  node_desired_size = var.node_desired_size
  node_min_size     = 0
  node_max_size     = 2

  tags = {
    Project     = "gitops-golden-path-platform"
    Environment = "dev"
    Owner       = "chrismalloycodes"
    ManagedBy   = "terraform"
  }
}
EOF

cat <<'EOF' > infra/environments/dev/outputs.tf
output "cluster_name" {
  value = module.eks_platform.cluster_name
}

output "cluster_endpoint" {
  value = module.eks_platform.cluster_endpoint
}

output "github_oidc_role_arn" {
  value = module.eks_platform.github_oidc_role_arn
}
EOF

cat <<'EOF' > .github/workflows/infra-oidc.yml
name: Infra - EKS & OIDC (Terraform)

on:
  pull_request:
    branches: [main]
    paths:
      - "infra/**"
      - ".github/workflows/infra-oidc.yml"
  push:
    branches: [main]
    paths:
      - "infra/**"
      - ".github/workflows/infra-oidc.yml"
  workflow_dispatch:
    inputs:
      action:
        description: "Terraform action to run"
        required: true
        default: "apply"
        type: choice
        options:
          - plan
          - apply

permissions:
  contents: read
  id-token: write
  pull-requests: write

env:
  TF_DIR: infra/environments/dev
  AWS_REGION: us-east-1

jobs:
  terraform:
    runs-on: ubuntu-latest
    steps:
      - name: Checkout repository
        uses: actions/checkout@v4

      - name: Configure AWS credentials via OIDC
        uses: aws-actions/configure-aws-credentials@v6
        with:
          role-to-assume: ${{ vars.AWS_OIDC_ROLE_ARN }}
          aws-region: ${{ env.AWS_REGION }}

      - name: Setup Terraform
        uses: hashicorp/setup-terraform@v3
        with:
          terraform_version: "1.9.8"

      - name: Terraform Init & Validate
        working-directory: ${{ env.TF_DIR }}
        run: |
          terraform init
          terraform fmt -check -recursive
          terraform validate

      - name: Terraform Plan
        id: plan
        working-directory: ${{ env.TF_DIR }}
        run: terraform plan -input=false -out=tfplan

      - name: Terraform Apply
        if: >-
          (github.event_name == 'push' && github.ref == 'refs/heads/main') ||
          (github.event_name == 'workflow_dispatch' && inputs.action == 'apply')
        working-directory: ${{ env.TF_DIR }}
        run: terraform apply -input=false tfplan
EOF

cat <<'EOF' > .github/workflows/nightly-teardown.yml
name: Cost Guardrail - Nightly EKS Teardown

on:
  schedule:
    - cron: "0 4 * * *" # 04:00 UTC daily (11:00 PM EST)
  workflow_dispatch: {}

permissions:
  contents: read
  id-token: write

env:
  TF_DIR: infra/environments/dev
  AWS_REGION: us-east-1

jobs:
  destroy-infra:
    runs-on: ubuntu-latest
    steps:
      - name: Checkout repository
        uses: actions/checkout@v4

      - name: Configure AWS credentials via OIDC
        uses: aws-actions/configure-aws-credentials@v6
        with:
          role-to-assume: ${{ vars.AWS_OIDC_ROLE_ARN }}
          aws-region: ${{ env.AWS_REGION }}

      - name: Setup Terraform
        uses: hashicorp/setup-terraform@v3
        with:
          terraform_version: "1.9.8"

      - name: Terraform Init & Destroy
        working-directory: ${{ env.TF_DIR }}
        run: |
          terraform init
          terraform destroy -auto-approve -input=false
EOF

git add . && git commit -m "feat: add modular aws eks terraform and github oidc workflows" && git pus