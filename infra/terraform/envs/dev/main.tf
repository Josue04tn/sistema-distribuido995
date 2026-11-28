locals {
  environment = "dev"
}

# The libvirt provider requires an explicit URI. qemu:///system is the usual
# choice; use qemu:///session if your user has a per-user libvirt daemon.
provider "libvirt" {
  uri = var.libvirt_uri
}

module "network" {
  source       = "../../modules/network"
  prefix       = local.environment
  cidr         = var.network_cidr
  domain       = var.cluster_domain
  mode         = "nat"
  dhcp_enabled = false
  pool_name    = var.pool_name
  pool_path    = var.pool_path
}

module "k3s_nodes" {
  source          = "../../modules/k3s-nodes"
  name_prefix     = "${local.environment}-k3s"
  network_name    = module.network.network_name
  cidr            = var.network_cidr
  cluster_domain  = var.cluster_domain
  node_count      = var.node_count
  ssh_public_key  = var.ssh_public_key
  k3s_version     = var.k3s_version
  k3s_token       = var.k3s_token
  memory_gb       = var.memory_gb
  vcpus           = var.vcpus
  disk_gb         = var.disk_gb
  base_image_url  = var.base_image_url
  pool_name       = module.network.pool_name
  download_dir    = var.download_dir
  kubeconfig_path = var.kubeconfig_path
}

# Providers for the platform modules use the kubeconfig fetched from the first
# node. These modules are applied in stage 2 (see README.md).
provider "kubernetes" {
  config_path = var.kubeconfig_path
}

provider "helm" {
  kubernetes {
    config_path = var.kubeconfig_path
  }
}

# The Flux provider requires cluster and Git settings at provider level. Keep
# them in the root so modules remain non-legacy and can use depends_on.
provider "flux" {
  kubernetes = {
    config_path    = var.kubeconfig_path
    config_context = var.kubeconfig_context
  }

  git = {
    url    = var.git_repository_url
    branch = var.git_branch

    http = {
      username = var.git_username
      password = var.git_password
    }
  }
}

module "storage" {
  source           = "../../modules/storage"
  namespace        = var.longhorn_namespace
  chart_version    = var.longhorn_chart_version
  default_replicas = var.longhorn_replicas
  ui_enabled       = var.longhorn_ui_enabled
  reclaim_policy   = var.longhorn_reclaim_policy
  depends_on       = [module.k3s_nodes]
}

module "flux_bootstrap" {
  source         = "../../modules/flux-bootstrap"
  repository_url = var.git_repository_url
  branch         = var.git_branch
  path           = "clusters/${local.environment}"
  interval       = "1m"
  components     = var.flux_components
  depends_on     = [module.storage]
}
