# Terraform – local platform bootstrap

Infrastructure as Code for the **bootstrap layer** of the platform: the parts that previously required manual commands (`kind create cluster`, Argo CD installation, the Grafana admin Secret, `kubectl apply -f argocd/`).

## Ownership boundaries

| Layer | Tool | Scope |
|---|---|---|
| Infrastructure | **Terraform** | kind cluster, Argo CD (Helm), `grafana-admin` Secret, one root Application |
| Delivery | **Argo CD** | Everything under [`argocd/`](../argocd): applications, monitoring stack, dashboards |
| Configuration | Kustomize / Helm | Manifest content |
| CI | GitHub Actions | Tests, builds, image updates |

Terraform never manages a resource that Argo CD manages.

## Layout

```
terraform/
├── modules/
│   ├── kind-cluster/       # renders a kind config, drives the kind CLI (create / destroy)
│   └── argocd-bootstrap/   # Argo CD Helm release, Grafana Secret, root Application
└── environments/local/
    ├── 01-cluster/         # stage 1: the cluster
    └── 02-bootstrap/       # stage 2: Argo CD, reads stage 1 outputs via terraform_remote_state
```

Two stages are needed because the Kubernetes and Helm providers cannot connect to a cluster created in the same apply.

**Why no kind provider?** There is no official HashiCorp provider for kind and community providers lag behind kind/Kubernetes releases. The `kind-cluster` module renders the cluster configuration declaratively (`yamlencode`) and calls the official `kind` CLI through `terraform_data`, including a destroy-time provisioner.

## Usage

Prerequisites: Terraform ≥ 1.6, kind, Docker, Helm (to look up chart versions).

> **Running several kind clusters on one host (e.g. under WSL2)** requires higher inotify limits, otherwise the new node's systemd fails to start (`could not find a log line that matches "Reached target .*Multi-User System.*"`). The default `max_user_instances=128` was the root cause observed on this lab:
>
> ```bash
> sudo sysctl -w fs.inotify.max_user_instances=512 fs.inotify.max_user_watches=524288
> printf 'fs.inotify.max_user_instances = 512\nfs.inotify.max_user_watches = 524288\n' | sudo tee /etc/sysctl.d/99-kind.conf
> ```

```bash
# Stage 1 – cluster
cd terraform/environments/local/01-cluster
cp terraform.tfvars.example terraform.tfvars
terraform init && terraform fmt -check -recursive ../../.. && terraform validate
terraform plan -out=tfplan && terraform apply tfplan

# Stage 2 – Argo CD
cd ../02-bootstrap
cp terraform.tfvars.example terraform.tfvars   # set the chart versions
terraform init && terraform validate
terraform plan -out=tfplan && terraform apply tfplan

KUBECONFIG=~/.kube/kind-gitops-tf kubectl -n argocd get pods
terraform output -raw grafana_admin_password   # never commit or paste it
```

Tear down (reverse order):

```bash
cd terraform/environments/local/02-bootstrap && terraform destroy
cd ../01-cluster && terraform destroy
```

## State and secrets

- State is local (`terraform.tfstate`) and **git-ignored**: it contains the generated Grafana password.
- `terraform.tfvars` is git-ignored; only `*.tfvars.example` is versioned.
- `.terraform.lock.hcl` **is** committed to pin provider versions.
- The cluster gets its own kubeconfig file (`~/.kube/kind-gitops-tf`, mode 600) so `~/.kube/config` and the existing `gitops-lab` context are never modified.
- Remote state (S3 + locking) is planned for the AWS phase only.
