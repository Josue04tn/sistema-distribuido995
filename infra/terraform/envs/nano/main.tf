module "k3d" {
  source          = "../../modules/k3d-cluster"
  cluster_name    = var.cluster_name
  servers         = var.servers
  agents          = var.agents
  k3s_image       = var.k3s_image
  http_port       = var.http_port
  api_port        = var.api_port
  kubeconfig_path = var.kubeconfig_path
  enable_registry = var.enable_registry
  registry_port   = var.registry_port
}
