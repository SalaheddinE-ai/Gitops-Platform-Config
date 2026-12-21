variable "region" {
  description = "AWS Region. The Academy sandbox allows us-east-1 and us-west-2 only."
  type        = string
  default     = "us-east-1"
}

variable "cluster_name" {
  description = "Name prefix of every resource and of the kubeconfig file."
  type        = string
  default     = "gitops-aws"
}

variable "instance_type" {
  description = "EC2 type. The sandbox allows nano, micro and small (t2/t3) only."
  type        = string
  default     = "t3.small"
}

variable "agent_count" {
  description = "k3s agents (workers) next to the server node."
  type        = number
  default     = 2
}

variable "instance_profile" {
  description = "Pre-created instance profile: the sandbox forbids creating IAM roles."
  type        = string
  default     = "LabInstanceProfile"
}

variable "admin_cidr" {
  description = "CIDR allowed to reach the Kubernetes API (6443). Null = your current public IP."
  type        = string
  default     = null
}

variable "k3s_version" {
  description = "k3s release installed on every node (https://github.com/k3s-io/k3s/releases)."
  type        = string
  default     = "v1.37.4+k3s1"
}

variable "kubeconfig_path" {
  description = "Where the cluster's kubeconfig is written on this machine."
  type        = string
  default     = "~/.kube/gitops-aws"
}
