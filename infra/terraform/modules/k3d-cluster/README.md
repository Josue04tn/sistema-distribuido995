# k3d cluster module (lite profile)

Creates a single-node K3s cluster inside Docker with `k3d`. This is the
default for machines with 6 GB total RAM; the libvirt modules in `../k3s-nodes`
remain the HA option.

Terraform only owns cluster existence and the kubeconfig. Flux, not Terraform,
reconciles workloads from `clusters/dev`.

## Usage

```hcl
module "k3d" {
  source          = "../../modules/k3d-cluster"
  cluster_name    = "store-lite"
  servers         = 1
  agents          = 0
  kubeconfig_path = "kubeconfig-lite"
}
```

Requires `k3d` on the machine running Terraform. Destroying the module deletes
the cluster. Keep `enable_registry = false` on the 6 GB host.
