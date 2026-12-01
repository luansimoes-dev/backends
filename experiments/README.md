# Controlled experiment runner

`run_matrix.py` runs the five harness scenarios for Elixir, Pekko, and Orleans,
with a fresh runtime database and three containers per backend for every run.
Compose applies the same `NODE_CPUS` and `NODE_MEM` limits to every backend
node. PostgreSQL runs as a separate service on an isolated Compose network.
Each run gets a private, project-scoped bridge network; only gRPC node ports
are published, bound to host loopback, while PostgreSQL and cluster ports stay
unpublished. The network is a regular private bridge (rather than Docker's
`internal: true`, which suppresses host-published gRPC ports); it does not join
other Compose projects.

The runner records the host/kernel, image and runtime versions, startup/readiness
times, GC settings, cluster configuration, and resource samples in each
`environment.json` and `resources.csv`. Its initial warmup is a separate
thundering-herd harness invocation whose output is discarded. Runtime run order
rotates on each repetition.

Each cluster's first node starts alone to initialize its database schema before
the other nodes start. The runner waits for all endpoint Pings, then waits for
Pekko's three members to report `Up` before sending workloads. Elixir and
Orleans expose no equivalent cluster-membership readiness signal, so their
manifest reports endpoint-Ping convergence instead.

Usage:

```sh
python3 experiments/run_matrix.py --dry-run
python3 experiments/run_matrix.py --repetitions 1 --games 50
```

`POSTGRES_USER`, `POSTGRES_PASSWORD`, `NODE_CPUS`, `NODE_MEM`, and per-node
host-port variables in `docker-compose.yml` are configurable. The database is
dropped and recreated before each run. The Elixir migration is applied from the
backend's checked-in Ecto migrations; Pekko and Orleans create their tables
when their applications start.

The infrastructure does not claim that every existing backend implements
three-node membership. Pekko has configured seed nodes and cluster sharding.
The current Elixir application uses a process-local Registry, and Orleans
currently calls `UseLocalhostClustering`; these implementations do not provide
cross-container game-state membership as currently written. The runner still
checks gRPC `Ping` on each endpoint and runs the requested scenarios, but
cross-node state and convergence measurements for those backends must be
interpreted in light of this limitation. `resources.csv` samples container
RSS and CPU once per second; these are Docker-reported measurements, not
in-process GC counters.
