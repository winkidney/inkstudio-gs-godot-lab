#!/usr/bin/env python3
"""Fit s19 light shafts to the released CAD and export its small runtime resource."""
from __future__ import annotations

import argparse
import base64
from hashlib import sha256
import json
from pathlib import Path
from zipfile import ZipFile
import zlib

import numpy as np
from scipy.interpolate import PchipInterpolator

from kiln_geometry import ink, ray_hit, tree, unit

ROOT = Path(__file__).resolve().parents[1]
CAD = ROOT / "docs/design/legendary-creatures/production/L03-A01/L03-A01-cad.zip"
MODEL = ROOT / "scenes/legendary-data/s19/model.json"
ASSET = ROOT / "godot/legendary/whale_eclipse_data.tres"
SOURCE = np.array([2.8456051024385625, 3.8069845206118416, -10.686652103519279])
SHADOW_SOURCE = SOURCE + np.array([.18,.64,-.18])
SHADOW_SIZE = (288,224)
SHADOW_RANGE = 30.
SHADOW_FOV = 79.
SHADOW_TARGET = [0.,3.20,0.]
DIMS = (84, 54, 74)
LO = np.array([-8.48, .49, -8.50])
HI = np.array([8.35, 7.82, 5.30])
PERIOD = 480
PIVOT = np.array([0., 5., 0.])
CAD_TAGS = {"whale": 1, "fluke": 2, "flipper": 3}

# 60 Hz endpoint table of the approved Gate 09 trajectory. Only the outer
# trajectory is stored. The original 30 Hz fin/fluke beat runs in both shaders.
KEYS = np.array([
    [0, -1.80,-.20,.95,-18.,0.,-1.],
    [18,-1.64,-.29,.86,-18.,0.,-1.],
    [49,-1.53,.03,-.56,-15.,-4.,-2.],
    [88,-.48,.47,-1.67,-4.,-3.,-8.],
    [112,.49,.88,-1.72,2.,-1.,-12.],
    [134,1.00,1.07,-1.47,7.,1.,-14.],
    [160,1.39,.80,-.76,16.,3.,-12.],
    [190,1.66,.53,.28,27.,6.,-9.],
    [219,1.59,.16,1.53,34.,7.,-6.1],
    [260,.50,.13,1.80,26.,5.,-5.],
    [310,-.60,.09,1.63,7.,3.,-3.],
    [360,-1.48,-.10,1.34,-8.,2.,-1.5],
    [408,-1.80,-.20,.95,-18.,0.,-1.],
    [480,-1.80,-.20,.95,-18.,0.,-1.],
])
# Six clearings in the far cloud shelf and basin, registered to the actual
# ellipse of the original art-directed sun. Aim points are INSIDE the
# requested receivers, then CAD ray casting chooses the visible surface.
BEAMS = [
    ([2.62, 4.68, -10.88], [-5.7878,1.92,.4706], 3.85,.82),
    ([3.12, 4.87, -11.04], [-3.82,1.67,-.3235], 3.80,1.18),
    ([2.64, 4.45, -10.90], [-1.5711,1.16,.4706], 2.70,.83),
    ([3.05, 4.48, -10.92], [.3967,.55,2.0588], 2.50,.66),
    ([3.38, 4.24, -11.00], [3.77,1.67,.8676], 3.63,1.15),
    ([3.58, 4.44, -10.63], [5.1756,1.67,2.4559], 3.81,.84),
]


def smooth(a, b, v):
    x = np.clip((v-a)/(b-a),0.,1.)
    return x*x*(3.-2.*x)


def geometry():
    with ZipFile(CAD) as archive:
        payload=archive.read("L03-A01/mesh.json")
    provenance=sha256(payload).hexdigest()
    assert provenance==json.loads(MODEL.read_text())["geometry_sha256"]
    data=json.loads(payload)
    raw=[]
    ids,indices=[],[]
    offset=0
    for part in data["parts"]:
        pts=ink(part["v"])
        tag=CAD_TAGS.get(part["role"],0)
        raw.append(np.column_stack((pts,np.full(len(pts),tag))))
        f=np.asarray(part["f"],dtype=np.int32)
        indices.append(f+offset)
        ids.extend([part["id"]]*len(f))
        offset+=len(pts)
    return provenance, np.vstack(raw),np.vstack(indices),np.array(ids)


def animate(points, frame, pose):
    """CPU witness of the two ordered vertex stages; no runtime CPU update."""
    p=points[:,:3].copy()
    tags=points[:,3]
    move=tags>0
    x,_,z=p.T
    a=np.floor(frame/2+.5)*np.pi*2/240.
    drift,breathe,flutter=np.sin(a),(.5-.5*np.cos(a)),np.sin(a*2)
    tail=np.where(tags!=3,.22*smooth(.7,4.8,x),0.)
    tail+=np.where(tags==2,.10*smooth(.44,2.82,np.abs(z+.22)),0.)
    fin=np.where(tags==3,.089*smooth(1.3,4.1,np.abs(z)),0.)
    p[move]+=np.column_stack([np.full(len(p),.79*drift),
                             .18*breathe+tail*flutter-fin*drift,
                             np.full(len(p),.12*breathe)])[move]
    tx=pose[:3]
    y,x,z=np.radians(pose[3:])
    Y=np.array([[np.cos(y),0,np.sin(y)],[0,1,0],[-np.sin(y),0,np.cos(y)]])
    Z=np.array([[np.cos(z),-np.sin(z),0],[np.sin(z),np.cos(z),0],[0,0,1]])
    X=np.array([[1,0,0],[0,np.cos(x),-np.sin(x)],[0,np.sin(x),np.cos(x)]])
    p[move]=(p[move]-PIVOT)@(Y@Z@X).T+PIVOT+tx
    return p


