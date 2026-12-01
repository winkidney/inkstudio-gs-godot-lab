#!/usr/bin/env python3
"""Build local light fields and physically swept sparks for the two wonder cut-ins."""
from __future__ import annotations

import argparse
from collections import Counter
import gzip
from hashlib import sha256
import json
from pathlib import Path
from zipfile import ZipFile

import numpy as np
from numba import njit

from kiln_geometry import ink, ray_hit, tree, unit

ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'scenes/linked-fx-data'
RECORD=ROOT/'records/world-wonders'
WIDTH=512
FPS=60
RAY_BIAS=.006
SAND=np.array([.42,.47,.12])
ARENA_LAMPS=((.42,.88,.12),(.33,2.60,.15),(.16,4.40,.20))
SUMMIT=np.array([0.,5.970,0.])
PYRAMID_LAMPS=((0.,6.350,0.),(0.,7.91,0.))
SCENES={
    'arena_lightning':('s16','W01-A01',RECORD/'cad/W01-A01/mesh.json'),
    'summit_cast':('s17','W02-A02',RECORD/'final-s17/cad/W02-A02/mesh.json'),
}
ARENA_RAMP=(0xB49070,0xDFA579,0xF2C490,0xFFF0C2)
SUMMIT_RAMP=(0xC39571,0xE0AD80,0xF6CF9F,0xF9E6B5)


def digest(b):
    return sha256(b).hexdigest()


def ease(a,b,x):
    u=np.clip((x-a)/(b-a),0.,1.)
    return u*u*(3.-2.*u)


def read_geometry(raw, design):
    if raw.suffix!='.zip':
        return raw.read_bytes()
    with ZipFile(raw) as z:
        return z.read(f'{design}/mesh.json')


class Wonder:
    def __init__(self, name, cad):
        scene, design, source=SCENES[name]
        source=cad or source
        self.asset=ROOT/'godot/assets'/scene
        tables=ROOT/'scenes/world-wonders-data'/scene
        self.scene=scene
        self.design=design
        model=json.loads((tables/'model.json').read_text())
        native_style=json.loads((self.asset/'style.json').read_text())
        self.rows=model['rows']
        raw=read_geometry(source,design)
        self.cad_sha=digest(raw)
        if self.cad_sha!=model['geometry_sha256'] or self.cad_sha!=native_style['wonderSun']['geometry_sha256']:
            raise ValueError(f'{scene} CAD, native table, and exported sun BVH do not share a source')
        native=(self.asset/'native.bin').read_bytes()
        self.native_sha=digest(native)
        original=np.frombuffer(native,dtype='<f4').reshape(-1,17)
        points=(self.asset/'sun-surfaces.bin').read_bytes()
        table=np.frombuffer(points,dtype='<f4').reshape(-1,8)
        surface=gzip.decompress((tables/'surface.f32.gz').read_bytes())
        if digest(surface)!=model['surface_sha256']:
            raise ValueError('Invalid authoring surface digest')
        release=np.frombuffer(surface,dtype='<f4').reshape(-1,14)
        if len(original)!=self.rows or len(table)!=self.rows or not np.array_equal(original[:,:3],table[:,:3]) or                 not np.array_equal(table[:,4:7],release[:,3:6]) or not np.array_equal(table[:,:3],release[:,:3]):
            raise ValueError('Atlas can only be baked against the exact original row order')
        self.p=np.ascontiguousarray(table[:,:3],dtype=np.float64)
        self.n=np.ascontiguousarray(table[:,4:7],dtype=np.float64)
        self.by_obj=np.empty(self.rows,dtype='U6')
        self.by_role=np.empty(self.rows,dtype='U24')
        self.by_id=np.empty(self.rows,dtype='U12')
        for part in model['parts']:
            sl=slice(part['row'],part['row']+part['rows'])
            self.by_obj[sl]=part['object']
            self.by_role[sl]=part['role']
            self.by_id[sl]=part['id']
        self.runtime_bvh=(self.asset/'sun-bvh.bin').read_bytes()
        self.runtime_tri=(self.asset/'sun-triangles.bin').read_bytes()
        if digest(self.runtime_bvh)!=model['bvh_sha256'] or digest(self.runtime_tri)!=model['triangle_sha256']:
            raise ValueError('The exported visibility geometry does not match its authored rows')
        self.bvh_n=np.frombuffer(self.runtime_bvh,dtype='<f4').reshape(-1,8)
        self.bvh_t=np.frombuffer(self.runtime_tri,dtype='<f4').reshape(-1,3,4)
        self.cad=json.loads(raw)
        self.parts=self.cad['parts']
        self.f=np.concatenate([ink(p['v'])[np.array(p['f'])] for p in self.parts])
        self.idnp=np.repeat(np.arange(len(self.parts)),[len(p['f']) for p in self.parts])
        self.norm=unit(np.cross(self.f[:,1]-self.f[:,0],self.f[:,2]-self.f[:,0]))
        self.acc=tree(self.f)
        self.lit_count=Counter()

    def trace(self,a,b):
        ray=b-a
        n=float(np.linalg.norm(ray))
        if n<1.e-8:
            return None
        d,i=ray_hit(a,ray/n,n,self.f,*self.acc)
        if i<0:
            return None
        p=a+ray*(d/n)
        q=self.parts[self.idnp[i]]
        return dict(part=q['id'],obj=q['object'],role=q.get('role',''),
                    n=self.norm[i],point=p,face=int(i),from_point=a,to_point=b,len=d)

    def light(self,lamp,mask,inner,outer,gamma=.55):
        p=self.p[mask]
        n=self.n[mask]
        xyz=np.array(lamp)
        L=xyz-p
        dist=np.linalg.norm(L,axis=1)
        facing=np.sum(L*n,axis=1)/np.maximum(dist,1.e-7)
        response=np.maximum(facing,0.)**gamma * (1.-ease(inner,outer,dist))
        selected=response>.002
        active=selected & visible_to(p,n,xyz,self.bvh_n,self.bvh_t,selected)
        self.lit_count[str(tuple(lamp))]+=int(active.sum())
        out=np.zeros(self.rows)
        out[mask]=response*active
        return out


