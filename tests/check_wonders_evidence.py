#!/usr/bin/env python3
"""Verify the captured native sun receivers and the full delivery evidence."""
from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image

ROOT=Path(__file__).resolve().parents[1]
BASE=ROOT/'records/world-wonders'
STAGES={'s16':('W01-A01',3),'s17':('W02-A02',5)}


def source_records(scene):
    return BASE/'final-s17' if scene=='s17' else BASE


def read(path):
    return json.loads(path.read_text())


def rgb(path,art=True):
    im=Image.open(path).convert('RGB')
    if im.size!=(900,620):
        raise ValueError(f'{path} is not a native 900 x 620 capture')
    if art:
        im=im.resize((450,310),Image.Resampling.NEAREST)
    return np.asarray(im,dtype=np.int16)


def maxdiff(a,b):
    return np.abs(a-b).max(2)


def screen(points,cam):
    off=np.asarray(cam['eye'])-cam['target']
    back=off/np.linalg.norm(off)
    right=np.cross(cam['up'],back); right/=np.linalg.norm(right)
    up=np.cross(back,right)
    p=np.asarray(points)[:,[0,2,1]]*[1,1,-1]-cam['target']
    return 225+(p@right)*310/cam['size'],155-(p@up)*310/cam['size']


def project(points,cam):
    x,y=[np.floor(k).astype(int) for k in screen(points,cam)]
    if np.any((x<0)|(x>=450)|(y<0)|(y>=310)):
        raise ValueError('sun witness lies outside the hero camera')
    return x,y


def within(x,y,polygon):
    inside=np.zeros_like(x,dtype=bool)
    u,v=polygon
    for i,j in zip(range(len(u)),np.roll(np.arange(len(u)),1)):
        if v[i]!=v[j]:
            inside ^= ((v[i]>y)!=(v[j]>y)) & (x<(u[j]-u[i])*(y-v[i])/(v[j]-v[i])+u[i])
    return inside


