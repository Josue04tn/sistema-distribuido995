#!/usr/bin/env bash
# Back up MariaDB, MongoDB and RabbitMQ definitions from a running cluster.
# Credentials are read from the workload environment (populated from Secrets)
# with `kubectl exec ... sh -c 'printenv ...'` and are never printed by this
# script. No SOPS plaintext is written to disk by the backup itself.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: scripts/backup.sh [options]

Creates backups/<ENV>/<date>/store-catalog-<ENV>-<timestamp>.tar.gz containing:
  manifest.txt                 (no secrets)
  mariadb.sql                  (mariadb-dump, single transaction)
  mongodb.archive              (mongodump --archive)
  rabbitmq-definitions.json    (GET /api/definitions via curl in-broker)

Defaults / environment variables:
  ENV=dev                 dev or prod
  NAMESPACE=store-catalog
  OUTPUT=backups/$ENV/$(date +%F)
  KUBE_CONTEXT=            optional kubectl context
  APP_RESOURCE=deploy/application   pod/deployment that already has the
                           DB_USER, DB_PASSWORD, MONGO_*, RABBITMQ_* env vars
  MARIADB_POD, MONGODB_POD, RABBITMQ_POD   explicit pod overrides
  RABBITMQ_MANAGEMENT_URL=http://catalog-rabbitmq:15672

Options:
  -e, --env ENV        Override ENV
  -n, --namespace NS   Override NAMESPACE
  -o, --output DIR     Override OUTPUT directory
  -h, --help           Show this help and exit.

Requirements: kubectl, tar, and the respective client tools inside the pods.
This script only reads from the cluster; it does not modify live data.
EOF
}

ENV="${ENV:-dev}"
NAMESPACE="${NAMESPACE:-store-catalog}"
OUTPUT="${OUTPUT:-}"
KUBE_CONTEXT="${KUBE_CONTEXT:-}"
APP_RESOURCE="${APP_RESOURCE:-deploy/application}"
MARIADB_POD="${MARIADB_POD:-}"
MONGODB_POD="${MONGODB_POD:-}"
RABBITMQ_POD="${RABBITMQ_POD:-}"
RABBITMQ_MANAGEMENT_URL="${RABBITMQ_MANAGEMENT_URL:-http://catalog-rabbitmq:15672}"
OUTPUT="${OUTPUT:-backups/$ENV/$(date +%F)}"

while [ "$#" -gt 0 ]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    -e|--env)
      [ "$#" -ge 2 ] || { printf 'ERROR: --env needs a value\n' >&2; exit 2; }
      ENV="$2"; shift 2 ;;
    -n|--namespace)
      [ "$#" -ge 2 ] || { printf 'ERROR: --namespace needs a value\n' >&2; exit 2; }
      NAMESPACE="$2"; shift 2 ;;
    -o|--output)
      [ "$#" -ge 2 ] || { printf 'ERROR: --output needs a value\n' >&2; exit 2; }
      OUTPUT="$2"; shift 2 ;;
    *) printf 'ERROR: unknown argument: %s\n\n' "$1" >&2; usage >&2; exit 2 ;;
  esac
done

case "$ENV" in
  dev|prod) ;;
  *) printf 'ERROR: ENV must be "dev" or "prod" (got: %s)\n' "$ENV" >&2; exit 2 ;;
esac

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

# Read one variable from the application container (populated from Secrets).
# printenv is executed remotely; the value is stored locally but never echoed.
read_from_app() {
  kube exec -n "$NAMESPACE" "$APP_RESOURCE" -- sh -c 'printenv "$1"' sh "$1"
}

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

printf 'INFO: ENV=%s NAMESPACE=%s OUTPUT=%s\n' "$ENV" "$NAMESPACE" "$OUTPUT"
printf 'INFO: source pods: mariadb=%s mongodb=%s rabbitmq=%s\n' "$MARIADB_POD" "$MONGODB_POD" "$RABBITMQ_POD"

mkdir -p "$OUTPUT"

work_dir="$(mktemp -d "${TMPDIR:-/tmp}/store-backup.XXXXXX")"
backup_files=(
  "$work_dir/manifest.txt"
  "$work_dir/mariadb.sql"
  "$work_dir/mongodb.archive"
  "$work_dir/rabbitmq-definitions.json"
)
cleanup() {
  for file in "${backup_files[@]}"; do
    rm -f "$file"
  done
  rmdir "$work_dir" 2>/dev/null || true
}
trap cleanup EXIT

# Credentials: sourced from the running app pod's environment (Secret-backed).
mariadb_user="$(read_from_app DB_USER)"
mariadb_password="$(read_from_app DB_PASSWORD)"
db_name="$(read_from_app DB_NAME || true)"
db_name="${db_name:-store}"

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

