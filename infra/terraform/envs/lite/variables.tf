variable "cluster_name" {
  type        = string
  default     = "store-lite"
  description = "k3d cluster name."
}

variable "servers" {
  type        = number
  default     = 1
  description = "K3s servers. Keep 1 for the 6 GB lite profile."
}

variable "agents" {
  type        = number
  default     = 0
  description = "K3s agents. Keep 0 for the 6 GB lite profile."
}

variable "k3s_image" {
  type        = string
  default     = "rancher/k3s:v1.31.2-k3s1"
  description = "K3s image used by k3d."
}

variable "http_port" {
  type        = number
  default     = 8080
  description = "Host port for the ingress."
}

variable "api_port" {
  type        = number
  default     = 6550
  description = "Host port for the Kubernetes API. Set 0 to disable."
}

variable "kubeconfig_path" {
  type        = string
  default     = "kubeconfig-lite"
  description = "Generated kubeconfig path; ignored by Git."
}

variable "enable_registry" {
  type        = bool
  default     = false
  description = "Attach a local registry. Disabled to save memory."
}

variable "registry_port" {
  type        = number
  default     = 5111
  description = "Attached registry host port."
}
