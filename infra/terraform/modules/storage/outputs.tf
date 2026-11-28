output "namespace" {
  value       = kubernetes_namespace.longhorn.metadata[0].name
  description = "Namespace where Longhorn is installed."
}

output "release_name" {
  value       = helm_release.longhorn.name
  description = "Helm release name."
}

output "release_status" {
  value       = helm_release.longhorn.status
  description = "Status reported by the Helm release."
}

output "storage_class_name" {
  value       = kubernetes_storage_class.longhorn.metadata[0].name
  description = "StorageClass used by workloads (default when create_default_storage_class is true)."
}

output "default_replicas" {
  value       = var.default_replicas
  description = "Replica count baked into the StorageClass and Helm values."
}
