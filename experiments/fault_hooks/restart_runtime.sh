#!/usr/bin/env bash
set -euo pipefail

service="${FAULT_SERVICE:?FAULT_SERVICE must name a compose service}"
compose_file="${COMPOSE_FILE:-experiments/docker-compose.yml}"
target="${FAULT_TARGET:?FAULT_TARGET must be the restarted node gRPC target}"
harness="${HARNESS_BIN:?HARNESS_BIN must point to the Go harness}"
started_ms="$(date +%s%3N)"
docker compose -f "$compose_file" start "$service"
deadline=$((SECONDS + ${FAULT_READY_TIMEOUT_SECONDS:-180}))
until "$harness" --healthcheck --target "$target" >/dev/null 2>&1; do
  if (( SECONDS >= deadline )); then
    echo "Timed out waiting for $service Ping at $target" >&2
    exit 1
  fi
  sleep 0.2
done
finished_ms="$(date +%s%3N)"
if [[ -n "${FAULT_METRICS_FILE:-}" ]]; then
  printf '%s\n' "$((finished_ms - started_ms))" > "$FAULT_METRICS_FILE"
fi
