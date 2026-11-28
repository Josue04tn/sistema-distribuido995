output "status" {
  value       = flux_bootstrap_git.this.id != null && flux_bootstrap_git.this.id != "" ? "bootstrapped" : "pending"
  description = "Bootstrap status derived from the flux_bootstrap_git resource id."
}

output "bootstrap_id" {
  value       = flux_bootstrap_git.this.id
  description = "Flux bootstrap resource id (the namespace)."
}

output "repository_url" {
  value       = var.repository_url
  description = "Repository Flux reconciles from."
}

output "branch" {
  value       = var.branch
  description = "Tracked branch (main for dev, release for prod)."
}

output "path" {
  value       = var.path
  description = "Path in the repository containing the Flux entrypoints."
}

output "repository_files" {
  value       = flux_bootstrap_git.this.repository_files
  sensitive   = true
  description = "Files created and managed by the provider in the Git repository."
}
