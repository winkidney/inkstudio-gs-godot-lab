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

from kiln_geometry import ink, ray_hit, tree, unit
import whale_swim as swim
import whale_fog as fog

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
PERIOD = swim.PERIOD
CAD_TAGS = {"whale": 1, "fluke": 2, "flipper": 3}
FAN = (1,2,3,4)
FAN_RADIUS = .74
FAN_DENSITY = .70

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


def field_points():
    n=tuple(DIMS)
    cell=(HI-LO)/n
    xx,yy,zz=[np.linspace(a+d*.5,b-d*.5,k) for a,b,d,k in zip(LO,HI,cell,n)]
    Z,Y,X=np.meshgrid(zz,yy,xx,indexing="ij")
    return np.column_stack([X.ravel(),Y.ravel(),Z.ravel()])


def volume(contacts, q):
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


def art_camera():
    """Register the real authored cylindrical solar alpha to world space."""
    assets=ROOT/"godot/assets/s19"
    style=json.loads((assets/"style.json").read_text())
    # Authored orbit + the fixed yaw/pitch offsets of this production shot.
    yaw,pitch=np.deg2rad([-16.,15.5])
    back=np.array([np.sin(yaw)*np.cos(pitch),np.sin(pitch),np.cos(yaw)*np.cos(pitch)])
    right=unit(np.cross([0,1,0],back))
    up=np.cross(back,right)
    target=np.array([0, float(style["camera"]["target"][1])+.70, 0.])
    size=float(style["camera"]["size"])
    sky=style["wonderSky"]
    tan=np.tan(np.deg2rad(sky["orthoFov"]*.5))
    eye=target+back*(size*1.25*.5/np.tan(np.deg2rad(style["camera"]["fov"]*.5)))
    i,j=np.mgrid[:270,:480]
    rays=(((2*(j+.5)/480-1)*900/620)[...,None]*right+(1-2*(i+.5)/270)[...,None]*up)*tan-back
    radius,y0,span,_=sky["bands"][0]
    a=np.sum(rays[:,:,[0,2]]**2,axis=-1)
    b=rays[:,:,[0,2]]@eye[[0,2]]
    c=radius**2-eye[[0,2]]@eye[[0,2]]
    q=eye+rays*((np.sqrt(b*b+a*c)-b)/a)[...,None]
    w,h=sky["w"],sky["h"]
    disk=np.fromfile(assets/"wonder-horizon.rgba",dtype=np.uint8).reshape(-1,h,w,4)[0]
    ix=np.floor(np.mod(np.arctan2(q[:,:,0],q[:,:,2])/(2.*np.pi),1)*w).astype(int)
    iy=np.clip(np.floor((y0+span-q[:,:,1])/span*h),0,h-1).astype(int)
    mask=(disk[iy,ix,3]>136)&(q[:,:,1]>y0)&(q[:,:,1]<y0+span)
    mid=q[mask].mean(axis=0)
    width=float(np.quantile(np.linalg.norm(q[mask]-mid,axis=1),.965))
    return np.stack([right,up,back]),mid,width,size


def openings(basis, posed_flukes):
    r,u,n=basis
    windows=[]
    # A line of fixed cloud openings, plus two newly exposed corridors at the
    # posed tail margins. Visibility still comes from the actual live CAD.
    for dx,dy,deep,wide,gain in [
        (-15.30,3.30,10.10,3.50,.72),(-10.24,5.65,10.32,3.20,.79),
        (7.34,5.69,11.42,2.90,.78),(13.18,3.23,10.58,2.65,.71)]:
        windows.append((SOURCE+dx*.015*r+dy*.085*u,SOURCE+dx*r+dy*u+deep*n,wide,gain))
    p=posed_flukes[(posed_flukes[:,0]>4.7)&(posed_flukes[:,1]>6.3)]
    for q in [p[np.argmax(p[:,2])],p[np.argmin(p[:,2])]]:
        windows.append((SHADOW_SOURCE,SHADOW_SOURCE+(q-SHADOW_SOURCE)*1.19+[.2,.19,.0],2.45,.87))
    return windows


