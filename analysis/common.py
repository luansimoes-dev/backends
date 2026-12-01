"""Shared result loading and normalization for the analysis command line tools."""

from __future__ import annotations

import json
import sys
from pathlib import Path
from typing import Any

import pandas as pd


ARTIFACTS = ("summary.json", "requests.csv", "events.jsonl", "resources.csv", "environment.json")
REQUEST_COLUMNS = {"timestamp_ns", "rpc_method", "status_code"}
RESOURCE_COLUMNS = {"timestamp_ns", "target", "cpu_percent", "rss_bytes"}


def read_csv(path: Path) -> pd.DataFrame:
    try:
        return pd.read_csv(path)
    except pd.errors.EmptyDataError:
        return pd.DataFrame()


def load_results(root: Path) -> tuple[list[dict[str, Any]], pd.DataFrame, list[str]]:
    root = root.resolve()
    runs: list[dict[str, Any]] = []
    incomplete: list[str] = []
    summaries = sorted(root.rglob("summary.json")) if root.exists() else []
    for summary_path in summaries:
        run_dir = summary_path.parent
        missing = [name for name in ARTIFACTS if not (run_dir / name).is_file()]
        if missing:
            incomplete.append(f"{run_dir}: missing {', '.join(missing)}")
            continue
        try:
            summary = json.loads(summary_path.read_text(encoding="utf-8"))
            environment = json.loads((run_dir / "environment.json").read_text(encoding="utf-8"))
            if not isinstance(summary, dict) or not isinstance(environment, dict):
                raise ValueError("summary.json and environment.json must contain JSON objects")
            requests = read_csv(run_dir / "requests.csv")
            resources = read_csv(run_dir / "resources.csv")
            if not REQUEST_COLUMNS.issubset(requests.columns):
                raise ValueError(f"requests.csv must include {sorted(REQUEST_COLUMNS)}")
            if not RESOURCE_COLUMNS.issubset(resources.columns):
                raise ValueError(f"resources.csv must include {sorted(RESOURCE_COLUMNS)}")
            events = []
            with (run_dir / "events.jsonl").open(encoding="utf-8") as file:
                for line_number, line in enumerate(file, start=1):
                    if line.strip():
                        try:
                            event = json.loads(line)
                        except json.JSONDecodeError as exc:
                            raise ValueError(f"invalid events.jsonl line {line_number}: {exc}") from exc
                        if not isinstance(event, dict):
                            raise ValueError(f"events.jsonl line {line_number} must be a JSON object")
                        events.append(event)
        except (OSError, json.JSONDecodeError, ValueError) as exc:
            incomplete.append(f"{run_dir}: {exc}")
            continue
        runtime = str(summary.get("backend") or environment.get("runtime") or run_dir.parent.parent.name)
        scenario = str(summary.get("scenario") or environment.get("scenario") or run_dir.parent.name)
        summary.update({"runtime": runtime, "scenario": scenario, "run_dir": str(run_dir)})
        orchestration = environment.get("orchestration", {})
        if not isinstance(orchestration, dict):
            incomplete.append(f"{run_dir}: environment orchestration must be a JSON object")
            continue
        summary.setdefault("startup_time_ms", orchestration.get("cluster_startup_time_ms"))
        summary.setdefault("runtime_boot_time_ms", environment.get("runtime_boot_time_ms"))
        summary.setdefault("membership_convergence_ms", orchestration.get("membership_convergence_ms"))
        runs.append({
            "runtime": runtime,
            "scenario": scenario,
            "run_dir": run_dir,
            "summary": summary,
            "environment": environment,
            "requests": requests,
            "resources": resources,
            "events": events,
        })
    for message in incomplete:
        print(f"Skipping incomplete run: {message}", file=sys.stderr)
    if not runs:
        detail = f" ({len(incomplete)} incomplete run(s) skipped)" if incomplete else ""
        raise ValueError(f"No complete experiment runs found under {root}{detail}")
    return runs, pd.DataFrame([run["summary"] for run in runs]), incomplete


def save_table(frame: pd.DataFrame, output: Path, stem: str, caption: str) -> None:
    output.mkdir(parents=True, exist_ok=True)
    frame.to_csv(output / f"{stem}.csv", index=False)
    def latex_escape(value: Any) -> str:
        text = str(value)
        replacements = {
            "\\": r"\textbackslash{}", "&": r"\&", "%": r"\%", "$": r"\$",
            "#": r"\#", "_": r"\_", "{": r"\{", "}": r"\}",
            "~": r"\textasciitilde{}", "^": r"\textasciicircum{}",
        }
        return "".join(replacements.get(char, char) for char in text)

    def latex_cell(value: Any) -> str:
        if pd.isna(value):
            return "--"
        if isinstance(value, (int, float)) and not isinstance(value, bool):
            return f"{value:.3f}" if isinstance(value, float) else str(value)
        return latex_escape(value)

    columns = [latex_escape(column) for column in frame.columns]
    rows = [" & ".join(latex_cell(value) for value in row) + r" \\" for row in frame.itertuples(index=False, name=None)]
    table = [
        r"\begin{table}[htbp]",
        r"\centering",
        rf"\caption{{{latex_escape(caption)}}}",
        rf"\label{{tab:{latex_escape(stem)}}}",
        rf"\begin{{tabular}}{{{'l' * len(columns)}}}",
        r"\toprule",
        " & ".join(columns) + r" \\",
        r"\midrule",
        *rows,
        r"\bottomrule",
        r"\end{tabular}",
        r"\end{table}",
        "",
    ]
    (output / f"{stem}.tex").write_text("\n".join(table), encoding="utf-8")
    (output / f"{stem}.md").write_text(
        frame.to_markdown(index=False, floatfmt=".3f") + "\n", encoding="utf-8"
    )
