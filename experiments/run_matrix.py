#!/usr/bin/env python3
"""Run a reproducible runtime/scenario/repetition matrix with Docker Compose."""

from __future__ import annotations

import argparse
import csv
import datetime as dt
import json
import os
import platform
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parents[1]
EXPERIMENTS = ROOT / "experiments"
COMPOSE_FILE = EXPERIMENTS / "docker-compose.yml"
RUNTIMES = ("elixir", "pekko", "orleans")
SCENARIOS = ("normal", "thundering_herd", "fail_stop", "split_brain", "runtime_crash")
NODE_SUFFIXES = ("node-1", "node-2", "node-3")
PORTS = {
    "elixir": (50051, 50061, 50062),
    "pekko": (50052, 50063, 50064),
    "orleans": (50055, 50065, 50066),
}
DB_NAMES = {"elixir": "shogi_elixir", "pekko": "shogi_pekko", "orleans": "shogi_orleans"}
SERVICES = {runtime: tuple(f"{runtime}-{suffix}" for suffix in NODE_SUFFIXES) for runtime in RUNTIMES}
HOOKS = EXPERIMENTS / "fault_hooks"
RESOURCE_HEADER = ("timestamp_ns", "target", "cpu_percent", "rss_bytes", "gc_count")


def command(args: list[str], *, env: dict[str, str], cwd: Path | None = None,
            input_text: str | None = None, check: bool = True,
            capture: bool = False) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        args,
        cwd=cwd,
        env=env,
        input=input_text,
        text=True,
        check=check,
        stdout=subprocess.PIPE if capture else None,
        stderr=subprocess.STDOUT if capture else None,
    )


def compose_args(runtime: str, project: str) -> list[str]:
    return ["docker", "compose", "--project-name", project, "--profile", runtime,
            "-f", str(COMPOSE_FILE)]


def compose_down_args(project: str) -> list[str]:
    args = ["docker", "compose", "--project-name", project]
    for runtime in RUNTIMES:
        args.extend(("--profile", runtime))
    return args + ["-f", str(COMPOSE_FILE), "down", "--remove-orphans"]


def ports_for(runtime: str, env: dict[str, str]) -> tuple[int, int, int]:
    prefix = runtime.upper()
    return tuple(int(env.get(f"{prefix}_NODE_{index}_PORT", str(port)))
                 for index, port in enumerate(PORTS[runtime], start=1))


def parse_memory(value: str) -> int:
    match = re.match(r"^\s*([0-9.]+)\s*([KMGT]?i?B)\s*$", value, re.IGNORECASE)
    if not match:
        return 0
    amount = float(match.group(1))
    unit = match.group(2).lower()
    scale = {"b": 1, "kb": 1000, "kib": 1024, "mb": 1000**2, "mib": 1024**2,
             "gb": 1000**3, "gib": 1024**3, "tb": 1000**4, "tib": 1024**4}
    return int(amount * scale[unit])


class ResourceSampler:
    def __init__(self, runtime: str, services: tuple[str, ...], project: str,
                 env: dict[str, str], interval: float = 1.0) -> None:
        self.runtime = runtime
        self.services = services
        self.project = project
        self.env = env
        self.interval = interval
        self.samples: list[dict[str, Any]] = []
        self.warnings: list[str] = []
        self._stop = threading.Event()
        self._thread = threading.Thread(target=self._sample_loop, daemon=True)

    def start(self) -> None:
        self._thread.start()

    def stop(self) -> None:
        self._stop.set()
        self._thread.join(timeout=self.interval + 5)
        if self._thread.is_alive():
            raise RuntimeError("Docker resource sampler did not stop")

    def _sample_loop(self) -> None:
        compose = compose_args(self.runtime, self.project)
        while not self._stop.is_set():
            sampled_at = time.time_ns()
            try:
                ids = []
                labels: dict[str, str] = {}
                for service in self.services:
                    result = command(compose + ["ps", "-q", service], env=self.env, capture=True)
                    container_id = result.stdout.strip()
                    if container_id:
                        ids.append(container_id)
                        labels[container_id[:12]] = service.rsplit("-", 1)[-1]
                if ids:
                    result = command(
                        ["docker", "stats", "--no-stream",
                         "--format", "{{.ID}}|{{.CPUPerc}}|{{.MemUsage}}", *ids],
                        env=self.env, check=False, capture=True,
                    )
                    if result.returncode:
                        self.warnings.append(result.stdout.strip() or "docker stats returned an error")
                    else:
                        for line in result.stdout.splitlines():
                            parts = line.split("|")
                            if len(parts) != 3:
                                continue
                            container_id, cpu, memory = parts
                            rss = parse_memory(memory.split("/", 1)[0])
                            self.samples.append({
                                "timestamp_ns": sampled_at,
                                "target": labels.get(container_id[:12], container_id[:12]),
                                "cpu_percent": float(cpu.rstrip("%").strip() or 0),
                                "rss_bytes": rss,
                                "gc_count": 0,
                            })
            except (OSError, subprocess.SubprocessError) as exc:
                self.warnings.append(str(exc))
            self._stop.wait(self.interval)


