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

  # containerd reads per-registry hosts.toml files from this directory
  # (same patch as the kind "local registry" guide).
  mirror_patch = {
    containerdConfigPatches = [
      "[plugins.\"io.containerd.grpc.v1.cri\".registry]\n  config_path = \"/etc/containerd/certs.d\""
    ]
  }

  full_config = merge(local.kind_config, length(var.registry_mirrors) > 0 ? local.mirror_patch : {})

  # One "registry=mirror" pair per line, consumed by the provisioner below.
  mirror_lines = join("\n", [for r, m in var.registry_mirrors : "${r}=${m}"])

  config_path = "${path.root}/.generated/${var.cluster_name}-kind-config.yaml"
}

resource "local_file" "kind_config" {
  filename        = local.config_path
  content         = yamlencode(local.full_config)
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

      # Point every node at the pull-through caches (no-op when none are set).
      while IFS='=' read -r registry mirror; do
        [ -n "$registry" ] || continue
        for node in $(kind get nodes --name "${var.cluster_name}"); do
          docker exec "$node" mkdir -p "/etc/containerd/certs.d/$registry"
          printf '[host."%s"]\n  capabilities = ["pull", "resolve"]\n' "$mirror" \
            | docker exec -i "$node" cp /dev/stdin "/etc/containerd/certs.d/$registry/hosts.toml"
        done
      done <<'MIRRORS'
      ${local.mirror_lines}
      MIRRORS
    EOT
  }

  provisioner "local-exec" {
    when        = destroy
    interpreter = ["/bin/bash", "-c"]
    command     = "kind delete cluster --name '${self.input.name}' --kubeconfig '${self.input.kubeconfig}' && rm -f '${self.input.kubeconfig}'"
  }
}
