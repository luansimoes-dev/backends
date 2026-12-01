# Shogi Headless

Backend OTP puro para o contrato em `priv/proto/shogi.proto`. Não depende de Phoenix,
LiveView, endpoint HTTP ou assets.

## Execução

```sh
mix deps.get
mix ecto.create
mix ecto.migrate
mix run --no-halt
```

`DATABASE_URL` configura o PostgreSQL e `GRPC_PORT` configura a porta (padrão `50051`).

O estado de cada partida vive em `Shogi.Game.Server`, registrado por `game_id` em
`Shogi.GameRegistry`. Comandos passam pelo boundary transacional de
`Shogi.Persistence`; a deduplicação é indexada por `{game_id, request_id}` e o
snapshot canônico é ordenado pelo `Shogi.Grpc.Mapper`.

A geração do contrato deve ser executada com o plugin `protobuf` a partir de
`priv/proto/shogi.proto`; o arquivo é mantido como fonte única do wire contract.
