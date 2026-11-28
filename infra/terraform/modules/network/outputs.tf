output "network_name" {
  value       = libvirt_network.cluster.name
  description = "Name to pass to the k3s-nodes module as network_name."
}

output "network_id" {
  value       = libvirt_network.cluster.id
  description = "libvirt network identifier (libvirt UUID)."
}

output "pool_name" {
  value       = libvirt_pool.images.name
  description = "Name to pass to the k3s-nodes module as pool_name."
}

output "cidr" {
  value       = var.cidr
  description = "Cluster network CIDR."
}

output "gateway_ip" {
  value       = local.gateway_ip
  description = "First address in the CIDR, used as gateway by cloud-init."
}
