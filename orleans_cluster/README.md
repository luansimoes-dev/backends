# Shogi Orleans Backend

Microsoft Orleans/.NET implementation of the frozen `shogi.v1.ShogiService` contract.

## Run and test

```sh
dotnet test ../orleans_cluster.tests/orleans_cluster.tests.csproj
dotnet run --project orleans_cluster.csproj
```

The gRPC listener uses `GRPC_PORT` (default `50052`). Orleans uses localhost clustering
with configurable `ORLEANS_SILO_PORT` and `ORLEANS_GATEWAY_PORT`; `ORLEANS_CLUSTER_ID`
and `ORLEANS_SERVICE_ID` identify the cluster. `DATABASE_URL` can override the
PostgreSQL connection string used for game snapshots and idempotency records.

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
