# Ownership boundary:
#   Terraform  -> Argo CD itself, the Grafana admin Secret, one root Application.
#   Argo CD    -> everything declared in the GitOps repository (apps, monitoring, dashboards).
# Terraform never manages a resource that Argo CD manages.

locals {
  argo_repo        = "https://argoproj.github.io/argo-helm"
  grafana_password = coalesce(var.grafana_admin_password, random_password.grafana.result)
}

# --- Argo CD ---------------------------------------------------------------

resource "helm_release" "argocd" {
  name             = "argocd"
  repository       = local.argo_repo
  chart            = "argo-cd"
  version          = var.argocd_chart_version
  namespace        = var.argocd_namespace
  create_namespace = true

  wait    = true
  timeout = 600

  # Lean footprint for a laptop cluster: no SSO (Dex) and no notifications controller.
  values = [yamlencode({
    dex           = { enabled = false }
    notifications = { enabled = false }
  })]
}

# --- Grafana admin credentials (consumed by kube-prometheus-stack) ----------

resource "random_password" "grafana" {
  length  = 24
  special = false
}

resource "kubernetes_namespace_v1" "monitoring" {
  metadata {
    name = var.monitoring_namespace
    labels = {
      "app.kubernetes.io/managed-by" = "terraform"
    }
  }
}

resource "kubernetes_secret_v1" "grafana_admin" {
  metadata {
    name      = "grafana-admin"
    namespace = kubernetes_namespace_v1.monitoring.metadata[0].name
    labels = {
      "app.kubernetes.io/managed-by" = "terraform"
    }
  }

  data = {
    "admin-user"     = var.grafana_admin_user
    "admin-password" = local.grafana_password
  }

  type = "Opaque"
}

# --- Root Application (app of apps) ----------------------------------------
# Rendered by the argocd-apps chart so that the Application CRD does not need
# to exist at plan time (a limitation of kubernetes_manifest).

resource "helm_release" "root_app" {
  count = var.enable_root_app ? 1 : 0

  name       = "platform-root"
  repository = local.argo_repo
  chart      = "argocd-apps"
  version    = var.argocd_apps_chart_version
  namespace  = var.argocd_namespace

  values = [yamlencode({
    applications = {
      platform-root = {
        namespace = var.argocd_namespace
        project   = "default"
        source = {
          repoURL        = var.gitops_repo_url
          targetRevision = var.gitops_revision
          path           = var.gitops_path
        }
        destination = {
          server    = "https://kubernetes.default.svc"
          namespace = var.argocd_namespace
        }
        syncPolicy = {
          automated = { prune = true, selfHeal = true }
        }
      }
    }
  })]

  # The monitoring stack expects the Grafana Secret before its first sync.
  depends_on = [helm_release.argocd, kubernetes_secret_v1.grafana_admin]
}
