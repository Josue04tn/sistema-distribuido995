output "cluster_name" {
  value = module.k3d.cluster_name
}

output "kubeconfig_path" {
  value = module.k3d.kubeconfig_path
}

output "ingress_url" {
  value = module.k3d.ingress_url
}
