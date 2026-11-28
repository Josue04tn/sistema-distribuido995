output "environment" {
  value       = "prod"
  description = "Environment name."
}

output "network_name" {
  value       = module.network.network_name
  description = "libvirt network name."
}

output "network_id" {
  value       = module.network.network_id
  description = "libvirt network UUID."
}

output "node_ips" {
  value       = module.k3s_nodes.node_ips
  description = "Static IPs of the three prod K3s servers."
}

output "cluster_endpoint" {
  value       = module.k3s_nodes.cluster_endpoint
  description = "Kubernetes API URL."
}

output "kubeconfig_local_path" {
  value       = module.k3s_nodes.kubeconfig_local_path
  description = "Local kubeconfig file consumed by the platform providers."
}

output "kubeconfig_fetch_command" {
  value       = module.k3s_nodes.kubeconfig_fetch_command
  description = "Run manually between stage 1 and stage 2."
}

output "storage_class_name" {
  value       = module.storage.storage_class_name
  description = "Default Longhorn StorageClass."
}

output "longhorn_release_status" {
  value       = module.storage.release_status
  description = "Longhorn Helm release status."
}

output "flux_status" {
  value       = module.flux_bootstrap.status
  description = "Flux bootstrap status."
}

output "flux_path" {
  value       = module.flux_bootstrap.path
  description = "Git path reconciled by Flux (clusters/prod)."
}

output "git_branch" {
  value       = var.git_branch
  description = "Tracked Git branch (release)."
}

output "generated_ssh_private_key" {
  value       = module.k3s_nodes.generated_ssh_private_key
  sensitive   = true
  description = "Private key generated when ssh_public_key is null. Save it securely."
}

output "k3s_token" {
  value       = module.k3s_nodes.k3s_token
  sensitive   = true
  description = "Generated K3s join token when k3s_token is null."
}
