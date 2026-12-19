output "cluster_name" {
  description = "Name of the kind cluster."
  value       = terraform_data.cluster.output.name
}

output "kubeconfig_path" {
  description = "Path of the kubeconfig file for this cluster."
  value       = terraform_data.cluster.output.kubeconfig
}

output "kube_context" {
  description = "kubeconfig context created by kind."
  value       = "kind-${terraform_data.cluster.output.name}"
}

output "node_count" {
  description = "Total number of nodes (control plane + workers)."
  value       = 1 + var.worker_count
}
