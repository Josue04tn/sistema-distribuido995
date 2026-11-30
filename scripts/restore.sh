#!/usr/bin/env bash
# Restore MariaDB, MongoDB and RabbitMQ definitions from a backup produced by
# scripts/backup.sh. Destructive changes require explicit confirmation.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: scripts/restore.sh [options]

Restores from a directory or a .tar.gz produced by scripts/backup.sh:
  mariadb.sql                -> mariadb client in the MariaDB pod
  mongodb.archive            -> mongorestore --archive in the MongoDB pod
  rabbitmq-definitions.json  -> PUT /api/definitions (in-pod curl, or via
                                kubectl port-forward when curl is unavailable)

Safety gates:
  CONFIRM_RESTORE=yes           required for any restore
  CONFIRM_DESTRUCTIVE_RESTORE=yes  additionally required with MONGORESTORE_DROP=yes

Defaults / environment variables:
  ENV=dev                   dev or prod (used for reporting)
  NAMESPACE=store-catalog
  INPUT=                    backup directory or tar.gz (required)
  KUBE_CONTEXT=             optional kubectl context
  APP_RESOURCE=deploy/application  pod/deployment with Secret-backed env vars
  MARIADB_POD, MONGODB_POD, RABBITMQ_POD   explicit pod overrides
  MONGORESTORE_DROP=no      set to yes to add --drop (needs extra confirmation)
  RABBITMQ_LOCAL_PORT=15672 local port used by the port-forward fallback
  APP_URL=http://localhost:8080  only used to print validation commands

Options:
  -e, --env ENV       Override ENV
  -n, --namespace NS  Override NAMESPACE
  -i, --input PATH    Override INPUT
  -h, --help          Show this help and exit.

This script does not claim to have restored anything unless it prints success.
EOF
}

ENV="${ENV:-dev}"
NAMESPACE="${NAMESPACE:-store-catalog}"
INPUT="${INPUT:-}"
KUBE_CONTEXT="${KUBE_CONTEXT:-}"
APP_RESOURCE="${APP_RESOURCE:-deploy/application}"
MARIADB_POD="${MARIADB_POD:-}"
MONGODB_POD="${MONGODB_POD:-}"
RABBITMQ_POD="${RABBITMQ_POD:-}"
MONGORESTORE_DROP="${MONGORESTORE_DROP:-no}"
RABBITMQ_LOCAL_PORT="${RABBITMQ_LOCAL_PORT:-15672}"
APP_URL="${APP_URL:-http://localhost:8080}"

while [ "$#" -gt 0 ]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    -e|--env)
      [ "$#" -ge 2 ] || { printf 'ERROR: --env needs a value\n' >&2; exit 2; }
      ENV="$2"; shift 2 ;;
    -n|--namespace)
      [ "$#" -ge 2 ] || { printf 'ERROR: --namespace needs a value\n' >&2; exit 2; }
      NAMESPACE="$2"; shift 2 ;;
    -i|--input)
      [ "$#" -ge 2 ] || { printf 'ERROR: --input needs a value\n' >&2; exit 2; }
      INPUT="$2"; shift 2 ;;
    *) printf 'ERROR: unknown argument: %s\n\n' "$1" >&2; usage >&2; exit 2 ;;
  esac
done

case "$ENV" in
  dev|prod) ;;
  *) printf 'ERROR: ENV must be "dev" or "prod" (got: %s)\n' "$ENV" >&2; exit 2 ;;
esac
if [ -z "$INPUT" ]; then
  printf 'ERROR: INPUT is required (backup directory or .tar.gz).\n' >&2
  exit 2
fi

for tool in kubectl tar; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    case "$tool" in
      kubectl) hint='https://kubernetes.io/docs/tasks/tools/' ;;
      tar) hint='install GNU tar for your platform' ;;
    esac
    printf 'ERROR: required tool "%s" is missing. Install: %s\n' "$tool" "$hint" >&2
    exit 2
  fi
done

if [ "${CONFIRM_RESTORE:-no}" != yes ]; then
  printf 'ERROR: restore can overwrite live data. Set CONFIRM_RESTORE=yes to proceed.\n' >&2
  printf '       Review INPUT=%s and ENV=%s first.\n' "$INPUT" "$ENV" >&2
  exit 2
fi
if [ "$MONGORESTORE_DROP" = yes ] && [ "${CONFIRM_DESTRUCTIVE_RESTORE:-no}" != yes ]; then
  printf 'ERROR: MONGORESTORE_DROP=yes drops collections not present in the archive.\n' >&2
  printf '       Set CONFIRM_DESTRUCTIVE_RESTORE=yes as well.\n' >&2
  exit 2
fi

kube_cmd=(kubectl)
if [ -n "$KUBE_CONTEXT" ]; then
  kube_cmd+=(--context "$KUBE_CONTEXT")
fi
kube() { "${kube_cmd[@]}" "$@"; }

