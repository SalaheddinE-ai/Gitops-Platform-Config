output "argocd_namespace" {
  description = "Namespace where Argo CD runs."
  value       = helm_release.argocd.namespace
}

output "argocd_chart_version" {
  description = "Deployed Argo CD chart version."
  value       = helm_release.argocd.version
}

output "root_app_enabled" {
  description = "Whether the root Application was created."
  value       = var.enable_root_app
}

output "grafana_admin_password" {
  description = "Grafana admin password (read with: terraform output -raw grafana_admin_password)."
  value       = local.grafana_password
  sensitive   = true
}
