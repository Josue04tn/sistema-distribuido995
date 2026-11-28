# Dev environment

Root module for the dev cluster: `10.10.0.0/24`, three small K3s servers
(4 GiB / 2 vCPU / 40 GiB each), Longhorn with **1 replica** (suitable for 8 GB
RAM hosts) and Flux tracking `main` at `clusters/dev`.

## Apply

Create the state backend first (`../../bootstrap`), then:

```sh
# From the kubernetes/ root. backend.hcl and terraform.tfvars are already
# present in this workspace; copy the .example files if recreating them.
make validate ENV=dev

# Stage 1: network + VMs (Kubernetes providers are not configured yet).
make plan ENV=dev
make apply ENV=dev

# Fetch kubeconfig from the first node.
make fetch-kubeconfig ENV=dev
kubectl --kubeconfig=infra/terraform/envs/dev/kubeconfig-dev get nodes -o wide

# Stage 2: Longhorn + Flux bootstrap.
make plan-platform ENV=dev
make apply-platform ENV=dev
make status
```

`kubeconfig_path` in tfvars must match the file you fetched (default
`kubeconfig-dev` in this directory). Never commit that file.

## Workspaces

Each environment has its own backend key, which is the recommended isolation.
If you intentionally run several instances of **this** environment against one
backend, use workspaces:

```sh
terraform workspace new dev-smoke
terraform workspace select dev-smoke
terraform plan
terraform workspace select default
```

Remember that all workspace instances share the same provider configuration
and CIDR unless you override `network_cidr` with a workspace-specific tfvars
file. Never put prod into a dev workspace.

## Secrets

`k3s_token` is generated when left null. Flux Git credentials are supplied
outside Terraform with `ssh-agent` or a git credential helper: the
`fluxcd/flux` provider cannot accept an unknown/sensitive `git.http` block
during `validate`, so no token variable is passed to the provider.
`terraform.tfvars` and kubeconfigs are gitignored.
