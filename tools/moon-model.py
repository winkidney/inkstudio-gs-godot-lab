"""Author the C01 detail mesh in Blender and sample only its real surfaces for Ink.

Run with Blender -b --factory-startup --disable-autoexec --python-exit-code 3.
The CAD file is an immutable reference; all modeling details are parented by part ID.
"""
from collections import Counter
import gzip
import hashlib
import json
from math import cos, pi, sin
import os
from pathlib import Path
import sys

import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
from moon_tree import refine as refine_tree
from moon_surface import rectangular_samples, triangular_samples
BASE = ROOT / "docs/design/moon-court/c01"
OUT = ROOT / "scenes/moon-court-data"
REVIEW = ROOT / "records/moon-model"
REVIEW.mkdir(parents=True, exist_ok=True)
OUT.mkdir(parents=True, exist_ok=True)
raw_path = BASE / "data/c01-mesh-data.json"
raw = json.loads(raw_path.read_text())
manifest = json.loads((BASE / "manifest.json").read_text())
cad = json.loads((BASE / "data/c01-datum.json").read_text())
assert hashlib.sha256(raw_path.read_bytes()).hexdigest() == manifest["source_mesh_sha256"]
assert len(raw["meshes"]) == 468
PAINT = {
    "base": "#61657f", "skirt": "#4b516b", "rim": "#a8a9bc", "water": "#222e48",
    "stone": "#aaaabd", "lightstone": "#bebacc", "rail": "#a1a3bb", "cap": "#cdc7d4",
    "island": "#818a93", "grass": "#85947d", "rock": "#9aa0b3",
    "wood": "#63546a", "wood_dark": "#4b4058", "wall": "#a8a1aa",
    "screen": "#aaa8ad", "tile": "#4a5575", "tile_dark": "#424b6a", "ridge": "#828ba8",
    "bark": "#766676", "leaf": "#a9b8a5", "flower": "#e9e6c9",
    "rabbit": "#e9e8d3", "ear": "#cad2b8", "eye": "#414b54", "lamp": "#ffcb75",
    "tile_edge": "#5b6787", "tile_fade": "#505b79",
    "bark_knot": "#63576a", "bud": "#d2d7b5", "flower_lit": "#faf2d9",
}
src_parts = [(g, p) for g in manifest["objects"] for p in g["parts"]]
table = {(g["id"][1:], p["source"]): (i, p) for i, (g, p) in enumerate(src_parts)}
meshes = []

bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete(use_global=False)
scene = bpy.context.scene
scene.unit_settings.system = "METRIC"
scene.unit_settings.length_unit = "METERS"
parent = bpy.data.collections.new("C01 • detailed assembly")
scene.collection.children.link(parent)
parts = {}
materials = {}

def rgb(key):
    h = PAINT[key]
    return np.array([int(h[i:i+2], 16) for i in (1,3,5)],dtype=float)

def srgb(v):
    return v / 12.92 if v < .04045 else ((v + .055) / 1.055) ** 2.4

for g in manifest["objects"]:
    sub = bpy.data.collections.new(g["id"]+"_"+g["name_en"])
    parent.children.link(sub)
    parts[g["id"]] = sub
for mat in PAINT:
    m=bpy.data.materials.new(mat)
    m.diffuse_color=tuple(srgb(c/255) for c in rgb(mat))+(1.0,)
    materials[mat]=m

def make(key, mat, verts, faces, detail=None, smooth=False):
    i,p=key
    k=p["id"]
    vertices=np.asarray(verts,dtype=float)
    origin=np.asarray(p["datum_world_mm"])*.001
    # The render/sampler both evaluate these authored mesh vertices. The source
    # assembly point is the object's local origin even on derived sub-parts.
    name=k if detail is None else k+"_"+detail
    msh=bpy.data.meshes.new(name)
    msh.from_pydata((vertices-origin).tolist(),[],[tuple(f) for f in faces])
    msh.update()
    ob=bpy.data.objects.new(name,msh)
    parts[p["owner"]].objects.link(ob)
    ob.location=origin
    ob["part_id"]=k
    ob["component"]=p["source"]
    ob["detail"]="" if detail is None else detail
    ob["world_datum_mm"]=p["datum_world_mm"]
    msh.materials.append(materials[mat])
    if smooth:
        for face in msh.polygons:
            face.use_smooth=True
    msh.calc_loop_triangles()
    meshes.append((i,p,mat,np.asarray([tuple(v.co) for v in msh.vertices])+np.asarray(ob.location),
                   np.asarray([tuple(f.vertices) for f in msh.loop_triangles],dtype=np.int32)))
    return ob

