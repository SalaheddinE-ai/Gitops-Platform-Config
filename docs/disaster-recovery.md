# Disaster Recovery – Backup and Restore Strategy

## Principle

The platform is GitOps-managed: **Git is the backup for everything declarative**.
Backups only need to cover state that cannot be rebuilt from Git.

## State inventory

| State | Where it lives | Rebuildable from Git? | Protection |
|---|---|---|---|
| Applications, monitoring stack, dashboards, RBAC, AppProjects, Gateway, NetworkPolicies | `Gitops-Platform-Config` | Yes | Git history (GitHub) |
| Container images | GHCR (`ghcr.io/salaheddine-ai/sample-microservice`), pinned by digest | Yes (rebuilt by CI) | Registry + CI |
| Cluster, Argo CD, bootstrap | `terraform/` | Yes | Terraform code + lock files |
| Grafana admin credentials | `platform/secrets` (SealedSecret) | Yes, **with the Sealed Secrets key** | Encrypted in Git |
| **Sealed Secrets controller key** | `kube-system` Secret (label `sealedsecrets.bitnami.com/sealed-secrets-key`) | **No** | **Offline backup** (see below) |
| Terraform state | `terraform/environments/local/*/terraform.tfstate` | Recreatable (local lab) | Git-ignored; contains secrets |
| Prometheus time series (3 days) | PVC `prometheus-…-db` | No | **Accepted loss** for the lab |
| Grafana database (users, preferences) | PVC `monitoring-grafana` | Mostly (dashboards are provisioned from Git) | **Accepted loss** |

## Objectives

| Metric | Target | Rationale |
|---|---|---|
| RPO, configuration | 0 | Every change is a Git commit |
| RPO, secrets | 0 | SealedSecrets in Git + key backup |
| RPO, metrics | ≤ 3 days (full loss accepted) | Lab environment, no compliance requirement |
| RTO, full platform | < 30 min | Measured during the recovery drill |

## Backups

### Sealed Secrets key (critical)

Take a new backup after the controller is installed and after every key rotation
(the controller rotates keys every 30 days by default; old keys are kept).

```bash
mkdir -p ~/.gitops-lab-backup && chmod 700 ~/.gitops-lab-backup
kubectl -n kube-system get secret -l sealedsecrets.bitnami.com/sealed-secrets-key -o yaml \
  > ~/.gitops-lab-backup/sealed-secrets-master-key.yaml
chmod 600 ~/.gitops-lab-backup/sealed-secrets-master-key.yaml
```

Rules: never commit this file, never send it, keep an additional offline copy
(password manager or encrypted USB drive).

## Restore procedure (full platform)

1. **Cluster** – `terraform/environments/local/01-cluster`:
   `terraform apply`.
2. **Bootstrap** – `terraform/environments/local/02-bootstrap/terraform.tfvars`:
   ```hcl
   enable_root_app         = true
   sealed_secrets_key_file = "~/.gitops-lab-backup/sealed-secrets-master-key.yaml"
   ```
   `terraform apply` installs Argo CD, restores the key, then creates the root
   Application `platform-root` pointing at `argocd/`.
3. **Argo CD** deploys every Application from Git: AppProjects, CRDs,
   cert-manager, Traefik, Sealed Secrets, monitoring, dashboards, RBAC,
   secrets, and the application in dev / staging / prod.
4. **Verify**:
   ```bash
   export KUBECONFIG=~/.kube/kind-gitops-lab
   kubectl -n argocd get applications.argoproj.io
   kubectl -n monitoring get secret grafana-admin   # decrypted from Git
   kubectl -n prod get pods
   ```

## Requirements

- The restored cluster needs **the same capacity as the original**: 1 control plane
  and 2 workers. The full platform on a single node used about 3.5 GB of RAM and
  250 % CPU, and the API server, controller-manager and Prometheus operator
  restarted in a loop.
- Do not run a second full cluster next to the first one on the lab laptop
  (WSL limited to 10 GB). Rebuild in place instead.
- Take a fresh key backup just before the drill: the backup holds every key,
  and Terraform restores all of them.

## Troubleshooting

### `monitoring` namespace stuck in `Terminating`

Cause: Argo CD was uninstalled (`terraform destroy` in `02-bootstrap`) while the
monitoring stack was running. The Prometheus operator was deleted first, so the
`monitoring.coreos.com/status-cleanup` finalizer on the `Prometheus` and
`Alertmanager` objects can never be removed.

```bash
kubectl get ns monitoring -o jsonpath='{range .status.conditions[*]}{.type}: {.message}{"\n"}{end}'
# Safe only because the operator that owns the finalizer no longer exists:
for r in $(kubectl -n monitoring get prometheuses,alertmanagers -o name); do
  kubectl -n monitoring patch "$r" --type merge -p '{"metadata":{"finalizers":[]}}'
done
```

Prevention: tear down with `terraform destroy` in `01-cluster` only. The
namespace is owned by Argo CD alone (`CreateNamespace=true`); Terraform creates
it only when `create_grafana_secret = true`.

### `no key could decrypt secret`

Cause: the restored key was created after the Sealed Secrets controller started.
The controller loads keys only at startup. This cannot happen on a new cluster
(the keys are created before Argo CD), only when the key is restored into a
running cluster.

```bash
kubectl -n kube-system rollout restart deploy/sealed-secrets-controller
kubectl -n monitoring annotate sealedsecret grafana-admin retry="$(date +%s)" --overwrite
```

If the error remains, the backup does not contain the key that sealed the
secret: take a new backup from the original cluster.

### Applications fail on an empty cluster (order of creation)

On a cluster built incrementally, every dependency already existed. On an empty
cluster Argo CD syncs all Applications at once and some fail first:
`namespaces "monitoring" not found` (dashboards, secrets), `namespaces "dev" not
found` (RBAC) and `monitoring.coreos.com/v1` not found (ServiceMonitor CRD not
installed yet). Every Application now retries 10 times with exponential backoff
(20 s to 5 min), and the two apps that deploy into `monitoring` create it. The
platform converges without manual action.

### Argo CD sync stopped after 5 retries

```bash
kubectl -n argocd patch application <name> --type merge -p '{"operation":{"sync":{}}}'
```

## Recovery drill log

| Date | Scenario | Result | Measured RTO | Notes |
|---|---|---|---|---|
| 2026-12-21 | Second single-node cluster next to `gitops-lab` | Partial: Argo CD rebuilt all 14 Applications and the restored key decrypted `grafana-admin`; the single node was then overloaded | n/a | Found the three issues in Troubleshooting; led to rebuilding in place with 3 nodes |
| 2026-12-21 | `gitops-lab` deleted → rebuilt by Terraform (3 nodes), cold image cache | **Passed**: 14/14 Applications Synced/Healthy, `grafana-admin` decrypted with the restored key | ≈ 2 h 15 min (cluster 52 s; the rest is the first download of ~1 GB of images at ≈ 0.2 MB/s) | Three Applications needed a manual sync because of creation order, fixed since by retries with backoff |
| 2026-12-21 | Same rebuild, warm image cache | **Passed**: 14/14 Applications Synced/Healthy | **≈ 17 min** (Terraform 4 min 05 s: cluster 59 s, Argo CD 2 min 31 s; Argo CD sync ≈ 13 min) | Target RTO < 30 min met |
