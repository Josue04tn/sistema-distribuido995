variable "cluster_name" {
  type        = string
  default     = "store-lite"
  description = "Name of the local k3d cluster."
}

variable "servers" {
  type        = number
  default     = 1
  description = "Number of k3d server containers. One is enough for the 6 GB lite profile."
  validation {
    condition     = var.servers >= 1
    error_message = "servers must be at least 1."
  }
}

variable "agents" {
  type        = number
  default     = 0
  description = "Number of k3d agent containers. Keep 0 on a 6 GB host."
  validation {
    condition     = var.agents >= 0
    error_message = "agents cannot be negative."
  }
}

variable "k3s_image" {
  type        = string
  default     = "rancher/k3s:v1.31.2-k3s1"
  description = "K3s container image used by k3d nodes."
}

variable "http_port" {
  type        = number
  default     = 8080
  description = "Host port mapped to the Traefik ingress through the k3d load balancer."
}

variable "api_port" {
  type        = number
  default     = 6550
  description = "Host port mapped to the Kubernetes API. 0 disables the mapping."
}

variable "kubeconfig_path" {
  type        = string
  default     = "kubeconfig-lite"
  description = "Local file where k3d writes the cluster kubeconfig."
}

variable "enable_registry" {
  type        = bool
  default     = false
  description = "Create an attached local registry. Disabled to save memory."
}

variable "registry_port" {
  type        = number
  default     = 5111
  description = "Host port of the optional attached registry."
}