first_pod_matching() {
  kube get pods -n "$NAMESPACE" --no-headers -o custom-columns=:metadata.name \
    | grep -E "$1" \
    | grep -v -E 'Terminating|Completed' \
    | head -n 1 || true
}

read_from_app() {
  kube exec -n "$NAMESPACE" "$APP_RESOURCE" -- sh -c 'printenv "$1"' sh "$1"
}

run_tmp="$(mktemp -d "${TMPDIR:-/tmp}/store-restore.XXXXXX")"
pf_log="$run_tmp/port-forward.log"
temp_work_dir=""
cleanup_files=("$pf_log")
pf_pid=""

cleanup() {
  for file in "${cleanup_files[@]}"; do
    rm -f "$file"
  done
  if [ -n "$temp_work_dir" ] && [ -d "$temp_work_dir" ]; then
    for file in manifest.txt mariadb.sql mongodb.archive rabbitmq-definitions.json; do
      rm -f "$temp_work_dir/$file"
    done
    rmdir "$temp_work_dir" 2>/dev/null || true
  fi
  rmdir "$run_tmp" 2>/dev/null || true
  if [ -n "$pf_pid" ]; then
    kill "$pf_pid" 2>/dev/null || true
    wait "$pf_pid" 2>/dev/null || true
    pf_pid=""
  fi
}
trap cleanup EXIT

if [ -d "$INPUT" ]; then
  work_dir="$INPUT"
  printf 'INFO: using extracted backup directory: %s\n' "$work_dir"
else
  work_dir="$(mktemp -d "${TMPDIR:-/tmp}/store-restore-input.XXXXXX")"
  temp_work_dir="$work_dir"
  tar -xzf "$INPUT" -C "$work_dir"
  printf 'INFO: extracted backup archive: %s\n' "$INPUT"
fi

for file in mariadb.sql mongodb.archive rabbitmq-definitions.json; do
  if [ ! -f "$work_dir/$file" ]; then
    printf 'ERROR: backup artifact is missing: %s/%s\n' "$work_dir" "$file" >&2
    exit 1
  fi
done

if [ -z "$MARIADB_POD" ]; then
  MARIADB_POD="$(first_pod_matching 'mariadb')"
fi
if [ -z "$MONGODB_POD" ]; then
  MONGODB_POD="$(first_pod_matching 'mongodb-rs-[0-9]+')"
fi
if [ -z "$RABBITMQ_POD" ]; then
  RABBITMQ_POD="$(first_pod_matching 'catalog-rabbitmq')"
fi
for pod in "$MARIADB_POD" "$MONGODB_POD" "$RABBITMQ_POD"; do
  if [ -z "$pod" ]; then
    printf 'ERROR: could not discover a data-tier pod in namespace %s. Set MARIADB_POD / MONGODB_POD / RABBITMQ_POD explicitly.\n' "$NAMESPACE" >&2
    exit 1
  fi
done

printf 'INFO: restoring into ENV=%s NAMESPACE=%s (confirmed).\n' "$ENV" "$NAMESPACE"
printf 'INFO: targets: mariadb=%s mongodb=%s rabbitmq=%s\n' "$MARIADB_POD" "$MONGODB_POD" "$RABBITMQ_POD"

mariadb_user="$(read_from_app DB_USER)"
mariadb_password="$(read_from_app DB_PASSWORD)"
mongo_user="$(read_from_app MONGO_USER || true)"
mongo_user="${mongo_user:-catalog_mongo}"
mongo_password="$(read_from_app MONGO_PASSWORD)"
mongo_hosts="$(read_from_app MONGO_HOSTS)"
mongo_auth_source="$(read_from_app MONGO_AUTH_SOURCE || true)"
mongo_auth_source="${mongo_auth_source:-admin}"
mongo_db="$(read_from_app MONGO_DB || true)"
mongo_db="${mongo_db:-store}"
mongo_replica_set="$(read_from_app MONGO_REPLICA_SET || true)"
rabbit_user="$(read_from_app RABBITMQ_USERNAME)"
rabbit_password="$(read_from_app RABBITMQ_PASSWORD)"

printf 'INFO: restoring MariaDB dump...\n'
kube exec -i -n "$NAMESPACE" "$MARIADB_POD" -- \
  env BACKUP_DB_USER="$mariadb_user" BACKUP_DB_PASSWORD="$mariadb_password" \
  sh -c '
    set -eu
    user="$(printenv BACKUP_DB_USER)"
    pass="$(printenv BACKUP_DB_PASSWORD)"
    command -v mariadb >/dev/null 2>&1 || {
      echo "ERROR: mariadb client is not present in this pod; set MARIADB_POD to a pod that has it." >&2
      exit 1
    }
    MYSQL_PWD="$pass" mariadb --user="$user"
  ' < "$work_dir/mariadb.sql"