def wait_postgres(runtime: str, project: str, env: dict[str, str], timeout: float = 120) -> None:
    compose = compose_args(runtime, project)
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        result = command(compose + ["exec", "-T", f"postgres-{runtime}", "pg_isready",
                                    "-U", env["POSTGRES_USER"], "-d", "postgres"],
                         env=env, check=False, capture=True)
        if result.returncode == 0:
            return
        time.sleep(2)
    raise TimeoutError("PostgreSQL did not become ready within 120 seconds")


def reset_database(runtime: str, project: str, env: dict[str, str]) -> None:
    compose = compose_args(runtime, project)
    database = DB_NAMES[runtime]
    user = env["POSTGRES_USER"]
    command(compose + ["exec", "-T", f"postgres-{runtime}", "psql", "-v", "ON_ERROR_STOP=1",
                       "-U", user, "-d", "postgres", "-c",
                       f'DROP DATABASE IF EXISTS "{database}" WITH (FORCE)'],
            env=env)
    command(compose + ["exec", "-T", f"postgres-{runtime}", "psql", "-v", "ON_ERROR_STOP=1",
                       "-U", user, "-d", "postgres", "-c",
                       f'CREATE DATABASE "{database}" OWNER "{user}"'],
            env=env)
    if runtime == "elixir":
        command(compose + ["run", "--rm", "--build", "--no-deps", "-e", "CLUSTER_HOSTS=",
                           "elixir-node-1", "mix", "ecto.migrate"],
                env=env)


def wait_grpc_targets(runtime: str, targets: str, env: dict[str, str], harness: Path,
                      timeout: float = 180) -> float:
    deadline = time.monotonic() + timeout
    last_output = ""
    started = time.monotonic()
    while time.monotonic() < deadline:
        result = command([str(harness), "--healthcheck", "--targets", targets],
                         env=env, check=False, capture=True)
        if result.returncode == 0:
            return (time.monotonic() - started) * 1000
        last_output = result.stdout.strip()
        time.sleep(2)
    raise TimeoutError(f"{runtime} gRPC Ping did not converge: {last_output}")


def wait_grpc(runtime: str, project: str, env: dict[str, str], harness: Path,
              timeout: float = 180) -> float:
    targets = ",".join(f"127.0.0.1:{port}" for port in ports_for(runtime, env))
    return wait_grpc_targets(runtime, targets, env, harness, timeout)


def wait_pekko_membership(project: str, env: dict[str, str], started: float,
                          timeout: float = 180) -> float:
    compose = compose_args("pekko", project)
    expected = tuple(
        f"Leader is moving node [pekko://ShogiPekko@pekko-node-{index}:2551] to [Up]"
        for index in range(1, 4)
    )
    deadline = time.monotonic() + timeout
    last_output = ""
    while time.monotonic() < deadline:
        result = command(
            compose + ["logs", "--no-color", "--since", "5m", *SERVICES["pekko"]],
            env=env, check=False, capture=True,
        )
        last_output = result.stdout
        if result.returncode == 0 and all(member in last_output for member in expected):
            return (time.monotonic() - started) * 1000
        time.sleep(1)
    raise TimeoutError(f"Pekko cluster membership did not converge: {last_output[-2000:]}")


