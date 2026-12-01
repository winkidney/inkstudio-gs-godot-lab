#!/usr/bin/env python3
"""Replay the packed s19 geometry and independently read its GPU shadow atlas."""
from __future__ import annotations

import argparse
import base64
from hashlib import sha256
import json
from pathlib import Path
import re
import sys
import zlib

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import build_whale_eclipse as source
from kiln_geometry import ray_hit, tree, unit


def decode():
    text = source.ASSET.read_text()
    meta = json.loads(json.loads(re.search(r'^recipe = (.*)$', text, re.M)[1]))
    enc = text.split("chunks = PackedStringArray(",1)[1]
    raw = zlib.decompress(base64.b64decode("".join(re.findall(r'"([^"]+)"',enc))))
    assert sha256(raw).hexdigest() == re.search(r'raw_sha256 = "([0-9a-f]{64})"',text)[1]
    assert meta["schema"] == 4 and meta["field_channels"] == 2
    assert meta["swim_stride"] == source.swim.SPLINE_WIDTH
    n,m = meta["verts"],meta["facets"]
    original_pos = np.frombuffer(raw,dtype="<f4",offset=0,count=n*4).reshape(-1,4)
    faces = np.frombuffer(raw,dtype="<i4",offset=n*16,count=m*3).reshape(-1,3)
    pose_offset = n*16+m*12
    pose = np.frombuffer(raw,dtype="<f4",offset=pose_offset,count=(source.PERIOD+1)*6).reshape(-1,6)
    rig_offset = pose_offset+(source.PERIOD+1)*24
    rig_size = (source.PERIOD+1)*source.swim.SPLINE_WIDTH
    rig = np.frombuffer(raw,dtype="<f4",offset=rig_offset,count=rig_size).reshape(len(pose),-1)
    pass_offset = rig_offset+rig_size*4
    stride = len(meta["motes"])*4
    dust = np.frombuffer(raw,dtype="<f2",offset=pass_offset,count=stride*len(pose)).reshape(len(pose),-1,4)
    rho = raw[pass_offset+stride*len(pose)*2:]
    a,v,f,ids = source.geometry()
    assert meta["geometry_sha256"] == a
    assert np.array_equal(v.astype("<f4"),original_pos) and np.array_equal(f,faces)
    target,controls = source.swim.tracks()
    assert np.array_equal(pose,target) and np.array_equal(rig,controls)
    assert np.array_equal(pose[0],pose[-1]) and np.array_equal(rig[0],rig[-1])
    assert len(rho) == 2*np.prod(meta["dimensions"])
    # These are cast against the real static model, not hand-painted surface
    # marks. Also reject any target unexpectedly hidden in the approved peak.
    posed = source.swim.pose(v,pose[134],rig[134])
    peak = posed[f]
    q = source.field_points()
    channels = np.column_stack([source.volume(meta["contacts"],q),
        source.upper_density(q,source.openings(np.array(meta["cloud_basis"]),posed[v[:,3]==2]))])
    assert rho == channels.tobytes()
    assert meta["contacts"] == source.quiet_fan(source.cast_centers(v[:,:3][f],ids))
    actual_motes,expected_dust,_,fog_report = source.fog.build(
        v,f,pose,rig,np.array(meta["cloud_basis"]),source.SOURCE,meta["contacts"])
    assert meta["motes"] == actual_motes and np.array_equal(dust,expected_dust)
    assert np.array_equal(dust[0],dust[-1])
    assert fog_report["peak_body_extra_m"] > .12 and fog_report["peak_tail_extra_m"] > .3
    assert np.linalg.norm(dust[0,:,:3]-dust[-2,:,:3],axis=1).max() < .015
    depth = tree(peak)
    shade_eye = np.array(meta["shadow"]["source"])
    view_yaw,pitch = np.deg2rad([-16.,15.5])
    view_back = np.array([np.sin(view_yaw)*np.cos(pitch),np.sin(pitch),np.cos(view_yaw)*np.cos(pitch)])
    witnessed = []
    for h in meta["contacts"]:
        start=np.array(h["source"])
        d=np.array(h["dir"])
        dist,idx=ray_hit(start,d,h["length"]+.03,peak,*depth)
        assert ids[idx] == h["part"] and abs(dist-h["length"])<1.e-8
        assert np.linalg.norm(start+d*dist-np.array(h["at"]))<1.e-8
        ahead=np.array(h["at"])+np.array(h["normal"])*.035
        ray=shade_eye-ahead
        assert ray_hit(ahead,unit(ray),np.linalg.norm(ray)-.02,peak,*depth)[1]<0
        assert ray_hit(ahead,view_back,40.,peak,*depth)[1]<0
        witnessed.append(h["part"])
    return meta, v, f, pose, rig, witnessed, fog_report


