#!/usr/bin/env python3
"""Generate publication-ready latency, resource, and resilience figures."""

from __future__ import annotations

import argparse
from pathlib import Path
from typing import Any

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import pandas as pd
import seaborn as sns

from common import load_results


RUNTIME_ORDER = ("elixir", "pekko", "orleans")
PALETTE = dict(zip(RUNTIME_ORDER, sns.color_palette("colorblind", n_colors=3)))


def save_figure(fig: plt.Figure, output: Path, stem: str) -> None:
    output.mkdir(parents=True, exist_ok=True)
    fig.tight_layout()
    fig.savefig(output / f"{stem}.png", dpi=300, bbox_inches="tight")
    fig.savefig(output / f"{stem}.pdf", bbox_inches="tight")
    plt.close(fig)


def add_empty_message(ax: plt.Axes, title: str, message: str = "No matching measurements") -> None:
    ax.set_title(title)
    ax.text(0.5, 0.5, message, ha="center", va="center", transform=ax.transAxes)
    ax.set_axis_off()


def event_times(run: dict[str, Any]) -> dict[str, int]:
    return {
        event.get("name", ""): int(event.get("timestamp_ns", 0))
        for event in run["events"]
        if event.get("name") in {"fault_injection_started", "fault_injected", "fault_healed"}
    }


def request_frame(run: dict[str, Any]) -> pd.DataFrame:
    frame = run["requests"].copy()
    if frame.empty or "timestamp_ns" not in frame:
        return pd.DataFrame()
    frame["timestamp_ns"] = pd.to_numeric(frame["timestamp_ns"], errors="coerce")
    frame = frame.dropna(subset=["timestamp_ns"])
    if frame.empty:
        return frame
    frame["seconds"] = (frame["timestamp_ns"] - frame["timestamp_ns"].min()) / 1e9
    frame["status_code"] = pd.to_numeric(frame.get("status_code", 0), errors="coerce").fillna(0)
    return frame


def latency_figure(runs: list[dict[str, Any]], output: Path) -> None:
    records = []
    for run in runs:
        if run["scenario"] not in ("normal", "thundering_herd"):
            continue
        summary = run["summary"]
        for percentile, field in (("P50", "latency_p50_ms"), ("P95", "latency_p95_ms"), ("P99", "latency_p99_ms")):
            value = pd.to_numeric(summary.get(field), errors="coerce")
            if pd.notna(value):
                records.append({
                    "runtime": run["runtime"], "scenario": run["scenario"],
                    "percentile": percentile, "latency_ms": float(value),
                })
    fig, axes = plt.subplots(1, 2, figsize=(12, 5), sharey=True)
    frame = pd.DataFrame(records)
    for ax, scenario in zip(axes, ("normal", "thundering_herd")):
        subset = frame[frame["scenario"] == scenario] if not frame.empty else frame
        if subset.empty:
            add_empty_message(ax, scenario.replace("_", " ").title())
            continue
        sns.boxplot(data=subset, x="runtime", y="latency_ms", hue="percentile",
                    order=RUNTIME_ORDER, hue_order=("P50", "P95", "P99"),
                    palette="colorblind", ax=ax, showfliers=False)
        sns.stripplot(data=subset, x="runtime", y="latency_ms", hue="percentile",
                      order=RUNTIME_ORDER, hue_order=("P50", "P95", "P99"),
                      dodge=True, color="black", alpha=0.45, size=3, ax=ax, legend=False)
        ax.set_title(scenario.replace("_", " ").title())
        ax.set_xlabel("Runtime")
        ax.set_ylabel("Latency (ms)")
        ax.tick_params(axis="x", rotation=15)
        if ax.legend_:
            ax.legend(title="Percentile", loc="best")
    fig.suptitle("Latency distributions by runtime and load scenario")
    save_figure(fig, output, "fig1_latency_comparison")


