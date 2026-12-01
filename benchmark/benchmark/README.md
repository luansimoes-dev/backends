# Shogi distributed-runtime benchmark — Phase 1

This package contains the original Phoenix/Elixir project (copied without `deps/`, `.git/`, build output or node modules) and the first draft of the cross-runtime contract and golden vectors. The uploaded source archive is not modified.

## Phase 1 contents

- `contract/proto/shogi.proto`: gRPC API and canonical messages.
- `contract/schemas/`: JSON schemas for request envelope and canonical state.
- `golden/manifest.json`: canonicalization, versioning and idempotency rules.
- `golden/boards/initial-board.json`: exact initial 9×9 position derived from `Shogi.Game.Board.new/0`.
- `golden/scenarios/`: 14 deterministic test vectors based on the existing source and tests.

## Important compatibility notes

1. Existing source currently has no public state `version` and no `request_id` deduplication. Both are explicit additions to the benchmark contract.
2. Version starts at 0 and increments for every successful state transition, including player joins. The current `move_count` is a separate counter and does not count joins.
3. `seed_state` appears only in test setup for custom board positions. It is not a production RPC.
4. Clocks are excluded from exact golden comparisons because the current runtime uses monotonic wall time. Golden tests should use frozen/disabled clocks; real clocks belong in load tests.
5. The existing rules code explicitly leaves uchifuzume (pawn-drop mate) as a TODO. All three engines must preserve that behavior until a separately versioned rules change is agreed.
6. The checkmate fixture is copied from `test/shogi/game/server_test.exs`.
7. The JSON fixtures are test vectors, not an executable conformance runner yet. The next incremental step is to implement the Elixir headless adapter and runner, then validate each vector against the source engine.

## Contract conventions

- Coordinates are zero-based: row/column 0 through 8; origin is the top-left corner.
- Board squares serialize in ascending `(row, col)` order.
- Hand piece multiplicity is significant; order is not.
- `request_id` is unique within a game. A duplicate returns the original result without reapplying the command.
- A stale `expected_version` returns `VERSION_CONFLICT` before game-rule validation.
- Application errors are carried in `GameResponse.error`; gRPC status codes are reserved for transport/infrastructure failures.
- Public state must not expose PIDs, ActorRefs, Grain IDs, node IDs or runtime-specific fields.

## Known error mapping from the source

The current GenServer uses `:game_not_started`, `:game_finished`, `:side_taken`, `:already_joined`, `:not_your_turn`, `:invalid_move`, `:invalid_drop`, `:not_a_player`, `:game_already_finished` and `:cannot_resign`. The protobuf enum also reserves `VERSION_CONFLICT`, `DUPLICATE_REQUEST`, `GAME_NOT_FOUND`, `INVALID_TIME_CONTROL`, `INTERNAL_ERROR` and `UNAVAILABLE` for adapter/transport behavior.
