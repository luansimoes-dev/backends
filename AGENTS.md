# AGENTS.md — Fase 4: Backend Distribuído de Shogi na JVM (Java 21 + Apache Pekko)

## 1. Contexto e Objetivo do Projeto
Este repositório implementa um benchmark científico comparando sistemas distribuídos através de um backend idêntico de Shogi em três runtimes:
1. **Elixir/OTP (`backends/elixir_headless/`):** Baseline de referência já concluído e validado contra todos os 14 golden tests (`G01`–`G14`).
2. **JVM / Apache Pekko (`backends/pekko_cluster/`):** Alvo desta fase (Java 21, Typed Actors, Cluster Sharding, Persistence JDBC no PostgreSQL, Pekko gRPC). *(Nota: Apache Pekko é o fork open-source Apache 2.0 do Akka, mantendo exatamente o mesmo modelo de atores e cluster sharding sem restrições de licença comercial).*
3. **Microsoft Orleans (.NET):** Fase 5.

**Objetivo desta fase:** Implementar `backends/pekko_cluster/` preservando **100% de equivalência funcional e externa** com o baseline Elixir, expondo exatamente o mesmo contrato gRPC (`shogi.proto`) e passando nos 14 golden tests executados pelo harness em Go (`harness/`).

---

## 2. Mapa de Arquivos de Referência (Leitura Obrigatória antes de Codificar)
Antes de escrever código, inspecione os seguintes artefatos do repositório:
- **Contrato gRPC/Protobuf congelado:** `benchmark/benchmark/contract/proto/shogi.proto` (já inclui `CreateGameRequest.seed_state` e `MoveRecord.request_id`).
- **Golden Tests (G01–G14):** `benchmark/benchmark/golden/manifest.json` e `benchmark/benchmark/golden/scenarios/G01_*.json` até `G14_*.json`.
- **Implementação de Referência (Elixir):**
  - `backends/elixir_headless/lib/shogi/game/board.ex`, `rules.ex`, `time_control.ex` (regras exatas de movimentação, captura, drop, promoção opcional/obrigatória, xeque e xeque-mate).
  - `backends/elixir_headless/lib/shogi/grpc/service.ex` e `mapper.ex` (mapeamento exato de coordenadas, enums, códigos de erro e `seed_state`).
  - `backends/elixir_headless/lib/shogi/game/server.ex` (ordem de validação de idempotência, status, `expected_version` e persistência).
- **Harness de Validação (Go):** `harness/` (binário de teste usado para validar os 14 golden tests e os 5 cenários de carga/falha).

---

## 3. Arquitetura Idiomática Obrigatória (`backends/pekko_cluster/`)

### 3.1 Stack Tecnológica e Build
- **Linguagem:** Java 21 (usar `records`, `sealed interfaces` e pattern matching para comandos, eventos e estado imutável).
- **Build Tool:** Gradle (Kotlin DSL ou Groovy) com plugins:
  - `org.apache.pekko.grpc.gradle` (ou `com.google.protobuf` + `pekko-grpc`) para gerar stubs Java diretamente de `benchmark/benchmark/contract/proto/shogi.proto`.
  - Dependências principais: `pekko-actor-typed`, `pekko-cluster-typed`, `pekko-cluster-sharding-typed`, `pekko-persistence-typed`, `pekko-persistence-jdbc`, `pekko-discovery`, `postgresql`, `hikaricp`, `jackson-databind` e `slf4j`/`logback`.

### 3.2 Modelo de Concorrência: Cluster Sharding
- **Cada partida = 1 Entity Actor (`GameEntity`):**
  - Identificado por `entityId = gameId`.
  - Registrado via `ClusterSharding.get(system).init(Entity.of(GameEntity.ENTITY_TYPE_KEY, ctx -> GameEntity.create(ctx.getEntityId())))`.
  - O `ClusterSharding` garante unicidade global da partida no cluster e roteamento transparente de qualquer nó gRPC para o nó detentor do shard.
- **Passivation e Reidratação:**
  - Configurar passivação automática para partidas inativas/encerradas (`pekko.cluster.sharding.passivate-idle-entity-after`).
  - Se um comando (`GetState`, `Reconnect`, `Move`, `Drop`, `Resign`, `GetHistory`) chegar após passivação, crash de nó ou rebalanceamento de shard, o `GameEntity` deve reidratar automaticamente seu estado completo (incluindo `version`, histórico com `request_id`s e tabuleiro) a partir do PostgreSQL antes de processar o comando.

