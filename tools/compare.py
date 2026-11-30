#!/usr/bin/env python3
"""Side-by-side sheet: Ink CPU render | Godot (pixel pass) | Godot raw, one row per scene."""
import argparse
import json
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw

root = Path(__file__).resolve().parent.parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("godot_dir", nargs="?", default="records/godot")
parser.add_argument("output_dir", nargs="?", default="records/compare")
parser.add_argument("--threshold", type=float, help="fail if any unrounded match32 value is below this")
parser.add_argument("--view-refs", type=Path, help="also compare views.json captures to the Ink references in this directory")
parser.add_argument("--view-threshold", type=float, help="require all three novel views per selected scene to meet this match32 value")
parser.add_argument("--only", help="comma-separated scene IDs for an isolated render trial")
args = parser.parse_args()
for threshold in (args.threshold, args.view_threshold):
    if threshold is not None and not 0 <= threshold <= 1:
        parser.error("threshold must be between 0 and 1")
if args.view_threshold is not None and not args.view_refs:
    parser.error("--view-threshold requires --view-refs")
gd = root / args.godot_dir
out = root / args.output_dir
out.mkdir(parents=True, exist_ok=True)
W, H = 450, 310
rows = []
scores = {}
only = set(args.only.split(",")) if args.only else None
for style in sorted((root / "godot/assets").glob("s*/style.json")):
    sid = style.parent.name
    if only is not None and sid not in only:
        continue
    meta = json.loads(style.read_text())
    ref_full = Image.open(root / f"records/ink-ref/{sid}.ppm").convert("RGB")
    # Score on Ink's own art grid: share of cells whose colour is within 32/255 (max channel) of Ink's.
    got = np.asarray(Image.open(gd / f"{sid}.png").convert("RGB").resize(ref_full.size, Image.NEAREST)).astype(int)
    diff = np.abs(got - np.asarray(ref_full).astype(int)).max(axis=2)
    scores[sid] = {"name": meta["name"], "match32": float((diff <= 32).mean()), "mean_abs": round(float(diff.mean()), 1)}
    ref = ref_full.resize((W, H), Image.NEAREST)
    a = Image.open(gd / f"{sid}.png").convert("RGB").resize((W, H), Image.NEAREST)
    b = Image.open(gd / f"{sid}-raw.png").convert("RGB").resize((W, H), Image.NEAREST)
    row = Image.new("RGB", (W * 3, H + 16), "black")
    for i, im in enumerate((ref, a, b)):
        row.paste(im, (i * W, 16))
    ImageDraw.Draw(row).text((4, 2), f"{sid} {meta['name']}  ({meta['count']} splats)   Ink CPU | Godot pixel | Godot raw", fill="white")
    row.save(out / f"{sid}.png")
    rows.append(row)
if not rows or (only is not None and scores.keys() != only):
    parser.error("no matching captures or unknown scene in --only")
sheet = Image.new("RGB", (W * 3, (H + 16) * len(rows)))
for i, r in enumerate(rows):
    sheet.paste(r, (0, i * (H + 16)))
sheet.save(out / "all.png")
(out / "scores.json").write_text(json.dumps(scores, indent=2))
for k, v in scores.items():
    print(k, v)
print(out / "all.png", len(rows))
view_scores = {}
if args.view_refs:
    views = json.loads((gd / "views.json").read_text())
    if views.get("renderer") != "native" or views.get("version") != 1:
        parser.error("view comparison expects a version 1 native views manifest")
    by_scene = {}
    seen = set()
    for view in views["views"]:
        stem = view["stem"]
        sid = view["scene"]
        if only is not None and sid not in only:
            continue
        if sid not in scores or stem not in {f"{sid}-{suffix}" for suffix in ("side", "back", "top")} or stem in seen:
            parser.error(f"unrecognized or repeated view {stem}")
        seen.add(stem)
        ref = Image.open(args.view_refs / f"{stem}.ppm").convert("RGB")
        image = Image.open(gd / f"{stem}.png").convert("RGB")
        if image.size != (views["width"], views["height"]):
            parser.error(f"unexpected view dimensions for {stem}")
        diff = np.abs(np.asarray(ref, dtype=np.int16) - np.asarray(image.resize(ref.size, Image.Resampling.NEAREST), dtype=np.int16)).max(axis=2)
        score = float((diff <= 32).mean())
        row = Image.new("RGB", (3 * W, H + 16))
        mask = Image.fromarray(np.where(diff > 32, 255, 0).astype(np.uint8))
        for i, im in enumerate((ref, image, mask)):
            row.paste(im.resize((W, H), Image.Resampling.NEAREST), (i * W, 16))
        ImageDraw.Draw(row).text((4, 2), f"{stem}  match32={score:.5f}  Ink CPU | Godot native | diff > 32", fill="white")
        by_scene.setdefault(sid, []).append((stem, score, row))
    if args.view_threshold is not None and len(seen) != 3 * len(scores):
        parser.error("required side, back or top view is missing")
    novel = out / "views"
    novel.mkdir(exist_ok=True)
    for sid, items in by_scene.items():
        sheet = Image.new("RGB", (3 * W, (H + 16) * len(items)))
        for i, (stem, score, row) in enumerate(items):
            sheet.paste(row, (0, i * (H + 16)))
            view_scores[stem] = score
        sheet.save(novel / f"{sid}.png")
    (novel / "scores.json").write_text(json.dumps(view_scores, indent=2) + "\n")
    print(novel / "scores.json", len(view_scores), "views")
failed = False
if args.threshold is not None:
    below = [sid for sid, row in scores.items() if row["match32"] < args.threshold]
    if below:
        print(f"below {args.threshold}: {' '.join(below)}")
        failed = True
if args.view_threshold is not None:
    below = [stem for stem, score in view_scores.items() if score < args.view_threshold]
    if below:
        print(f"views below {args.view_threshold}: {' '.join(below)}")
        failed = True
raise SystemExit(int(failed))
