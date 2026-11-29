#!/usr/bin/env python3
"""Side-by-side sheet: Ink CPU render | Godot (pixel pass) | Godot raw, one row per scene."""
import json, sys
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw

root = Path(__file__).resolve().parent.parent
gd = root / (sys.argv[1] if len(sys.argv) > 1 else "records/godot")
out = root / (sys.argv[2] if len(sys.argv) > 2 else "records/compare")
out.mkdir(parents=True, exist_ok=True)
W, H = 450, 310
rows = []
scores = {}
for style in sorted((root / "godot/assets").glob("s*/style.json")):
    sid = style.parent.name
    meta = json.loads(style.read_text())
    ref_full = Image.open(root / f"records/ink-ref/{sid}.ppm").convert("RGB")
    # Score on Ink's own art grid: share of cells whose colour is within 32/255 (max channel) of Ink's.
    got = np.asarray(Image.open(gd / f"{sid}.png").convert("RGB").resize(ref_full.size, Image.NEAREST)).astype(int)
    diff = np.abs(got - np.asarray(ref_full).astype(int)).max(axis=2)
    scores[sid] = {"name": meta["name"], "match32": round(float((diff <= 32).mean()), 3), "mean_abs": round(float(diff.mean()), 1)}
    ref = ref_full.resize((W, H), Image.NEAREST)
    a = Image.open(gd / f"{sid}.png").convert("RGB").resize((W, H), Image.NEAREST)
    b = Image.open(gd / f"{sid}-raw.png").convert("RGB").resize((W, H), Image.NEAREST)
    row = Image.new("RGB", (W * 3, H + 16), "black")
    for i, im in enumerate((ref, a, b)):
        row.paste(im, (i * W, 16))
    ImageDraw.Draw(row).text((4, 2), f"{sid} {meta['name']}  ({meta['count']} splats)   Ink CPU | Godot pixel | Godot raw", fill="white")
    row.save(out / f"{sid}.png")
    rows.append(row)
sheet = Image.new("RGB", (W * 3, (H + 16) * len(rows)))
for i, r in enumerate(rows):
    sheet.paste(r, (0, i * (H + 16)))
sheet.save(out / "all.png")
(out / "scores.json").write_text(json.dumps(scores, indent=2))
for k, v in scores.items():
    print(k, v)
print(out / "all.png", len(rows))