@njit(cache=True)
def dc(a,b):
    return a[0]*b[0]+a[1]*b[1]+a[2]*b[2]


@njit(cache=True)
def xc(a,b):
    return np.array((a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]))


@njit(cache=True)
def visible_line(p, d, inv, dist, B, T):
    stack=np.empty(48,dtype=np.int32)
    stack[0]=0
    top=1
    while top>0:
        top-=1
        i=stack[top]
        a,b=B[i,:3],B[i,4:7]
        left,right=(a-p)*inv,(b-p)*inv
        lo,hi=np.minimum(left,right),np.maximum(left,right)
        if max(lo[0],lo[1],lo[2],1.e-5)>min(hi[0],hi[1],hi[2],dist):
            continue
        first,last=int(B[i,3]),int(B[i,7])
        if first<0:
            stack[top],stack[top+1]=-first-1,last
            top+=2
            continue
        for j in range(first,first+last):
            a,u,v=T[j,0,:3],T[j,1,:3],T[j,2,:3]
            x=xc(d,v)
            det=dc(u,x)
            if abs(det)<1.e-8:
                continue
            off=p-a
            s=dc(off,x)/det
            if 0.<=s<=1.:
                cross=xc(off,u)
                t=dc(d,cross)/det
                z=dc(v,cross)/det
                if t>=0. and s+t<=1. and 1.e-5<z<dist:
                    return False
    return True


@njit(cache=True)
def visible_to(P,N,light,B,T,selected):
    vis=np.zeros(len(P),dtype=np.bool_)
    for i in range(len(P)):
        if not selected[i]:
            continue
        p=P[i]+RAY_BIAS*N[i]
        v=light-p
        dist=np.sqrt(dc(v,v))
        d=v/max(dist,1.e-6)
        inv=np.empty(3)
        for j in range(3):
            inv[j]=(-1. if d[j]<0 else 1.)/max(abs(d[j]),1.e-8)
        vis[i]=visible_line(p,d,inv,dist-.011,B,T)
    return vis


