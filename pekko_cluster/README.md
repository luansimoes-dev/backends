# Pekko Cluster Shogi Backend

Java 21 / Apache Pekko implementation of the benchmark gRPC contract.

## Run

```bash
./gradlew run
```

Configuration:

- `GRPC_PORT` (default `50052`)
- `CLUSTER_NODE_HOST` (default `127.0.0.1`)
- `CLUSTER_NODE_PORT` (default `2551`)
- `CLUSTER_SEED_NODES` (Pekko seed-node config list)
- `DATABASE_URL` (default `jdbc:postgresql://localhost:5432/shogi_pekko`)
- `DB_USER` (default `postgres`)
- `DB_PASSWORD` (default `postgres`)

The cluster uses the native Pekko Split-Brain Resolver with `keep-majority`
and `stable-after = 5 s`. If PostgreSQL is unavailable, the repository logs a
warning and uses an in-memory fallback so local tests can start.
