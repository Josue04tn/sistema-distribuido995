# Three K3s servers with embedded etcd. Node 0 starts the cluster with
# --cluster-init; the others join via https://<first-node-ip>:6443 and the
# shared token. MetalLB owns LoadBalancer IPs (--disable servicelb), while the
# bundled Traefik ingress is deliberately left enabled.

locals {
  gateway_ip       = cidrhost(var.cidr, 1)
  cidr_prefix      = tonumber(split("/", var.cidr)[1])
  node_ips         = [for i in range(var.node_count) : cidrhost(var.cidr, var.ip_offset + i)]
  first_node_ip    = local.node_ips[0]
  cluster_endpoint = "https://${local.first_node_ip}:6443"
  mac_addresses = [
    for i in range(var.node_count) :
    format("52:54:00:%02x:%02x:%02x", 0, floor(i / 256), i % 256)
  ]
  image_file           = "${var.download_dir}/${basename(var.base_image_url)}"
  ssh_public_key_value = var.ssh_public_key != null ? var.ssh_public_key : tls_private_key.ssh[0].public_key_openssh
  k3s_token_value      = var.k3s_token != null ? var.k3s_token : random_password.k3s_token[0].result

  server_args = [
    for i in range(var.node_count) : join(" ", [
      "--node-name=${var.name_prefix}-server-${i}",
      "--node-ip=${local.node_ips[i]}",
      i == 0 ? "--cluster-init" : "--server=${local.cluster_endpoint}",
      "--tls-san=${local.first_node_ip}",
    ])
  ]
}

# A token is only generated when none was supplied. Sensitive values remain in
# state: protect the remote state bucket and its encryption key.
resource "random_password" "k3s_token" {
  count   = var.k3s_token == null ? 1 : 0
  length  = 48
  special = false
}

# Convenience SSH key pair when no public key is provided. The private key is
# a sensitive output and must be stored outside this repository.
resource "tls_private_key" "ssh" {
  count     = var.ssh_public_key == null ? 1 : 0
  algorithm = "ED25519"
}

# Download the Ubuntu 24.04 cloud image on the libvirt host. No Terraform
# provisioner connects to the VMs; the image is uploaded into the pool by
# libvirt_volume.base_image below.
resource "null_resource" "base_image" {
  triggers = {
    url = var.base_image_url
  }

  provisioner "local-exec" {
    command     = <<-EOT
      set -eu
      mkdir -p "${var.download_dir}"
      if [ ! -s "${local.image_file}" ]; then
        curl -fsSL --retry 5 --retry-delay 2 -o "${local.image_file}.part" "${var.base_image_url}"
        mv "${local.image_file}.part" "${local.image_file}"
      fi
    EOT
    interpreter = ["/bin/bash", "-c"]
  }
}

resource "libvirt_volume" "base_image" {
  name       = "${var.base_image_name}-base.qcow2"
  pool       = var.pool_name
  source     = local.image_file
  format     = "qcow2"
  depends_on = [null_resource.base_image]
}

resource "libvirt_volume" "server" {
  count          = var.node_count
  name           = "${var.name_prefix}-server-${count.index}.qcow2"
  pool           = var.pool_name
  base_volume_id = libvirt_volume.base_image.id
  size           = var.disk_gb * 1024 * 1024 * 1024
  format         = "qcow2"
}

data "cloudinit_config" "node" {
  count         = var.node_count
  gzip          = false
  base64_encode = false

  part {
    filename     = "cloud-init.yaml"
    content_type = "text/cloud-config"
    content = templatefile("${path.module}/cloud-init.yaml.tftpl", {
      node_name            = "${var.name_prefix}-server-${count.index}"
      cluster_domain       = var.cluster_domain
      ssh_public_keys_json = jsonencode([local.ssh_public_key_value])
      k3s_token_json       = jsonencode(local.k3s_token_value)
      k3s_version_json     = jsonencode(var.k3s_version)
      k3s_server_args      = local.server_args[count.index]
      first_node_ip        = local.first_node_ip
    })
  }
}

resource "libvirt_cloudinit_disk" "node" {
  count     = var.node_count
  name      = "${var.name_prefix}-server-${count.index}-cloudinit.iso"
  pool      = var.pool_name
  user_data = data.cloudinit_config.node[count.index].rendered
  network_config = templatefile("${path.module}/network-config.yaml.tftpl", {
    mac_address      = local.mac_addresses[count.index]
    node_ip          = local.node_ips[count.index]
    cidr_prefix      = local.cidr_prefix
    gateway_ip       = local.gateway_ip
    dns_servers_json = jsonencode(var.dns_servers)
  })
  meta_data = <<-EOT
    instance-id: ${var.name_prefix}-server-${count.index}
    local-hostname: ${var.name_prefix}-server-${count.index}
  EOT
}

resource "libvirt_domain" "server" {
  count     = var.node_count
  name      = "${var.name_prefix}-server-${count.index}"
  memory    = var.memory_gb * 1024
  vcpu      = var.vcpus
  running   = true
  autostart = true
  cloudinit = libvirt_cloudinit_disk.node[count.index].id

  disk {
    volume_id = libvirt_volume.server[count.index].id
  }

  network_interface {
    network_name = var.network_name
    mac          = local.mac_addresses[count.index]
    addresses    = [local.node_ips[count.index]]
  }

  console {
    type        = "pty"
    target_type = "serial"
    target_port = "0"
  }

  graphics {
    type        = "spice"
    listen_type = "none"
  }
}