def upper_density(q, windows):
    s=np.zeros(len(q))
    for origin,destination,cutoff,power in windows:
        a=q-origin
        t=a@unit(destination-origin)
        co=t/np.maximum(np.linalg.norm(a,axis=1),.001)
        ends=smooth(.52,2.62,t)*(1-smooth(8.,17.75,t))
        angular=smooth(np.cos(np.deg2rad(cutoff)),np.cos(np.deg2rad(cutoff*.24)),co)
        s=np.maximum(s,power*ends*angular)
    x,y,z=q.T
    grain=.88+.09*np.sin(x*1.88+y*1.22)+.05*np.cos(z*1.68+y*.67)
    taper=smooth(LO[1]+.15,LO[1]+.54,y)*(1-smooth(HI[1]-.60,HI[1]-.04,y))
    return (255.*np.clip(grain*taper*s,0,1)).round().astype(np.uint8)


def quiet_fan(contacts):
    return [dict(contacts[j],radius=contacts[j]["radius"]*FAN_RADIUS,
                 weight=contacts[j]["weight"]*FAN_DENSITY,
                 footprint=contacts[j]["footprint"]*.89) for j in FAN]


def output(artifact, proof, diagnostic=None):
    cad_sha,v,f,owners=geometry()
    pose,rig=swim.tracks()
    apex=swim.pose(v,pose[134],rig[134])
    basis,center,radius,height=art_camera()
    contacts_old=cast_centers(v[:,:3][f],owners)
    contacts=quiet_fan(contacts_old)
    q=field_points()
    channels= (volume(contacts,q),upper_density(q,openings(basis,apex[v[:,3]==2])))
    tex=np.stack(channels,axis=1)
    motes,path,passive,fog_report=fog.build(v,f,pose,rig,basis,SOURCE,contacts)
    raw=(v.astype("<f4").tobytes()+f.astype("<i4").tobytes()+pose.tobytes()
         +rig.tobytes()+path.tobytes()+tex.tobytes())
    info=dict(schema=4,period=PERIOD,verts=len(v),facets=len(f),geometry_sha256=cad_sha,
              source=SOURCE.tolist(),pivot=swim.PIVOT.tolist(),
              shadow=dict(source=SHADOW_SOURCE.tolist(),size=SHADOW_SIZE,range=SHADOW_RANGE,
                          fov=SHADOW_FOV,target=SHADOW_TARGET),field_lo=LO.tolist(),field_hi=HI.tolist(),dimensions=DIMS,
              contacts=contacts,keys=swim.KEYS.tolist(),spine_x=swim.X.tolist(),
              swim_stride=swim.SPLINE_WIDTH,field_channels=2,
              solar_center=center.tolist(),solar_radius=radius,cloud_basis=basis.tolist(),
              motes=motes,terrain_height=float(v[v[:,3]==0,1].max()+.055))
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
    sweep=np.stack([swim.pose(v,p,r) for p,r in zip(pose,rig)])
    lowest=sweep[:,moving,1].min()
    clearance=float(lowest-v[~moving,1].max())
    assert clearance>.30
    fills=np.ptp(sweep[:272]@basis[1],axis=1)/(height*np.array([swim.camera_zoom(i) for i in range(272)]))
    assert .60<=fills.min() and fills.max()<=.75
    old=volume(contacts_old,q)
    verify=dict(**info,clearance_conservative_m=clearance,fog=fog_report,
                main_fan=dict(previous_count=len(contacts_old),count=len(contacts),
                              radius_factor=FAN_RADIUS,density_factor=FAN_DENSITY,
                              density_energy_old=int(old.sum()),density_energy_new=int(channels[0].sum()),
                              density_cells_gt32_old=int((old>32).sum()),density_cells_gt32_new=int((channels[0]>32).sum())),
                fill_director=[float(fills.min()),float(fills.max())],density_nonzero=np.count_nonzero(tex,axis=0).tolist(),
                resource_raw_sha256=sha256(raw).hexdigest())
    if diagnostic:
        diagnostic.mkdir(parents=True,exist_ok=True)
        (diagnostic/"drift.rgba16f").write_bytes(passive.tobytes())
        (diagnostic/"previous-field.rg8").write_bytes(np.column_stack([old,channels[1]]).tobytes())
        (diagnostic/"previous-contacts.json").write_text(json.dumps(contacts_old)+"\n")
    if proof:
        proof.parent.mkdir(parents=True,exist_ok=True)
        proof.write_text(json.dumps(verify,indent=2)+"\n")
    print("whale shafts",[(c["part"],np.round(c["at"],3).tolist()) for c in contacts],
          "raw",len(raw),"clearance",clearance)


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--asset",type=Path,default=ASSET)
    p.add_argument("--proof",type=Path)
    p.add_argument("--diagnostic",type=Path,help="emit original fan and motion-only reference for isolated A/B")
    a=p.parse_args()
    output(a.asset,a.proof,a.diagnostic)


if __name__=="__main__":
    main()
