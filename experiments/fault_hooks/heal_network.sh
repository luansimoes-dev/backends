#!/usr/bin/env bash
set -euo pipefail

service="${FAULT_SERVICE:?FAULT_SERVICE must name a compose service}"
network="${EXPERIMENT_NETWORK:?EXPERIMENT_NETWORK must name the isolated experiment network}"
compose_file="${COMPOSE_FILE:-experiments/docker-compose.yml}"
container="$(docker compose -f "$compose_file" ps -aq "$service")"
test -n "$container"
docker network connect --alias "$service" "$network" "$container"
