#!/usr/bin/env python3
"""Validate, consolidate, and export the experimental result matrix."""

from __future__ import annotations

import argparse
from pathlib import Path

import pandas as pd

from common import load_results, save_table
from stats import significance_table


PERFORMANCE_COLUMNS = {
    "throughput_ops_sec": "throughput_ops_sec",
    "latency_p50_ms": "latency_p50_ms",
    "latency_p95_ms": "latency_p95_ms",
    "latency_p99_ms": "latency_p99_ms",
    "game_initialization_time_ms": "game_initialization_time_ms",
    "peak_memory_mb": "peak_memory_mb",
    "avg_cpu_percent": "avg_cpu_percent",
}
RESILIENCE_COLUMNS = {
    "affected_games_count": "affected_games_count",
    "recovery_time_p50_ms": "recovery_time_p50_ms",
    "recovery_time_p95_ms": "recovery_time_p95_ms",
    "recovery_time_max_ms": "recovery_time_max_ms",
    "runtime_boot_time_ms": "runtime_boot_time_ms",
    "membership_convergence_ms": "membership_convergence_ms",
    "message_loss_count": "message_loss_count",
    "duplicate_processing_count": "duplicate_processing_count",
    "state_conflicts_detected": "state_conflicts_detected",
}


def mean_table(frame: pd.DataFrame, scenarios: tuple[str, ...],
               metrics: dict[str, str]) -> pd.DataFrame:
    selected = frame[frame["scenario"].isin(scenarios)].copy()
    for output, source in metrics.items():
        selected[output] = pd.to_numeric(selected[source], errors="coerce") if source in selected else float("nan")
    if selected.empty:
        return pd.DataFrame(columns=["runtime", "scenario", *metrics])
    return selected.groupby(["runtime", "scenario"], as_index=False, dropna=False)[list(metrics)].mean()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, default=Path(__file__).resolve().parents[1] / "results")
    parser.add_argument("--output", type=Path, default=Path(__file__).resolve().parent / "tables")
    args = parser.parse_args()
    _, frame, _ = load_results(args.input)
    performance = mean_table(frame, ("normal", "thundering_herd"), PERFORMANCE_COLUMNS)
    resilience = mean_table(frame, ("fail_stop", "split_brain", "runtime_crash"), RESILIENCE_COLUMNS)
    significance = significance_table(frame)
    save_table(performance, args.output, "table_1_performance",
               "Performance under normal and thundering-herd load")
    save_table(resilience, args.output, "table_2_resilience",
               "Resilience, recovery, and consistency")
    save_table(significance, args.output, "table_3_significance",
               "Kruskal-Wallis and Mann-Whitney U significance tests")
    print(f"Validated {len(frame)} complete runs and wrote tables to {args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