def resources_figure(runs: list[dict[str, Any]], output: Path) -> None:
    fig, axes = plt.subplots(2, 1, figsize=(11, 7), sharex=True)
    found = False
    for run in runs:
        if run["scenario"] != "thundering_herd":
            continue
        frame = run["resources"].copy()
        if frame.empty or not {"timestamp_ns", "rss_bytes", "cpu_percent"}.issubset(frame.columns):
            continue
        frame["timestamp_ns"] = pd.to_numeric(frame["timestamp_ns"], errors="coerce")
        frame["rss_bytes"] = pd.to_numeric(frame["rss_bytes"], errors="coerce")
        frame["cpu_percent"] = pd.to_numeric(frame["cpu_percent"], errors="coerce")
        frame = frame.dropna(subset=["timestamp_ns", "rss_bytes", "cpu_percent"])
        if frame.empty:
            continue
        found = True
        frame["elapsed_s"] = (frame["timestamp_ns"] - frame["timestamp_ns"].min()) / 1e9
        color = PALETTE.get(run["runtime"], "gray")
        for _, node in frame.groupby("target"):
            axes[0].plot(node["elapsed_s"], node["rss_bytes"] / 1_000_000,
                         color=color, alpha=0.45, linewidth=1)
            axes[1].plot(node["elapsed_s"], node["cpu_percent"],
                         color=color, alpha=0.45, linewidth=1)
    if not found:
        for ax, title in zip(axes, ("Memory", "CPU")):
            add_empty_message(ax, title)
    else:
        axes[0].set_ylabel("RSS (MB)")
        axes[1].set_ylabel("CPU (%)")
        axes[1].set_xlabel("Elapsed time (s)")
        handles = [plt.Line2D([0], [0], color=PALETTE[runtime], label=runtime) for runtime in RUNTIME_ORDER]
        fig.legend(handles=handles, loc="upper right")
    fig.suptitle("Container resource use during thundering-herd load")
    save_figure(fig, output, "fig2_thundering_herd_resources")


def failure_timeline_figure(runs: list[dict[str, Any]], output: Path) -> None:
    relevant = [run for run in runs if run["scenario"] == "fail_stop"]
    fig, axes = plt.subplots(1, 2, figsize=(12, 5))
    recovery_rows = []
    plotted = False
    for run in relevant:
        requests = request_frame(run)
        if requests.empty:
            continue
        events = event_times(run)
        injected = events.get("fault_injected")
        if injected is not None:
            successful = requests[
                (requests.get("rpc_method") == "Reconnect") &
                (requests["status_code"] == 0) &
                (requests["timestamp_ns"] >= injected)
            ]
            recovery_rows.extend({
                "runtime": run["runtime"],
                "recovery_ms": max(0, (int(timestamp) - injected) / 1e6),
            } for timestamp in successful["timestamp_ns"])

        requests["second_bin"] = requests["seconds"].astype(int)
        timeline = requests.groupby("second_bin").agg(
            throughput=("rpc_method", "size"),
            errors=("status_code", lambda values: int((values != 0).sum())),
        )
        axes[1].plot(timeline.index, timeline["throughput"], color=PALETTE.get(run["runtime"], "gray"),
                     marker="o", label=f"{run['runtime']} throughput")
        axes[1].plot(timeline.index, timeline["errors"], linestyle="--",
                     color=PALETTE.get(run["runtime"], "gray"), alpha=0.75,
                     label=f"{run['runtime']} errors")
        if injected is not None:
            fault_relative = (injected - int(requests["timestamp_ns"].min())) / 1e9
            axes[1].axvline(fault_relative, color="black", linestyle=":", alpha=0.6)
        plotted = True
    recovery = pd.DataFrame(recovery_rows)
    if recovery.empty:
        add_empty_message(axes[0], "Per-game recovery time")
    else:
        sns.boxplot(data=recovery, x="runtime", y="recovery_ms", order=RUNTIME_ORDER,
                    palette="colorblind", ax=axes[0], showfliers=False)
        sns.stripplot(data=recovery, x="runtime", y="recovery_ms", order=RUNTIME_ORDER,
                      color="black", alpha=0.45, size=3, ax=axes[0])
        axes[0].set_ylabel("Recovery time from fault (ms)")
    if not plotted:
        add_empty_message(axes[1], "Throughput and errors around node SIGKILL")
    else:
        axes[1].set_title("Throughput and errors around node SIGKILL")
        axes[1].set_xlabel("Elapsed time from first request (s)")
        axes[1].set_ylabel("Requests / errors per second")
        axes[1].legend(fontsize="small")
    fig.suptitle("Fail-stop recovery and request timeline")
    save_figure(fig, output, "fig3_fail_stop_recovery")


