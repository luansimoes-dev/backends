#!/usr/bin/env bash
set -euo pipefail

service="${FAULT_SERVICE:?FAULT_SERVICE must name a compose service}"
compose_file="${COMPOSE_FILE:-experiments/docker-compose.yml}"
docker compose -f "$compose_file" kill --signal SIGKILL "$service"
