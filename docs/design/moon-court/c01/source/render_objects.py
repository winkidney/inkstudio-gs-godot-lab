"""Orthographic part studies. Their placements are the ones exported to object DXF."""
from pathlib import Path
import json
import os
import sys
from collections import defaultdict

import bpy
from mathutils import Vector

ROOT=Path(__file__).resolve().parents[1]
blob=json.loads((ROOT/"data/c01-mesh-data.json").read_text())
cat=json.loads((ROOT/"manifest.json").read_text())
bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete(use_global=False)
for unused in list(bpy.data.collections):
    if not unused.objects:
        bpy.data.collections.remove(unused)
scene=bpy.context.scene
scene.unit_settings.system="METRIC"
scene.unit_settings.length_unit="METERS"
scene["scope"]="C01-A01 frozen geometry. Exploded translations are metadata, not install positions."
scene["source_mesh_sha256"]=cat["source_mesh_sha256"]
scene.render.engine="BLENDER_WORKBENCH"
scene.render.image_settings.file_format="PNG"
scene.render.image_settings.color_mode="RGBA"
scene.render.resolution_percentage=100
scene.render.film_transparent=True
scene.view_settings.view_transform="Standard"
s=scene.display.shading
s.light="STUDIO"
s.color_type="MATERIAL"
s.show_shadows=True
s.show_cavity=True
s.cavity_type="BOTH"
s.cavity_ridge_factor=1.08
s.cavity_valley_factor=.72
s.curvature_ridge_factor=1.2
s.curvature_valley_factor=.82
s.show_object_outline=True
s.object_outline_color=(.075,.095,.14)
s.show_specular_highlight=False

def channel(c):
    x=int(c,16)/255
    return x/12.92 if x<.04045 else ((x+.055)/1.055)**2.4

materials={}
for n,h in blob["colors"].items():
    m=bpy.data.materials.new(n)
    m.diffuse_color=tuple(channel(h[i:i+2]) for i in (1,3,5))+(1.0,)
    materials[n]=m
parent=bpy.data.collections.new("C01 · INDIVIDUAL COMPONENTS")
scene.collection.children.link(parent)
model={(x["part"],x["name"]):x for x in blob["meshes"]}
rows={}
for g in cat["objects"]:
    layer=bpy.data.collections.new(g["id"]+"_"+g["name_en"])
    layer["cn"]=g["name"]
    layer["world_datum_mm"]=g["datum_world_mm"]
    parent.children.link(layer)
    for p in g["parts"]:
        source=model[(g["id"][1:],p["source"])]
        pos=Vector(p["datum_world_mm"])*.001
        mesh=bpy.data.meshes.new(p["id"]+"_mesh")
        mesh.from_pydata([Vector(v)*.001-pos for v in source["v"]],[],source["f"])
        mesh.update()
        ob=bpy.data.objects.new(p["id"],mesh)
        layer.objects.link(ob)
        ob.location=pos
        ob.data.materials.append(materials[p["material"]])
        ob["object"]=g["id"]
        ob["source_mesh"]=p["source"]
        ob["functional_group"]=p["section"]
        ob["cad_part_cn"]=p["label"]
        ob["explode_offset_mm"]=p["explode_offset_mm"]
        ob["installed_datum_mm"]=p["datum_world_mm"]
        if p["material"] in {"bark","flower","leaf","grass","rabbit","ear","eye"}:
            for polygon in mesh.polygons:
                polygon.use_smooth=True
        rows[p["id"]]=(ob,pos,Vector(p["explode_offset_mm"])*.001,source)

C=bpy.data.cameras.new("Object Orthographic")
C.type="ORTHO"
C.clip_start=.001
C.clip_end=250
camera=bpy.data.objects.new(C.name,C)
scene.collection.objects.link(camera)
scene.camera=camera
W,H=1380,1000
scene.render.resolution_x=W
scene.render.resolution_y=H
QUIRKS={
    "P01":(.50,-1,.80),"P02":(.16,-1,1.33),"P03":(.45,-1,.97),
    "P04":(.37,-1,.79),"P05":(.43,-1,1.13),"P06":(.40,-1,.53),
    "P07":(.39,-1,.67),"P08":(.64,-1,.74),"P09":(.48,-1,1.03),
    "P10":(.24,-1,.50),"P11":(.40,-1,.56),"P12":(.64,-1,.43),"P13":(.38,-1,1.65),
}

