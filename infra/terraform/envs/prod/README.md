# Prod environment

Root module for prod: `10.20.0.0/24`, three larger K3s servers
(8 GiB / 4 vCPU / 80 GiB each), Longhorn with 3 replicas and a `Retain`
StorageClass, and Flux tracking the `release` branch at `clusters/prod`.
Promotion from `main` to `release` happens through a reviewed PR.

## Apply

Create the state backend first (`../../bootstrap`), then:

```sh
# From the kubernetes/ root. backend.hcl is already present; copy
# terraform.tfvars.example if recreating it.
make validate ENV=prod

# Stage 1: network + VMs.
make plan ENV=prod
make apply ENV=prod

# Fetch kubeconfig from the first node.
make fetch-kubeconfig ENV=prod
kubectl --kubeconfig=infra/terraform/envs/prod/kubeconfig-prod get nodes -o wide

# Stage 2: Longhorn + Flux bootstrap from the release branch.
make plan-platform ENV=prod
make apply-platform ENV=prod
make status
```

K3s nodes must have enough spare disk for 3 Longhorn replicas (roughly 3x the
expected persisted data) before enabling the default replicas count. If hosts
only have 8 GB of RAM, reduce `longhorn_replicas` to 1 or 2 and disable the UI
as in `envs/dev`.

## Workspaces

Prod has its own backend key; keep it separate from dev. Workspaces are for
multiple instances of prod only:

```sh
terraform workspace new prod-dr
terraform workspace select prod-dr
terraform plan
terraform workspace select default
```

The S3 backend adds the workspace suffix to the configured key. Never select a
dev workspace from this directory and never reuse the dev lock table entries
for prod beyond the shared table itself.

## Secrets

Use a separate `k3s_token` (generated when null) and a dedicated Git deploy
key for `release`. Load it in `ssh-agent` or configure a git credential helper;
do not put tokens in tfvars or in the Flux provider (its `git.http` schema
rejects unknown/sensitive values during `validate`). State contains sensitive
values: keep the prod bucket private, encrypted and versioned, and restrict who
can run `terraform apply`.