def arena_field(w):
    p,n=w.p,w.n
    sand=w.by_id=='P02-001'
    radial=np.linalg.norm((p-SAND)[:,(0,2)],axis=1)
    # Near force, followed by a cut-off that fades before the outer foundation.
    floor=1.-ease(2.75,4.27,radial)
    cap=sand&(n[:,1]>.24)
    r=np.minimum(w.light(ARENA_LAMPS[0],cap,3.7,4.53,.22)*floor*1.52,1.)
    r*=.93+.07*np.cos(1.89*(p[:,0]-.42)+.72*(p[:,2]-.12))
    env=np.isin(w.by_obj,['P03','P04','P05','P06','P07','P08'])
    radial_oval=np.sqrt((p[:,0]/5.79)**2+(p[:,2]/4.82)**2)
    inward=-np.sum(n[:,(0,2)]*unit(p[:,(0,2)]),axis=1)
    # Include radial inner nosings and arch portals, never the back exterior.
    inside=env & (radial_oval < .995) & ((inward>.055) | (n[:,1]>.44))
    g0=w.light(ARENA_LAMPS[1],inside,3.25,6.33,.41)
    g1=w.light(ARENA_LAMPS[2],inside,3.18,6.78,.53)
    g=np.maximum(.94*g0,.87*g1)
    # Same impact channel viewed higher up gives a secondary cast on the
    # sandstone bands plus a streak across the arena low wall.
    b0=w.light(ARENA_LAMPS[1],cap,2.95,4.98,.66)*floor
    b1=w.light(ARENA_LAMPS[2],inside,2.91,5.82,.62)
    b=np.maximum(b0*.86,b1*.50)
    # Burned hub and a few branching fissures. The mask is sampled on P02-001
    # only, so it cannot appear through the nearer piers or outside the arena.
    d=p-SAND
    a=np.arctan2(d[:,2],d[:,0])
    angles=np.array([-.72,.38,1.58,2.60,-2.30])
    lengths=np.array([1.02,.72,1.31,.91,.53])
    rad=radial
    center=1.-ease(.16,.54+0.08*np.cos(3*a),rad)
    edge=np.zeros(w.rows)
    for i,(ang,long) in enumerate(zip(angles,lengths)):
        turn=ang+.19*np.sin((i+.7)*rad*5.9)
        sep=np.abs(np.sin((a-turn)*.5))*2.*rad
        taper=1.-ease(long*.56,long,rad)
        width=.036+.05*taper
        edge=np.maximum(edge,(1.-ease(width*.4,width,sep))*taper)
    charcoal=np.maximum(center,.86*edge)*cap
    fields=np.column_stack((r,g,b,charcoal))
    return fields,{
        'impact_m':SAND.tolist(),'sources_m':[list(t) for t in ARENA_LAMPS],
        'suggested_tints_rgb':[[.38,.56,.90],[.46,.63,.95],[.90,.63,.34]],
        'channel_roles':['strike on ochre sand','visibility-tested inward arcade/seat wash','sand and vault rebound','P02-001 char mask'],
    }


def summit_field(w):
    p,n=w.p,w.n
    radius=np.linalg.norm(p[:,(0,2)],axis=1)
    upper=w.by_obj=='P20'
    temple=upper&(p[:,1]>=4.697)
    terrace=np.isin(w.by_obj,['P08','P09','P10']) & (n[:,1]>.27) & (p[:,1]>=3.69)
    stair=np.isin(w.by_obj,['P11','P12','P13','P14']) & (n[:,1]>.43) & (p[:,1]>=3.224)
    steps=(terrace|stair)&(radius<=3.40+1.e-8)
    # Short edges immediately beneath the three authorized tread bands catch
    # the elevated ring too. Exclude every deeper platform and the receiver
    # wall (P15) of the independent equinox sequence.
    lip=np.zeros(w.rows,dtype=bool)
    for ident,top in (('P08',3.703445),('P09',4.205857),('P10',4.690324)):
        lip |= (w.by_obj==ident)&(p[:,1]>=top-.42)&(n[:,1]>-.06)&(n[:,1]<=.27)
    lip |= np.isin(w.by_obj,['P11','P12','P13','P14'])&(p[:,1]>=3.27)&(n[:,1]>-.06)&(n[:,1]<=.43)
    lip &= radius<3.4
    ring=np.zeros(w.rows)
    spokes=[]
    for phi in np.arange(8)*np.pi/4.:
        source=[1.71*np.cos(phi),SUMMIT[1],1.71*np.sin(phi)]
        spokes.append(source)
        ring=np.maximum(ring,w.light(source,temple|steps,2.11,4.11,.59))
    r=np.minimum(1.03*ring,1.)*(1.-ease(2.6,3.40,radius))
    g0=w.light(PYRAMID_LAMPS[0],temple|steps,2.12,4.40,.49)
    g1=w.light(PYRAMID_LAMPS[1],temple|steps,3.08,5.66,.61)
    g=np.maximum(g0,1.08*g1)*(1.-ease(2.68,3.4,radius))
    # Subordinate step-band source on the rim of the same circle. All
    # receiving rows are real tread surfaces with visible sky/light paths.
    spill=np.zeros(w.rows)
    for phi in np.arange(8)*np.pi/4.:
        loc=[2.96*np.cos(phi),SUMMIT[1],2.96*np.sin(phi)]
        spill=np.maximum(spill,w.light(loc,steps|lip,2.79,3.82,.31))
    falloff=1.-ease(2.70,3.42,radius)
    b=np.minimum(1.,spill*1.16)*falloff
    r=np.maximum(r,np.where(lip,.56*b,0.0))
    fields=np.column_stack((r,g,b,np.zeros(w.rows)))
    return fields,{
        'ring_center_m':SUMMIT.tolist(),'ring_sources_m':spokes,
        'column_sources_m':[list(t) for t in PYRAMID_LAMPS],
        'suggested_tints_rgb':[[.74,.38,.18],[.93,.63,.30],[.61,.32,.12]],
        'channel_roles':['light from ring on upper temple and stone','acutely lit shaft and exposed steps','low-band terrace reflection','unused'],
    }


