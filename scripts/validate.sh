#!/usr/bin/env bash
# Static validation for the K3s/k3d migration: JS syntax, JSON syntax and
# rendering of every Kustomize entrypoint. This script never contacts a cluster.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: scripts/validate.sh [options]

Checks (from the repository root):
  - node --check on application/worker JavaScript (when the file exists)
  - JSON.parse via node for package.json, telemetry package.json and
    RabbitMQ topology definitions (when the file exists)
  - kubectl kustomize <dir> for every Kustomize entrypoint in the repo

Missing optional files are reported as SKIP; malformed files are FAIL.
No jq is required.

Options:
  -h, --help    Show this help and exit.

Optional environment overrides:
  NODE_BIN, KUBECTL_BIN   Explicit binary names (defaults: node, kubectl).

Exit codes:
  0  no failures
  1  at least one FAIL
  2  bad invocation or missing required tool
EOF
}

case "${1:-}" in
  -h|--help) usage; exit 0 ;;
  "") ;;
  *) printf 'ERROR: unknown argument: %s\n\n' "$1" >&2; usage >&2; exit 2 ;;
esac

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

node_bin="${NODE_BIN:-node}"
kubectl_bin="${KUBECTL_BIN:-kubectl}"

# WSL exposes Windows binaries as `node.exe` / `kubectl.exe`, so accept those
# names as a fallback instead of failing in a valid mixed Windows/Linux setup.
if ! command -v "$node_bin" >/dev/null 2>&1 && command -v node.exe >/dev/null 2>&1; then
  node_bin=node.exe
fi
if ! command -v "$kubectl_bin" >/dev/null 2>&1 && command -v kubectl.exe >/dev/null 2>&1; then
  kubectl_bin=kubectl.exe
fi

for pair in "node:$node_bin" "kubectl:$kubectl_bin"; do
  tool="${pair%%:*}"
  binary="${pair#*:}"
  if ! command -v "$binary" >/dev/null 2>&1; then
    case "$tool" in
      node) hint='install Node.js: https://nodejs.org/en/download/' ;;
      kubectl) hint='install kubectl (with built-in kustomize): https://kubernetes.io/docs/tasks/tools/' ;;
    esac
    printf 'ERROR: required tool "%s" is not installed. %s\n' "$tool" "$hint" >&2
    exit 2
  fi
done

log_file="$(mktemp "${TMPDIR:-/tmp}/store-validate.XXXXXX")"
cleanup() { rm -f "$log_file"; }
trap cleanup EXIT

ok=0
fail=0
skip=0

run_check() {
  local label="$1"
  shift
  if "$@" >"$log_file" 2>&1; then
    printf 'OK   %s\n' "$label"
    ok=$((ok + 1))
  else
    printf 'FAIL %s\n' "$label"
    sed -n '1,20p' "$log_file" | sed 's/^/     /'
    fail=$((fail + 1))
  fi
}

skip_check() {
  printf 'SKIP %s\n' "$1"
  skip=$((skip + 1))
}

js_files=(
  application/index.js
  application/init-db.js
  application/instrumentation.cjs
  worker/index.js
  worker/events.js
  worker/instrumentation.cjs
)

json_files=(
  application/package.json
  worker/package.json
  web/telemetry/package.json
  infrastructure/rabbitmq/topology/definitions.json
)

kustomize_dirs=(
  k8s/base
  k8s/init
  k8s/overlays/nano
  k8s/overlays/dev
  k8s/overlays/prod
  infrastructure/namespace
  infrastructure/mariadb/operator
  infrastructure/mariadb/cluster
  infrastructure/mariadb/cluster/base
  infrastructure/mariadb/cluster/ha
  infrastructure/mongodb/operator
  infrastructure/mongodb/cluster
  infrastructure/mongodb/cluster/base
  infrastructure/mongodb/cluster/ha
  infrastructure/redis/operator
  infrastructure/redis/cluster
  infrastructure/redis/cluster/base
  infrastructure/redis/cluster/ha
  infrastructure/rabbitmq/operator
  infrastructure/rabbitmq/cluster
  infrastructure/rabbitmq/cluster/base
  infrastructure/rabbitmq/cluster/ha
  infrastructure/rabbitmq/topology
  infrastructure/metallb/controller
  infrastructure/metallb/config
  infrastructure/observability/collector
  infrastructure/observability/lgtm
  infrastructure/security/cert-manager
  infrastructure/security/cert-manager/issuer
  infrastructure/security/cert-manager/issuer/base
  infrastructure/security/cert-manager/issuer/prod
  infrastructure/security/wazuh
  infrastructure/security/supply-chain
  clusters/nano
  clusters/nano/flux-system
  clusters/nano/image-automation
  clusters/nano/notifications
  clusters/dev
  clusters/dev/flux-system
  clusters/dev/image-automation
  clusters/dev/notifications
  clusters/prod
  clusters/prod/flux-system
  clusters/prod/image-automation
  clusters/prod/notifications
)

printf '== JavaScript syntax ==\n'
for file in "${js_files[@]}"; do
  if [ -f "$file" ]; then
    run_check "node --check $file" "$node_bin" --check "$file"
  else
    skip_check "node --check $file (file not present)"
  fi
done

printf '\n== JSON syntax ==\n'
for file in "${json_files[@]}"; do
  if [ -f "$file" ]; then
    run_check "JSON $file" "$node_bin" -e 'const fs = require("fs"); JSON.parse(fs.readFileSync(process.argv[1], "utf8"));' "$file"
  else
    skip_check "JSON $file (file not present)"
  fi
done

printf '\n== Kustomize renders ==\n'
for dir in "${kustomize_dirs[@]}"; do
  if [ -f "$dir/kustomization.yaml" ]; then
    run_check "kubectl kustomize $dir" "$kubectl_bin" kustomize "$dir"
  else
    skip_check "kubectl kustomize $dir (kustomization.yaml not present)"
  fi
done

printf '\nValidation summary: OK=%d FAIL=%d SKIP=%d\n' "$ok" "$fail" "$skip"
if [ "$fail" -gt 0 ]; then
  exit 1
fi
