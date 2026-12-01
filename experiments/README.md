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
single-game smoke invocation whose output is discarded. Runtime run order
rotates on each repetition.

Each cluster's first node starts alone to initialize its database schema before
the other nodes start. The runner waits for all endpoint Pings and for each
runtime's actual membership convergence before sending workloads: Pekko member
logs, both Horde registry and dynamic-supervisor membership for Elixir, and
three active ADO.NET membership rows for Orleans.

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

Elixir nodes use long Erlang names, a shared configurable cookie, EPMD and a
fixed distribution port range; `CLUSTER_HOSTS` configures `libcluster`, while
Horde provides distributed game registration and supervision. Orleans silos
use ADO.NET PostgreSQL membership, shared cluster/service IDs, and advertise
their Docker IPv4 addresses while listening on all interfaces. Its official
PostgreSQL schema scripts are embedded and applied once under a PostgreSQL
advisory lock before each silo starts. The split-brain hook disconnects a node
from the whole private Compose network, isolating its gRPC, EPMD/distribution,
or silo traffic together; healing reattaches it with its service alias.
`resources.csv` samples container RSS and CPU once per second; these are
Docker-reported measurements, not in-process GC counters.