def settle_or_fly(w, start, impulse, frames, bouncing):
    dt=.5/FPS
    p=np.array(start,dtype=float)
    v=np.array(impulse,dtype=float)
    samples=[p.copy()]
    contacts=[]
    done=False
    for k in range(1,2*frames+1):
        v=v*.995+np.array([0.,-9.72*dt,0.])
        nxt=p+v*dt
        hit=w.trace(p,nxt)
        if hit:
            n=np.array(hit['n'])
            # Use the exterior side of the CAD polygon.
            if v@n>0.:
                n=-n
            hit={**hit,'t':k/2.,'n':n}
            contacts.append(hit)
            p=hit['point']+.018*n
            tangent=v-(v@n)*n
            if not bouncing:
                done=True
            else:
                v=.76*tangent + .35*abs(v@n)*n
                if len(contacts)>=3 or np.linalg.norm(v)<.44:
                    done=True
        else:
            p=nxt
        if k%2==0 or done:
            samples.append(p.copy())
        if done or p[1]<.28:
            break
    return samples,contacts,done


def track(rng, start, pts, hold, ramp, strong=False):
    radius=float(rng.uniform(.028,.041) if strong else rng.uniform(.019,.032))
    color=int(rng.choice(ramp))
    # XYZ retained as Float32-compatible decimal values. Flight ends at the
    # exact first surface receipt, with a narrow normal lift for display.
    moments=np.asarray(pts,dtype='<f4').round(6).ravel().tolist()
    return [int(start),int(hold),round(radius,5),color,moments]


def spark_arena(w):
    rng=np.random.default_rng(160181)
    below=np.array([SAND[0],.30,SAND[2]])
    h=w.trace(SAND+[0,1.,0],below)
    if not h or h['part']!='P02-001' or abs(h['point'][1]-.435)>.001:
        raise ValueError('arena contact does not land on P02-001 sand')
    data=[]
    paths=[]
    for start,cnt,peak in ((81,18,1.), (98,9,.63), (111,6,.44)):
        for i in range(cnt):
            a,vv=rng.uniform(0,2*np.pi),rng.uniform(1.72,4.2)
            d=np.array([np.cos(a),0.,np.sin(a)])
            p=h['point']+.019*h['n']+d*rng.uniform(.015,.15)
            v=d*vv*np.sqrt(peak)+[0.,rng.uniform(1.24,2.54)*np.sqrt(peak),0.]
            pts,contacts,on=settle_or_fly(w,p,v,int(rng.integers(27,43)),True)
            delay=int(rng.integers(0,4))
            frame=start+(delay if i>=3 else 0)
            data.append(track(rng,frame,pts,int(rng.integers(2,7)) if on else 0,ARENA_RAMP,i<3))
            paths.append(contacts)
    return data,paths,{'cad_impact':h,'sparks_per_strike':{'81':18,'98':9,'111':6}}


