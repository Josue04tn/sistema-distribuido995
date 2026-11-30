output "cluster_name" {
  description = "k3d cluster name."
  value       = module.k3d.cluster_name
}

output "kubeconfig_path" {
  description = "Path to the generated kubeconfig."
  value       = module.k3d.kubeconfig_path
}
