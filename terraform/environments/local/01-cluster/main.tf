module "kind_cluster" {
  source = "../../../modules/kind-cluster"

  cluster_name     = var.cluster_name
  worker_count     = var.worker_count
  node_image       = var.node_image
  kubeconfig_path  = var.kubeconfig_path
  registry_mirrors = var.registry_mirrors
}