def key(group, name):
    return table[(group,name)]

for row in raw["meshes"]:
    if row["part"]=="10":
        continue
    v=np.asarray(row["v"],dtype=float)*.001
    f=np.asarray(row["f"],dtype=np.int32)
    p=key(row["part"],row["name"])
    mat=row["color"]
    make(p,mat,v,f,smooth=mat in ("rabbit","ear","eye"))

for name,mat,verts,faces,detail in refine_tree([row for row in raw["meshes"] if row["part"]=="10"]):
    make(key("10",name),mat,verts,faces,detail,smooth=mat.startswith("bark"))

def joined(items):
    vs=[];fs=[];offset=0
    for v,f in items:
        vs.extend(v)
        fs.extend(f+offset)
        offset += len(v)
    return vs,fs

def tube_curve(points,radius,sides=7):
    verts=[]
    for j,q in enumerate(points):
        before=points[max(0,j-1)]
        after=points[min(len(points)-1,j+1)]
        t=(Vector(after)-Vector(before)).normalized()
        u=t.cross(Vector((0,0,1))).normalized()
        if u.length_squared<.01:
            u=t.cross(Vector((1,0,0))).normalized()
        v=t.cross(u).normalized()
        for k in range(sides):
            phase=k*2*pi/sides
            verts.append(np.asarray(Vector(q)+radius*(u*cos(phase)+v*sin(phase))))
    f=[]
    for j in range(len(points)-1):
        for k in range(sides):
            l=(k+1)%sides
            a=j*sides
            f.extend(((a+k,a+l,a+sides+l),(a+k,a+sides+l,a+sides+k)))
    for k in range(1,sides-1):
        f.extend(((0,k+1,k),((len(points)-1)*sides,(len(points)-1)*sides+k,(len(points)-1)*sides+k+1)))
    return np.asarray(verts),np.asarray(f,dtype=int)

roof_plans=[a["points"] for a in cad["plan"] if a["part"]=="09"]
for plan, tag in zip(roof_plans, ("west","return","hall")):
    original=next(m for m in raw["meshes"] if m["part"]=="09" and m["name"]==tag+"_eaves")
    verts=np.asarray(original["v"])*.001
    bvh=BVHTree.FromPolygons([Vector(p) for p in verts],[tuple(f) for f in original["f"]],all_triangles=True)
    corners=np.asarray(plan)*.001
    a,b,c,d=corners
    length=np.linalg.norm(b-a)
    span=np.linalg.norm(d-a)
    u=(b-a)/length
    v=(d-a)/span
    strips=[[],[]]
    for col,x in enumerate(np.linspace(.055,length-.055,int(length/.112))):
        for side in (0,1):
            points=[]
            for y in np.linspace(.019,span*.5-.008,13):
                xy=a+u*x+v*(y if side==0 else span-y)
                q,*_ = bvh.ray_cast(Vector((*xy,8)),Vector((0,0,-1)))
                if q is not None:
                    points.append((xy[0],xy[1],q.z+.019))
            # True curved tile ribs follow the surface, rather than a tile
            # pattern blown up across the shape from the concept raster.
            if len(points)>2:
                strips[col%2].append(tube_curve(points,.027+(col%3)*.002))
    for idx,bank in enumerate(strips):
        if bank:
            v,f=joined(bank)
            make(key("09",tag+"_eaves"),"tile_edge" if idx else "tile_fade",v,f,"tile_ribs_"+str(idx),True)

