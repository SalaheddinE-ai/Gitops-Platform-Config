output "cluster_name" {
  value = module.kind_cluster.cluster_name
}

output "kubeconfig_path" {
  value = module.kind_cluster.kubeconfig_path
}

output "kube_context" {
  value = module.kind_cluster.kube_context
}

output "node_count" {
  value = module.kind_cluster.node_count
}