def solar_capture(final,scene,design):
    source=source_records(scene)
    proof=read(source/'model'/design/'sun-proof.json')
    camera=read(ROOT/'godot/assets'/scene/'style.json')['camera']
    x,y=project(proof['line_m'],camera)
    on=rgb(final/'native'/f'{scene}.png')
    off=rgb(final/'unlit'/f'{scene}.png')
    change=maxdiff(on,off)
    expected=np.array(proof['model_hero_visibility'],dtype=bool)
    visible=np.array(proof['from_hero_camera'],dtype=bool)
    switches=np.flatnonzero(np.diff(np.r_[False,expected & visible,False]))
    plot=None
    if scene=='s17':
        cad=read(source/'cad'/design/'mesh.json')
        cheek=next(p for p in cad['parts'] if p['role']=='serpent_receiver')
        plot=screen(cheek['v'][len(cheek['v'])//2:],camera)
    offsets=[(0,0),(1,0),(0,1),(-1,0),(0,-1)] if plot else [(0,0)]
    scored=[]
    runs=list(zip(switches[::2],switches[1::2]))
    for dx,dy in offsets:
        # EWA is sampled at a discrete cell, not the projected mm-space point.
        # Check one common one-cell alignment along the whole strip, confined
        # to the true rail face. Do not cherry-pick a different cell per wedge.
        u=x+dx; v=y+dy
        sampled=change[v,u]
        inside=visible & within(u+.5,v+.5,plot) if plot else visible
        tested=[]
        for k,(start,end) in enumerate(runs):
            if end-start<3 or start<3 or end>len(x)-3:
                continue
            mid=(start+end)//2
            if not inside[mid]:
                continue
            a=max(start,mid-1); b=min(end,mid+2)
            previous=runs[k-1][1] if k else 0
            following=runs[k+1][0] if k+1<len(runs) else len(x)
            dark=[]
            for first,last in ((previous,start),(end,following)):
                p=np.arange(first,last)
                p=p[~expected[p] & inside[p]]
                if len(p)>=3:
                    j=len(p)//2
                    dark.append(int(np.median(sampled[p[j-1:j+2]])))
            high=int(np.median(sampled[a:b]))
            low=min(dark) if dark else None
            retained=bool(high>=21 and low is not None and high-low>=13)
            tested.append({'line':[int(start),int(end)],'art_point':[int(u[mid]),int(v[mid])],
                           'peak_rgb_change':high,'adjacent_shadow_rgb_change':low,'retained':retained})
        scored.append((sum(int(t['retained']) for t in tested),dx,dy,tested))
    count,dx,dy,tested=max(scored,key=lambda s:s[0])
    return {'changed_art_pixels':int(np.count_nonzero(change>12)),
            'detected_cast_bands':count,'art_cell_alignment':[dx,dy],'detected':tested}


def aggregate(final,optical_only,only=None,geometry=None):
    stages={scene:STAGES[scene] for scene in ([only] if only else ['s16','s17'])}
    summary={}
    for scene,(design,minimum) in stages.items():
        rec=solar_capture(final,scene,design)
        print(scene,'sun-off changed',rec['changed_art_pixels'],'art cells; visible bands',
              rec['detected_cast_bands'],rec['detected'],flush=True)
        summary[scene]={'solar':rec}
    if optical_only:
        return summary
    views=read(final/'compare/views/scores.json'); static=read(final/'compare/scores.json')
    cameras={a['stem']:a['camera'] for a in read(final/'native/views.json')['views']}
    legacy=read(final/'legacy-compare/scores.json')
    legacy_views=read(final/'legacy-compare/views/scores.json')
    if len(legacy)!=15 or len(legacy_views)!=45:
        raise ValueError('missing legacy static snapshots')
    assert min(r['match32'] for r in legacy.values())>=.95
    assert min(legacy_views.values())>=.95
    bench=read(final/'bench.json')
    geo=read(geometry or BASE/'final-s17/geometry.json')
    for scene,(design,minimum) in stages.items():
        source=source_records(scene)
        rec=summary[scene]; optical=rec['solar']
        assert optical['detected_cast_bands']>=minimum, f'{scene} lost cast bands in the hero render'
        assert optical['changed_art_pixels']>100
        rec['static']={'hero':static[scene]['match32'],
                       **{v:views[f'{scene}-{v}'] for v in ('side','back','top')}}
        assert min(rec['static'].values())>=.95
        cad_geo=read(source/'cad'/design/'mesh.json')
        x,y=screen([p for part in cad_geo['parts'] for p in part['v']],cameras[f'{scene}-top'])
        assert x.min()>1 and x.max()<449 and y.min()>1 and y.max()<309, 'CAD is cut by the top frame'
        rec['top_bounds_art_pixels']=[float(x.min()),float(y.min()),float(x.max()),float(y.max())]
        cycle=final/'cycles'/scene
        quality=read(cycle/'compare/scores.json')
        assert [x['tick'] for x in quality['frames']]==list(range(241))
        assert quality['below_threshold']==0 and quality['worst']['match32']>=.95
        assert quality['renderer']=='native'
        for leaf,extension in (('ink','ppm'),('godot','png')):
            folder=cycle/leaf
            first=Image.open(folder/f'f0000.{extension}').convert('RGB')
            last=Image.open(folder/f'f0240.{extension}').convert('RGB')
            mid=Image.open(folder/f'f0120.{extension}').convert('RGB')
            assert first.tobytes()==last.tobytes(), f'{scene} {leaf} cycle did not close'
            assert first.tobytes()!=mid.tobytes(), f'{scene} {leaf} has no dynamic sunlight'
        rec['cycle']={'frames':241,'worst':quality['worst'],'average':quality['mean_match32'],
                      'first_last_pixels_equal':True}
        rec['benchmark']=bench[scene]
        assert rec['benchmark']['window']==[900,620] and rec['benchmark']['grid']==[450,310]
        assert rec['benchmark']['timed_frames']>=900 and np.ptp(rec['benchmark']['scene_seconds'])>=8
        rec['geometry']=geo[scene]
        rec['cad']=read(source/'cad'/design/'verification.json')
        rec['blender']=read(source/'model'/design/'model-check.json')
    summary['legacy']={'scenes':len(legacy),'extra_views':len(legacy_views),
                       'min_hero':min(r['match32'] for r in legacy.values()),
                       'min_extra_view':min(legacy_views.values())}
    return summary


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('root',type=Path)
    p.add_argument('--optical-only',action='store_true')
    p.add_argument('--only',choices=STAGES)
    p.add_argument('--geometry',type=Path)
    p.add_argument('--out',type=Path)
    a=p.parse_args()
    result=aggregate(a.root,a.optical_only,a.only,a.geometry)
    if a.out:
        a.out.write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
