# Lite Terraform environment

Default profile for the 6 GB machine. It creates a single-node K3s cluster with
`k3d` inside Docker. No libvirt, no Longhorn, no 3-node etcd quorum.

```sh
# From the repository root
terraform -chdir=infra/terraform/envs/lite init
terraform -chdir=infra/terraform/envs/lite apply
export KUBECONFIG=infra/terraform/envs/lite/kubeconfig-lite

# Stage 2: bootstrap Flux from envs/lite-flux, then let clusters/dev reconcile.
```

Local state is intentional here: remote state with locking is available in
`envs/dev` and `envs/prod` for real clusters. Never commit `terraform.tfvars`
or the generated kubeconfig (both are gitignored).

The `kubeconfig_path` is relative to the directory where Terraform runs; use
an absolute path if you invoke it from elsewhere.
