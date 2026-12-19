variable "argocd_chart_version" {
  description = "Pinned version of the argo/argo-cd Helm chart."
  type        = string
}

variable "argocd_apps_chart_version" {
  description = "Pinned version of the argo/argocd-apps Helm chart (used for the root Application)."
  type        = string
}

variable "argocd_namespace" {
  description = "Namespace where Argo CD is installed."
  type        = string
  default     = "argocd"
}

variable "monitoring_namespace" {
  description = "Namespace of the monitoring stack (receives the Grafana admin Secret)."
  type        = string
  default     = "monitoring"
}

variable "grafana_admin_user" {
  description = "Grafana admin user name."
  type        = string
  default     = "admin"
}

variable "grafana_admin_password" {
  description = "Grafana admin password. Leave null to generate a random one."
  type        = string
  default     = null
  sensitive   = true
}

variable "enable_root_app" {
  description = "Create the root Application that makes Argo CD deploy everything under gitops_path."
  type        = bool
  default     = true
}

variable "gitops_repo_url" {
  description = "Git repository watched by the root Application."
  type        = string
}

variable "gitops_revision" {
  description = "Branch, tag or commit tracked by the root Application."
  type        = string
  default     = "main"
}

variable "gitops_path" {
  description = "Directory of the repository containing the Argo CD Application manifests."
  type        = string
  default     = "argocd"
}
