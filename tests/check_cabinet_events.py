#!/usr/bin/env python3
"""Verify that Godot's --frames replay reports actual Ink-aligned ray hits."""
import json
import math
import sys
from pathlib import Path


def hits(manifest):
    return json.loads(Path(manifest).read_text())["hits"]


reference, actual = [hits(s) for s in sys.argv[1:]]
if len(reference) != 3 or len(actual) != len(reference):
    raise SystemExit(f"expected 3 hits/misses, got {len(reference)} Ink / {len(actual)} Godot")
for ref, got in zip(reference, actual, strict=True):
    if (ref["event"], ref["tick"]) != (got["event"], got["tick"]):
        raise SystemExit(f"unexpected event: {got}")
    a, b = ref["hit"], got["hit"]
    if (a is None) != (b is None) or a is not None and (
        a["row"] != b["row"] or math.dist(a["position"], b["position"]) > 1e-4
    ):
        raise SystemExit(f"tick {ref['tick']}: wrong Godot hit: {b} (Ink: {a})")
print("Cabinet replay: 3 events matched by row and world hit position")
