terraform {
  required_version = ">= 1.8.0"

  required_providers {
    flux = {
      source  = "fluxcd/flux"
      version = "~> 1.9.0"
    }
  }
}