lamp_row=next(m for m in raw["meshes"] if m["name"]=="amber_diffuser")
lamp=np.asarray(lamp_row["v"],dtype=float).mean(axis=0)*.001
angle=np.deg2rad(cad["hall"]["angle_deg"])
c,s=cos(angle),sin(angle)
def rotate_xy(x,y): return np.array([c*x-s*y,s*x+c*y,0.])
cage=[]
for x in [-.121,.121]:
    for y in [-.108,.108]:
        at=lamp+rotate_xy(x,y)
        cage.append(tube_curve([tuple(at-[0,0,.159]),tuple(at+[0,0,.159])],.013,5))
for z in [-.122,.122]:
    corners=[lamp+rotate_xy(x,y)+[0,0,z] for x,y in [(-.122,-.109),(.122,-.109),(.122,.109),(-.122,.109),(-.122,-.109)]]
    cage.append(tube_curve(corners,.011,5))
v,f=joined(cage)
make(key("12","amber_diffuser"),"wood_dark",v,f,"cage")

# A camera and named assemblage make the fine mesh an editable review source.
scene["baseline"]="C01-A01"
scene["cad_mesh_sha256"]=manifest["source_mesh_sha256"]
scene["coordinates"]="millimetres in CAD, metres in Blender"
bpy.context.preferences.filepaths.save_version=0
camera_data=bpy.data.cameras.new("C01 hero")
camera=bpy.data.objects.new("C01 hero",camera_data)
scene.collection.objects.link(camera)
camera_data.type="ORTHO"
camera_data.ortho_scale=16.65
camera.location=(0,-20.2,12.1)
camera.rotation_euler=(Vector((0,0,1.75))-camera.location).to_track_quat("-Z","Y").to_euler()
scene.camera=camera
scene.render.engine="BLENDER_WORKBENCH"
scene.display.shading.light="STUDIO"
scene.display.shading.color_type="MATERIAL"
scene.display.shading.show_cavity=True
scene.display.shading.cavity_type="BOTH"
scene.view_settings.view_transform="Standard"
scene.render.film_transparent=True
scene.render.resolution_x=1200; scene.render.resolution_y=827;scene.render.resolution_percentage=100
for screen in bpy.data.screens:
    for area in screen.areas:
        if area.type=="VIEW_3D":
            area.spaces.active.region_3d.view_perspective="CAMERA"
            area.spaces.active.shading.color_type="MATERIAL"
bpy.ops.wm.save_as_mainfile(filepath=str(REVIEW/"c01-authored.blend"),compress=True)
if "--no-preview" not in sys.argv:
    scene.render.filepath=str(REVIEW/"mesh-first.png")
    bpy.ops.render.render(write_still=True)

# Sample actual triangle surfaces. Only static authored pigment is baked;
# light/normals come from geometry, never from a screenshot. Bilateral UVs and
# scene-wide cuts remain editable on the Blender master.
def tri_samples(v, f, spacing, local_seed):
    edges=v[f]
    ab=edges[:,1]-edges[:,0]; ac=edges[:,2]-edges[:,0]
    cross=np.cross(ab,ac)
    twice=np.linalg.norm(cross,axis=1)
    valid=twice>1e-9
    nrm=cross[valid]/twice[valid,None]
    size=twice[valid]*.5
    edges=edges[valid]; ab=ab[valid]; ac=ac[valid]
    long=np.maximum(np.linalg.norm(ab,axis=1),np.linalg.norm(ac,axis=1))
    div=np.maximum(np.ceil(size/(spacing**2*.86)), np.ceil(long/(spacing*1.7))).astype(int).clip(1,750)
    owners=np.repeat(np.arange(len(div)),div)
    run=np.arange(len(owners)) - np.repeat(np.cumsum(div)-div,div)
    count=div[owners]
    hash_=np.mod(np.sin((owners+local_seed*.131)*4.172)*13197.276,1.0)
    u=np.sqrt((run+.5)/count)
    r=np.mod(run*.61803398875+hash_,1.)
    r=np.where(count==1,.5,r)
    u=np.where(count==1,2/3,u)
    point=edges[owners,0]+(u*(1-r))[:,None]*ab[owners]+(u*r)[:,None]*ac[owners]
    width=np.sqrt(size[owners]/count)*.72
    sigma=np.clip(width,spacing*.15,spacing*.83)
    # Near-zero volume normal prevents "balloon" creases on flat tiles.
    thick=np.maximum(.0042,np.minimum(.0075,.14*sigma))
    return point,nrm[owners],sigma,thick

