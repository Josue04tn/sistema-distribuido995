# Flux bootstrap module

Runs `flux_bootstrap_git` in the cluster selected by the **root** Flux provider.
The `fluxcd/flux` provider version is pinned in `versions.tf` (`~> 1.9.0`).

The provider is configured in `envs/dev/main.tf` / `envs/prod/main.tf` because
the Git URL and branch are provider-level arguments. Keeping provider config in
the root makes this a non-legacy module, so callers may use `depends_on`.

```hcl
module "flux_bootstrap" {
  source          = "../../modules/flux-bootstrap"
  repository_url  = var.git_repository_url
  branch          = var.git_branch
  path            = "clusters/dev"
  interval        = "1m"
  components      = var.flux_components
  depends_on      = [module.storage]
}
```

Defaults: path `clusters/dev`, interval `1m`, components `source-controller`,
`kustomize-controller`, `helm-controller` and `notification-controller`.
Production uses `path = "clusters/prod"` and the root provider's `release`
branch.

## Credentials and Git side effects

`flux_bootstrap_git` **writes manifests into the Git repository and pushes
them**. It creates `clusters/<env>/flux-system/gotk-components.yaml`,
`gotk-sync.yaml` and `kustomization.yaml`, then configures Flux to reconcile
that path. Credentials must be configured **outside** this repository:

- SSH: load the deploy key into `ssh-agent` (or set `GIT_SSH_COMMAND`), or
- HTTPS: let a git credential helper supply them.

No token variable is passed to the Flux provider: its `git.http` schema cannot
handle unknown/sensitive values during `terraform validate`. Credentials are
used only for the local Git push performed by the provider; they are not stored
in the manifests. No long-lived credentials belong in the repo.

The generated `GitRepository` tracks `branch` with `interval`; change
workloads by committing to that branch/path, not with `kubectl apply`.
`delete_git_manifests = false` prevents an accidental `terraform destroy` from
removing the committed manifests; Flux uninstall still removes the controllers
from the cluster.