def spark_summit(w):
    rng=np.random.default_rng(171177)
    data=[]
    paths=[]
    for side,owner in (([0.,0.,1.],'P11'),([1.,0.,0.],'P12'),([0.,0.,-1.],'P13'),([-1.,0.,0.],'P14')):
        a=np.array(side)
        across=np.cross(a,[0.,1.,0.])
        n=0
        for i in range(1000):
            # Aim on the footprint of the real upper treads, not a broad flat
            # plane. Rejected casts hit the original temple/rail or wrong step.
            dst=a*rng.uniform(1.75,2.91)+across*rng.uniform(-.46,.46)
            hit=w.trace(dst+[0.,7.7,0.],dst+[0.,2.8,0.])
            if not hit or hit['obj']!=owner or hit['point'][1]<3.18 or hit['n'][1]<.68:
                continue
            p=a*rng.uniform(1.19,2.02)+across*rng.uniform(-.95,.95)+[0.,rng.uniform(5.98,6.73),0.]
            span=np.linalg.norm((hit['point']-p)[[0,2]])
            flight=float(rng.uniform(.53,.80))
            vxy=(hit['point']-p)*np.array([1,0,1])/flight
            vy=((hit['point'][1]-p[1])+4.86*flight**2)/flight
            if span>.4 and np.dot(vxy,a)<0.:
                continue
            pts,contacts,on=settle_or_fly(w,p,vxy+[0.,vy,0.],66,False)
            if not on or contacts[-1]['obj']!=owner or contacts[-1]['point'][1]<3.18 or contacts[-1]['n'][1]<.68:
                continue
            delay=int(rng.integers(0,17))
            start=177+(delay if n>=2 else 0)
            data.append(track(rng,start,pts,int(rng.integers(6,21)),SUMMIT_RAMP,n<3))
            paths.append(contacts)
            n+=1
            if n==13:break
        if n!=13:
            raise ValueError(f'Could only confirm {n} summit flights to {owner}')
    return data,paths,{'source_m':SUMMIT.tolist(),'release_frame':177}


def json_value(v):
    if isinstance(v,np.ndarray):
        return v.tolist()
    if isinstance(v,np.generic):
        return v.item()
    return v


def build(name,args):
    w=Wonder(name,args.cad)
    atlas,info=(arena_field if name=='arena_lightning' else summit_field)(w)
    motion,contacts,details=(spark_arena if name=='arena_lightning' else spark_summit)(w)
    height=(w.rows+WIDTH-1)//WIDTH
    rgba=np.zeros((height*WIDTH,4),dtype=np.uint8)
    rgba[:w.rows]=np.round(np.clip(atlas,0.,1.)*255.).astype(np.uint8)
    raw=rgba.tobytes()
    meta={'schema':1,'program':name,'scene':w.scene,'design':w.design,
          'rows':w.rows,'width':WIDTH,'height':height,'sha256':digest(raw),
          'native_sha256':w.native_sha,'cad_sha256':w.cad_sha,'format':'rgba8',
          **info,'debris':{'sample_hz':FPS,'tracks':motion}}
    dest=args.out/f'{name}-light'
    dest.with_suffix('.rgba.gz').write_bytes(gzip.compress(raw,compresslevel=9,mtime=0))
    dest.with_suffix('.json').write_text(json.dumps(meta,separators=(',',':'),default=json_value)+'\n')
    support={}
    for c in range(4):
        sl=rgba[:w.rows,c]
        support[str(c)]={'non_zero_rows':int(np.count_nonzero(sl)),
                         'energy_over_32_rows':int(np.count_nonzero(sl>32)),
                         'receivers':dict(Counter(w.by_obj[sl>32]))}
    contacts_n=Counter(h['obj'] for path in contacts for h in path)
    evidence={'source':meta['cad_sha256'],'native':meta['native_sha256'],
              'atlas_sha256':meta['sha256'],'support':support,'ray_hits':dict(w.lit_count),
              'particle_tracks':len(motion),'physical_contact_objects':dict(contacts_n),
              **details,'full_cad_contacts':contacts}
    if args.evidence:
        (args.evidence/f'{name}-contacts.json').write_text(json.dumps(evidence,separators=(',',':'),default=json_value)+'\n')
    print(name,'rows',w.rows, meta['sha256'],'channels',[(v['non_zero_rows'],v['energy_over_32_rows']) for v in support.values()],
          'tracks',len(motion),'physical contacts',dict(contacts_n),flush=True)


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--program',choices=SCENES)
    p.add_argument('--cad',type=Path)
    p.add_argument('--out',type=Path,default=OUT)
    p.add_argument('--evidence',type=Path)
    args=p.parse_args()
    if args.cad and not args.program:
        p.error('--cad requires a specific --program')
    args.out.mkdir(parents=True,exist_ok=True)
    if args.evidence:
        args.evidence.mkdir(parents=True,exist_ok=True)
    for name in [args.program] if args.program else SCENES:
        build(name,args)


if __name__=='__main__':
    main()
