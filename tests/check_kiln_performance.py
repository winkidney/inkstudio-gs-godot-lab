#!/usr/bin/env python3
"""Check the packed S20 sidecar and optionally check a full render receipt."""
import argparse
import gzip
from hashlib import sha256
import json
from pathlib import Path
from zipfile import ZipFile

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "scenes/legendary-data/s20"
CAD = ROOT / "docs/design/legendary-creatures/production/L05-A01/L05-A01-cad.zip"


def read(path):
    return json.loads(path.read_text())


def pixels(path):
    with Image.open(path) as image:
        return np.asarray(image.convert("RGB"), dtype=np.int16)


def check_data():
    model = read(SOURCE / "model.json")
    data = SOURCE / "performance"
    spec = read(data / "manifest.json")
    with ZipFile(CAD) as zf:
        assert sha256(zf.read("L05-A01/mesh.json")).hexdigest() == spec["cad_sha256"]
    assert spec["cad_sha256"] == model["geometry_sha256"]
    assert spec["surface_sha256"] == model["surface_sha256"]
    assert spec["rows"] == model["rows"] and spec["width"] == 512
    assert spec["jet"]["outer_profile_m"] == read(SOURCE / "performance-spec.json")["jet"]["outer_profile_m"]
    times, layers = np.asarray(spec["pose_time"]), spec["pose_layer"]
    assert times[0] == 0 and times[-1] == spec["period"] == 8
    assert len(times) == len(layers) > 481 and np.all(np.diff(times) > 0)
    assert layers[0] == layers[-1] == 0 and max(layers) + 1 == spec["pose_layer_count"]
    assert np.max(np.abs(np.searchsorted(times, np.arange(481) / 60, side="left") - np.arange(481))) <= len(times) - 481
    assert np.allclose(times[np.searchsorted(times, np.arange(481) / 60)], np.arange(481) / 60)

    width, offsets = spec["width"], spec["spark_offsets"]
    sizes = {
        "bind": width * spec["row_height"] * 16,
        "tri": width * spec["triangle_height"] * 16,
        "pose": width * spec["pose_height"] * spec["pose_layer_count"] * 16,
        "heat": width * spec["row_height"] * len(spec["heat_time"]) * 4,
        "spark": offsets[-1] * 8 * 4,
    }
    assert len(offsets) == 482 and np.all(np.diff(offsets) >= 0)
    assert offsets[0] == offsets[1] == 0 and offsets[-1] == offsets[-2]
    for kind, length in sizes.items():
        table = spec["files"][kind]
        raw = gzip.decompress((data / (table["file"] + ".gz")).read_bytes())
        assert len(raw) == length == table["bytes"] and sha256(raw).hexdigest() == table["sha256"], kind
    return {"poses": len(times), "pose_layers": len(set(layers)), "rows": spec["rows"], "table_bytes": sizes}


def capture(run, lane, manifest, index):
    item = manifest["frames"][index]
    path = run / lane / item["file"]
    assert sha256(path.read_bytes()).hexdigest() == item["sha256"]
    return pixels(path)


def check_rec(run):
    proof_modes = ("proof-v3", "proof-v3-off")
    on, off = [read(run / lane / "manifest.json") for lane in proof_modes]
    assert on["grid"] == off["grid"] == [480, 270] and not on["no_fx"] and off["no_fx"]
    assert on["timeline_sha256"] == off["timeline_sha256"]
    asset = ROOT / "godot/assets/s20"
    current = read(asset / "style.json")
    palette = {tuple(bytes.fromhex(h.lstrip("#"))) for h in current["pal"]} | {tuple(current["bg"][:3])}
    by_shot = {}
    images = {}
    for i, shot in enumerate(on["shots"]):
        assert on["frames"][i]["camera"] == off["frames"][i]["camera"]
        a, b = [capture(run, lane, meta, i) for lane, meta in zip(proof_modes, (on, off))]
        assert set(map(tuple, np.unique(a.reshape(-1, 3), axis=0))) <= palette, shot["id"]
        delta = np.abs(a-b).max(axis=-1)
        by_shot[shot["id"]] = {f"pct_gt_{k}": 100 * float((delta > k).mean()) for k in (0, 11, 15, 32)}
        images[shot["id"]] = a
    assert by_shot["jet-peak"]["pct_gt_32"] >= 15.0
    assert by_shot["original-phase"]["pct_gt_0"] == by_shot["return-phase"]["pct_gt_0"] == 0.0
    assert np.array_equal(images["original-phase"], images["return-phase"])
    before, after = run / "baseline-b74b261", run / "capture-off"
    baseline = sorted(p.name for p in before.glob("*.png"))
    assert len(baseline) == 5
    for name in baseline:
        assert np.array_equal(pixels(before / name), pixels(after / name)), name
    for name in ("native.bin", "scene.ply", "sun-surfaces.bin", "sun-bvh.bin", "sun-triangles.bin"):
        assert sha256((run / "baseline-assets" / name).read_bytes()).digest() == sha256((asset / name).read_bytes()).digest()
    routes = read(run / "geometry.json")
    assert sum(routes["cast"]["first_hit_count"].values()) == 129
    assert routes["sparks"]["counts"]["floor_bounces_portal"] >= 10
    return {"changed_pixels": by_shot, "palette_outside_count": 0, "cycle_0_8_identical": True,
            "no_fx_identical_b74b261": baseline, "physical": {
                "rigged_splats": routes["rigged_splats"], "first_hit": routes["cast"]["first_hit_count"],
                **routes["sparks"]["counts"]}}


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--record", type=Path)
    args = p.parse_args()
    result = {"data": check_data()}
    if args.record:
        result["render"] = check_rec(args.record)
    print(json.dumps(result, indent=2))
