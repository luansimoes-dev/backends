# AGENTS.md — Fase 6: Automação Experimental e Análise Científica (`experiments/` e `analysis/`)

## 1. Contexto e Objetivo
Os três backends distribuídos de Shogi e o harness experimental em Go já estão implementados e validados contra os 14 golden tests (`G01`–`G14`):
1. `backends/elixir_headless/` (Elixir/OTP)
2. `backends/pekko_cluster/` (JVM / Apache Pekko)
3. `backends/orleans_cluster/` (.NET / Microsoft Orleans)
4. `harness/` (Gerador de carga, injetor de falhas e coletor de métricas em Go)

**Objetivo desta fase:** Construir a infraestrutura de execução controlada e análise estatística em `experiments/` e `analysis/` para executar toda a matriz experimental sob condições idênticas de infraestrutura, consolidar os artefatos (`summary.json`, `requests.csv`, `events.jsonl`, `resources.csv`) e gerar tabelas comparativas e gráficos prontos para publicação científica.

---

## 2. Estrutura de Diretórios a Criar

- `experiments/`
  - `docker-compose.yml` (ou perfis separados `compose.elixir.yml`, `compose.pekko.yml`, `compose.orleans.yml` + `compose.postgres.yml`) com **limites rígidos e idênticos de CPU e memória** por nó e rede interna isolada.
  - `run_matrix.py` (ou `run_matrix.sh`): Orquestrador automatizado que executa a matriz `3 runtimes × 5 cenários × N repetições`, aplicando limpeza de banco, aquecimento (warmup), coleta de manifesto do ambiente e armazenamento organizado em `results/<runtime>/<scenario>/run_<id>/`.
  - `fault_hooks/`: Scripts auxiliares padronizados invocados pelo harness (`kill_node.sh`, `partition_network.sh`, `heal_network.sh`, `crash_runtime.sh`, `restart_runtime.sh`) funcionando sobre os containers/processos do cluster.
- `analysis/`
  - `requirements.txt` (`pandas`, `numpy`, `scipy`, `matplotlib`, `seaborn`).
  - `aggregate.py`: Lê todas as execuções em `results/`, valida completude dos arquivos e gera tabelas consolidadas em CSV e Markdown/LaTeX (`tables/`).
  - `stats.py`: Calcula média, desvio padrão, mediana (P50), P95, P99, intervalo de confiança de 95% e testes não-paramétricos de significância (**Kruskal-Wallis** e **Mann-Whitney U** pareado entre os três runtimes).
  - `plots.py`: Gera gráficos de alta resolução (PNG 300 DPI e PDF vetorial) em `figures/` prontos para inclusão no artigo.

---

## 3. Requisitos de Rigor Experimental (`experiments/`)

### 3.1 Paridade de Infraestrutura
- Cada backend deve rodar com **3 nós/silos** (`node-1`, `node-2`, `node-3`) + **1 instância dedicada do PostgreSQL**.
- Aplicar limites idênticos de recursos em todos os 3 runtimes (ex: `cpus: "1.5"` e `mem_limit: 1536m` por nó, configuráveis via variáveis de ambiente `NODE_CPUS` e `NODE_MEM`).
- Garantir que o PostgreSQL seja resetado (`DROP DATABASE` / `CREATE DATABASE` + migrations) antes de cada execução para evitar degradação por crescimento acumulado de tabelas/índices.

### 3.2 Protocolo de Execução Automatizado (`run_matrix.py`)
Para cada combinação `(runtime, scenario, repetition)`:
1. **Ambiente limpo:** Derrubar containers anteriores, recriar o banco de dados do runtime e subir os 3 nós do cluster.
2. **Healthcheck e Convergência Inicial:** Aguardar até que os 3 endpoints gRPC respondam ao `Ping` e o cluster esteja formado.
3. **Warmup obrigatório:** Executar uma carga curta de aquecimento (descartada das métricas) para aquecer JIT (JVM/Pekko e .NET/Orleans) e pools de conexão.
4. **Execução oficial via Harness:** Invocar `./harness/harness` apontando para os 3 nós (`--targets ...`), passando os hooks de falha correspondentes (`--fault-cmd`, `--heal-cmd`, `--recover-cmd`) e salvando a saída em `results/<runtime>/<scenario>/run_<01..N>/`.
5. **Manifesto de Reprodutibilidade (`environment.json`):** Salvar junto aos resultados: versões exatas do SO/kernel, Elixir/OTP, JDK/Pekko, .NET/Orleans, PostgreSQL, parâmetros de GC, timeouts de cluster/Split-Brain e limites de CPU/RAM aplicados.
6. **Ordem intercalada:** Alternar a ordem dos runtimes entre repetições (ex: `Elixir -> Pekko -> Orleans`, depois `Pekko -> Orleans -> Elixir`) para mitigar viés térmico ou de ruído do host.

---

## 4. Requisitos do Pipeline de Análise (`analysis/`)

### 4.1 Tabelas Consolidadas (`tables/`)
Gerar tabelas comparativas formatadas tanto em `.csv` quanto em `.tex` (LaTeX `booktabs`) cobrindo:
- **Tabela 1 — Desempenho em Regime Normal e Pico (`normal` e `thundering_herd`):**
  - Throughput (ops/s), Latência P50, P95 e P99 (ms), Tempo total de inicialização das 1.000 partidas (ms), Pico de RSS Memory (MB) e CPU média (%).
- **Tabela 2 — Resiliência, Recuperação e Consistência (`fail_stop`, `split_brain` e `runtime_crash`):**
  - `affected_games_count`, `recovery_time_ms` (P50, P95, Máx), `runtime_boot_time_ms`, `membership_convergence_ms`, `message_loss_count`, `duplicate_processing_count` e `state_conflicts_detected`.
- **Tabela 3 — Significância Estatística:**
  - Valores-$p$ dos testes Kruskal-Wallis e Mann-Whitney U comparando os pares `(Elixir vs Pekko)`, `(Elixir vs Orleans)` e `(Pekko vs Orleans)` para Latência P99 e Tempo de Recuperação.

### 4.2 Gráficos Científicos (`figures/`)
Gerar gráficos limpos, com legendas legíveis e paleta daltônica (*colorblind-safe*):
1. `fig1_latency_comparison`: Boxplot + jitter (ou violin plot) das latências P50, P95 e P99 por runtime nos cenários `normal` e `thundering_herd`.
2. `fig2_thundering_herd_resources`: Série temporal (extraída de `resources.csv`) mostrando consumo de memória RAM (MB) e CPU (%) durante o pico de 1.000 partidas simultâneas.
3. `fig3_fail_stop_recovery`: Distribuição do `Recovery Time` por partida e linha do tempo de throughput/erros antes, durante e após o `SIGKILL` de um nó (`fail_stop`).
4. `fig4_split_brain_behavior`: Linha do tempo comparando disponibilidade durante a partição e `Membership Convergence Time` após a cura (`split_brain`).
5. `fig5_runtime_crash_rehydration`: Comparação entre tempo de boot do runtime e tempo total de reidratação de estado a partir do PostgreSQL (`runtime_crash`).

---

## 5. Critérios de Aceite
1. `experiments/run_matrix.py --dry-run` e um smoke test completo (`--repetitions 1 --games 50`) executam os 3 backends nos 5 cenários sem intervenção manual.
2. `analysis/aggregate.py`, `analysis/stats.py` e `analysis/plots.py` processam a pasta `results/` sem erros, gerando todas as tabelas `.csv`/`.tex` e figuras `.png`/`.pdf`.
3. Nenhum arquivo de contrato (`shogi.proto`) ou golden test é modificado.
