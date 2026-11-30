"""Read the C01 Blender master back and verify its immutable part interfaces."""
import gzip
import hashlib
import json
import math
import os
from pathlib import Path
import sys

import bpy
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "docs/design/moon-court/c01"
DATA = ROOT / "scenes/moon-court-data"
manifest = json.loads((BASE / "manifest.json").read_text())
model = json.loads((DATA / "model.json").read_text())
parts = {p["id"]: p for owner in manifest["objects"] for p in owner["parts"]}
assert len(parts) == len(model["parts"]) == 468
assert model["cad_sha256"] == bpy.context.scene["cad_mesh_sha256"] == manifest["source_mesh_sha256"]
assembly = bpy.data.collections["C01 • detailed assembly"]
assert {c.name.split("_", 1)[0] for c in assembly.children} == {o["id"] for o in manifest["objects"]}
seen = set()
peak = 0.0
mesh_count = 0
for group in assembly.children:
    for mesh in group.objects:
        part = parts[mesh["part_id"]]
        assert mesh.type == "MESH" and mesh.data.polygons and mesh.data.materials
        assert group.name.split("_", 1)[0] == part["owner"]
        assert mesh["component"] == part["source"]
        assert list(mesh["world_datum_mm"]) == part["datum_world_mm"]
        err = math.dist([v * 1000 for v in mesh.location], part["datum_world_mm"])
        peak = max(peak, err)
        assert err < .002, (mesh.name, err)
        seen.add(part["id"])
        mesh_count += 1
assert seen == set(parts)

raw = gzip.decompress((DATA / "static-surfaces.f32.gz").read_bytes())
assert hashlib.sha256(raw).hexdigest() == model["surface_sha256"]
rows = np.frombuffer(raw, dtype="<f4").reshape(-1, model["stride"])
assert np.all(np.isfinite(rows)) and len(rows) == model["splat_rows"]
assert model["schema"] == 2 and model["stride"] == 14
assert np.all(rows[:, 9:12] > 0)
axis = rows[:, 6:9]
oriented = np.linalg.norm(axis, axis=1) > .5
assert np.allclose(np.linalg.norm(axis[oriented], axis=1), 1, atol=1e-5)
assert np.allclose(np.sum(axis[oriented]*rows[oriented, 3:6],axis=1), 0, atol=1e-5)
keys = rows[:, -1].astype(np.int64)
assert np.all(rows[:, -1] == keys) and 0 <= keys.min() <= keys.max() < len(parts)
counts = np.bincount(keys, minlength=len(parts))
assert {part["id"] for part in model["parts"]} == seen
assert list(counts) == [part["rows"] for part in model["parts"]]
assert [part["id"] for part in model["parts"] if not part["rows"]] == ["P02-001"]
print(json.dumps({
    "blender": bpy.app.version_string,
    "scene": bpy.context.scene["baseline"],
    "design_collections": len(assembly.children),
    "original_part_ids": len(parts),
    "editable_meshes": mesh_count,
    "max_origin_error_mm": peak,
    "surface_samples": len(rows),
    "optical_part": "P02-001",
    "surface_sha256": model["surface_sha256"],
}, indent=2), flush=True)
if os.environ.get("C01_EXIT_WITHOUT_AUDIO_CALLBACK") == "1":
    os._exit(0)
