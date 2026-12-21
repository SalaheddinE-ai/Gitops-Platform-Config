variable "cluster_name" {
  description = "Name of the kind cluster (the kubeconfig context will be kind-<name>)."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,30}$", var.cluster_name))
    error_message = "cluster_name must be lowercase alphanumeric with dashes (2-31 chars)."
  }
}

variable "worker_count" {
  description = "Number of worker nodes in addition to the control plane."
  type        = number
  default     = 2

  validation {
    condition     = var.worker_count >= 0 && var.worker_count <= 5
    error_message = "worker_count must be between 0 and 5."
  }
}

variable "node_image" {
  description = "Optional kindest/node image (e.g. kindest/node:v1.37.0). Empty = kind default."
  type        = string
  default     = ""
}

variable "kubeconfig_path" {
  description = "Dedicated kubeconfig file written for this cluster (keeps ~/.kube/config untouched)."
  type        = string
}

variable "wait_timeout" {
  description = "How long kind waits for the control plane to be Ready."
  type        = string
  default     = "180s"
}

variable "registry_mirrors" {
  description = <<-EOT
    Pull-through caches, keyed by upstream registry (e.g. "quay.io" = "http://kind-cache-quay:5000").
    Nodes try the mirror first and fall back to the upstream registry, so a stopped
    cache only costs speed. Start the caches with scripts/registry-cache.sh.
  EOT
  type        = map(string)
  default     = {}
}
