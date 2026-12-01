#!/usr/bin/env python3
"""Audit the two PixelFX response atlases against their actual CAD row binding."""
import argparse
from collections import Counter
import gzip
import json
from pathlib import Path
import sys

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import build_linked_wonder_responses as target


def read_atlas(w, program):
    path = ROOT / "scenes" / "linked-fx-data" / (program + "-light")
    meta = json.loads(path.with_suffix(".json").read_text())
    buf = gzip.decompress(path.with_suffix(".rgba.gz").read_bytes())
    assert meta["program"] == program and meta["scene"] == w.scene
    assert meta["native_sha256"] == w.native_sha and meta["cad_sha256"] == w.cad_sha
    assert target.digest(buf) == meta["sha256"]
    assert meta["rows"] == w.rows and meta["width"] == target.WIDTH
    texels = np.frombuffer(buf, dtype=np.uint8).reshape(meta["height"], target.WIDTH, 4)
    rgba = texels.reshape(-1, 4)
    assert not np.any(rgba[w.rows:])
    return rgba[:w.rows], meta


def verify(program, evidence):
    w = target.Wonder(program, None)
    rgba, meta = read_atlas(w, program)
    count = Counter()
    paths = meta["debris"]["tracks"]
    assert meta["debris"]["sample_hz"] == 60
    hit_data = json.loads((evidence / (program + "-contacts.json")).read_text())
    assert hit_data["atlas_sha256"] == meta["sha256"]
    assert len(paths) == len(hit_data["full_cad_contacts"])
    intersections = []
    all_support = set(w.by_obj[np.any(rgba > 0, axis=1)])
    if program == "arena_lightning":
        assert np.any(rgba[:, 3]) and not np.any(rgba[w.by_id != "P02-001", 3])
        assert all_support <= {"P02", "P03", "P04", "P05", "P06", "P07", "P08"}
        assert np.all(rgba[w.by_id != "P02-001", 0] == 0)
        p = target.SAND
        fixed_hit = w.trace(p + [0., 1., 0.], p - [0., .4, 0.])
        assert fixed_hit["part"] == "P02-001" and abs(fixed_hit["point"][1] - .435) < 1.e-9
    else:
        assert np.all(rgba[:, 3] == 0)
        assert all_support == {"P08", "P09", "P10", "P11", "P12", "P13", "P14", "P20"}
        assert np.all(rgba[np.linalg.norm(w.p[:, [0, 2]], axis=1) > 3.40 + 1.e-8] == 0)
    for i, (spec, receipts) in enumerate(zip(paths, hit_data["full_cad_contacts"])):
        start, hold, radius, rgb, data = spec
        xyz = np.array(data, dtype=np.float32).reshape(-1, 3).astype(float)
        assert len(xyz) > 2 and np.isfinite(xyz).all() and .014 < radius < .064
        for a, b in zip(xyz, xyz[1:]):
            if hit := w.trace(a, b):
                intersections.append((i, hit["part"], hit["point"].tolist()))
        for receipt in receipts:
            hit = w.trace(np.array(receipt["from_point"]), np.array(receipt["to_point"]))
            assert hit["part"] == receipt["part"] and hit["face"] == receipt["face"]
            assert np.linalg.norm(hit["point"] - receipt["point"]) < 1.e-8
            count[hit["obj"]] += 1
        if program == "summit_cast":
            assert 177 <= start <= 193 and start + hold + len(xyz) < 266
            landing = receipts[-1]
            assert len(receipts) == 1 and landing["n"][1] > .68 and landing["point"][1] >= 3.18
            assert np.linalg.norm(xyz[-1] - landing["point"] - .018*np.array(landing["n"])) < 2.e-6
    assert not intersections, intersections
    expected = {"P02": 71} if program == "arena_lightning" else {f"P{i:02d}": 13 for i in range(11, 15)}
    assert dict(count) == expected
    return dict(native_rows=w.rows, validated_contact_objects=dict(count), track_count=len(paths),
                swept_track_center_violations=intersections, receive=list(sorted(all_support)),
                sha256=meta["sha256"])


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--evidence", type=Path, required=True)
    p.add_argument("--report", type=Path, required=True)
    a = p.parse_args()
    result = {program: verify(program, a.evidence) for program in target.SCENES}
    out = json.dumps(result, indent=2) + "\n"
    a.report.write_text(out)
    print(out, end="")


if __name__ == "__main__":
    main()
