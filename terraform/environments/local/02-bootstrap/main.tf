# Stage 2 reads the cluster connection details from stage 1's state.
# Two stages are used because Kubernetes/Helm providers cannot be configured
# from a cluster that is created in the same apply.
data "terraform_remote_state" "cluster" {
  backend = "local"
  config = {
    path = "${path.module}/../01-cluster/terraform.tfstate"
  }
}

locals {
  kubeconfig = data.terraform_remote_state.cluster.outputs.kubeconfig_path
  context    = data.terraform_remote_state.cluster.outputs.kube_context
}

provider "kubernetes" {
  config_path    = local.kubeconfig
  config_context = local.context
}

provider "helm" {
  kubernetes = {
    config_path    = local.kubeconfig
    config_context = local.context
  }
}

module "argocd_bootstrap" {
  source = "../../../modules/argocd-bootstrap"

  argocd_chart_version      = var.argocd_chart_version
  argocd_apps_chart_version = var.argocd_apps_chart_version
  enable_root_app           = var.enable_root_app
  gitops_repo_url           = var.gitops_repo_url
  gitops_revision           = var.gitops_revision
  grafana_admin_password    = var.grafana_admin_password
  create_grafana_secret     = var.create_grafana_secret
  sealed_secrets_key_file   = var.sealed_secrets_key_file
}

# The monitoring namespace now belongs to Argo CD. Forget it without deleting
# it, so that an existing state does not destroy a live namespace.
removed {
  from = module.argocd_bootstrap.kubernetes_namespace_v1.monitoring

  lifecycle {
    destroy = false
  }
}
