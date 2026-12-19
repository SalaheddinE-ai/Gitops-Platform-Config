# There is no official HashiCorp provider for kind, and community providers
# lag behind kind / Kubernetes releases. This module therefore renders a kind
# configuration declaratively and drives the official kind CLI, keeping the
# cluster lifecycle (create / destroy) under Terraform control.

locals {
  node = var.node_image == "" ? {} : { image = var.node_image }

  kind_config = {
    kind       = "Cluster"
    apiVersion = "kind.x-k8s.io/v1alpha4"
    name       = var.cluster_name
    nodes = concat(
      [merge({ role = "control-plane" }, local.node)],
      [for i in range(var.worker_count) : merge({ role = "worker" }, local.node)],
    )
  }

  config_path = "${path.root}/.generated/${var.cluster_name}-kind-config.yaml"
}

resource "local_file" "kind_config" {
  filename        = local.config_path
  content         = yamlencode(local.kind_config)
  file_permission = "0644"
}

resource "terraform_data" "cluster" {
  # Any change to the topology recreates the cluster.
  triggers_replace = [local_file.kind_config.content]

  # Stored in state so the destroy-time provisioner can use it via self.input.
  input = {
    name       = var.cluster_name
    kubeconfig = pathexpand(var.kubeconfig_path)
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]
    command     = <<-EOT
      set -euo pipefail
      if kind get clusters | grep -qx "${var.cluster_name}"; then
        echo "kind cluster ${var.cluster_name} already exists, exporting kubeconfig only"
        kind export kubeconfig --name "${var.cluster_name}" --kubeconfig "${pathexpand(var.kubeconfig_path)}"
      else
        kind create cluster \
          --config "${local_file.kind_config.filename}" \
          --kubeconfig "${pathexpand(var.kubeconfig_path)}" \
          --wait "${var.wait_timeout}"
      fi
      chmod 600 "${pathexpand(var.kubeconfig_path)}"
    EOT
  }

  provisioner "local-exec" {
    when        = destroy
    interpreter = ["/bin/bash", "-c"]
    command     = "kind delete cluster --name '${self.input.name}' --kubeconfig '${self.input.kubeconfig}' && rm -f '${self.input.kubeconfig}'"
  }
}