def wait_elixir_membership(project: str, env: dict[str, str], started: float,
                           timeout: float = 180) -> float:
    compose = compose_args("elixir", project)
    nodes = [f'shogi@elixir-node-{index}.shogi.internal' for index in range(1, 4)]
    node_list = "[" + ", ".join(f':"{node}"' for node in nodes) + "]"
    probe = (
        f"nodes = {node_list}; Enum.each(nodes, &Node.connect/1); "
        "registry_members = :rpc.call(hd(nodes), Horde.Cluster, :members, [Shogi.GameRegistry], 5000); "
        "supervisor_members = :rpc.call(hd(nodes), Horde.Cluster, :members, [Shogi.GameSupervisor], 5000); "
        "member_nodes = fn members -> case members do "
        "items when is_list(items) -> Enum.map(items, fn {_name, node} -> node end); "
        "_ -> [] end end; "
        "registry_nodes = member_nodes.(registry_members); "
        "supervisor_nodes = member_nodes.(supervisor_members); "
        "if Enum.all?(nodes, &(&1 in registry_nodes)) and Enum.all?(nodes, &(&1 in supervisor_nodes)), "
        "do: IO.puts(\"cluster-converged\"), "
        "else: (IO.inspect(%{registry: registry_members, supervisor: supervisor_members}); System.halt(1))"
    )
    deadline = time.monotonic() + timeout
    last_output = ""
    while time.monotonic() < deadline:
        result = command(
            compose + [
                "exec", "-T", "-e",
                "ERL_FLAGS=+S 1:1 -kernel inet_dist_listen_min 9101 inet_dist_listen_max 9101",
                "elixir-node-1", "elixir", "--name", "shogi_probe@elixir-node-1.shogi.internal",
                "--hidden", "--cookie", env["ERLANG_COOKIE"], "-e", probe,
            ],
            env=env, check=False, capture=True,
        )
        last_output = result.stdout.strip()
        if result.returncode == 0 and "cluster-converged" in last_output:
            return (time.monotonic() - started) * 1000
        time.sleep(2)
    raise TimeoutError(f"Elixir Horde membership did not converge: {last_output[-2000:]}")


def wait_orleans_membership(project: str, env: dict[str, str], started: float,
                            timeout: float = 180) -> float:
    compose = compose_args("orleans", project)
    cluster_id = env["ORLEANS_CLUSTER_ID"].replace("'", "''")
    query = (
        "SELECT COUNT(DISTINCT address || ':' || port) "
        "FROM orleansmembershiptable "
        f"WHERE deploymentid = '{cluster_id}' AND status = 3"
    )
    deadline = time.monotonic() + timeout
    last_output = ""
    while time.monotonic() < deadline:
        result = command(
            compose + [
                "exec", "-T", "postgres-orleans", "psql", "-U", env["POSTGRES_USER"],
                "-d", DB_NAMES["orleans"], "-Atqc", query,
            ],
            env=env, check=False, capture=True,
        )
        last_output = result.stdout.strip()
        if result.returncode == 0 and last_output.isdigit() and int(last_output) >= 3:
            return (time.monotonic() - started) * 1000
        time.sleep(2)
    raise TimeoutError(f"Orleans ADO.NET membership did not reach 3 active silos: {last_output}")


def runtime_version(runtime: str, service: str, project: str,
                    env: dict[str, str]) -> str:
    compose = compose_args(runtime, project)
    probes = {
        "elixir": ["elixir", "--version"],
        "pekko": ["java", "-version"],
        "orleans": ["dotnet", "--version"],
    }
    result = command(compose + ["exec", "-T", service, *probes[runtime]],
                     env=env, check=False, capture=True)
    if result.returncode:
        return f"unavailable (exit {result.returncode}): {result.stdout.strip()}"
    return result.stdout.strip()


