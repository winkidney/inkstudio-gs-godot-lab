#!/usr/bin/env python3
"""Verify production moonrise proof frames and same-time source isolation."""
import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw


def rgb(folder, stem):
    with Image.open(folder / f"{stem}.png") as source:
        return np.asarray(source.convert("RGB"), dtype=np.int16)


def diff(a, b):
    return np.max(np.abs(a-b), axis=-1)


def measure(d):
    y, x = np.where(d > 0)
    strong = int(np.count_nonzero(d > 32))
    return {
        "changed": int(x.size),
        "delta32": strong,
        "delta32_pct": round(100 * strong / d.size, 5),
        "bbox_xyxy_inclusive": [int(x.min()), int(y.min()), int(x.max()), int(y.max())] if x.size else None,
    }


def window_mask(camera, axis, normal, lane, y=(1.28, 3.01)):
    eye = np.array(camera["eye"], dtype=float) - camera["target"]
    eye /= np.linalg.norm(eye)
    up = np.array(camera["up"])
    right = np.cross(up, eye)
    factor = 270 / camera["size"]
    points = []
    for u, height in [(lane-.2945,y[0]),(lane+.2945,y[0]),(lane+.2945,y[1]),(lane-.2945,y[1])]:
        at = axis*u + normal + np.array([0,height,0]) - camera["target"]
        points.append((240+np.dot(at,right)*factor,135-np.dot(at,up)*factor))
    mask = Image.new("L",(480,270))
    ImageDraw.Draw(mask).polygon(points,fill=1)
    return np.asarray(mask,dtype=bool)


def audit(captures):
    full, little = captures/"native-stills", captures/"stills-450"
    repo = Path(__file__).resolve().parents[1]
    style = json.loads((repo/"godot/assets/s15/style.json").read_text())
    rig = json.loads((repo/"godot/moon/hall-light.json").read_text())
    pal = {tuple(bytes.fromhex(v[1:])) for v in style["pal"]} | {tuple(style["bg"])}
    tested = {}
    for folder, shape in ((full,(270,480,3)),(little,(310,450,3))):
        count = 0
        for p in sorted(folder.glob("*.png")):
            src = rgb(folder,p.stem)
            assert src.shape == shape, p
            assert set(map(tuple,np.unique(src.reshape(-1,3),axis=0))) <= pal, p
            count += 1
        tested[str(shape[:2][::-1])] = count
    assert all(tested.values()), tested
    views = json.loads((full/"views.json").read_text())["shots"]
    w = views["f133"]["camera"]
    assert w == views["f000"]["camera"] == views["f299"]["camera"]
    assert all(.86 < v < 1.02 for v in views["f133"]["lamps"])
    on = rgb(full,"f133")
    opening = measure(diff(on,rgb(full,"f000")))
    assert opening["delta32_pct"] >= 10, opening
    controls = {name:measure(diff(on,rgb(full,"f133-"+name))) for name in (
        "hall-off","paper-off","warm-receiver-mirror-off","plane-mirror-off","moon-mirror-off",
        "water-spill-off","ripple-off","air-off")}
    for name in ("hall-off","paper-off","warm-receiver-mirror-off","moon-mirror-off","water-spill-off","air-off"):
        assert controls[name]["delta32"] > 0, name
    paper = diff(on,rgb(full,"f133-paper-off"))
    axis = np.array(rig["wall_axis"])
    normal = np.array(rig["wall_normal"]) * (rig["plane"]-.014)
    bays = [int(np.count_nonzero((paper>32)&window_mask(w,axis,normal,u))) for u in rig["panel_centers"]]
    assert all(v>40 for v in bays), bays
    flight = measure(diff(rgb(full,"f299"),rgb(full,"f299-flight-off")))
    ring = measure(diff(rgb(full,"f332"),rgb(full,"f332-halo-off")))
    assert flight["delta32"] > 100 and ring["delta32"] > 20
    pestle = abs(views["f152"]["pestle_cell"][1]-views["f164"]["pestle_cell"][1])
    assert pestle >= 15
    return {
        "palette_exact_captures":tested,
        "f000_to_f133_same_camera_includes_moonrise":opening,
        "same_tick_f133":controls,
        "paper_delta32_by_projected_cad_window":bays,
        "f299_flight_toggle":flight,
        "f332_ring_toggle":ring,
        "pestle_stroke_cells":round(pestle,3),
    }


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("captures",type=Path)
    cli.add_argument("report",type=Path)
    args = cli.parse_args()
    data = audit(args.captures)
    args.report.write_text(json.dumps(data,indent=2)+"\n",encoding="utf-8")
    print("Moonrise visual gates passed " + json.dumps(data["f000_to_f133_same_camera_includes_moonrise"]))
