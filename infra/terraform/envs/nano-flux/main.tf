provider "flux" {
  kubernetes = {
    config_path = var.kubeconfig_path
  }

  git = {
    url    = "https://github.com/Josue04tn/sistema-distribuido995.git"
    branch = var.git_branch

    http = {
      username = var.git_username
      password = var.git_password
    }
  }
}

module "flux_bootstrap" {
  source         = "../../modules/flux-bootstrap"
  repository_url = "https://github.com/Josue04tn/sistema-distribuido995.git"
  branch         = var.git_branch
  path           = "clusters/nano"
  flux_version   = "v2.6.0"
}