def postgres_version(runtime: str, project: str, env: dict[str, str]) -> str:
    compose = compose_args(runtime, project)
    result = command(compose + ["exec", "-T", f"postgres-{runtime}", "psql", "-Atqc", "SHOW server_version"],
                     env=env, check=False, capture=True)
    return result.stdout.strip() if result.returncode == 0 else "unavailable"


def build_harness(binary: Path) -> None:
    command(["go", "build", "-o", str(binary), "./cmd/harness"],
            env=os.environ.copy(), cwd=ROOT / "harness")


def output_dir(root: Path, runtime: str, scenario: str, repetition: int) -> Path:
    return root / runtime / scenario / f"run_{repetition:02d}"


def print_dry_run(args: argparse.Namespace) -> None:
    for repetition in range(args.repetitions):
        order = list(RUNTIMES)
        shift = repetition % len(order)
        order = order[shift:] + order[:shift]
        for scenario in args.scenarios:
            for runtime in order:
                run_dir = output_dir(args.output, runtime, scenario, repetition + 1)
                print(f"{runtime:8} {scenario:16} repetition={repetition + 1:02d} "
                      f"games={args.games} -> {run_dir}")
                print(f"  docker compose --profile {runtime} up -d postgres-{runtime} "
                      + " ".join(SERVICES[runtime]))
                print(f"  reset database {DB_NAMES[runtime]}; gRPC Ping all 3 nodes; "
                      "discard warmup; run harness; write environment.json")
    print(f"Dry run: {len(args.scenarios) * len(RUNTIMES) * args.repetitions} runs; Docker was not invoked.")


