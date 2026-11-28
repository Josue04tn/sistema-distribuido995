# The fluxcd/flux provider is configured in the root environment because its
# cluster and Git settings are provider-level arguments. Keeping it there makes
# this a non-legacy module, so callers may use depends_on safely.

resource "flux_bootstrap_git" "this" {
  path                 = var.path
  interval             = var.interval
  components           = var.components
  namespace            = var.namespace
  version              = var.flux_version
  delete_git_manifests = var.delete_git_manifests
}
