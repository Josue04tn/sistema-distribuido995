# K3s nodes module

Creates `node_count` (default 3) libvirt domains on a network created by
`modules/network`. The first server boots with `--cluster-init` (embedded etcd);
servers 1..n join with the shared token at `https://<first-node-ip>:6443`.
`--disable servicelb` stops K3s from claiming LoadBalancer IPs so MetalLB can
own them; the bundled Traefik ingress is intentionally kept.

Each node has a static IP from the cluster CIDR (`.10`, `.11`, `.12` by
default) applied through `network-config.yaml.tftpl` (netplan v2, matched by
MAC address) because the libvirt network has DHCP disabled. The user-data
template (`cloud-init.yaml.tftpl`) installs the requested `k3s_version` via
`get.k3s.io`, writes the token to `/etc/k3s/k3s.env` with mode 0600, and runs
the install once on first boot. The Ubuntu 24.04 cloud image is downloaded with
`curl` into `download_dir` by a `null_resource`, then uploaded into the libvirt
pool as a reusable base volume; each node disk is a CoW volume on top of it.

## Inputs of special interest

| Variable | Default | Purpose |
|---|---|---|
| `node_count` | `3` | Server count; use an odd number for etcd quorum. |
| `ssh_public_key` | `null` | Public key for the `ubuntu` user. If null, an ED25519 key pair is generated and the private key is a sensitive output. |
| `k3s_token` | `null` | Sensitive join token. If null, `random_password` generates a 48-character alphanumeric token. |
| `k3s_version` | `v1.31.2+k3s1` | Release or channel passed as `INSTALL_K3S_VERSION`. |
| `memory_gb` / `vcpus` / `disk_gb` | `4` / `2` / `40` | Per-node sizing; prod overrides these. |
| `base_image_url` | Ubuntu 24.04 noble cloud image | Change for an offline mirror or another architecture. |
| `pool_name` / `download_dir` | `default` / `/var/cache/libvirt/k3s-images` | libvirt pool and host-side image cache. The root environments override these with `k3s-images` (created by `modules/network`) and `/tmp/k3s-images`. |

## Kubeconfig

Terraform does **not** provision or read the kubeconfig. After the domains
exist, run the `kubeconfig_fetch_command` output on the Terraform host:

```sh
ssh ubuntu@<first-node-ip> 'sudo cat /etc/rancher/k3s/k3s.yaml' > kubeconfig-dev
sed -i 's#https://127.0.0.1:6443#https://<first-node-ip>:6443#g' kubeconfig-dev
chmod 600 kubeconfig-dev
```

K3s writes `/etc/rancher/k3s/k3s.yaml` on every server by default; if your
installation uses a custom `--kubeconfig` location, adjust `outputs.tf`. The
kubeconfig is never committed (it is gitignored). Kubernetes providers in the root environments read it from
`kubeconfig_path`, so storage and Flux must be applied in a second stage.

## Alternatives to libvirt

- `multipass launch --name k3s-0` (x3), then run the same cloud-init script or
  install K3s manually; use the join URL/token from the outputs.
- Any cloud: create three VMs in a VPC/subnet, install K3s with the same
  `--cluster-init` / `--server` arguments and open port `6443` between them.
- Developer smoke test only: `minikube start --nodes 3` (no etcd HA, no
  Longhorn and no remote state).
