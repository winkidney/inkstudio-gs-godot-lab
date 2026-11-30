#!/usr/bin/env python3
"""Separate camera drift, projected similarity and physical state for s12 captures."""
import argparse
import csv
import json
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from sidebyside import images, read_manifest, same_camera, same_events


def live_state(before, after, oracle):
    expected = [(item["tick"], item["hit"] is not None) for item in before["hits"]]
    actual = [(item["tick"], item["hit"] is not None) for item in after["hits"]]
    if expected != actual or not expected or not expected[-1][1]:
        raise ValueError(f"Idol hit/miss schedule changed: {actual} vs {expected}")
    shot = after["hits"][-1]["state"]
    last = after["frames"][-1]["state"]
    if not (shot["unsupported_components"] > 0 and shot["largest_piece_rows"] >= 3000 and
            last["settled"] > 0 and oracle[last["tick"]]["settled"] > 0 and
            shot["removed"] == last["removed"] and shot["strikes"] == last["strikes"]):
        raise ValueError(f"Idol head did not detach and leave resting rubble: {shot} -> {last}")
    print(f"Idol tears away {shot['largest_piece_rows']} head splats, {last['settled']} resting pieces at tick {last['tick']}")


def run(args):
    ref, references = read_manifest(args.ink)
    gd, frames = read_manifest(args.godot)
    for key in ("scene", "source", "seed", "width", "height"):
        if ref[key] != gd[key]:
            raise ValueError(f"manifest identity differs at {key}")
    if ref["source"] != "idol" or not same_events(ref["events"], gd["events"]) or references.keys() != frames.keys():
        raise ValueError("expected aligned Idol ticks and rays")
    states = {r["tick"]: r for r in json.loads(args.ink_state.read_text())}
    rows = []
    for tick in sorted(frames):
        expected, got = references[tick], frames[tick]
        ec, gc = expected["camera"], got["camera"]
        delta = np.array(ec["eye"]) - np.array(gc["eye"])
        _, _, diff = images(args.ink / expected["file"], args.godot / got["file"], (ref["width"], ref["height"]))
        source, runtime = states[tick], got["state"]
        center = 0.0
        if source["largest_piece_center"] and runtime["largest_piece_center"]:
            center = float(np.linalg.norm(np.array(runtime["largest_piece_center"]) - np.array(source["largest_piece_center"])))
        rows.append(dict(tick=tick, same_camera=same_camera(ec, gc), camera_max_axis_error=float(np.abs(delta).max()),
                         match32=float((diff <= 32).mean()), largest_center_error=center,
                         rng_draw_delta=runtime["rng_draws"] - source["rng_draws"],
                         rubble_delta=runtime["rubble"] - source["rubble"], settled_delta=runtime["settled"] - source["settled"]))
    args.out.mkdir(parents=True, exist_ok=True)
    with (args.out / "tick-errors.csv").open("w", newline="") as file:
        writer = csv.DictWriter(file, rows[0])
        writer.writeheader()
        writer.writerows(rows)
    different = [r for r in rows if not r["same_camera"]]
    low = [r for r in rows if r["match32"] < args.threshold]
    rng = [r for r in rows if r["rng_draw_delta"]]
    worst = min(rows, key=lambda r: r["match32"])
    summary = dict(samples=len(rows), mean_match32=float(np.mean([r["match32"] for r in rows])),
                   worst_tick=worst["tick"], worst_match32=worst["match32"], below_threshold=len(low),
                   differing_cameras=len(different), first_camera_mismatch=different[0]["tick"] if different else None,
                   max_camera_axis_error=max(r["camera_max_axis_error"] for r in rows),
                   first_rng_mismatch=rng[0]["tick"] if rng else None)
    (args.out / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")
    print(json.dumps(summary))
    if ref["events"] and args.check_collapse:
        live_state(ref, gd, states)
    return int(bool(low or different))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ink", type=Path)
    parser.add_argument("godot", type=Path)
    parser.add_argument("ink_state", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument("--threshold", type=float, default=0.95)
    parser.add_argument("--check-collapse", action="store_true")
    raise SystemExit(run(parser.parse_args()))
