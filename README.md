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

## Key Engineering Highlights

- Production-Minded Go Service (apps/go-telemetry-service): Uses Go's net/http ServeMux with explicit ReadHeaderTimeout, structured JSON logging via log/slog, /healthz and /readyz endpoints, unit tests in main_test.go, and a non-root multi-stage Alpine container image.

- Software Supply-Chain Security (.github/workflows/ci-app.yml): Runs `go vet` and `go test -race`, publishes container images to ghcr.io, attaches a CycloneDX SBOM artifact via Anchore Syft, and signs the immutable image digest using keyless Sigstore Cosign over GitHub OIDC.

- GitOps & Policy-as-Code (platform/): Uses Argo CD to reconcile desired state from Git with automated pruning and self-healing, paired with a Kyverno ClusterPolicy (require-container-resources) in Enforce mode to block pods in demo-app missing CPU or memory requests and limits.

- Zero-Secret AWS EKS & OIDC (infra/ & .github/workflows/infra-oidc.yml): Provisions VPC and EKS resources with short-lived GitHub Actions OIDC federation instead of static IAM access keys, plus a nightly/on-demand teardown workflow (nightly-teardown.yml) to prevent runaway cloud spend.

## Quickstart: Zero-Cost Local Lab (kind + Argo CD + Kyverno)

You can run the Kubernetes, Argo CD, and Kyverno stack locally without AWS credentials or cloud spend:

```bash
# 1. Create a local kind cluster
kind create cluster --name golden-path

# 2. Install Argo CD and Kyverno
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n argocd --server-side --force-conflicts \
  -f [https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml](https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml)

kubectl create namespace kyverno --dry-run=client -o yaml | kubectl apply -f -
kubectl apply --server-side --force-conflicts \
  -f [https://github.com/kyverno/kyverno/releases/latest/download/install.yaml](https://github.com/kyverno/kyverno/releases/latest/download/install.yaml)

# 3. Apply the Argo CD Application and target namespace
kubectl apply -f platform/argocd/root-app.yaml
kubectl create namespace demo-app --dry-run=client -o yaml | kubectl apply -f -

# 4. Verify Kyverno rejects a pod missing resource requests/limits
kubectl run bad-pod --image=nginx:alpine -n demo-app --restart=Never
```

