output "node_names" {
  value       = [for domain in libvirt_domain.server : domain.name]
  description = "Names of the libvirt domains."
}

output "node_ips" {
  value       = local.node_ips
  description = "Static IPs of the three K3s servers (.10, .11, .12 in dev by default)."
}

output "first_node_ip" {
  value       = local.first_node_ip
  description = "IP of the --cluster-init node; the join endpoint for other servers."
}

output "cluster_endpoint" {
  value       = local.cluster_endpoint
  description = "Kubernetes API URL to use in kubeconfig."
}

output "kubeconfig_local_path" {
  value       = var.kubeconfig_path
  description = "Local file where the manually fetched kubeconfig should be written."
}

output "kubeconfig_remote_path" {
  value       = "/etc/rancher/k3s/k3s.yaml"
  description = "Path of the admin kubeconfig on the first K3s server."
}

output "kubeconfig_fetch_command" {
  value       = <<-EOT
    ssh -o StrictHostKeyChecking=accept-new ${var.ssh_user}@${local.first_node_ip} 'sudo cat /etc/rancher/k3s/k3s.yaml' > ${var.kubeconfig_path} \
      && sed -i 's#https://127.0.0.1:6443#https://${local.first_node_ip}:6443#g' ${var.kubeconfig_path} \
      && chmod 600 ${var.kubeconfig_path}
  EOT
  description = "Run this command manually after apply; Terraform does not read or store kubeconfig contents."
}

output "generated_ssh_private_key" {
  value       = var.ssh_public_key == null ? tls_private_key.ssh[0].private_key_openssh : null
  sensitive   = true
  description = "Private key matching the generated public key, when ssh_public_key was not supplied."
}

output "k3s_token" {
  value       = local.k3s_token_value
  sensitive   = true
  description = "Cluster token (generated if not supplied); needed to add more servers."
}
