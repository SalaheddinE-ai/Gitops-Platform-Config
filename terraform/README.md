# Terraform – local platform bootstrap

Infrastructure as Code for the **bootstrap layer** of the platform: the parts that previously required manual commands (`kind create cluster`, Argo CD installation, the Grafana admin Secret, `kubectl apply -f argocd/`).

## Ownership boundaries

| Layer | Tool | Scope |
|---|---|---|
| Infrastructure | **Terraform** | kind cluster, Argo CD (Helm), restored Sealed Secrets keys, one root Application (optionally the `grafana-admin` Secret and its namespace) |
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

Prerequisites: Terraform ≥ 1.7, kind, Docker, Helm (to look up chart versions).

> **Running several kind clusters on one host (e.g. under WSL2)** requires higher inotify limits, otherwise the new node's systemd fails to start (`could not find a log line that matches "Reached target .*Multi-User System.*"`). The default `max_user_instances=128` was the root cause observed on this lab:
>
> ```bash
> sudo sysctl -w fs.inotify.max_user_instances=512 fs.inotify.max_user_watches=524288
> printf 'fs.inotify.max_user_instances = 512\nfs.inotify.max_user_watches = 524288\n' | sudo tee /etc/sysctl.d/99-kind.conf
> ```

### Image cache (recommended)

A new kind cluster has an empty image store, so every rebuild downloads all images
again (about 3 GB). On the lab connection the Argo CD image alone took 8 minutes and
the Helm `pre-install` hook timed out after 10 minutes. Start the pull-through caches
once; their data lives in Docker volumes and survives cluster rebuilds:

```bash
./terraform/scripts/registry-cache.sh          # docker.io, quay.io, registry.k8s.io, ghcr.io, public.ecr.aws
```

The nodes try the cache first and fall back to the upstream registry, so the cluster
still works when the caches are stopped. Check a cache hit with
`docker logs kind-cache-quay | tail`.

### Apply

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

KUBECONFIG=~/.kube/kind-gitops-lab kubectl -n argocd get pods
terraform output -raw grafana_admin_password   # never commit or paste it
```

Tear down: **destroy the cluster, not the bootstrap layer.**

```bash
cd terraform/environments/local/01-cluster && terraform destroy   # kind delete cluster: everything inside goes with it
cd ../02-bootstrap && rm -f terraform.tfstate terraform.tfstate.backup   # this state described the deleted cluster
```

Do **not** run `terraform destroy` in `02-bootstrap` on its own. Uninstalling Argo CD
cascade-deletes the applications, including the Prometheus operator, before the
`Prometheus` and `Alertmanager` objects are finalized. Their finalizer
(`monitoring.coreos.com/status-cleanup`) can then never be removed and the
namespace stays in `Terminating` (see [`docs/disaster-recovery.md`](../docs/disaster-recovery.md#troubleshooting)).

## State and secrets

- State is local (`terraform.tfstate`) and **git-ignored**: it contains the generated Grafana password.
- `terraform.tfvars` is git-ignored; only `*.tfvars.example` is versioned.
- `.terraform.lock.hcl` **is** committed to pin provider versions.
- The cluster gets its own kubeconfig file (`~/.kube/kind-gitops-lab`, mode 600); `~/.kube/config` is never modified. Use `export KUBECONFIG=~/.kube/kind-gitops-lab`.
- Remote state (S3 + locking) is planned for the AWS phase only.