def cast_centers(tris, owners):
    acc=tree(tris)
    res=[]
    for source,destination,outer,power in BEAMS:
        p=np.array(source)
        direction=unit(np.array(destination)-p)
        d,k=ray_hit(p,direction,np.linalg.norm(p-destination)+.25,tris,*acc)
        if k<0:
            raise ValueError(f"Expected CAD terminal for beam aiming at {destination}")
        ident=str(owners[k])
        if not ident.startswith(("P02","P04")):
            raise ValueError(f"Unexpected CAD terminal {ident}")
        f=tris[k]
        n=unit(np.cross(f[1]-f[0],f[2]-f[0]))
        if n@direction>0.:
            n=-n
        where=p+d*direction
        res.append(dict(source=p.tolist(),dir=direction.tolist(),radius=outer,weight=power,
                        length=float(d),part=ident,face=int(k),at=where.tolist(),
                        normal=n.tolist(),footprint=round(float(max(.42,d*np.tan(np.radians(outer))*.69)),6)))
    return res


def volume(contacts):
    n=tuple(DIMS)
    cell=(HI-LO)/n
    xx,yy,zz=[np.linspace(a+d*.5,b-d*.5,k) for a,b,d,k in zip(LO,HI,cell,n)]
    Z,Y,X=np.meshgrid(zz,yy,xx,indexing="ij")
    q=np.column_stack([X.ravel(),Y.ravel(),Z.ravel()])
    x,y,z=q.T
    open_volume=smooth(.64,1.62,y)*(1.-smooth(6.55,7.80,y))
    bowl=np.exp(-((x/7.85)**4+((z-.02)/7.5)**4))
    # A little true world density allows the beam to drift from bright core
    # to feathered edge. No per-shot baked image or positional key texture.
    dust=.76+.12*np.sin(x*2.26+y*.8+z*.89)+.07*np.cos(.6*z+1.64*y)
    v=np.zeros(len(q))
    for h in contacts:
        a=q-np.array(h["source"])
        axis=np.array(h["dir"])
        forward=a@axis
        co=(a@axis)/np.maximum(np.linalg.norm(a,axis=-1),.001)
        outer=np.cos(np.radians(h["radius"]))
        inner=np.cos(np.radians(h["radius"]*.22))
        # Geometric footprint has a small continuous fade over the last
        # half metre. Real light-space depth clips any intervening occluders.
        angular=smooth(outer,inner,co)
        taper=smooth(.24,1.30,forward)*(1.-smooth(h["length"]-.52,h["length"]+.03,forward))
        v=np.maximum(v,angular*taper*h["weight"])
    return (np.clip(bowl*open_volume*dust*v,0.,1.)*255.).round().astype(np.uint8)


def output(artifact, proof):
    cad_sha,v,f,owners=geometry()
    pose=PchipInterpolator(KEYS[:,0],KEYS[:,1:],axis=0)(np.arange(PERIOD+1)).astype("<f4")
    assert np.array_equal(pose[0],pose[-1])
    contacts=cast_centers(v[:,:3][f],owners)
    tex=volume(contacts)
    raw=v.astype("<f4").tobytes()+f.astype("<i4").tobytes()+pose.tobytes()+tex.tobytes()
    info=dict(schema=1,period=PERIOD,verts=len(v),facets=len(f),geometry_sha256=cad_sha,
              source=SOURCE.tolist(),pivot=PIVOT.tolist(),
              shadow=dict(source=SHADOW_SOURCE.tolist(),size=SHADOW_SIZE,range=SHADOW_RANGE,
                          fov=SHADOW_FOV,target=SHADOW_TARGET),field_lo=LO.tolist(),field_hi=HI.tolist(),
              dimensions=DIMS,contacts=contacts,keys=KEYS.tolist())
    packed=base64.b64encode(zlib.compress(raw,9)).decode()
    chunks='",\n"'.join(packed[i:i+4096] for i in range(0,len(packed),4096))
    data=json.dumps(info,separators=(",",":"))
    artifact.write_text(f'''[gd_resource type="Resource" load_steps=2 format=3]

[ext_resource type="Script" path="res://legendary/whale_eclipse_data.gd" id="1"]

[resource]
script = ExtResource("1")
recipe = {json.dumps(data)}
raw_size = {len(raw)}
raw_sha256 = "{sha256(raw).hexdigest()}"
chunks = PackedStringArray("{chunks}")
''')
    moving=v[:,3]>0
    lowest=np.min([np.min(animate(v,i,k)[moving,1]) for i,k in enumerate(pose)])
    clearance=float(lowest-v[~moving,1].max())
    assert clearance>.49
    verify=dict(**info,clearance_conservative_m=clearance,density_nonzero=int(np.count_nonzero(tex)),
                resource_raw_sha256=sha256(raw).hexdigest())
    if proof:
        proof.parent.mkdir(parents=True,exist_ok=True)
        proof.write_text(json.dumps(verify,indent=2)+"\n")
    print("whale shafts",[(c["part"],np.round(c["at"],3).tolist()) for c in contacts],
          "raw",len(raw),"clearance",clearance)


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--asset",type=Path,default=ASSET)
    p.add_argument("--proof",type=Path)
    a=p.parse_args()
    output(a.asset,a.proof)


if __name__=="__main__":
    main()
