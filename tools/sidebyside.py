#!/usr/bin/env python3
"""Compare manifest-aligned Ink/Godot frames, or assemble the legacy video with no arguments."""
import argparse
import json
import sys
from pathlib import Path
from statistics import mean

import numpy as np
from PIL import Image, ImageDraw


def read_manifest(folder):
    meta = json.loads((folder / "manifest.json").read_text())
    if meta.get("version") != 1 or meta.get("hz") != 30:
        raise ValueError(f"{folder}: expected version 1 / 30 Hz")
    frames = {}
    for frame in meta["frames"]:
        tick = frame["tick"]
        if type(tick) is not int or tick < 0 or tick in frames:
            raise ValueError(f"{folder}: invalid or repeated tick {tick}")
        if Path(frame["file"]).name != frame["file"]:
            raise ValueError(f"{folder}: expected a frame filename at tick {tick}")
        frames[tick] = frame
    if not frames:
        raise ValueError(f"{folder}: no frames")
    return meta, frames


def same_camera(a, b):
    if a["ortho"] != b["ortho"]:
        return False
    fields = ["eye", "target", "up"] if "up" in a or "up" in b else ["eye", "target"]
    if any(not np.allclose(a[k], b[k], atol=0.002, rtol=0) for k in fields):
        return False
    lens = "size" if a["ortho"] else "fov"
    return bool(np.isclose(a[lens], b[lens], atol=0.01, rtol=0))


def same_events(a, b):
    if not isinstance(a, list) or not isinstance(b, list) or len(a) != len(b):
        return False
    for ref, got in zip(a, b):
        if not isinstance(ref, dict) or not isinstance(got, dict):
            return False
        if {k: v for k, v in ref.items() if k not in ("origin", "direction")} != {
            k: v for k, v in got.items() if k not in ("origin", "direction")
        }:
            return False
        for field in ("origin", "direction"):
            x, y = np.asarray(ref[field]), np.asarray(got[field])
            # Godot parses and rewrites doubles when recording the event request.
            if x.shape != (3,) or y.shape != (3,) or not np.allclose(x, y, atol=1e-12, rtol=0):
                return False
    return True


def images(ref, got, size):
    with Image.open(ref) as im:
        ink = im.convert("RGB")
    with Image.open(got) as im:
        if im.size != size:
            raise ValueError(f"{got}: expected {size}, got {im.size}")
        gd = im.convert("RGB").resize(ink.size, Image.Resampling.NEAREST)
    diff = np.abs(np.asarray(ink, dtype=np.int16) - np.asarray(gd, dtype=np.int16)).max(axis=2)
    return ink, gd, diff


def compare(reference, actual, out, threshold):
    ref, ref_frames = read_manifest(reference)
    got, got_frames = read_manifest(actual)
    for k in ("scene", "source", "seed", "width", "height"):
        if ref[k] != got[k]:
            raise ValueError(f"manifest mismatch in {k}")
    if not same_events(ref["events"], got["events"]):
        raise ValueError("manifest mismatch in events")
    if ref_frames.keys() != got_frames.keys():
        missing = sorted(ref_frames.keys() - got_frames.keys())
        extra = sorted(got_frames.keys() - ref_frames.keys())
        raise ValueError(f"missing ticks {missing}, extra ticks {extra}")
    size = (ref["width"], ref["height"])
    scores = []
    for tick in sorted(ref_frames):
        a, b = ref_frames[tick], got_frames[tick]
        if not same_camera(a["camera"], b["camera"]):
            raise ValueError(f"camera mismatch at tick {tick}: {a['camera']} vs {b['camera']}")
        _, _, diff = images(reference / a["file"], actual / b["file"], size)
        scores.append({"tick": tick, "match32": float((diff <= 32).mean())})
    worst = min(scores, key=lambda row: row["match32"])
    below = sum(row["match32"] < threshold for row in scores)
    report = {
        "scene": ref["scene"], "source": ref["source"], "seed": ref["seed"], "hz": ref["hz"],
        "renderer": got["renderer"], "threshold": threshold, "below_threshold": below,
        "mean_match32": mean(row["match32"] for row in scores), "worst": worst, "frames": scores,
    }
    out.mkdir(parents=True, exist_ok=True)
    (out / "scores.json").write_text(json.dumps(report, indent=2) + "\n")
    tick = worst["tick"]
    ink, gd, diff = images(reference / ref_frames[tick]["file"], actual / got_frames[tick]["file"], size)
    panel = Image.new("RGB", (3 * size[0], size[1]))
    mask = Image.fromarray(np.where(diff > 32, 255, 0).astype(np.uint8))
    for i, im in enumerate((ink, gd, mask)):
        panel.paste(im.resize(size, Image.Resampling.NEAREST), (i * size[0], 0))
    panel.save(out / "worst.png")
    print(f"{ref['scene']} {len(scores)} frames: mean {report['mean_match32']:.5f}, "
          f"worst {worst['match32']:.5f} at tick {tick}, {below} below {threshold}")
    return 1 if below else 0


def assemble_video():
    root = Path(__file__).resolve().parent.parent
    out = root / "records/sidebyside/frames"
    out.mkdir(parents=True, exist_ok=True)
    scenes = sorted(p.parent.name for p in (root / "godot/assets").glob("s*/style.json"))
    k = 0
    for i, sid in enumerate(scenes):
        name = json.loads((root / f"godot/assets/{sid}/style.json").read_text())["name"]
        for f in range(45):
            ink = Image.open(root / f"records/inkmotion/{sid}/f{f:04d}.ppm").convert("RGB")
            px = round(900 / ink.width)
            ink = ink.resize((ink.width * px, ink.height * px), Image.Resampling.NEAREST).crop((0, 0, 900, 620))
            gd = Image.open(root / f"records/godotmotion/f{i * 45 + f + 1:08d}.png").convert("RGB")
            frame = Image.new("RGB", (1800, 620))
            frame.paste(ink, (0, 0))
            frame.paste(gd, (900, 0))
            d = ImageDraw.Draw(frame)
            d.rectangle((0, 596, 1800, 620), fill=(0, 0, 0))
            d.text((8, 602), f"{sid} {name} - Ink Studio CPU renderer", fill=(255, 255, 255))
            d.text((908, 602), "Godot 4.7 (patched GDGS + Ink motion/fog/skinning)", fill=(255, 255, 255))
            frame.save(out / f"{k:05d}.png")
            k += 1
    print(k, "frames")


def main():
    if len(sys.argv) == 1:
        assemble_video()
        return 0
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reference", type=Path)
    parser.add_argument("godot", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument("--threshold", type=float, default=0.95)
    args = parser.parse_args()
    if not 0 <= args.threshold <= 1:
        parser.error("threshold must be between 0 and 1")
    try:
        return compare(args.reference, args.godot, args.out, args.threshold)
    except (OSError, ValueError, TypeError, KeyError) as exc:
        parser.exit(2, f"sidebyside: {exc}\n")


if __name__ == "__main__":
    sys.exit(main())
