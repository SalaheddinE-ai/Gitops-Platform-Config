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
   export KUBECONFIG=~/.kube/kind-gitops-tf
   kubectl -n argocd get applications.argoproj.io
   kubectl -n monitoring get secret grafana-admin   # decrypted from Git
   kubectl -n prod get pods
   ```

## Recovery drill log

| Date | Scenario | Result | Measured RTO | Notes |
|---|---|---|---|---|
| _to be filled after the drill_ | Empty cluster → full platform | | | |
