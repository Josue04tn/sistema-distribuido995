locals {
  network_name = coalesce(var.name, "${var.prefix}-net")
  gateway_ip   = cidrhost(var.cidr, 1)
}

# Terraform owns the pool so stage 1 does not depend on a pre-existing
# libvirt 'default' pool (which is often defined but inactive in WSL).
resource "libvirt_pool" "images" {
  name = var.pool_name
  type = "dir"
  target {
    path = var.pool_path
  }
}

resource "libvirt_network" "cluster" {
  name      = local.network_name
  mode      = var.mode
  domain    = var.domain
  addresses = [var.cidr]
  autostart = var.autostart

  # DHCP is disabled by default: k3s-nodes writes static addresses with
  # cloud-init network-config (netplan v2) instead.
  dhcp {
    enabled = var.dhcp_enabled
  }

  dns {
    local_only = true
  }
}
