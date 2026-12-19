variable "argocd_chart_version" {
  description = "Pinned argo/argo-cd chart version (helm search repo argo/argo-cd)."
  type        = string
}

variable "argocd_apps_chart_version" {
  description = "Pinned argo/argocd-apps chart version (helm search repo argo/argocd-apps)."
  type        = string
}

variable "enable_root_app" {
  description = "Let Argo CD deploy the whole platform from the GitOps repository."
  type        = bool
  default     = false
}

variable "gitops_repo_url" {
  description = "GitOps repository URL."
  type        = string
  default     = "https://github.com/SalaheddinE-ai/Gitops-Platform-Config.git"
}

variable "gitops_revision" {
  description = "Revision tracked by the root Application."
  type        = string
  default     = "main"
}

variable "grafana_admin_password" {
  description = "Grafana admin password. Null = randomly generated and stored in state."
  type        = string
  default     = null
  sensitive   = true
}
