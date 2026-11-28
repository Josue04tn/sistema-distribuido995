# Longhorn is installed after the K3s nodes exist. The root environment
# configures the helm and kubernetes providers with the kubeconfig fetched from
# the first node (see modules/k3s-nodes/outputs.tf).

resource "kubernetes_namespace" "longhorn" {
  metadata {
    name = var.namespace
    labels = {
      "app.kubernetes.io/part-of" = "longhorn"
    }
  }
}

resource "helm_release" "longhorn" {
  name             = "longhorn"
  repository       = "https://charts.longhorn.io"
  chart            = "longhorn"
  version          = var.chart_version
  namespace        = kubernetes_namespace.longhorn.metadata[0].name
  create_namespace = false
  wait             = var.wait
  timeout          = var.timeout
  max_history      = 3

  # Chart defaultReplicaCount affects volumes created without an explicit
  # replica count. The StorageClass below pins numberOfReplicas as well.
  set {
    name  = "defaultReplicaCount"
    value = tostring(var.default_replicas)
  }

  # The StorageClass is managed below, so let the chart not create its own
  # default class (two default classes would conflict).
  set {
    name  = "persistence.defaultClass"
    value = "false"
  }

  set {
    name  = "ui.enabled"
    value = tostring(var.ui_enabled)
  }
}

resource "kubernetes_storage_class" "longhorn" {
  metadata {
    name = var.storage_class_name
    annotations = var.create_default_storage_class ? {
      "storageclass.kubernetes.io/is-default-class" = "true"
    } : {}
  }

  storage_provisioner    = "driver.longhorn.io"
  reclaim_policy         = var.reclaim_policy
  volume_binding_mode    = "WaitForFirstConsumer"
  allow_volume_expansion = true

  parameters = {
    numberOfReplicas    = tostring(var.default_replicas)
    fsType              = "ext4"
    staleReplicaTimeout = "2880"
  }

  # Longhorn recreates its default SC with chart defaults; avoid a
  # destroy/create cycle on drift (dev uses 1 replica, chart defaults to 3).
  lifecycle {
    ignore_changes = [parameters, volume_binding_mode, metadata[0].annotations]
  }

  depends_on = [helm_release.longhorn]
}
