#!/usr/bin/env bash
# Chaos experiments for the store-catalog platform.
# Every mutating action requires CONFIRM_CHAOS=yes; node drains additionally
# require CONFIRM_NODE_DRAIN=yes and always uncordon on exit.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: scripts/chaos.sh [options] ACTION [TARGET]

ACTION:
  pod    Delete one pod of a Deployment, then wait for rollout/Readiness.
         TARGET is the Deployment name (default: application).
  node   Cordon + drain a node, then uncordon it. TARGET is the node name
         and is required.

Safety gates:
  CONFIRM_CHAOS=yes         required for any action
  CONFIRM_NODE_DRAIN=yes    additionally required for the node action

Options:
  -n, --namespace NS   Override NAMESPACE (default: store-catalog)
  -d, --deployment D   Override the default pod-action deployment
  -h, --help           Show this help and exit.

Environment variables:
  ACTION, TARGET, NAMESPACE, DEPLOYMENT, KUBE_CONTEXT,
  ROLLOUT_TIMEOUT=180s, DRAIN_TIMEOUT=300s, APP_URL=http://localhost:8080

No action is taken unless the confirmation variables are set. This script
does not claim to have run against a live cluster.
EOF
}

ACTION="${ACTION:-}"
TARGET="${TARGET:-}"
NAMESPACE="${NAMESPACE:-store-catalog}"
DEPLOYMENT="${DEPLOYMENT:-application}"
KUBE_CONTEXT="${KUBE_CONTEXT:-}"
ROLLOUT_TIMEOUT="${ROLLOUT_TIMEOUT:-180s}"
DRAIN_TIMEOUT="${DRAIN_TIMEOUT:-300s}"
APP_URL="${APP_URL:-http://localhost:8080}"

while [ "$#" -gt 0 ]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    -n|--namespace)
      [ "$#" -ge 2 ] || { printf 'ERROR: --namespace needs a value\n' >&2; exit 2; }
      NAMESPACE="$2"; shift 2 ;;
    -d|--deployment)
      [ "$#" -ge 2 ] || { printf 'ERROR: --deployment needs a value\n' >&2; exit 2; }
      DEPLOYMENT="$2"; shift 2 ;;
    *)
      if [ -z "$ACTION" ]; then
        ACTION="$1"
      elif [ -z "$TARGET" ]; then
        TARGET="$1"
      else
        printf 'ERROR: too many positional arguments (ACTION TARGET expected).\n' >&2
        exit 2
      fi
      shift ;;
  esac
done

case "$ACTION" in
  pod|node) ;;
  *) printf 'ERROR: ACTION must be "pod" or "node" (got: %s).\n' "${ACTION:-<empty>}" >&2; usage >&2; exit 2 ;;
esac

if [ "${CONFIRM_CHAOS:-no}" != yes ]; then
  printf 'ERROR: chaos changes the live cluster. Set CONFIRM_CHAOS=yes to proceed.\n' >&2
  exit 2
fi

if ! command -v kubectl >/dev/null 2>&1; then
  printf 'ERROR: kubectl is not installed. Install: https://kubernetes.io/docs/tasks/tools/\n' >&2
  exit 2
fi

kube_cmd=(kubectl)
if [ -n "$KUBE_CONTEXT" ]; then
  kube_cmd+=(--context "$KUBE_CONTEXT")
fi
kube() { "${kube_cmd[@]}" "$@"; }

print_validation() {
  printf '\nValidation commands (run manually):\n'
  printf '  kubectl -n %s get pods -o wide\n' "$NAMESPACE"
  printf '  curl -fsS %s/healthz\n' "$APP_URL"
  printf '  curl -fsS %s/readyz\n' "$APP_URL"
  printf '  curl -fsS %s/products/cheapest\n' "$APP_URL"
}

if [ "$ACTION" = pod ]; then
  deployment="${TARGET:-$DEPLOYMENT}"
  pod="$(kube get pods -n "$NAMESPACE" -l "app=$deployment" --no-headers \
    -o custom-columns=:metadata.name | grep -v 'Terminating' | head -n 1 || true)"
  if [ -z "$pod" ]; then
    printf 'ERROR: no running pod found for deployment "%s" in namespace %s.\n' "$deployment" "$NAMESPACE" >&2
    exit 1
  fi
  printf 'INFO: chaos pod action: deleting pod %s (deployment %s) in namespace %s.\n' "$pod" "$deployment" "$NAMESPACE"
  kube delete pod -n "$NAMESPACE" "$pod" --wait=false
  kube rollout status -n "$NAMESPACE" "deployment/$deployment" --timeout="$ROLLOUT_TIMEOUT"
  kube wait -n "$NAMESPACE" --for=condition=Ready pod -l "app=$deployment" --timeout="$ROLLOUT_TIMEOUT"
  printf 'INFO: deployment %s rolled out and has Ready pods.\n' "$deployment"
  print_validation
  exit 0
fi

if [ "$ACTION" = node ]; then
  if [ -z "$TARGET" ]; then
    printf 'ERROR: node action requires TARGET (node name).\n' >&2
    exit 2
  fi
  if [ "${CONFIRM_NODE_DRAIN:-no}" != yes ]; then
    printf 'ERROR: draining evicts workloads. Set CONFIRM_NODE_DRAIN=yes in addition to CONFIRM_CHAOS=yes.\n' >&2
    exit 2
  fi
  node="$TARGET"
  cordoned=0
  cleanup_node() {
    if [ "$cordoned" -eq 1 ]; then
      printf 'INFO: uncordoning node %s after chaos experiment.\n' "$node"
      kube uncordon "$node" >/dev/null 2>&1 || true
      cordoned=0
    fi
  }
  trap cleanup_node EXIT

  printf 'INFO: chaos node action: cordon + drain node %s.\n' "$node"
  kube cordon "$node"
  cordoned=1
  kube drain "$node" \
    --ignore-daemonsets \
    --delete-emptydir-data \
    --timeout="$DRAIN_TIMEOUT"
  printf 'INFO: node %s drained; uncordoning now.\n' "$node"
  kube uncordon "$node"
  cordoned=0
  kube get nodes -o wide
  print_validation
  exit 0
fi
