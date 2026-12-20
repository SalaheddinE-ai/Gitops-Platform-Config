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

output "sealed_secrets_key_restored" {
  description = "Whether a Sealed Secrets key backup was restored."
  value       = var.sealed_secrets_key_file != null
}

output "grafana_admin_password" {
  description = "Grafana admin password when created by Terraform (null when it comes from the sealed Secret in Git)."
  value       = local.grafana_password
  sensitive   = true
}