def run_one(runtime: str, scenario: str, repetition: int, args: argparse.Namespace,
            harness: Path, env: dict[str, str], project: str) -> bool:
    compose = compose_args(runtime, project)
    services = SERVICES[runtime]
    run_dir = output_dir(args.output, runtime, scenario, repetition)
    if run_dir.exists() and not args.force:
        raise FileExistsError(f"Refusing to overwrite existing result directory: {run_dir}")
    if run_dir.exists():
        shutil.rmtree(run_dir)
    run_dir.mkdir(parents=True)

    command(compose_down_args(project), env=env, check=False)
    command(compose + ["up", "-d", f"postgres-{runtime}"], env=env)
    wait_postgres(runtime, project, env)
    reset_database(runtime, project, env)
    boot_started = time.monotonic()
    runtime_ports = ports_for(runtime, env)
    first_target = f"127.0.0.1:{runtime_ports[0]}"
    # Let the first node initialize the shared schema before peers connect.
    command(compose + ["up", "-d", "--build", services[0]], env=env)
    wait_grpc_targets(runtime, first_target, env, harness)
    command(compose + ["up", "-d", *services[1:]], env=env)
    ping_convergence_ms = wait_grpc(runtime, project, env, harness)
    if runtime == "pekko":
        convergence_ms = wait_pekko_membership(project, env, boot_started)
        convergence_measurement = "elapsed from first node start until all Pekko members report Up"
    elif runtime == "elixir":
        convergence_ms = wait_elixir_membership(project, env, boot_started)
        convergence_measurement = (
            "elapsed until Horde.Registry and Horde.DynamicSupervisor report all three BEAM nodes"
        )
    elif runtime == "orleans":
        convergence_ms = wait_orleans_membership(project, env, boot_started)
        convergence_measurement = "elapsed until PostgreSQL membership reports three active silos"
    else:
        raise ValueError(f"Unsupported runtime: {runtime}")
    runtime_boot_ms = (time.monotonic() - boot_started) * 1000

    node_version = runtime_version(runtime, services[0], project, env)
    db_version = postgres_version(runtime, project, env)
    targets = ",".join(f"127.0.0.1:{port}" for port in runtime_ports)
    fault_service = services[1]
    env.update({
        "FAULT_SERVICE": fault_service,
        "COMPOSE_FILE": str(COMPOSE_FILE),
        "EXPERIMENT_NETWORK": f"{project}_internal",
        "FAULT_HOLD_SECONDS": str(args.fault_hold_seconds),
        "FAULT_TARGET": f"127.0.0.1:{runtime_ports[1]}",
        "HARNESS_BIN": str(harness),
        "FAULT_METRICS_FILE": str(run_dir / ".fault_runtime_boot_ms"),
    })

    with tempfile.TemporaryDirectory(prefix="shogi-warmup-") as tmp:
        warmup = command(
            [str(harness), "--backend", runtime, "--targets", targets,
             "--scenario", "smoke", "--games", "1",
             "--concurrency", str(args.concurrency), "--out", str(Path(tmp) / "discarded")],
            env=env, check=False, capture=True,
        )
        if warmup.returncode:
            print(warmup.stdout, file=sys.stderr)
            raise RuntimeError(f"Warmup failed for {runtime}/{scenario}")

    fault_cmd = ""
    recover_cmd = ""
    if scenario == "fail_stop":
        fault_cmd = f"{HOOKS / 'kill_node.sh'}"
        recover_cmd = f"{HOOKS / 'restart_runtime.sh'}"
    elif scenario == "split_brain":
        fault_cmd = f"{HOOKS / 'partition_network.sh'}"
        recover_cmd = f"{HOOKS / 'heal_network.sh'}"
    elif scenario == "runtime_crash":
        fault_cmd = f"{HOOKS / 'crash_runtime.sh'}"
        recover_cmd = f"{HOOKS / 'restart_runtime.sh'}"

    command_line = [
        str(harness), "--backend", runtime, "--targets", targets, "--nodes",
        "node-1,node-2,node-3", "--scenario", scenario, "--games", str(args.games),
        "--concurrency", str(args.concurrency), "--duration", f"{args.duration_seconds}s",
        "--seed", str(args.seed + repetition), "--fault-cmd", fault_cmd,
        "--recover-cmd", recover_cmd, "--out",
    ]

    sampler = ResourceSampler(runtime, services, project, env, args.sample_interval)
    sampler.start()
    started = dt.datetime.now(dt.timezone.utc)
    with tempfile.TemporaryDirectory(prefix="shogi-run-") as tmp:
        process = command(command_line + [tmp], env=env, check=False, capture=True)
        if process.stdout:
            print(process.stdout, end="" if process.stdout.endswith("\n") else "\n")
        result_candidates = list((Path(tmp) / runtime / scenario).glob("*")) if (Path(tmp) / runtime / scenario).exists() else []
        for candidate in result_candidates:
            if candidate.is_dir():
                for artifact in candidate.iterdir():
                    shutil.copy2(artifact, run_dir / artifact.name)
    sampler.stop()
    finished = dt.datetime.now(dt.timezone.utc)

    with (run_dir / "resources.csv").open("w", newline="", encoding="utf-8") as file:
        writer = csv.DictWriter(file, fieldnames=RESOURCE_HEADER)
        writer.writeheader()
        writer.writerows(sampler.samples)
    fault_boot_file = run_dir / ".fault_runtime_boot_ms"
    fault_runtime_boot_ms = int(fault_boot_file.read_text(encoding="utf-8").strip()) if fault_boot_file.exists() else None
    fault_boot_file.unlink(missing_ok=True)

    summary_path = run_dir / "summary.json"
    if summary_path.exists():
        summary = json.loads(summary_path.read_text(encoding="utf-8"))
        summary["runtime_boot_time_ms"] = fault_runtime_boot_ms
        summary["startup_time_ms"] = runtime_boot_ms
        summary["membership_convergence_ms"] = convergence_ms
        try:
            with (run_dir / "requests.csv").open(newline="", encoding="utf-8") as file:
                requests = list(csv.DictReader(file))
            creates = [int(row["timestamp_ns"]) for row in requests
                       if row.get("rpc_method") == "CreateGame"]
            joins = [int(row["timestamp_ns"]) for row in requests
                     if row.get("rpc_method") == "JoinGame"]
            if creates and joins:
                summary["game_initialization_time_ms"] = max(0, max(joins) - min(creates)) / 1_000_000
        except (OSError, ValueError, KeyError) as exc:
            print(f"Could not derive game initialization time: {exc}", file=sys.stderr)
        if sampler.samples:
            summary["peak_memory_mb"] = max(sample["rss_bytes"] for sample in sampler.samples) / 1_000_000
            summary["avg_cpu_percent"] = sum(sample["cpu_percent"] for sample in sampler.samples) / len(sampler.samples)
        summary_path.write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")

    env_manifest = {
        "runtime": runtime,
        "scenario": scenario,
        "repetition": repetition,
        "started_at": started.isoformat(),
        "finished_at": finished.isoformat(),
        "status": "completed" if process.returncode == 0 else "failed",
        "harness_exit_code": process.returncode,
        "host": {
            "os": platform.platform(),
            "kernel": platform.release(),
            "architecture": platform.machine(),
            "python": platform.python_version(),
            "logical_cpus": os.cpu_count(),
            "memory_total_bytes": os.sysconf("SC_PAGE_SIZE") * os.sysconf("SC_PHYS_PAGES"),
        },
        "runtime_versions": {
            runtime: node_version,
            "component": {
                "elixir": "Elixir/OTP runtime version reported above",
                "pekko": "Apache Pekko 1.1.5",
                "orleans": "Microsoft Orleans 9.2.1",
            }[runtime],
        },
        "database": {
            "image": "postgres:17-alpine",
            "version": db_version,
            "name": DB_NAMES[runtime],
            "reset": "DROP DATABASE WITH (FORCE), CREATE DATABASE",
            "schema_initialization": (
                "mix ecto.migrate" if runtime == "elixir"
                else "application startup CREATE TABLE IF NOT EXISTS"
            ),
        },
        "infrastructure": {
            "nodes": 3,
            "node_cpus": env["NODE_CPUS"],
            "node_memory": env["NODE_MEM"],
            "network": f"{project}_internal",
            "network_isolated": True,
            "compose_project": project,
        },
        "configuration": {
            "gc": {
                "elixir": env.get("ELIXIR_ERL_FLAGS"),
                "pekko": env.get("JAVA_TOOL_OPTIONS"),
                "orleans": {"DOTNET_gcServer": env.get("DOTNET_gcServer")},
            },
            "cluster": {
                "pekko_split_brain_stable_after": "5 s",
                "elixir_membership": "libcluster Epmd with Horde Registry and DynamicSupervisor",
                "orleans_membership": "ADO.NET PostgreSQL clustering",
            },
            "fault_hold_seconds": args.fault_hold_seconds,
        },
        "orchestration": {
            "cluster_startup_time_ms": runtime_boot_ms,
            "membership_convergence_ms": convergence_ms,
            "endpoint_ping_convergence_ms": ping_convergence_ms,
            "convergence_measurement": convergence_measurement,
        },
        "workload": {
            "games": args.games,
            "concurrency": args.concurrency,
            "duration_seconds": args.duration_seconds,
            "seed": args.seed + repetition,
        },
        "resource_sampling": {
            "source": "docker stats",
            "interval_seconds": args.sample_interval,
            "sample_count": len(sampler.samples),
            "warnings": sampler.warnings,
            "gc_count": "not available from current harness/container sampler",
        },
    }
    (run_dir / "environment.json").write_text(
        json.dumps(env_manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    command(compose_down_args(project), env=env, check=False)
    if process.returncode:
        print(f"Run failed; artifacts retained in {run_dir}", file=sys.stderr)
        return False
    missing = [name for name in ("summary.json", "requests.csv", "events.jsonl") if not (run_dir / name).is_file()]
    if missing:
        raise RuntimeError(f"Harness did not produce required files for {runtime}/{scenario}: {missing}")
    return True


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repetitions", type=int, default=3)
    parser.add_argument("--games", type=int, default=1000)
    parser.add_argument("--concurrency", type=int, default=16)
    parser.add_argument("--duration-seconds", type=float, default=10)
    parser.add_argument("--fault-hold-seconds", type=float, default=5)
    parser.add_argument("--sample-interval", type=float, default=1)
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("--output", type=Path, default=ROOT / "results")
    parser.add_argument("--project-name", default=os.environ.get("COMPOSE_PROJECT_NAME", "shogi-experiments"))
    parser.add_argument("--scenarios", nargs="+", choices=SCENARIOS, default=list(SCENARIOS))
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--force", action="store_true", help="replace existing run directories")
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    if args.repetitions < 1 or args.games < 1 or args.concurrency < 1:
        raise SystemExit("--repetitions, --games, and --concurrency must be positive")
    if args.sample_interval <= 0 or args.duration_seconds <= 0:
        raise SystemExit("--sample-interval and --duration-seconds must be positive")
    args.output = args.output.resolve()
    if args.dry_run:
        print_dry_run(args)
        return 0

    for tool in ("docker", "go"):
        if shutil.which(tool) is None:
            raise SystemExit(f"Required executable not found: {tool}")
    env = os.environ.copy()
    env["POSTGRES_USER"] = env.get("POSTGRES_USER", "postgres")
    env["POSTGRES_PASSWORD"] = env.get("POSTGRES_PASSWORD", "postgres")
    env["NODE_CPUS"] = env.get("NODE_CPUS", "1.5")
    env["NODE_MEM"] = env.get("NODE_MEM", "1536m")
    env["ELIXIR_ERL_FLAGS"] = env.get("ELIXIR_ERL_FLAGS", "+S 2:2")
    env["ERLANG_COOKIE"] = env.get("ERLANG_COOKIE", "shogi_benchmark_cookie")
    java_tool_options = env.get("JAVA_TOOL_OPTIONS", "-XX:+UseG1GC")
    if "-Dconfig.resource=" not in java_tool_options:
        java_tool_options = f"{java_tool_options} -Dconfig.resource=application-docker.conf"
    env["JAVA_TOOL_OPTIONS"] = java_tool_options
    env["DOTNET_gcServer"] = env.get("DOTNET_gcServer", "1")
    env["ORLEANS_CLUSTER_ID"] = env.get("ORLEANS_CLUSTER_ID", "shogi-orleans-experiments")
    env["ORLEANS_SERVICE_ID"] = env.get("ORLEANS_SERVICE_ID", "shogi-orleans-experiments")
    env["COMPOSE_PROJECT_NAME"] = args.project_name
    if not re.fullmatch(r"[a-zA-Z_][a-zA-Z0-9_]{0,62}", env["POSTGRES_USER"]):
        raise SystemExit("POSTGRES_USER must be a PostgreSQL identifier without quotes or punctuation")
    if not re.fullmatch(r"[a-z0-9][a-z0-9_-]*", args.project_name):
        raise SystemExit("--project-name must contain only lowercase letters, digits, '-' or '_'")

    failures: list[str] = []
    with tempfile.TemporaryDirectory(prefix="shogi-harness-") as tmp:
        harness = Path(tmp) / "harness"
        build_harness(harness)
        for repetition in range(1, args.repetitions + 1):
            order = list(RUNTIMES)
            shift = (repetition - 1) % len(order)
            order = order[shift:] + order[:shift]
            for scenario in args.scenarios:
                for runtime in order:
                    print(f"=== {runtime}/{scenario}/run_{repetition:02d} ===", flush=True)
                    run_env = env.copy()
                    run_env["COMPOSE_PROFILES"] = runtime
                    try:
                        if not run_one(runtime, scenario, repetition, args, harness, run_env, args.project_name):
                            failures.append(f"{runtime}/{scenario}/run_{repetition:02d}")
                    except (OSError, subprocess.SubprocessError, TimeoutError, RuntimeError) as exc:
                        failures.append(f"{runtime}/{scenario}/run_{repetition:02d}: {exc}")
                        print(f"ERROR: {failures[-1]}", file=sys.stderr)
                        command(compose_down_args(args.project_name),
                                env=run_env, check=False)
    if failures:
        print(f"{len(failures)} run(s) failed:", file=sys.stderr)
        for failure in failures:
            print(f"  - {failure}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