printf 'INFO: restoring MongoDB archive...\n'
kube exec -i -n "$NAMESPACE" "$MONGODB_POD" -- \
  env BACKUP_MONGO_HOSTS="$mongo_hosts" BACKUP_MONGO_USER="$mongo_user" \
      BACKUP_MONGO_PASSWORD="$mongo_password" BACKUP_MONGO_AUTH_SOURCE="$mongo_auth_source" \
      BACKUP_MONGO_DB="$mongo_db" BACKUP_MONGO_REPLICA_SET="$mongo_replica_set" \
      BACKUP_MONGO_DROP="$MONGORESTORE_DROP" \
  sh -c '
    set -eu
    hosts="$(printenv BACKUP_MONGO_HOSTS)"
    user="$(printenv BACKUP_MONGO_USER)"
    pass="$(printenv BACKUP_MONGO_PASSWORD)"
    auth_db="$(printenv BACKUP_MONGO_AUTH_SOURCE)"
    db="$(printenv BACKUP_MONGO_DB)"
    rs="$(printenv BACKUP_MONGO_REPLICA_SET || true)"
    drop="$(printenv BACKUP_MONGO_DROP)"
    command -v mongorestore >/dev/null 2>&1 || {
      echo "ERROR: mongorestore is not present in this pod; set MONGODB_POD to a pod that has the database tools." >&2
      exit 1
    }
    if [ "$drop" = yes ]; then
      if [ -n "$rs" ]; then
        mongorestore --archive --host "$hosts" --username "$user" --password "$pass" \
          --authenticationDatabase "$auth_db" --db "$db" --replicaSet "$rs" --drop
      else
        mongorestore --archive --host "$hosts" --username "$user" --password "$pass" \
          --authenticationDatabase "$auth_db" --db "$db" --drop
      fi
    else
      if [ -n "$rs" ]; then
        mongorestore --archive --host "$hosts" --username "$user" --password "$pass" \
          --authenticationDatabase "$auth_db" --db "$db" --replicaSet "$rs"
      else
        mongorestore --archive --host "$hosts" --username "$user" --password "$pass" \
          --authenticationDatabase "$auth_db" --db "$db"
      fi
    fi
  ' < "$work_dir/mongodb.archive"

printf 'INFO: importing RabbitMQ definitions...\n'
if kube exec -n "$NAMESPACE" "$RABBITMQ_POD" -- sh -c 'command -v curl >/dev/null 2>&1'; then
  kube exec -i -n "$NAMESPACE" "$RABBITMQ_POD" -- \
    env BACKUP_RMQ_USER="$rabbit_user" BACKUP_RMQ_PASS="$rabbit_password" \
    sh -c '
      set -eu
      user="$(printenv BACKUP_RMQ_USER)"
      pass="$(printenv BACKUP_RMQ_PASS)"
      curl --silent --show-error --fail --user "$user:$pass" \
        -H "content-type: application/json" -X PUT \
        --data-binary @- http://127.0.0.1:15672/api/definitions
    ' < "$work_dir/rabbitmq-definitions.json"
else
  printf 'WARN: curl is not available in the broker pod; falling back to kubectl port-forward.\n' >&2
  if ! command -v curl >/dev/null 2>&1; then
    printf 'ERROR: local curl is required for the port-forward path. Install curl.\n' >&2
    exit 1
  fi
  kube port-forward -n "$NAMESPACE" "pod/$RABBITMQ_POD" "${RABBITMQ_LOCAL_PORT}:15672" >"$pf_log" 2>&1 &
  pf_pid=$!
  pf_ready=0
  for _ in $(seq 1 20); do
    if curl --silent --fail "http://127.0.0.1:${RABBITMQ_LOCAL_PORT}/api/overview" >/dev/null 2>&1; then
      pf_ready=1
      break
    fi
    sleep 1
  done
  if [ "$pf_ready" -ne 1 ]; then
    printf 'ERROR: kubectl port-forward did not become ready. Log:\n' >&2
    sed -n '1,20p' "$pf_log" >&2
    exit 1
  fi
  curl --silent --show-error --fail \
    --user "$rabbit_user:$rabbit_password" \
    -H 'content-type: application/json' -X PUT \
    --data-binary @"$work_dir/rabbitmq-definitions.json" \
    "http://127.0.0.1:${RABBITMQ_LOCAL_PORT}/api/definitions"
  kill "$pf_pid" 2>/dev/null || true
  wait "$pf_pid" 2>/dev/null || true
  pf_pid=""
fi

printf '\nINFO: restore commands completed.\n'
printf 'Validation commands (run manually):\n'
printf '  kubectl -n %s get pods -o wide\n' "$NAMESPACE"
printf '  curl -fsS %s/healthz\n' "$APP_URL"
printf '  curl -fsS %s/readyz\n' "$APP_URL"
printf '  curl -fsS %s/products/cheapest\n' "$APP_URL"
