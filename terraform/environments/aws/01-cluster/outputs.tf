output "kubeconfig_path" {
  value = pathexpand(var.kubeconfig_path)
}

output "kube_context" {
  value = var.cluster_name
}

output "server_public_ip" {
  value = aws_eip.server.public_ip
}

output "node_instance_ids" {
  description = "Open a shell on a node: aws ssm start-session --target <id>"
  value       = concat([aws_instance.server.id], aws_instance.agent[*].id)
}

output "node_count" {
  value = 1 + var.agent_count
}
