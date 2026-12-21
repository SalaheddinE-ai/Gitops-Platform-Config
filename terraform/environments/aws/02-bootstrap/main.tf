# Same bootstrap module as the local cluster: Argo CD, then one root
# Application. Only the path differs: clusters/aws selects the workloads that
# fit on three t3.small nodes.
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
  enable_root_app           = true
  gitops_repo_url           = var.gitops_repo_url
  gitops_revision           = var.gitops_revision
  gitops_path               = "clusters/aws"
}
