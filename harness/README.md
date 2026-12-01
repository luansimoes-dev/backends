# Shogi experimental harness

Runtime-agnostic Go harness for `shogi.v1.ShogiService`.

```sh
make proto
make test
make build
./harness --target localhost:50051 --scenario smoke --out results
```

The harness uses only gRPC for application interaction. Fault commands are explicit
user-provided commands; no runtime-specific assumptions are embedded. `--targets`
accepts a comma-separated list and routes requests round-robin.