def atlas_error(path, frame, meta, v, f, poses, rig):
    S=meta["shadow"]
    w,h=S["size"]
    rgba=np.fromfile(path,dtype="<f4").reshape(h,w,4)
    # Decode by the same round-to-byte rule as the stage shader.
    im=np.floor(np.clip(rgba[:,:,:2],0.,1.)*255.+.5).astype(np.int32)
    z0=im[:,:,0]*256+im[:,:,1]
    exact=S["range"]*z0/65535.
    back=unit(np.array(S["source"])-S["target"])
    right=unit(np.cross([0,1,0],back))
    up=np.cross(back,right)
    tangent=np.tan(np.deg2rad(S["fov"]*.5))
    eye=np.asarray(S["source"])
    tris=source.swim.pose(v,poses[frame],rig[frame])[f]
    accel=tree(tris)
    ds=[]
    expected=covered=0
    # Avoid relying on screen pixels alone. For samples at least two cells
    # inside the depth silhouette, compare actual CAD ray depth numerically.
    for y in range(6,h-6,3):
        for x in range(6,w-6,3):
            z=exact[y,x]
            d=unit(-back+right*((x+.5-w*.5)*2./h*tangent)+up*((h*.5-y-.5)*2./h*tangent))
            greatest,ix=ray_hit(eye,d,S["range"],tris,*accel)
            if ix<0:
                continue
            expected+=1
            if z>=S["range"]-.08:
                continue
            covered+=1
            # On a one-cell cut edge, FP projection and native coverage can
            # round to different faces. Keep these in the coverage metric.
            if np.max(np.abs(exact[y-1:y+2,x-1:x+2]-z))>.4:
                continue
            ds.append(abs(z-greatest*(-d@back)))
    assert expected and covered/expected>.95 and len(ds)>400
    assert np.percentile(ds,90)<.005
    return dict(expected_hits=expected,rendered_hits=covered,interior=len(ds),
                median_range_error_m=float(np.median(ds)),p90_range_error_m=float(np.percentile(ds,90)),
                p99_range_error_m=float(np.percentile(ds,99)))


def _delta(first,other):
    z=np.max(np.abs(first-other),axis=2)
    return dict(any=int(np.count_nonzero(z)),cells_gt32=int(np.count_nonzero(z>32)),
                pct_gt32=100.*float(np.mean(z>32)))


