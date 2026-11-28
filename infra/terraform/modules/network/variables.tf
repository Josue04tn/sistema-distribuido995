variable "name" {
  type        = string
  default     = null
  description = "Explicit libvirt network name. When null, '<prefix>-net' is used."
}

variable "prefix" {
  type        = string
  default     = "sistemas"
  description = "Name prefix used when 'name' is not set."
}

variable "cidr" {
  type        = string
  default     = "10.10.0.0/24"
  description = "IPv4 CIDR of the cluster network."
  validation {
    condition     = can(cidrhost(var.cidr, 1))
    error_message = "cidr must be a valid IPv4 CIDR (for example 10.10.0.0/24)."
  }
}

variable "domain" {
  type        = string
  default     = "cluster.local"
  description = "DNS domain served by the libvirt network."
}

variable "mode" {
  type        = string
  default     = "nat"
  description = "libvirt network mode: none, nat, route, open or bridge."
  validation {
    condition     = contains(["none", "nat", "route", "open", "bridge"], var.mode)
    error_message = "mode must be one of none, nat, route, open or bridge."
  }
}

variable "dhcp_enabled" {
  type        = bool
  default     = false
  description = "libvirt DHCP server. Keep false and assign static addresses via cloud-init."
}

variable "autostart" {
  type        = bool
  default     = true
  description = "Start the network when libvirtd starts."
}

variable "pool_name" {
  type        = string
  default     = "k3s-images"
  description = "libvirt storage pool for base images, node disks and cloud-init ISOs."
}

variable "pool_path" {
  type        = string
  default     = "/var/lib/libvirt/images/k3s-images"
  description = "Host directory backing the libvirt storage pool."
}
