variable "namespace" {
  type        = string
  default     = "longhorn-system"
  description = "Namespace where Longhorn is installed."
}

variable "chart_version" {
  type        = string
  default     = "1.7.2"
  description = "Longhorn Helm chart version (pin for reproducible installs)."
}

variable "default_replicas" {
  type        = number
  default     = 3
  description = "Default number of Longhorn replicas per volume. Use 1 or 2 on 8 GB RAM hosts."
  validation {
    condition     = var.default_replicas >= 1 && var.default_replicas <= 3
    error_message = "default_replicas must be between 1 and 3."
  }
}

variable "storage_class_name" {
  type        = string
  default     = "longhorn"
  description = "Name of the StorageClass backed by Longhorn."
}

variable "create_default_storage_class" {
  type        = bool
  default     = true
  description = "Mark the Longhorn StorageClass as the cluster default."
}

variable "reclaim_policy" {
  type        = string
  default     = "Delete"
  description = "Kubernetes reclaim policy for the Longhorn StorageClass."
  validation {
    condition     = contains(["Delete", "Retain"], var.reclaim_policy)
    error_message = "reclaim_policy must be Delete or Retain."
  }
}

variable "ui_enabled" {
  type        = bool
  default     = true
  description = "Enable the Longhorn UI (disable on memory-constrained hosts)."
}

variable "wait" {
  type        = bool
  default     = true
  description = "Wait for Helm resources to become ready."
}

variable "timeout" {
  type        = number
  default     = 600
  description = "Helm timeout in seconds."
}
