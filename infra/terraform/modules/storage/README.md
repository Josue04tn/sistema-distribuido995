# Storage module

Installs Longhorn with the `hashicorp/helm` provider (pinned in `versions.tf`)
and creates a `kubernetes_storage_class` pointing at `driver.longhorn.io` as the
cluster default. Both the chart's `defaultReplicaCount` and the StorageClass
`numberOfReplicas` parameter are set from `default_replicas`; the chart's own
default StorageClass is disabled to avoid two defaults.

```hcl
module "storage" {
  source            = "../../modules/storage"
  default_replicas  = 1      # dev on 8 GB RAM hosts
  chart_version     = "1.7.2"
}
```

The root environment configures `helm` and `kubernetes` with the kubeconfig
fetched from the first K3s node; apply this module after the `k3s-nodes` module.

## Memory and replica guidance

Longhorn runs a manager, engine/image components and a UI per node. On hosts
with **8 GB of RAM** keep replicas low: `default_replicas = 1` (single node
copy, no redundancy) or `2` (tolerates one node loss) for `dev`. Use `3` only
when the three nodes have enough RAM and spare disk (roughly 2-3x the volume
data size) — that is the `prod` setting. Consider `ui_enabled = false` on
tight hosts. Longhorn also needs the nodes' extra disk space and open ports
between nodes; check `kubectl -n longhorn-system get pods` after apply.

Backups of MariaDB/MongoDB volumes are a Phase 8 task; the default reclaim
policy here is `Delete`, so set `reclaim_policy = "Retain"` before destroying a
stateful environment.