LIGHT=np.asarray([-.47,-.38,.79]); LIGHT/=np.linalg.norm(LIGHT)
light_ray=Vector(LIGHT)
roof_v,roof_f=joined([(v,f) for _,p,mat,v,f in meshes if p["owner"]=="P09" and mat=="tile"])
roof_shadow=BVHTree.FromPolygons([Vector(v) for v in roof_v], [tuple(f) for f in roof_f], all_triangles=True)

def shade(pos,normal,mat,part):
    x,y,z=pos.T
    noise=(np.sin(x*18.70+y*24.03+z*38.7)+.53*np.sin(x*40.2-y*29.1+z*74.0))/1.53
    v=normal@LIGHT
    lam=.82+.22*np.maximum(v,0.)+.10*np.maximum(normal[:,2],0.)
    jitter=.038*noise
    if mat=="lamp": return np.broadcast_to(np.array([252.,190.,107.]),(len(x),3)).copy()
    if mat in ("eye","wood_dark"): lam=np.maximum(lam,.79)
    owner=part["owner"]
    if owner in ("P07","P08") and mat.startswith("wood"):
        lam=.66+.35*np.maximum(v,0.)+.09*np.maximum(normal[:,2],0.)
        consider=np.flatnonzero((v>.04)&(z>1.22))
        for k in consider:
            hit=roof_shadow.ray_cast(Vector(pos[k]+.022*normal[k]),light_ray,4.0)[0]
            if hit is not None:
                lam[k]=.61+.12*v[k]
    if owner in ("P01","P03","P04","P05","P06") and mat in ("stone","lightstone","rail","base","skirt","cap","island"):
        rad=np.hypot(x,y)
        th=np.mod(np.arctan2(y,x)+pi,2*pi)
        if owner=="P01":
            # Block breaks in two bands around the circular plinth wall.
            course=np.floor(z/.154)
            angular=np.mod(th/.115+course*.46,1.)
            seam=(np.minimum(angular,1-angular)<.032) | (np.mod(z+.007,.154)<.014)
            jitter+=np.where(seam,-.11,.025*np.sin(np.floor(th/.115+course*.46)*2.7))
        if owner=="P03" and mat=="stone":
            q=(rad-4.68)/.46
            r=(th+.034*(np.floor(q)%2))/.093
            thin=(np.minimum(np.mod(q,1),1-np.mod(q,1))<.025)|(np.minimum(np.mod(r,1),1-np.mod(r,1))<.023)
            jitter+=np.where((normal[:,2]>.6)&thin,-.17,.03*np.sin(np.floor(r)*7+np.floor(q)))
    if owner in ("P01","P03","P04","P05","P06","P07","P08","P09"):
        # Undersides and the inside bank have no view of the moon; a reflected
        # stone course should not get the same pigment as the exposed deck.
        shadow=normal[:,2]<-.25
        lam*=np.where(shadow,.67,1.)
        if owner in ("P01","P03") and mat in ("stone","base","lightstone","skirt"):
            inward=(x*normal[:,0]+y*normal[:,1])<-np.hypot(x,y)*.44
            lam*=np.where(inward&(z<1.1),.73,1.)
    if mat.startswith("bark"):
        jitter+=.054*np.sin(13*x-7*y+3*z+1.2*np.sin(z*5))+ .023*np.sin(49*x+37*y-z)
    if mat in ("tile_edge","tile_fade"):
        jitter+=np.where(np.mod(x*.50+y*3.0+z*.92,1)<.045,-.15,.039)
    dist=np.linalg.norm(pos-lamp,axis=1)
    warm=np.maximum(0,1-dist/1.27)**2
    c=rgb(mat)[None,:]*(lam+jitter)[:,None]+warm[:,None]*np.array([44,19,-3])[None,:]
    if mat in ("flower","flower_lit"):
        # Shaded flowers stay in the green-grey ramp, with ivory on exposed
        # facets. Do not lift the whole branch cluster to the same highlight.
        face_light=np.clip(v,0.,1.)
        c *= (.80+.20*face_light)[:,None]
        if mat=="flower_lit":
            c += face_light[:,None]*np.array([10.,8.,3.])
    return np.clip(np.rint(c),0,255)