### 3.3 Engine Pura de Shogi (`com.shogi.pekko.engine`)
- Implementar `Board`, `Rules`, `Piece`, `Position` e `TimeControl` como classes/records **totalmente imutáveis e livres de dependências do Pekko/gRPC**.
- Espelhar fielmente as regras validadas no Elixir (`G01`–`G14`), incluindo:
  - Convenção exata de coordenadas (`file`/`rank`) definida nos JSONs dos golden tests.
  - Promoção opcional vs. obrigatória (ex: peão/lança na última fileira, cavalo nas duas últimas).
  - Regras de *Drop* (peão na mesma coluna / *nifu*, casa sem movimento futuro, *uchifuzume* se aplicável conforme `rules.ex`).
  - Detecção de xeque e xeque-mate (`G11_checkmate`).

### 3.4 Pipeline de Execução no `GameEntity` (Invariantes Críticas)
Todo comando mutável (`CreateGame`, `JoinGame`, `Move`, `Drop`, `Resign`) recebido pelo ator deve seguir estritamente esta ordem:
1. **Idempotência (`request_id`):** Verificar se `request_id` já foi processado nesta partida (consultando o histórico/mapa de requisições persistido). Se já existir, devolver imediatamente a resposta original em cache sem alterar o estado ou incrementar `version` (`G14_duplicate_request`).
2. **Estado da Partida:**
   - Para `CreateGame`: rejeitar se a partida já foi inicializada (exceto se for replay idempotente do mesmo `request_id`). Se `seed_state` estiver presente, hidratar o estado inicial exatamente a partir dele (`G06`–`G09`, `G11`).
   - Para `Move`, `Drop`, `Resign`: rejeitar se `status == FINISHED` (`G12_move_after_finish`).
   - Para `JoinGame`: rejeitar se ambos os assentos já estiverem preenchidos.
3. **Versionamento Otimista (`expected_version`):**
   - Comparar `cmd.expectedVersion()` com `state.version()`. Se diferentes, retornar erro padronizado de conflito de versão (`G13_version_conflict`).
4. **Autorização e Turno (`player_id`):**
   - Validar se `player_id` pertence à partida e se é o turno correto (`G05_wrong_turn`).
5. **Validação de Regra na Engine Pura:**
   - Executar o lance/drop/desistência na engine pura. Se ilegal, responder erro sem persistir nem alterar `version` (`G04_illegal_move`).
6. **Persistência Transacional antes do ACK:**
   - Persistir o evento/novo snapshot e o `request_id` no PostgreSQL (via `EventSourcedBehavior` com `pekko-persistence-jdbc` ou repositório JDBC transacional) **antes** de responder ao `replyTo` do gRPC.
   - Incrementar `version` em `+1`, registrar o `MoveRecord` com `request_id` no histórico e enviar a resposta gRPC.

---

## 4. Configuração de Cluster e Split-Brain (`application.conf`)
Para suportar os cenários experimentais 3 (`fail_stop`), 4 (`split_brain`) e 5 (`runtime_crash`) do harness:
- Configurar `pekko.actor.provider = "cluster"`.
- Permitir configuração dinâmica via variáveis de ambiente (`CLUSTER_NODE_HOST`, `CLUSTER_NODE_PORT`, `GRPC_PORT`, `CLUSTER_SEED_NODES`, `DATABASE_URL`).
- Configurar o **Split-Brain Resolver (SBR)** nativo do Pekko (`pekko.cluster.downing-provider-class = "org.apache.pekko.cluster.sbr.SplitBrainResolverProvider"`) com estratégia `keep-majority` (ou `static-quorum` configurável) e `stable-after = 5s` (documentado no README do backend para análise científica).
- Usar banco de dados PostgreSQL isolado (ex: `shogi_pekko`) com tabelas geradas automaticamente ou via migration SQL no startup.

---

## 5. Critérios de Aceite e Validação
A Fase 4 só é considerada concluída quando:
1. **Build e Testes Unitários:** `./gradlew test` compila e passa nos testes unitários da engine pura (`Board`, `Rules`) e testes de ator (`ActorTestKit`).
2. **14/14 Golden Tests via Harness Go:** Com o servidor Pekko e o PostgreSQL em execução, rodar o harness oficial:
   ```bash
   ./harness/harness \
     --backend pekko_cluster \
     --target localhost:50052 \
     --scenario golden \
     --golden-root benchmark/benchmark/golden \
     --out /tmp/pekko-golden-results
