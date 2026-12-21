# Ownership boundary:
#   Terraform  -> Argo CD itself, the Grafana admin Secret, one root Application.
#   Argo CD    -> everything declared in the GitOps repository (apps, monitoring, dashboards).
# Terraform never manages a resource that Argo CD manages.

locals {
  argo_repo = "https://argoproj.github.io/argo-helm"

  grafana_password = (
    var.create_grafana_secret
    ? coalesce(var.grafana_admin_password, random_password.grafana[0].result)
    : null
  )

  # Backup file is a List returned by kubectl. It holds every key the controller
  # has generated (one per 30-day rotation), and a SealedSecret can only be
  # decrypted by the key that sealed it, so all of them are restored.
  sealed_keys = (
    var.sealed_secrets_key_file == null
    ? {}
    : { for k in yamldecode(file(pathexpand(var.sealed_secrets_key_file))).items : k.metadata.name => k }
  )
}

# --- Disaster recovery: restore the Sealed Secrets key --------------------
# Must exist before the controller starts (deployed later by Argo CD), so
# that the SealedSecrets stored in Git can be decrypted on a new cluster.

resource "kubernetes_secret_v1" "sealed_secrets_key" {
  for_each = local.sealed_keys

  metadata {
    name      = each.key
    namespace = "kube-system"
    labels = {
      "sealedsecrets.bitnami.com/sealed-secrets-key" = "active"
      "app.kubernetes.io/managed-by"                 = "terraform"
    }
  }

  type = "kubernetes.io/tls"

  # Values in the backup are already base64-encoded.
  binary_data = {
    "tls.crt" = each.value.data["tls.crt"]
    "tls.key" = each.value.data["tls.key"]
  }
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
  # First pull of the Argo CD image (221 MB) can take ~8 min on a slow link;
  # the pre-install hook waits for it. Later rebuilds hit the image cache.
  timeout = 1800

  # Lean footprint for a laptop cluster: no SSO (Dex) and no notifications controller.
  values = [yamlencode({
    dex           = { enabled = false }
    notifications = { enabled = false }
    # Metrics Service only: the ServiceMonitor lives in Git (monitoring/rules)
    # because its CRD does not exist yet when Argo CD is installed.
    controller = { metrics = { enabled = true } }
  })]
}

# --- Grafana admin credentials (optional) -----------------------------------
# By default the Secret comes from Git (platform/secrets, SealedSecret).

resource "random_password" "grafana" {
  count = var.create_grafana_secret ? 1 : 0

  length  = 24
  special = false
}

# Only created when Terraform also creates the Grafana Secret. By default the
# namespace belongs to Argo CD (kube-prometheus-stack, CreateNamespace=true):
# a namespace with two owners was deleted by "terraform destroy" while Argo CD
# still had objects in it, and stayed stuck in Terminating.
resource "kubernetes_namespace_v1" "monitoring_for_grafana_secret" {
  count = var.create_grafana_secret ? 1 : 0

  metadata {
    name = var.monitoring_namespace
    labels = {
      "app.kubernetes.io/managed-by" = "terraform"
    }
  }
}

resource "kubernetes_secret_v1" "grafana_admin" {
  count = var.create_grafana_secret ? 1 : 0

  metadata {
    name      = "grafana-admin"
    namespace = kubernetes_namespace_v1.monitoring_for_grafana_secret[0].metadata[0].name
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

  # The key and the Grafana Secret (if any) must exist before the first sync.
  depends_on = [
    helm_release.argocd,
    kubernetes_secret_v1.grafana_admin,
    kubernetes_secret_v1.sealed_secrets_key,
  ]
}
