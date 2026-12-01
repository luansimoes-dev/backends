#!/usr/bin/env python3
"""Descriptive statistics and non-parametric comparisons across runtimes."""

from __future__ import annotations

import argparse
from pathlib import Path
from typing import Any

import numpy as np
import pandas as pd
from scipy import stats

from common import load_results, save_table


PAIRS = (("elixir", "pekko"), ("elixir", "orleans"), ("pekko", "orleans"))


def numeric_values(frame: pd.DataFrame, scenario: str, metric: str) -> dict[str, np.ndarray]:
    subset = frame[frame["scenario"] == scenario]
    groups: dict[str, np.ndarray] = {}
    for runtime, rows in subset.groupby("runtime"):
        if metric not in rows:
            continue
        values = pd.to_numeric(rows[metric], errors="coerce").dropna().to_numpy(dtype=float)
        values = values[np.isfinite(values)]
        if len(values):
            groups[str(runtime)] = values
    return groups


def p_value_or_nan(operation: Any) -> float:
    try:
        return float(operation())
    except (ValueError, FloatingPointError):
        return float("nan")


def significance_table(frame: pd.DataFrame) -> pd.DataFrame:
    metrics = (
        ("latency_p99_ms", ("normal", "thundering_herd")),
        ("recovery_time_ms", ("fail_stop", "split_brain", "runtime_crash")),
    )
    rows: list[dict[str, Any]] = []
    for metric, scenarios in metrics:
        for scenario in scenarios:
            groups = numeric_values(frame, scenario, metric)
            samples = [values for values in groups.values()]
            if len(samples) >= 2:
                flat = np.concatenate(samples)
                kruskal_p = p_value_or_nan(lambda: stats.kruskal(*samples).pvalue) if np.ptp(flat) else 1.0
            else:
                kruskal_p = float("nan")
            rows.append({
                "metric": metric,
                "scenario": scenario,
                "test": "Kruskal-Wallis",
                "comparison": "all runtimes",
                "p_value": kruskal_p,
                "n_first": int(sum(len(values) for values in samples)),
                "n_second": "",
            })
            for first, second in PAIRS:
                left, right = groups.get(first, np.array([])), groups.get(second, np.array([]))
                p_value = (
                    p_value_or_nan(lambda: stats.mannwhitneyu(left, right, alternative="two-sided").pvalue)
                    if len(left) and len(right) else float("nan")
                )
                rows.append({
                    "metric": metric,
                    "scenario": scenario,
                    "test": "Mann-Whitney U",
                    "comparison": f"{first} vs {second}",
                    "p_value": p_value,
                    "n_first": len(left),
                    "n_second": len(right),
                })
    return pd.DataFrame(rows)


def descriptive_table(frame: pd.DataFrame) -> pd.DataFrame:
    metrics = (
        "throughput_ops_sec", "latency_p50_ms", "latency_p95_ms", "latency_p99_ms",
        "recovery_time_ms", "peak_memory_mb", "avg_cpu_percent",
    )
    rows = []
    for metric in metrics:
        if metric not in frame:
            continue
        for (runtime, scenario), group in frame.groupby(["runtime", "scenario"]):
            values = pd.to_numeric(group[metric], errors="coerce").dropna().to_numpy(dtype=float)
            values = values[np.isfinite(values)]
            if not len(values):
                continue
            n = len(values)
            mean = float(np.mean(values))
            std = float(np.std(values, ddof=1)) if n > 1 else float("nan")
            margin = float(stats.t.ppf(0.975, n - 1) * stats.sem(values)) if n > 1 else float("nan")
            rows.append({
                "metric": metric,
                "scenario": scenario,
                "runtime": runtime,
                "n": n,
                "mean": mean,
                "std": std,
                "median_p50": float(np.percentile(values, 50)),
                "p95": float(np.percentile(values, 95)),
                "p99": float(np.percentile(values, 99)),
                "ci95_low": mean - margin if n > 1 else float("nan"),
                "ci95_high": mean + margin if n > 1 else float("nan"),
            })
    return pd.DataFrame(rows)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, default=Path(__file__).resolve().parents[1] / "results")
    parser.add_argument("--output", type=Path, default=Path(__file__).resolve().parent / "tables")
    args = parser.parse_args()
    _, frame, _ = load_results(args.input)
    save_table(descriptive_table(frame), args.output, "descriptive_statistics",
               "Descriptive statistics and 95\\% confidence intervals")
    save_table(significance_table(frame), args.output, "significance",
               "Non-parametric significance tests across runtimes")
    print(f"Wrote descriptive and significance tables to {args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
