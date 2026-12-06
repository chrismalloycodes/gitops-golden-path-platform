# GitOps Golden Path Platform

A cloud-native platform engineering reference repository combining a **Go telemetry microservice**, **supply-chain security (Syft SBOM + keyless Cosign OIDC)**, **declarative GitOps (Argo CD)**, **Kubernetes admission policy-as-code (Kyverno)**, and **modular AWS EKS + OIDC Terraform**.

Designed so the full CI/CD, GitOps, and policy-enforcement loop can run at **zero cost** inside a local `kind` cluster (such as in GitHub Codespaces) while keeping AWS EKS provisioning and zero-secret GitHub OIDC ready for cloud deployment.

---

## Architecture Overview

```text
  [Go App + Unit Tests] ---> [GitHub Actions: ci-app.yml]
                                   |
                                   +--> Pushes image to ghcr.io (sha-<commit> & :latest)
                                   +--> Generates CycloneDX SBOM artifact (Syft)
                                   +--> Signs image digest keyless via OIDC (Cosign)

  [Git Main Branch] ---> [Argo CD Application] ---> [Kubernetes Cluster (kind / EKS)]
                                                          |
                                                          +--> [Kyverno Admission Webhook]
                                                               Enforces CPU/memory requests & limits
```

---

## Repository Structure

```text
.
├── apps/
│   └── go-telemetry-service/       # Go HTTP service (/healthz, /readyz), structured slog, unit tests, multi-stage Dockerfile
├── infra/
│   ├── modules/cluster/            # Reusable VPC + EKS + GitHub OIDC IAM role Terraform module
│   └── environments/dev/           # Dev environment composition & outputs
├── platform/
│   ├── argocd/root-app.yaml        # Declarative Argo CD Application with automated sync, prune, and self-heal
│   └── kyverno-policies/
│       └── require-limits.yaml     # ClusterPolicy enforcing container CPU & memory requests/limits
└── .github/workflows/
    ├── ci-app.yml                  # Go test/vet, ghcr.io push, Syft SBOM, Cosign OIDC signing
    ├── infra-oidc.yml              # Terraform fmt/validate/plan/apply via AWS OIDC (zero static keys)
    └── nightly-teardown.yml        # Scheduled & manual Terraform destroy guardrail for AWS EKS
```