def camera_for(wd,points,margin=1.15):
    back=Vector(wd).normalized()
    fwd=-back
    right=fwd.cross(Vector((0,0,1))).normalized()
    up=right.cross(fwd).normalized()
    q=[(p.dot(right),p.dot(up),p.dot(back)) for p in points]
    low=[min(a[i] for a in q) for i in range(3)]
    high=[max(a[i] for a in q) for i in range(3)]
    mid=[(a+b)*.5 for a,b in zip(low,high)]
    out=right*mid[0]+up*mid[1]+back*(high[2]+max(high[0]-low[0],high[1]-low[1])*.75+.5)
    camera.location=out
    camera.rotation_euler=fwd.to_track_quat("-Z","Y").to_euler()
    C.ortho_scale=margin*max(high[0]-low[0],(high[1]-low[1])*W/H)
    bpy.context.view_layer.update()
    return out,right,up,fwd,C.ortho_scale

def visible_pins(group,origin,right,up,fwd,span):
    # Each leader is attached to a ray-verified, actually visible triangle.
    graph=bpy.context.evaluated_depsgraph_get()
    pins=[]
    for seq,section in enumerate(group["sections"]):
        possible=[]
        ids=set(section["parts"])
        for p in section["parts"]:
            ob,_,_,source=rows[p]
            loc=ob.location
            poly=ob.data.polygons
            indices=list(range(0,len(poly),max(1,len(poly)//27)))
            if poly:
                indices.append(len(poly)-1)
            for i in indices:
                w=poly[i].center+loc
                r=w-origin
                u=r.dot(right)
                v=r.dot(up)
                uv=(.5+u/span, .5-v/(span*H/W))
                possible.append((u,v,uv,p))
        center_u=sum(a[0] for a in possible)/len(possible)
        side=(-1 if center_u<0 else 1) if abs(center_u)>span*.075 else (-1 if seq%2==0 else 1)
        # Avoid the silhouette extreme so a leader can be read at small scale.
        possible.sort(key=lambda a:(abs(abs(a[0]/span)-.20)+.13*abs(a[0]/span) - .20*side*a[0]/span, -a[1]))
        fallback=(possible[0][2],possible[0][3])
        match=None
        for u,v,uv,no in possible:
            origin_ray=origin+right*u+up*v
            hit,loc,no0,index,ob,mat=scene.ray_cast(graph,origin_ray,fwd,distance=125)
            if hit and ob.name in ids:
                match=(uv,ob.name)
                break
        uv,p=(match if match is not None else fallback)
        pins.append({"id":section["id"],"uv":uv,"part":p,"visible_by_pick_ray":match is not None})
    return pins

def activate(group,explode=False):
    target="*" if group is None else group["id"]
    coords=[]
    for ident,(ob,pos,delta,source) in rows.items():
        show=target=="*" or ob["object"]==target
        ob.hide_render=not show
        ob.hide_set(not show)
        ob.location=pos+(delta if show and explode else Vector((0,0,0)))
        if show:
            change=delta if explode else Vector((0,0,0))
            coords.extend(Vector(v)*.001+change for v in source["v"])
    bpy.context.view_layer.update()
    return coords

evidence={}
for g in cat["objects"]:
    evidence[g["id"]]={}
    for key in ["assembled","exploded"]:
        exp=key=="exploded"
        pts=activate(g,exp)
        origin,right,up,forward,fit=camera_for(QUIRKS[g["id"]],pts)
        pins=visible_pins(g,origin,right,up,forward,fit) if exp else []
        file=ROOT/"objects"/g["id"]/f"raw-{key}.png"
        scene.render.filepath=str(file)
        bpy.ops.render.render(write_still=True)
        evidence[g["id"]][key]={
            "camera_location_mm":[p*1000 for p in origin],"view_dir":list(forward),"right":list(right),"up":list(up),
            "width_mm":fit*1000,"image_size":[W,H],"pins":pins,
        }
    print(g["id"],"assembly and exploded rendered; pins",[(p["id"],p["visible_by_pick_ray"]) for p in evidence[g["id"]]["exploded"]["pins"]],flush=True)

# Optional modeling handoff, opened in the assembled position.
verts=activate(None)
camera_for((.02,-1,.55),verts,1.10)
scene.render.filepath="//c01-render.png"
for s in bpy.data.screens:
    for area in s.areas:
        if area.type=="VIEW_3D":
            space=area.spaces.active
            space.region_3d.view_perspective="CAMERA"
            space.shading.color_type="MATERIAL"
bpy.context.preferences.filepaths.save_version=0
bpy.ops.wm.save_as_mainfile(filepath=str(ROOT/"c01-object-parts.blend"),compress=True)
(ROOT/"data/render-cameras.json").write_text(json.dumps(evidence,indent=2)+"\n")
print("C01",bpy.app.version_string,len(rows),"body meshes rendered exactly from the package",flush=True)
if os.environ.get("C01_EXIT_WITHOUT_AUDIO_CALLBACK")=="1":
    sys.stdout.flush()
    sys.stderr.flush()
    os._exit(0)
