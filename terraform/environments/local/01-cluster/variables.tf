variable "cluster_name" {
  description = "Name of the kind cluster to create."
  type        = string
  default     = "gitops-lab"
}

variable "worker_count" {
  description = "Number of worker nodes."
  type        = number
  default     = 2
}

variable "node_image" {
  description = "Optional kindest/node image. Empty = kind default."
  type        = string
  default     = ""
}

variable "kubeconfig_path" {
  description = "Dedicated kubeconfig file for this cluster."
  type        = string
  default     = "~/.kube/kind-gitops-lab"
}
