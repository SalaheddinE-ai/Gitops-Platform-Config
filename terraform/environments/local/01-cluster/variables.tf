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

variable "registry_mirrors" {
  description = "Pull-through caches started by scripts/registry-cache.sh. Set to {} to pull directly."
  type        = map(string)
  default = {
    "docker.io"       = "http://kind-cache-docker:5000"
    "quay.io"         = "http://kind-cache-quay:5000"
    "registry.k8s.io" = "http://kind-cache-k8s:5000"
    "ghcr.io"         = "http://kind-cache-ghcr:5000"
    "public.ecr.aws"  = "http://kind-cache-ecr:5000"
  }
}
