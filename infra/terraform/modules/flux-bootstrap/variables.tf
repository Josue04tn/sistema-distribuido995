variable "repository_url" {
  type        = string
  default     = "https://github.com/Josue04tn/sistema-distribuido995.git"
  description = "Repository reported by the module outputs. Provider auth is configured in the root module."
}

variable "branch" {
  type        = string
  default     = "main"
  description = "Branch reported by the module outputs. Provider auth is configured in the root module."
}

variable "path" {
  type        = string
  default     = "clusters/dev"
  description = "Path inside the repository holding this environment's Flux entrypoints."
}

variable "interval" {
  type        = string
  default     = "1m"
  description = "Reconciliation interval of the bootstrapped GitRepository/Kustomization."
}

variable "components" {
  type        = set(string)
  default     = ["source-controller", "kustomize-controller", "helm-controller", "notification-controller"]
  description = "Flux toolkit components to install."
}

variable "namespace" {
  type        = string
  default     = "flux-system"
  description = "Namespace for the Flux controllers and sync secret."
}

variable "flux_version" {
  type        = string
  default     = null
  description = "Flux version to install; null uses the provider default."
}

variable "delete_git_manifests" {
  type        = bool
  default     = false
  description = "Whether destroying the resource removes the generated manifests from Git. Keep false by default."
}
