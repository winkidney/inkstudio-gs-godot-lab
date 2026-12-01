#!/usr/bin/env python3
"""Measure the bounded scene responses in a native PixelFX take."""
import argparse
from pathlib import Path
from hashlib import sha256

import numpy as np
from PIL import Image, ImageDraw

from check_showreel import ROOT, pixels, read, take, write_json

PROFILES = {
    "moon_fireworks": ((49, 120), [49, 73]),
    "arena_lightning": ((81, 113), [81, 98, 111]),
    "summit_cast": ((122, 178), [123, 131, 177]),
}


def audit(folder, out, threshold):
    manifest = take(folder)
    rows = {}
    out.mkdir(parents=True, exist_ok=True)
    for shot in manifest["shots"]:
        name = shot.get("performance", "")
        if name not in PROFILES or name in rows:
            continue
        start, count = shot["first_frame"], shot["frames"]
        frames = manifest["frames"][start:start+count]
        assert frames and all(f["camera"] == frames[0]["camera"] and f["scene_time"] == frames[0]["scene_time"]
                              for f in frames), name
        original = pixels(folder / frames[0]["file"]).astype(np.int16)
        style = read(ROOT / "godot" / "assets" / shot["scene"] / "style.json")
        bg = style["bg"]
        allowed = {int(c[1:], 16) for c in style["pal"]} | {(bg[0] << 16) + (bg[1] << 8) + bg[2]}
        lo, hi = PROFILES[name][0]
        samples = {}
        for i in range(lo, min(hi + 1, count)):
            array = pixels(folder / frames[i]["file"])
            delta = np.abs(array.astype(np.int16) - original).max(axis=2)
            projection = delta > 32
            y, x = np.nonzero(projection)
            v = array.astype(np.uint32)
            rgb = (v[..., 0] << 16) + (v[..., 1] << 8) + v[..., 2]
            outside = set(np.unique(rgb[projection])) - allowed
            assert not outside, (name, i, outside)
            box = [int(x.min()), int(y.min()), int(x.max()), int(y.max())] if x.size else None
            samples[i] = {
                "pct_gt_32": float(100 * projection.mean()), "pct_ge_16": float(100 * (delta >= 16).mean()),
                "bbox": box, "changed": int(projection.sum()),
            }
        peak = max(samples, key=lambda i: samples[i]["pct_gt_32"])
        assert samples[peak]["pct_gt_32"] >= threshold, (name, samples[peak])
        hero = folder / frames[peak]["file"]
        control = folder / frames[0]["file"]
        output = out / f"{shot['scene']}-before-after.png"
        with Image.open(control) as a, Image.open(hero) as b:
            w, h = a.size
            plot = Image.new("RGB", (w * 2, h + 24), "#242332")
            plot.paste(a, (0, 0))
            plot.paste(b, (w, 0))
            text = ImageDraw.Draw(plot)
            text.text((8, h + 5), "ORIGINAL SAME VIEW", fill="#faf0da")
            text.text((w + 8, h + 5), f"{name} | f{peak} | {samples[peak]['pct_gt_32']:.2f}% RGB >32", fill="#faf0da")
            plot.save(output)
        rows[name] = {
            "scene": shot["scene"], "peak_frame": peak, **samples[peak],
            "timing_frames": {n: samples.get(n) for n in PROFILES[name][1]},
            "before": str(control), "after": str(hero), "comparison": str(output),
            "after_png_sha256": sha256(hero.read_bytes()).hexdigest(),
            "palette_outside": 0, "samples": samples,
        }
    assert rows.keys() == PROFILES.keys()
    write_json(out / "metrics.json", {"grid": manifest["grid"], "comparison": "unchanged camera and base scene time", "effects": rows})
    for name, stats in rows.items():
        print(name, "frame", stats["peak_frame"], f"{stats['pct_gt_32']:.2f}% (RGB >32)")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("take", type=Path)
    p.add_argument("out", type=Path)
    p.add_argument("--min-pct", type=float, default=0.0)
    args = p.parse_args()
    audit(args.take.resolve(), args.out.resolve(), args.min_pct)
