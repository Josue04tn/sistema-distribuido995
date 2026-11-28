terraform {
  required_version = ">= 1.8.0"

  backend "s3" {}

  required_providers {
    flux = {
      source  = "fluxcd/flux"
      version = "1.9.6"
    }
  }
}

variable "kubeconfig_path" {
  type = string
}

variable "git_password" {
  type      = string
  sensitive = true
}

provider "flux" {
  kubernetes = {
    config_path = var.kubeconfig_path
  }

  git = {
    url    = "https://github.com/Josue04tn/sistema-distribuido995.git"
    branch = "platform-migration"

    http = {
      username = "Josue04tn"
      password = var.git_password
    }
  }
}

module "flux_bootstrap" {
  source         = "../../modules/flux-bootstrap"
  repository_url = "https://github.com/Josue04tn/sistema-distribuido995.git"
  branch         = "platform-migration"
  path           = "clusters/dev"
  flux_version   = "v2.6.0"
}
