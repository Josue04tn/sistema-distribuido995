# Local k3d cluster for the 6 GB lite profile. Terraform owns the desired
# cluster shape; day-2 workloads are reconciled by Flux from Git.

resource "null_resource" "k3d" {
  triggers = {
    cluster_name    = var.cluster_name
    servers         = tostring(var.servers)
    agents          = tostring(var.agents)
    k3s_image       = var.k3s_image
    http_port       = tostring(var.http_port)
    api_port        = tostring(var.api_port)
    enable_registry = tostring(var.enable_registry)
    registry_port   = tostring(var.registry_port)
    kubeconfig_path = var.kubeconfig_path
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]
    command     = <<-EOT
      set -euo pipefail
      command -v k3d >/dev/null 2>&1 || {
        echo "k3d is required: https://k3d.io/#installation" >&2
        exit 1
      }
      if k3d cluster list --no-headers | awk '{print $1}' | grep -qx '${var.cluster_name}'; then
        echo "k3d cluster ${var.cluster_name} already exists; skipping create"
      else
        ports=("--port ${var.http_port}:80@loadbalancer")
        if [ '${tostring(var.api_port)}' != '0' ]; then
          ports+=("--port ${var.api_port}:6443@loadbalancer")
        fi
        if [ '${tostring(var.enable_registry)}' = 'true' ]; then
          ports+=("--registry-create ${var.cluster_name}-registry:${var.registry_port}")
        fi
        k3d cluster create '${var.cluster_name}' \
          --servers '${var.servers}' \
          --agents '${var.agents}' \
          --image '${var.k3s_image}' \
          "$${ports[@]}"
      fi
      mkdir -p "$(dirname '${var.kubeconfig_path}')"
      k3d kubeconfig get '${var.cluster_name}' > '${var.kubeconfig_path}'
      chmod 600 '${var.kubeconfig_path}'
    EOT
  }

  provisioner "local-exec" {
    when        = destroy
    interpreter = ["/bin/bash", "-c"]
    command     = <<-EOT
      set -euo pipefail
      command -v k3d >/dev/null 2>&1 || exit 0
      k3d cluster delete '${self.triggers.cluster_name}' || true
    EOT
  }
}
