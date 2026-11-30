"""Read the labeled Blender assembly back without the generation process."""
import json
import os
from pathlib import Path
import sys

import bpy

p=Path(__file__).resolve().parents[1]
catalog=json.loads((p/"manifest.json").read_text())
source={(q["part"],q["name"]):q for q in json.loads((p/"data/c01-mesh-data.json").read_text())["meshes"]}
scene=bpy.context.scene
assert scene.unit_settings.system=="METRIC" and len(bpy.data.libraries)==0
assert scene["source_mesh_sha256"]==catalog["source_mesh_sha256"]
collection=bpy.data.collections["C01 · INDIVIDUAL COMPONENTS"]
assert len(collection.children)==len(catalog["objects"])==13
bpy.context.view_layer.update()
all_ids=set()
err=0.0
for group in catalog["objects"]:
    col=collection.children[group["id"]+"_"+group["name_en"]]
    assert {o.name for o in col.objects}=={r["id"] for r in group["parts"]}
    for ref in group["parts"]:
        o=col.objects[ref["id"]]
        m=source[(group["id"][1:],ref["source"])]
        assert o["object"]==group["id"] and o["source_mesh"]==ref["source"] and o["functional_group"]==ref["section"]
        assert tuple(o["explode_offset_mm"])==tuple(ref["explode_offset_mm"])
        assert not o.hide_render and not o.hide_get()
        assert len(o.data.vertices)==len(m["v"]) and [tuple(i.vertices) for i in o.data.polygons]==[tuple(i) for i in m["f"]]
        for v,x in zip(o.data.vertices,m["v"]):
            q=o.matrix_world@v.co
            err=max(err,max(abs(a*1000-b) for a,b in zip(q,x)))
        all_ids.add(ref["id"])
assert len(all_ids)==len(source)==468 and err<.002
check=p/"verification.json"
data=json.loads(check.read_text())
data["blender_readback"]={"version":bpy.app.version_string,"collections":len(collection.children),
                           "labeled_parts":len(all_ids),"max_world_vertex_error_mm":err,
                           "external_libraries":0,"restored_assembled_state":True}
check.write_text(json.dumps(data,ensure_ascii=False,indent=2)+"\n",encoding="utf-8")
print("C01 scene reopened:",data["blender_readback"],flush=True)
if os.environ.get("C01_EXIT_WITHOUT_AUDIO_CALLBACK")=="1":
    sys.stdout.flush()
    sys.stderr.flush()
    os._exit(0)