counts=Counter()
rect_counts=Counter()
facet_counts=Counter()
records=[]
for mi,(i,p,mat,v,f) in enumerate(meshes):
    if p["owner"]=="P02":
        continue  # restored by the live mask and optical layer, not a frozen opaque plate
    group=p["owner"]
    step=.133 if group in ("P01","P03","P05") else .097
    if group in ("P11","P12"): step=.033
    if mat in ("leaf","flower","flower_lit","bud"): step=.072
    if group=="P01":
        # Coincident joint faces between the two courses never contribute to
        # any view. Keep them on the mesh, but do not shade two buried caps.
        f=f[~np.all(np.isclose(v[f][:,:,2],.318,atol=1e-5),axis=1)]
    boxes=np.empty((0,3))
    if group in ("P01","P03","P04","P05","P06","P07","P08","P09"):
        box_step=.092 if group in ("P03","P04","P06") else .086
        if group in ("P01","P05"): box_step=.115
        # Curved tile tubes are not rectangular structural faces.
        if mat not in ("tile_edge","tile_fade"):
            boxes, bn, bu, br, f=rectangular_samples(v,f,box_step)
            rect_counts[group]+=len(boxes)
    if group in ("P01","P03","P04","P05","P06","P09","P10","P13") and len(f):
        facet_step = {"P01":.105,"P03":.092,"P04":.082,"P05":.086,"P06":.092,"P09":.088,"P10":.064,"P13":.073}[group]
        point,normal,tangent,radii=triangular_samples(v,f,facet_step)
        facet_counts[group]+=len(point)
    else:
        point,normal,sigma,thick=tri_samples(v,f,step,1501+i*11+mi%23)
        tangent=np.zeros_like(normal)
        radii=np.column_stack((sigma,sigma,thick))
    if len(boxes):
        point=np.concatenate([point,boxes]); normal=np.concatenate([normal,bn])
        tangent=np.concatenate([tangent,bu]); radii=np.concatenate([radii,br])
    col=shade(point,normal,mat,p).astype(np.int32)
    R=np.zeros((len(point),14),dtype="<f4")
    # Godot is Y-up. Positions, normals and anisotropic axes share the basis.
    R[:,:3]=point[:,[0,2,1]]*[1,1,-1]
    R[:,3:6]=normal[:,[0,2,1]]*[1,1,-1]
    R[:,6:9]=tangent[:,[0,2,1]]*[1,1,-1]
    R[:,9:12]=radii
    R[:,12]=(col[:,0]<<16)|(col[:,1]<<8)|col[:,2]
    R[:,13]=i
    counts[i]+=len(R)
    records.append(R)
data=np.concatenate(records).tobytes()
assert len(counts)==467, "Every geometry part must contribute, with only P02 assigned to optics"
(OUT/"static-surfaces.f32.gz").write_bytes(gzip.compress(data,compresslevel=6,mtime=0))
owner=[]
for i,(g,p) in enumerate(src_parts):
    owner.append({"id":p["id"],"group":g["id"],"source":p["source"],"rows":counts[i]})
model={
    "schema":2,"design":"C01-A01","blender":bpy.app.version_string,
    "cad_sha256":manifest["source_mesh_sha256"],"surface_sha256":hashlib.sha256(data).hexdigest(),
    "splat_rows":len(data)//56,"stride":14,"parts":owner,
    "rectangular_rows":dict(rect_counts),"facet_rows":dict(facet_counts),
    "posed_components":[],
}
(OUT/"model.json").write_text(json.dumps(model,indent=2)+"\n")
print("Moon C01 model",len(meshes),"editable meshes;",len(data)//56,"surface samples;",len(counts),"solid part IDs plus P02 optics",flush=True)
if os.environ.get("C01_EXIT_WITHOUT_AUDIO_CALLBACK")=="1":
    sys.stdout.flush()
    sys.stderr.flush()
    os._exit(0)
