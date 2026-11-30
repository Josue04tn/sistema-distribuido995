# Flux bootstrap for the lite cluster

Stage 2 after `envs/lite` has created the k3d cluster. Terraform installs the
Flux controllers and writes `clusters/dev/flux-system`; from then on, Git is
the source of truth.

```sh
export TF_VAR_git_password="<short-lived GitHub token>"
terraform -chdir=infra/terraform/envs/lite-flux init
terraform -chdir=infra/terraform/envs/lite-flux apply
```

The token is never stored in this repository. The `flux-system` Kubernetes
Secret created here is also used by `ImageUpdateAutomation` to commit new image
tags. For a public read-only bootstrap you can remove that Secret, but image
automation will then need its own write credentials.
