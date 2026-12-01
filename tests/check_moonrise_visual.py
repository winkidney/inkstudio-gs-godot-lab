#!/usr/bin/env python3
"""Audit native-grid moonrise shots and same-tick optical source interventions."""

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image


def image(folder, name):
    with Image.open(folder / f"{name}.png") as shot:
        return np.asarray(shot.convert("RGB"), dtype=np.int16)


def changes(lit, control):
    d = np.max(np.abs(lit - control), axis=2)
    ys, xs = np.where(d > 0)
    assert xs.size, "the tested source made no visible difference"
    strong = int(np.count_nonzero(d > 32))
    found, counts = np.unique(lit[ys, xs], axis=0, return_counts=True)
    return {
        "pixels": int(xs.size),
        "over_32_pixels": strong,
        "over_32_percent_of_frame": round(100 * strong / d.size, 4),
        "bbox_xyxy_inclusive": [int(xs.min()), int(ys.min()), int(xs.max()), int(ys.max())],
        "dominant_rgb": [int(v) for v in found[counts.argmax()]],
    }


def audit(captures):
    full, thumbnail = captures / "final-stills", captures / "stills-450"
    repo = Path(__file__).resolve().parents[1]
    style = json.loads((repo / "godot/assets/s15/style.json").read_text())
    palette = {tuple(bytes.fromhex(color[1:])) for color in style["pal"]} | {tuple(style["bg"])}
    checked = 0
    for folder, shape in ((full, (270, 480, 3)), (thumbnail, (310, 450, 3))):
        for path in sorted(folder.glob("*.png")):
            if "raw-mirror" in path.name:
                continue
            rgb = image(folder, path.stem)
            assert rgb.shape == shape, (path, rgb.shape)
            assert {tuple(row) for row in np.unique(rgb.reshape(-1, 3), axis=0)} <= palette, path
            checked += 1
    assert checked >= 25, checked
    water = image(full, "f070")
    optics = {
        source: changes(water, image(full, f"f070-mirror-source-{index}-off"))
        for source, index in (("moon", 1), ("east_lamp", 3), ("west_lamp", 5))
    }
    assert optics["moon"]["over_32_pixels"] > 500
    for key in ("east_lamp", "west_lamp"):
        red, green, blue = optics[key]["dominant_rgb"]
        assert red > green > blue and optics[key]["over_32_pixels"] > 0, optics[key]
    flight = changes(image(full, "f222"), image(full, "f222-flight-off"))
    assert flight["bbox_xyxy_inclusive"][3] - flight["bbox_xyxy_inclusive"][1] >= 100
    halo = changes(image(full, "f274"), image(full, "f274-halo-off"))
    assert halo["over_32_pixels"] > 40
    view = json.loads((full / "views.json").read_text())["views"]
    rise = abs(view["f000"]["moon_cell"][1] - view["f070"]["moon_cell"][1])
    pestle = abs(view["f108"]["pestle_cell"][1] - view["f120"]["pestle_cell"][1])
    assert rise > 50.0 and pestle > 15.0
    moon_up = changes(image(full, "f070"), image(full, "f000"))
    return {
        "palette_checked_frames_480_and_450": checked,
        "same_frame_optical_toggles_f070": optics,
        "same_frame_f222_trail_toggle": flight,
        "same_frame_f274_halo_toggle": halo,
        "moonrise_f000_to_f070_same_camera_includes_court_clock": moon_up,
        "moon_rise_cells_at_480": round(rise, 3),
        "pestle_stroke_cells_at_480": round(pestle, 3),
    }


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("captures", type=Path)
    cli.add_argument("report", type=Path)
    args = cli.parse_args()
    result = audit(args.captures)
    args.report.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(f"Moonrise: {result['palette_checked_frames_480_and_450']} palette-exact native-grid captures")
