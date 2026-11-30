#!/usr/bin/env bash
# Nano profile: one k3d server node, zero agents, no LoadBalancer, no API port.
# Designed for a Linux/WSL/Git Bash host with 4 GB TOTAL RAM.
# This script is idempotent, but it only changes the cluster when the
# confirmation variables below are set explicitly.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: scripts/nano-up.sh [options]

Creates (or reuses) the k3d cluster "store-nano", writes a kubeconfig to
.kube/store-nano, then bootstraps Flux or falls back to a local
"kubectl apply -k clusters/nano".

Safety gates (environment variables):
  CONFIRM_CLUSTER_CHANGES=yes   required to create the cluster / apply manifests
  CONFIRM_FLUX_BOOTSTRAP=yes    required to run `flux bootstrap github` (writes
                                to the GitHub repo). Without it, the local
                                kubectl apply fallback is used instead.

Optional configuration:
  CLUSTER_NAME=store-nano        k3d cluster name
  KUBECONFIG_PATH=.kube/store-nano
  MIN_FREE_MB=2048              refuse to start below this free RAM
  EXPOSE_PORTS=yes              map host 8080->80 and 4318->4318 (default: no)
  KUBE_CONTEXT=...              optional kubectl context for the fallback apply

Options:
  -h, --help    Show this help and exit.

Install hints are printed when optional tools are missing. This script does
not install tools and does not claim to have run against a live cluster.
EOF
}

case "${1:-}" in
  -h|--help) usage; exit 0 ;;
  "") ;;
  *) printf 'ERROR: unknown argument: %s\n\n' "$1" >&2; usage >&2; exit 2 ;;
esac

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

CLUSTER_NAME="${CLUSTER_NAME:-store-nano}"
KUBECONFIG_PATH="${KUBECONFIG_PATH:-.kube/store-nano}"
MIN_FREE_MB="${MIN_FREE_MB:-2048}"
EXPOSE_PORTS="${EXPOSE_PORTS:-no}"
CONFIRM_CLUSTER_CHANGES="${CONFIRM_CLUSTER_CHANGES:-no}"
CONFIRM_FLUX_BOOTSTRAP="${CONFIRM_FLUX_BOOTSTRAP:-no}"
KUBE_CONTEXT="${KUBE_CONTEXT:-}"

if ! printf '%s' "$MIN_FREE_MB" | grep -Eq '^[0-9]+$'; then
  printf 'ERROR: MIN_FREE_MB must be an integer number of megabytes (got: %s).\n' "$MIN_FREE_MB" >&2
  exit 2
fi

require_tool() {
  local tool="$1" hint="$2"
  if ! command -v "$tool" >/dev/null 2>&1; then
    printf 'ERROR: required tool "%s" is not installed. Install it first: %s\n' "$tool" "$hint" >&2
    exit 2
  fi
}

report_optional() {
  local tool="$1" hint="$2"
  if command -v "$tool" >/dev/null 2>&1; then
    "$tool" version 2>/dev/null | sed -n '1p' || true
    printf 'INFO: %s is available.\n' "$tool"
    return 0
  fi
  printf 'WARN: %s is not installed; install it when needed: %s\n' "$tool" "$hint" >&2
  return 1
}

require_tool docker 'https://docs.docker.com/get-docker/'
require_tool kubectl 'https://kubernetes.io/docs/tasks/tools/'
require_tool k3d 'https://k3d.io/'

if report_optional flux 'https://fluxcd.io/flux/installation/'; then have_flux=1; else have_flux=0; fi
if report_optional helm 'https://helm.sh/docs/intro/install/'; then have_helm=1; else have_helm=0; fi
if report_optional sops 'https://github.com/getsops/sops#install'; then have_sops=1; else have_sops=0; fi

if [ "$have_helm" -eq 0 ]; then
  printf 'WARN: Helm-managed resources will be reconciled by Flux only; no local helm render is attempted.\n' >&2
fi
if [ "$have_sops" -eq 0 ]; then
  printf 'WARN: Secrets are SOPS-managed and are never committed in plaintext. Decrypt them out-of-band before relying on workloads that need secrets.\n' >&2
fi

free_memory_mb() {
  if [ -r /proc/meminfo ]; then
    awk '
      /^MemAvailable:/ { print int($2 / 1024); found = 1; exit }
      /^MemFree:/ { free_kb = $2 }
      END { if (!found && free_kb) print int(free_kb / 1024) }
    ' /proc/meminfo
  elif command -v free >/dev/null 2>&1; then
    free -m | awk '/^Mem:/ { print ($7 ~ /^[0-9]+$/ ? $7 : $4) }'
  else
    printf 'unknown\n'
  fi
}

