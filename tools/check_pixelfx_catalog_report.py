#!/usr/bin/env python3
"""Audit complete PixelFX runtime evidence, including resumable batch logs."""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
CATALOG = ROOT / "docs/third-party/pixelfx-godot-catalog.json"
REGISTRY = ROOT / "godot/addons/pixelfx_particles/fx/registry.gd"


def read(path: Path) -> list[dict]:
    text = path.read_text(encoding="utf-8")
    if path.suffix == ".jsonl":
        return [json.loads(line) for line in text.splitlines()]
    return json.loads(text)["effects"]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reports", type=Path, nargs="+", help="report.json / cases.jsonl, retries last")
    parser.add_argument("--engine-log", type=Path, action="append", required=True,
                        help="combined Godot stdout/stderr for each report, in the same order")
    args = parser.parse_args()
    if len(args.engine_log) != len(args.reports):
        parser.error("Each report needs its own --engine-log")
    for path in args.engine_log:
        for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
            if line.startswith(("ERROR:", "SCRIPT ERROR:", "SHADER ERROR:")):
                raise SystemExit(f"Engine error invalidates parity evidence in {path}: {line}")
    ids = json.loads(CATALOG.read_text(encoding="utf-8"))["effects"]
    # Read the actual pinned GDScript inventory consumed by Godot.
    rows = dict(re.findall(r'^\s*"([^"]+)": \{[^\n]+?"act": (true|false)\},$', REGISTRY.read_text(encoding="utf-8"), re.M))
    if len(rows) != 244 or sorted(rows) != sorted(ids):
        raise SystemExit("Runtime registry and pinned scene inventory disagree")
    expected = {(effect, False) for effect in ids}
    expected |= {(effect, True) for effect, act in rows.items() if act == "true"}
    latest = {}
    for path in args.reports:
        for row in read(path):
            key = row["id"], row["act"]
            if key not in expected:
                raise SystemExit(f"Unexpected catalog case {key}")
            latest[key] = row
    failed = []
    for key, row in latest.items():
        flags = ["pass", "lifecycle", "replay", "restored_bare"]
        if not (all(row.get(flag) for flag in flags) and row["raw_frames"] > 0
                and row["courtyard_visible_frames"] > 0
                and row["max_raw_mean_error"] <= 0.20):
            failed.append((key, row.get("errors", [])))
    missing = sorted(expected - latest.keys())
    summary = {
        "fx": sum(not act for _, act in latest),
        "acts": sum(act for _, act in latest),
        "source_frames": sum(row.get("raw_frames", 0) for row in latest.values()),
        "exact_source_frames": sum(row.get("exact_raw", 0) for row in latest.values()),
        "frames_with_local_light": sum(row.get("frames_with_local_light", 0) for row in latest.values()),
        "failed": failed,
        "missing": missing,
    }
    print(json.dumps(summary, indent=2))
    if failed or missing:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