printf 'INFO: dumping MariaDB database "%s"...\n' "$db_name"
kube exec -n "$NAMESPACE" "$MARIADB_POD" -- \
  env BACKUP_DB_USER="$mariadb_user" BACKUP_DB_PASSWORD="$mariadb_password" BACKUP_DB_NAME="$db_name" \
  sh -c '
    set -eu
    user="$(printenv BACKUP_DB_USER)"
    pass="$(printenv BACKUP_DB_PASSWORD)"
    db="$(printenv BACKUP_DB_NAME)"
    command -v mariadb-dump >/dev/null 2>&1 || {
      echo "ERROR: mariadb-dump is not present in this pod; set MARIADB_POD to a pod that has it." >&2
      exit 1
    }
    MYSQL_PWD="$pass" mariadb-dump --user="$user" --single-transaction --routines --triggers --databases "$db"
  ' > "$work_dir/mariadb.sql"

printf 'INFO: dumping MongoDB database "%s"...\n' "$mongo_db"
kube exec -n "$NAMESPACE" "$MONGODB_POD" -- \
  env BACKUP_MONGO_HOSTS="$mongo_hosts" BACKUP_MONGO_USER="$mongo_user" \
      BACKUP_MONGO_PASSWORD="$mongo_password" BACKUP_MONGO_AUTH_SOURCE="$mongo_auth_source" \
      BACKUP_MONGO_DB="$mongo_db" BACKUP_MONGO_REPLICA_SET="$mongo_replica_set" \
  sh -c '
    set -eu
    hosts="$(printenv BACKUP_MONGO_HOSTS)"
    user="$(printenv BACKUP_MONGO_USER)"
    pass="$(printenv BACKUP_MONGO_PASSWORD)"
    auth_db="$(printenv BACKUP_MONGO_AUTH_SOURCE)"
    db="$(printenv BACKUP_MONGO_DB)"
    rs="$(printenv BACKUP_MONGO_REPLICA_SET || true)"
    command -v mongodump >/dev/null 2>&1 || {
      echo "ERROR: mongodump is not present in this pod; set MONGODB_POD to a pod that has the database tools." >&2
      exit 1
    }
    if [ -n "$rs" ]; then
      mongodump --host "$hosts" --username "$user" --password "$pass" \
        --authenticationDatabase "$auth_db" --db "$db" --replicaSet "$rs" --archive
    else
      mongodump --host "$hosts" --username "$user" --password "$pass" \
        --authenticationDatabase "$auth_db" --db "$db" --archive
    fi
  ' > "$work_dir/mongodb.archive"

printf 'INFO: exporting RabbitMQ definitions...\n'
kube exec -n "$NAMESPACE" "$RABBITMQ_POD" -- \
  env BACKUP_RMQ_URL="$RABBITMQ_MANAGEMENT_URL" BACKUP_RMQ_USER="$rabbit_user" BACKUP_RMQ_PASS="$rabbit_password" \
  sh -c '
    set -eu
    url="$(printenv BACKUP_RMQ_URL)"
    user="$(printenv BACKUP_RMQ_USER)"
    pass="$(printenv BACKUP_RMQ_PASS)"
    command -v curl >/dev/null 2>&1 || {
      echo "ERROR: curl is not present in this pod; enable rabbitmq_management or set RABBITMQ_POD." >&2
      exit 1
    }
    curl --silent --show-error --fail --user "$user:$pass" "$url/api/definitions"
  ' > "$work_dir/rabbitmq-definitions.json"

{
  printf '# Store catalog backup manifest (no secrets)\n'
  printf 'created_at=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  printf 'env=%s\n' "$ENV"
  printf 'namespace=%s\n' "$NAMESPACE"
  printf 'mariadb_pod=%s\n' "$MARIADB_POD"
  printf 'mongodb_pod=%s\n' "$MONGODB_POD"
  printf 'rabbitmq_pod=%s\n' "$RABBITMQ_POD"
  printf 'files=manifest.txt,mariadb.sql,mongodb.archive,rabbitmq-definitions.json\n'
} > "$work_dir/manifest.txt"

archive_path="$OUTPUT/store-catalog-${ENV}-$(date +%Y%m%dT%H%M%S).tar.gz"
tar -czf "$archive_path" -C "$work_dir" \
  manifest.txt mariadb.sql mongodb.archive rabbitmq-definitions.json

printf 'INFO: backup archive created: %s\n' "$archive_path"
printf 'INFO: contents: manifest.txt, mariadb.sql, mongodb.archive, rabbitmq-definitions.json\n'