free_mb="$(free_memory_mb)"
if ! printf '%s' "$free_mb" | grep -Eq '^[0-9]+$'; then
  printf 'ERROR: could not determine free RAM. Set ALLOW_UNKNOWN_MEMORY=yes to bypass this check at your own risk.\n' >&2
  if [ "${ALLOW_UNKNOWN_MEMORY:-no}" != yes ]; then
    exit 2
  fi
elif [ "$free_mb" -lt "$MIN_FREE_MB" ]; then
  printf 'ERROR: only %s MB RAM is free, but the nano profile needs at least %s MB (4 GB TOTAL machine budget: one server, no agents, no LoadBalancer). Stop other workloads.\n' "$free_mb" "$MIN_FREE_MB" >&2
  exit 2
else
  printf 'INFO: free RAM check passed (%s MB free, minimum %s MB).\n' "$free_mb" "$MIN_FREE_MB"
fi

if [ "$CONFIRM_CLUSTER_CHANGES" != yes ]; then
  printf 'ERROR: this script creates/reuses a k3d cluster and may apply manifests.\n' >&2
  printf '       Re-run with CONFIRM_CLUSTER_CHANGES=yes after reviewing the plan above.\n' >&2
  exit 2
fi

if k3d cluster list --no-headers | awk '{print $1}' | grep -qx "$CLUSTER_NAME"; then
  printf 'INFO: k3d cluster "%s" already exists; skipping creation.\n' "$CLUSTER_NAME"
else
  create_args=(cluster create "$CLUSTER_NAME" --servers 1 --agents 0 --no-lb --wait)
  if [ "$EXPOSE_PORTS" = yes ]; then
    # With --no-lb, map directly to the single server container.
    create_args+=(-p '8080:80@server:0' -p '4318:4318@server:0')
    printf 'INFO: port mappings enabled: host 8080->80, host 4318->4318.\n'
  fi
  k3d "${create_args[@]}"
fi

mkdir -p "$(dirname "$KUBECONFIG_PATH")"
k3d kubeconfig get "$CLUSTER_NAME" > "$KUBECONFIG_PATH"
chmod 600 "$KUBECONFIG_PATH"
export KUBECONFIG="$KUBECONFIG_PATH"
printf 'INFO: kubeconfig written to %s (mode 600).\n' "$KUBECONFIG_PATH"

api_ready=0
for _ in $(seq 1 30); do
  if kubectl cluster-info >/dev/null 2>&1; then
    api_ready=1
    break
  fi
  sleep 2
done
if [ "$api_ready" -ne 1 ]; then
  printf 'ERROR: Kubernetes API in cluster "%s" did not become ready in time.\n' "$CLUSTER_NAME" >&2
  exit 1
fi
kubectl get nodes -o wide

if [ "$have_flux" -eq 1 ]; then
  if [ "$CONFIRM_FLUX_BOOTSTRAP" = yes ]; then
    printf 'INFO: bootstrapping Flux on branch main (path clusters/nano, personal repo).\n'
    flux bootstrap github \
      --owner Josue04tn \
      --repository sistema-distribuido995 \
      --branch main \
      --path clusters/nano \
      --personal
    flux check
  else
    printf 'WARN: flux is installed but CONFIRM_FLUX_BOOTSTRAP is not "yes"; skipping the GitHub write.\n' >&2
    printf 'WARN: to enable it, run: CONFIRM_FLUX_BOOTSTRAP=yes %s\n' "$0" >&2
  fi
else
  printf 'WARN: flux is not installed; install it before deploying the platform.\n' >&2
fi

if ! kubectl -n flux-system get deploy/source-controller >/dev/null 2>&1; then
  printf 'WARN: Flux controllers are not installed. "clusters/nano" only contains\n' >&2
  printf '      Flux Kustomization CRs, so applying it without controllers creates no\n' >&2
  printf '      workloads. Install Flux (flux install or flux bootstrap) first.\n' >&2
  printf '      A minimal local fallback is available with:\n' >&2
  printf '        kubectl apply -k infrastructure/namespace\n' >&2
  printf '        kubectl apply -k k8s/overlays/nano\n' >&2
else
  printf 'INFO: Flux controllers detected; platform will be reconciled from clusters/nano.\n'
fi

printf '\nValidation commands (run manually):\n'
printf '  KUBECONFIG=%s kubectl get nodes -o wide\n' "$KUBECONFIG_PATH"
printf '  KUBECONFIG=%s kubectl -n flux-system get kustomizations\n' "$KUBECONFIG_PATH"
printf '  KUBECONFIG=%s kubectl -n store-catalog get pods -o wide\n' "$KUBECONFIG_PATH"
printf '  scripts/validate.sh\n'