def split_brain_figure(runs: list[dict[str, Any]], output: Path) -> None:
    relevant = [run for run in runs if run["scenario"] == "split_brain"]
    fig, ax = plt.subplots(figsize=(10, 5))
    plotted = False
    for run in relevant:
        requests = request_frame(run)
        if requests.empty:
            continue
        requests["second_bin"] = requests["seconds"].astype(int)
        availability = requests.groupby("second_bin")["status_code"].apply(
            lambda values: float((values == 0).mean())
        )
        ax.plot(availability.index, availability.values, marker="o", linewidth=1.5,
                color=PALETTE.get(run["runtime"], "gray"), label=run["runtime"])
        events = event_times(run)
        origin = int(requests["timestamp_ns"].min())
        for event_name, label, style in (
            ("fault_injected", "partition", "--"), ("fault_healed", "healed", ":")
        ):
            timestamp = events.get(event_name)
            if timestamp is not None:
                ax.axvline((timestamp - origin) / 1e9, linestyle=style, color="black", alpha=0.65)
                ax.text((timestamp - origin) / 1e9, 0.98, label, rotation=90,
                        va="top", ha="right", transform=ax.get_xaxis_transform())
        plotted = True
    if not plotted:
        add_empty_message(ax, "Availability during network partition")
    else:
        ax.set_title("Successful RPC fraction during partition and healing")
        ax.set_xlabel("Elapsed time from first request (s)")
        ax.set_ylabel("Availability")
        ax.set_ylim(-0.05, 1.05)
        ax.legend(title="Runtime")
    fig.suptitle("Split-brain behavior and recovery")
    save_figure(fig, output, "fig4_split_brain_behavior")


def runtime_crash_figure(runs: list[dict[str, Any]], output: Path) -> None:
    records = []
    for run in runs:
        if run["scenario"] != "runtime_crash":
            continue
        summary = run["summary"]
        for metric, label in (
            ("runtime_boot_time_ms", "Runtime boot to Ping"),
            ("recovery_time_ms", "State reconnect/recovery"),
        ):
            value = pd.to_numeric(summary.get(metric), errors="coerce")
            if pd.notna(value):
                records.append({"runtime": run["runtime"], "metric": label, "time_ms": float(value)})
    frame = pd.DataFrame(records)
    fig, ax = plt.subplots(figsize=(8, 5))
    if frame.empty:
        add_empty_message(ax, "Runtime crash and state rehydration")
    else:
        sns.barplot(data=frame, x="runtime", y="time_ms", hue="metric", order=RUNTIME_ORDER,
                    palette="colorblind", errorbar=("ci", 95), ax=ax)
        ax.set_ylabel("Time (ms)")
        ax.set_xlabel("Runtime")
        ax.set_title("Node restart readiness and game-state reconnect")
        ax.legend(title="")
    fig.suptitle("Runtime crash and state rehydration")
    save_figure(fig, output, "fig5_runtime_crash_rehydration")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, default=Path(__file__).resolve().parents[1] / "results")
    parser.add_argument("--output", type=Path, default=Path(__file__).resolve().parent / "figures")
    args = parser.parse_args()
    runs, _, _ = load_results(args.input)
    sns.set_theme(style="whitegrid", context="paper", palette="colorblind")
    latency_figure(runs, args.output)
    resources_figure(runs, args.output)
    failure_timeline_figure(runs, args.output)
    split_brain_figure(runs, args.output)
    runtime_crash_figure(runs, args.output)
    print(f"Wrote five PNG/PDF figure pairs to {args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
