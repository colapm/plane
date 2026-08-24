#!/usr/bin/env bash
# Bring Plane's backend datastore to a usable state.
#
# Shared by .niteshift/setup and .niteshift/resume: a resume can hand back a
# sandbox whose Docker volumes were rebuilt, so migrations, the instance
# registration and the seeded development user all have to be reapplied. Every
# step here is idempotent and finite.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$REPO_ROOT"

COMPOSE=(docker compose -f docker-compose-local.yml -f .niteshift/files/docker-compose.override.yml)
API_DIR="$REPO_ROOT/apps/api"
PY="$API_DIR/.venv/bin/python"

log() { printf '\n==> %s\n' "$*"; }

# Retry a command until it succeeds or the attempt budget runs out.
retry_until() {
  local attempts=$1 delay=$2
  shift 2
  local i
  for ((i = 1; i <= attempts; i++)); do
    if "$@" >/dev/null 2>&1; then
      return 0
    fi
    sleep "$delay"
  done
  echo "timed out waiting for: $*" >&2
  return 1
}

log "Starting infrastructure containers"
# `infra` is declared in .niteshift/services.yaml; starting it here means setup
# and the supervisor share a single Compose stack instead of racing two copies.
ns services start infra

log "Waiting for Postgres, Valkey, RabbitMQ and MinIO"
retry_until 60 2 "${COMPOSE[@]}" exec -T plane-db pg_isready -U plane -d plane
retry_until 60 2 "${COMPOSE[@]}" exec -T plane-redis valkey-cli ping
retry_until 60 2 curl -sf http://localhost:9000/minio/health/live

log "Applying database migrations"
(
  cd "$API_DIR"
  set -a
  # shellcheck source=/dev/null
  . ./.env
  set +a

  # RabbitMQ answers `rabbitmq-diagnostics ping` well before it accepts AMQP
  # logins on the seeded vhost, so wait the way Celery connects instead.
  retry_until 90 2 "$PY" "$REPO_ROOT/.niteshift/files/wait_for_broker.py"

  "$PY" manage.py migrate --settings=plane.settings.local

  # Mirrors bin/docker-entrypoint-api-local.sh: register the instance, load the
  # instance configuration and make sure the uploads bucket exists.
  MACHINE_SIGNATURE="$(printf 'niteshift-%s' "$(hostname)" | sha256sum | awk '{print $1}')"
  export MACHINE_SIGNATURE
  "$PY" manage.py register_instance "$MACHINE_SIGNATURE"
  "$PY" manage.py configure_instance
  "$PY" manage.py create_bucket
  "$PY" manage.py clear_cache
)

log "Starting the API"
ns services start api
retry_until 60 2 curl -sf http://localhost:8000/api/instances/

log "Seeding the development instance admin"
"$REPO_ROOT/.niteshift/files/seed-dev-user.sh"

log "Backend bootstrap complete"