def check_raster(directory,meta,v,f,pose,rig):
    style=json.loads((ROOT/"godot/assets/s19/style.json").read_text())
    palette={tuple(bytes.fromhex(c.strip("#"))) for c in style["pal"]}|{tuple(style["bg"][:3])}
    checked=set()
    hands={}
    for w,h in [(480,270),(450,310)]:
        def read(stem):
            p=directory / f"{stem}-{w}.png"
            im=np.array(Image.open(p).convert("RGB"),dtype=np.int16)
            assert im.shape==(h,w,3)
            assert set(map(tuple,np.unique(im.reshape(-1,3),axis=0))) <= palette, p
            checked.add(p)
            return im
        lead,peak,open_lit,open_flat=[read(x) for x in ("lead","peak","opening","opening-pose-only")]
        flat=read("pose-only")
        for action in ("fluke-ready","fluke-down","pectoral-ready","pectoral-stroke","tail-out"):
            read(action)
        assert np.array_equal(read("start"),read("closed"))
        assert np.array_equal(peak,read("peak-seek"))
        assert np.array_equal(peak,read("peak-firstdraw"))
        assert np.array_equal(read("legacy"),read("cleared"))
        shade=flat-peak
        sky=np.median(shade[18:38,8:92] @ np.array([.23,.65,.12]))
        assert 12.0 <= sky <= 33.0
        pos=(h*14//20,h*18//20)
        g=shade[pos[0]:pos[1],w*3//10:w*7//10]
        m=(flat[pos[0]:pos[1],w*3//10:w*7//10,0]>155)
        floor=float(np.median(g[m] @ np.array([.23,.65,.12])))
        assert floor>5
        hands[str(w)]=dict(early_to_eclipse=_delta(peak,lead),physical_effects_only=_delta(peak,flat),
                           opening_kick=_delta(open_lit,open_flat),same_pose_sky_luma_steps=float(sky),
                           same_pose_ground_luma_steps=floor)
    for name in ("peak-alt64-480","peak-alt90-480","peak-alt160-480","peak-alt180-480"):
        img=np.array(Image.open(directory/f"{name}.png").convert("RGB"),dtype=np.int16)
        assert set(map(tuple,np.unique(img.reshape(-1,3),axis=0))) <= palette
        checked.add(directory/f"{name}.png")
    peak=directory/"peak-light-atlas.rgba32f"
    assert (directory/"later-light-atlas.rgba32f").read_bytes() != peak.read_bytes()
    return dict(art_witness=hands,palette_checked=len(checked),exact_start_and_return=True,exact_seek=True,
                old_after_clear=True,atlas_from_CAD=atlas_error(peak,134,meta,v,f,pose,rig))


def check_motion(v, poses, rig):
    swim = source.swim
    moving = v[:,3]>0
    att = np.stack([swim.pose(v,p,r) for p,r in zip(poses,rig,strict=True)])
    assert np.array_equal(att[0],att[-1])
    gap = float(att[:,moving,1].min()-v[~moving,1].max())
    accel = float(np.linalg.norm(np.diff(att[:,moving],n=2,axis=0),axis=-1).max())
    speed = np.linalg.norm(np.diff(att[:,moving],axis=0),axis=-1).max(axis=1)
    view,_,_,base_height = source.art_camera()
    head_spans = np.ptp(att[:272]@view[1],axis=1)/(base_height*np.array([swim.camera_zoom(i) for i in range(272)]))
    keys = json.loads((ROOT/"tools/showreel-whale-eclipse.json").read_text())["shots"][0]
    assert keys["frames"] == 272
    assert [(k["frame"],k["zoom"]) for k in keys["camera"]] == swim.CAMERA_KEYS
    assert .60 <= head_spans.min() <= head_spans.max() <= .75
    assert gap > .30 and accel < .032 and np.min(speed) > .001
    local = np.stack([swim.local(v,r)-swim.local(v,r,False) for r in rig])
    fluke_tip = (v[:,3]==2)&(v[:,2]<-2.62)
    front_tip = (v[:,3]==3)&(v[:,2]>3.75)
    fluke = local[:,fluke_tip,1].mean(axis=1)
    up = int(np.argmax(fluke[96:150])+96)
    down = int(np.argmin(fluke[up:219])+up)
    stern = float(fluke[up]-fluke[down])
    stroke = (local[183,front_tip]-local[154,front_tip]).mean(axis=0)
    root_pec = (v[:,3]==3)&(np.abs(v[:,2])<1.15)
    root_tail = (v[:,3]==2)&(np.linalg.norm((v[:,[0,2]]-[4.22,-.22])*[1.,.84],axis=1)<.50)
    joins = [float(np.linalg.norm(local[:,a],axis=-1).max()) for a in (root_pec,root_tail)]
    assert up < down < 219 and stern > 1.0 and stroke[0] > .70
    assert joins[0]<.01 and joins[1]<.043
    return dict(conservative_terrain_gap_m=gap,max_60hz_step_m=float(speed.max()),
                max_60hz_step_change_m=accel,subject_height=[float(head_spans.min()),float(head_spans.max())],
                full_fluke_stroke_frames=[up,down],fluke_tip_down_m=stern,
                front_pectoral_tip_delta_154_to_183_m=stroke.tolist(),
                added_near_hinge_motion_m=joins,spine_station_lag_frames=(swim.LAG/swim.TAU*swim.WAVE_PERIOD).tolist(),
                fluke_additional_lag_frames=.25*swim.WAVE_PERIOD)


def board(path):
    panel=Image.new("RGB",(480*3,300*2),(34,32,40))
    draw=ImageDraw.Draw(panel)
    names=[("lead","f018 lead"),("peak","f134 eclipse"),("opening","f219 light returns"),
           ("peak-alt64","f134 side +64 deg"),("peak-alt160","f134 rear +160 deg"),
           ("pose-only","f134 same pose without eclipse light")]
    for i,(name,label) in enumerate(names):
        x,y=i%3*480,i//3*300
        draw.text((x+8,y+8),label,fill="white")
        panel.paste(Image.open(path/f"{name}-480.png").convert("RGB"),(x,y+30))
    panel.save(path/"formal-board.webp",lossless=True)


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--captures",type=Path)
    args=p.parse_args()
    meta,v,f,poses,rig,parts,fog=decode()
    result={"contacts":parts,"scene_geometry":meta["geometry_sha256"],"poses":len(poses),
            "motion":check_motion(v,poses,rig),"fog":fog}
    if args.captures:
        result.update(check_raster(args.captures,meta,v,f,poses,rig))
        board(args.captures)
    print(json.dumps(result,indent=2))
