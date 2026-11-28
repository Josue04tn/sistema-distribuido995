# Network module

Creates one libvirt network **and the storage pool** used by the K3s nodes.
DHCP is off by default: each node gets a static address from
`modules/k3s-nodes` cloud-init (`network-config.yaml.tftpl`, netplan v2), so
node IPs are deterministic. `gateway_ip` is the first address of the CIDR;
`network_name` and `pool_name` are passed to the node module. Keep `dev`
(`10.10.0.0/24`) and `prod` (`10.20.0.0/24`) on separate networks.

The pool is named `k3s-images` and backed by
`/var/lib/libvirt/images/k3s-images`. Creating it here avoids depending on the
libvirt `default` pool, which is often defined but inactive in WSL.

```hcl
module "network" {
  source       = "../../modules/network"
  prefix       = "dev"
  cidr         = "10.10.0.0/24"
  dhcp_enabled = false
}
```

The provider is pinned in `versions.tf` (`dmacvicar/libvirt ~> 0.8.3`, whose
classic `libvirt_network` schema is used here).
`terraform init` generates the lock file for your platform.

## Cloud/VPC alternative

For a cloud deployment, replace this module with the provider's VPC/network
module and pass the resulting network/subnet to the node module (or its cloud
equivalent). A commented sketch, deliberately not provisioned by this module:

<!--
# Cloud alternative (commented, not applied):
resource "aws_vpc" "cluster" {
  cidr_block           = var.cidr
  enable_dns_hostnames = true
  enable_dns_support   = true
}

resource "aws_subnet" "cluster" {
  vpc_id            = aws_vpc.cluster.id
  cidr_block        = var.cidr
  availability_zone = var.availability_zone
}

resource "aws_internet_gateway" "cluster" {
  vpc_id = aws_vpc.cluster.id
}

# Then create 3 VMs in aws_subnet.cluster and install K3s with the same
# cloud-init script from modules/k3s-nodes/cloud-init.yaml.tftpl.
-->
