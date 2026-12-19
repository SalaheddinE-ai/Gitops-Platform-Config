# GitOps Platform Config

![Kubernetes](https://img.shields.io/badge/Kubernetes-KIND-326CE5?logo=kubernetes&logoColor=white)
![ArgoCD](https://img.shields.io/badge/GitOps-ArgoCD-EF7B4D?logo=argo&logoColor=white)
![Kustomize](https://img.shields.io/badge/Config-Kustomize-326CE5?logo=kubernetes&logoColor=white)
![Helm](https://img.shields.io/badge/Charts-Helm-0F1689?logo=helm&logoColor=white)
![Prometheus](https://img.shields.io/badge/Monitoring-Prometheus%20%2B%20Grafana-E6522C?logo=prometheus&logoColor=white)

The **single source of truth** for my Production-Grade GitOps Platform. Every resource running in the cluster is declared here; ArgoCD continuously reconciles the cluster with the `main` branch, so a merged pull request *is* a deployment.

> Part of a 3-repository project:
> | Repository | Role |
> |---|---|
> | [sample-microservice](https://github.com/SalaheddinE-ai/Sample-Microservice) | Application code, tests, Dockerfile, CI/CD pipeline |
> | **Gitops-Platform-Config** (this repo) | Kubernetes manifests, Kustomize overlays, ArgoCD Applications |
> | [Production-Grade-GitOps-Platform](https://github.com/SalaheddinE-ai/Production-Grade-GitOps-Platform) | Project documentation, architecture and validation evidence |

---

## How a release reaches the cluster

```mermaid
flowchart LR
    CI["sample-microservice CI<br/>image pushed to GHCR"] -->|opens PR with<br/>new image digest| PR["PR on this repo<br/>base/deployment.yaml"]
    PR -->|review & merge| Main["main branch"]
    Main -->|watched by| Argo["ArgoCD"]
    Argo --> Dev["dev · 2 replicas"]
    Argo --> Stg["staging · 2 replicas"]
    Argo --> Prod["prod · 3 replicas"]
    Prom["Prometheus"] -.->|ServiceMonitor<br/>scrapes /metrics| Dev & Stg & Prod
```

1. The application pipeline builds and scans a new image, then opens a pull request here that pins `base/deployment.yaml` to the new `ghcr.io/salaheddine-ai/sample-microservice@sha256:…` digest.
2. Once the PR is merged, ArgoCD detects the change and syncs all three environments (`automated`, `prune`, `selfHeal`).
3. Any manual drift in the cluster is reverted automatically by ArgoCD self-healing.

## Repository structure

```
.
├── argocd/                      # ArgoCD Application manifests
│   ├── sample-microservice.yaml #   dev      → overlays/dev
│   ├── staging-microservice.yaml#   staging  → overlays/staging
│   ├── prod-microservice.yaml   #   prod     → overlays/prod
│   ├── kube-prometheus-stack.yaml # Prometheus, Grafana, Alertmanager (Helm)
│   └── metrics-server.yaml      #   resource metrics for kubectl top / HPA (Helm)
├── base/                        # Shared manifests for the microservice
│   ├── deployment.yaml          #   digest-pinned image, probes, resources
│   ├── service.yaml             #   ClusterIP :80 → :3000
│   ├── servicemonitor.yaml      #   Prometheus scrape config (/metrics, 15s)
│   └── kustomization.yaml
├── overlays/                    # Per-environment customisation
│   ├── dev/                     #   namespace dev,     2 replicas
│   ├── staging/                 #   namespace staging, 2 replicas
│   └── prod/                    #   namespace prod,    3 replicas
├── kind/kind-cluster.yaml       # Local cluster: 1 control plane + 2 workers
└── security-reports/            # Trivy filesystem and image scan reports
```

## Workload design

| Concern | Implementation |
|---|---|
| Immutable releases | Image referenced by `@sha256` digest, updated only through pull requests |
| Zero-downtime rollouts | `RollingUpdate` with `maxUnavailable: 0`, `maxSurge: 1` |
| Health | `startupProbe`, `readinessProbe` and `livenessProbe` on `/health` |
| Resource governance | Requests `100m / 128Mi`, limits `500m / 256Mi` |
| Environment isolation | One namespace per environment, created by the overlay |
| Observability | `ServiceMonitor` picked up by the Prometheus Operator in every namespace |

## Monitoring stack

`argocd/kube-prometheus-stack.yaml` deploys the **kube-prometheus-stack** Helm chart (v96.9.0) into the `monitoring` namespace, also managed by ArgoCD:

- **Prometheus** – 3 days retention, 5 Gi persistent volume, discovers `ServiceMonitor`s in all namespaces.
- **Grafana** – default dashboards, 2 Gi persistent volume, admin credentials read from an existing secret (`grafana-admin`), never committed to Git.
- **Alertmanager**, **node-exporter**, **kube-state-metrics** and the **Prometheus Operator**.

`argocd/metrics-server.yaml` installs metrics-server in `kube-system` (with `--kubelet-insecure-tls`, required on KIND).

## Getting started

Prerequisites: Docker, [kind](https://kind.sigs.k8s.io/), `kubectl`.

```bash
# 1. Create the local cluster
kind create cluster --name gitops-platform --config kind/kind-cluster.yaml

# 2. Install ArgoCD
kubectl create namespace argocd
kubectl apply -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml

# 3. Create the Grafana admin secret (not stored in Git)
kubectl create namespace monitoring
kubectl -n monitoring create secret generic grafana-admin \
  --from-literal=admin-user=admin --from-literal=admin-password='<choose-a-password>'

# 4. Register the applications
kubectl apply -f argocd/

# 5. Open the ArgoCD UI
kubectl -n argocd port-forward svc/argocd-server 8080:443
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d
```

Check the deployments:

```bash
kubectl get applications -n argocd
for ns in dev staging prod; do kubectl get pods -n $ns; done
kubectl -n prod port-forward svc/sample-microservice 3000:80 && curl localhost:3000/health
```

> If the GHCR package is private, add an `imagePullSecret` to each environment namespace before syncing.

Render an environment locally without applying it:

```bash
kubectl kustomize overlays/prod
```

## What I built

Compared with the original project this repo started from (`holuphilix/sample-microservice:latest` from Docker Hub, minimal Deployment):

- Image pinned by **GHCR digest**, updated only through pull requests opened by the application pipeline.
- Deployment hardened with startup / readiness / liveness probes, resource requests and limits, and a zero-downtime rolling-update strategy.
- ArgoCD Applications for dev, staging and prod pointed to my own repositories.
- **kube-prometheus-stack** declared as an ArgoCD Application, with persistent storage, retention, resource limits and Grafana credentials from a Secret.
- **metrics-server** added, with the KIND kubelet TLS fix.
- **ServiceMonitor** added so Prometheus scrapes the microservice in every environment.

## Author

**Salaheddine ES-AISSI ELISMAILI** – Engineering student, ENSA El Jadida
[GitHub](https://github.com/SalaheddinE-ai) · [LinkedIn](https://www.linkedin.com/in/salaheddine-es-aissi-elismaili/)

## Acknowledgements

Based on the original [Gitops-Platform-Config](https://github.com/Holuphilix/Gitops-Platform-Config) by Philip Oludolamu (Holuphilix), extended with GHCR digest pinning, automated image-update pull requests, ServiceMonitor scraping, persistent monitoring storage and metrics-server.
