variable "cluster_name" {
  type        = string
  default     = "store-nano"
  description = "k3d cluster name for the 4 GB nano profile."
}

variable "servers" {
  type        = number
  default     = 1
  description = "K3s servers. Must stay 1 for the 4 GB nano profile."
}

variable "agents" {
  type        = number
  default     = 0
  description = "K3s agents. Must stay 0 for the 4 GB nano profile."
}

variable "k3s_image" {
  type        = string
  default     = "rancher/k3s:v1.31.2-k3s1"
  description = "K3s image used by k3d."
}

variable "http_port" {
  type        = number
  default     = 8080
  description = "Host port for the Traefik ingress."
}

variable "api_port" {
  type        = number
  default     = 0
  description = "Host port for the Kubernetes API. 0 disables it to save resources."
}

variable "kubeconfig_path" {
  type        = string
  default     = "kubeconfig-nano"
  description = "Generated kubeconfig path; ignored by Git."
}

variable "enable_registry" {
  type        = bool
  default     = false
  description = "Local registry. Disabled to save memory."
}

variable "registry_port" {
  type        = number
  default     = 5111
  description = "Attached registry host port."
}
