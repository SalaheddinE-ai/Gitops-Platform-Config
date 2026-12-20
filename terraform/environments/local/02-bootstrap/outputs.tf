output "argocd_namespace" {
  value = module.argocd_bootstrap.argocd_namespace
}

output "argocd_chart_version" {
  value = module.argocd_bootstrap.argocd_chart_version
}

output "root_app_enabled" {
  value = module.argocd_bootstrap.root_app_enabled
}

output "sealed_secrets_key_restored" {
  value = module.argocd_bootstrap.sealed_secrets_key_restored
}

output "grafana_admin_password" {
  value     = module.argocd_bootstrap.grafana_admin_password
  sensitive = true
}
