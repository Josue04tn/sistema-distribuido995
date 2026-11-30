output "cluster_name" {
  value       = var.cluster_name
  description = "Name of the managed k3d cluster."
}

output "kubeconfig_path" {
  value       = var.kubeconfig_path
  description = "Path to the generated kubeconfig file."
}

output "ingress_url" {
  value       = "http://localhost:${var.http_port}"
  description = "Local URL routed to the K3s Traefik ingress."
}
