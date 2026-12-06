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
