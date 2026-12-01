# Shogi Orleans Backend

Microsoft Orleans/.NET implementation of the frozen `shogi.v1.ShogiService` contract.

## Run and test

```sh
dotnet test ../orleans_cluster.tests/orleans_cluster.tests.csproj
dotnet run --project orleans_cluster.csproj
```

The gRPC listener uses `GRPC_PORT` (default `50052`). Orleans uses PostgreSQL ADO.NET
clustering with `ORLEANS_SILO_PORT`, `ORLEANS_GATEWAY_PORT`, `ORLEANS_CLUSTER_ID`,
`ORLEANS_SERVICE_ID`, and `SILO_HOST`. The silo advertises the resolved IPv4 address
for `SILO_HOST` and listens on all interfaces. `DATABASE_URL` supplies the shared
PostgreSQL connection string for membership and game snapshots.

The official Orleans PostgreSQL clustering and persistence scripts are embedded from
`sql/` and applied once under an advisory lock before silo startup. The migration
marker makes startup idempotent and serializes concurrent silo initialization.

Games are Orleans grains keyed by `game_id`. Grain activation restores the latest
snapshot and request-response cache, and each committed transition is atomically
written before its gRPC response is returned. Golden scenarios freeze clocks to the
configured time control, matching the benchmark contract.

Run the official conformance suite from the repository root:

```sh
./harness/harness --backend orleans_cluster --target localhost:50052 \
  --scenario golden --golden-root benchmark/benchmark/golden \
  --out /tmp/orleans-golden-results
```
