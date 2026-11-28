variable "node_count" {
  type        = number
  default     = 3
  description = "Number of K3s server nodes. Three gives embedded etcd HA (odd counts recommended)."
  validation {
    condition     = var.node_count >= 1
    error_message = "node_count must be at least 1."
  }
}

variable "name_prefix" {
  type        = string
  default     = "k3s"
  description = "Prefix for VM names, volumes and cloud-init ISOs."
}

variable "network_name" {
  type        = string
  description = "libvirt network created by modules/network."
}

variable "cidr" {
  type        = string
  default     = "10.10.0.0/24"
  description = "Cluster CIDR used to derive static node IPs."
  validation {
    condition     = can(cidrhost(var.cidr, 10))
    error_message = "cidr must be a valid IPv4 CIDR large enough for at least 10 hosts."
  }
}

variable "ip_offset" {
  type        = number
  default     = 10
  description = "First host offset in cidr used for node IPs (.10, .11, .12 by default)."
}

variable "ssh_public_key" {
  type        = string
  default     = null
  description = "SSH public key installed on every node. When null, an ED25519 key pair is generated locally."
}

variable "k3s_version" {
  type        = string
  default     = "v1.31.2+k3s1"
  description = "INSTALL_K3S_VERSION value (a release or a channel such as stable)."
}

variable "k3s_token" {
  type        = string
  default     = null
  sensitive   = true
  description = "Cluster join token. When null, a random alphanumeric token is generated."
}

variable "memory_gb" {
  type        = number
  default     = 4
  description = "Memory per node in GiB."
  validation {
    condition     = var.memory_gb >= 2
    error_message = "memory_gb must be at least 2 for K3s."
  }
}

variable "vcpus" {
  type        = number
  default     = 2
  description = "vCPUs per node."
}

variable "disk_gb" {
  type        = number
  default     = 40
  description = "Root disk size per node in GiB."
}

variable "base_image_url" {
  type        = string
  default     = "https://cloud-images.ubuntu.com/releases/noble/release/ubuntu-24.04-server-cloudimg-amd64.img"
  description = "Ubuntu 24.04 cloud image URL downloaded with curl into download_dir."
}

variable "base_image_name" {
  type        = string
  default     = "ubuntu-24.04-server-cloudimg-amd64"
  description = "Name of the base image volume in the libvirt pool."
}

variable "download_dir" {
  type        = string
  default     = "/var/cache/libvirt/k3s-images"
  description = "Host directory where the downloaded base image is cached before upload to libvirt."
}

variable "pool_name" {
  type        = string
  default     = "default"
  description = "libvirt storage pool for base images, node disks and cloud-init ISOs."
}

variable "ssh_user" {
  type        = string
  default     = "ubuntu"
  description = "SSH user used in the kubeconfig fetch command."
}

variable "cluster_domain" {
  type        = string
  default     = "cluster.local"
  description = "DNS domain for node FQDNs."
}

variable "kubeconfig_path" {
  type        = string
  default     = "kubeconfig-dev"
  description = "Local path for the kubeconfig fetched manually after apply."
}

variable "dns_servers" {
  type        = list(string)
  default     = ["1.1.1.1", "8.8.8.8"]
  description = "Nameservers written to the netplan network config."
}
