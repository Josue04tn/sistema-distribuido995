variable "libvirt_uri" {
  type        = string
  default     = "qemu:///system"
  description = "libvirt connection URI used by the network and K3s node modules."
}

variable "network_cidr" {
  type        = string
  default     = "10.20.0.0/24"
  description = "Prod cluster network CIDR."
}

variable "cluster_domain" {
  type        = string
  default     = "cluster.local"
  description = "DNS domain used by the libvirt network and node FQDNs."
}

variable "node_count" {
  type        = number
  default     = 3
  description = "Number of K3s servers (etcd HA quorum)."
}

variable "ssh_public_key" {
  type        = string
  default     = null
  description = "SSH public key for the ubuntu user; null generates an ED25519 pair."
}

variable "k3s_version" {
  type        = string
  default     = "v1.31.2+k3s1"
  description = "K3s release or channel to install."
}

variable "k3s_token" {
  type        = string
  default     = null
  sensitive   = true
  description = "Sensitive join token; null generates a random token."
}

variable "memory_gb" {
  type        = number
  default     = 8
  description = "Memory per prod node in GiB."
}

variable "vcpus" {
  type        = number
  default     = 4
  description = "vCPUs per prod node."
}

variable "disk_gb" {
  type        = number
  default     = 80
  description = "Disk per prod node in GiB."
}

variable "base_image_url" {
  type        = string
  default     = "https://cloud-images.ubuntu.com/releases/noble/release/ubuntu-24.04-server-cloudimg-amd64.img"
  description = "Ubuntu 24.04 cloud image URL."
}

variable "pool_name" {
  type        = string
  default     = "k3s-images"
  description = "libvirt storage pool managed by modules/network."
}

variable "pool_path" {
  type        = string
  default     = "/var/lib/libvirt/images/k3s-images"
  description = "Host directory backing the libvirt storage pool."
}

variable "download_dir" {
  type        = string
  default     = "/var/cache/libvirt/k3s-images"
  description = "Host cache directory for the downloaded image."
}

variable "kubeconfig_path" {
  type        = string
  default     = "kubeconfig-prod"
  description = "Local kubeconfig path fetched from the first node."
}

variable "longhorn_namespace" {
  type        = string
  default     = "longhorn-system"
  description = "Namespace for Longhorn."
}

variable "longhorn_chart_version" {
  type        = string
  default     = "1.7.2"
  description = "Pinned Longhorn Helm chart version."
}

variable "longhorn_replicas" {
  type        = number
  default     = 3
  description = "Default volume replicas for prod (need three capable hosts and spare disk)."
}

variable "longhorn_ui_enabled" {
  type        = bool
  default     = true
  description = "Enable the Longhorn UI in prod."
}

variable "longhorn_reclaim_policy" {
  type        = string
  default     = "Retain"
  description = "Keep volumes on StorageClass deletion in prod."
}

variable "git_repository_url" {
  type        = string
  default     = "https://github.com/Josue04tn/sistema-distribuido995.git"
  description = "Repository that Flux writes to and reconciles."
}

variable "git_branch" {
  type        = string
  default     = "release"
  description = "Prod tracks the promotion branch release."
}

variable "flux_components" {
  type        = set(string)
  default     = ["source-controller", "kustomize-controller", "helm-controller", "notification-controller"]
  description = "Flux components installed by bootstrap."
}

variable "kubeconfig_context" {
  type        = string
  default     = null
  description = "Optional kubeconfig context for the Flux provider."
}
