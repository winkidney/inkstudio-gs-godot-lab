"""Export/re-audit the authored eight-second pose as float32 CAD XYZ keys.

The Godot adapter must interpolate these ordered keys linearly. Interpolating
directly between 60 Hz rows is not equivalent when an extra knot intervenes.
"""
import argparse
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
from time import perf_counter

import numpy as np
from scipy.spatial import ConvexHull
from numba import njit

import rig as g
import geometry_checks as geom
import swept_clearance as ccd
import motion
from nozzle import beam

NECK = g.SHOULDER_ID
NOSE = 'P03-015'
TABLE = []
KNOT_LIMIT = 12
for name in g.DYN:
    count = len(g.VERTS[name])
    TABLE.append(dict(id=name, vertices=count, offset=0 if not TABLE else TABLE[-1]['offset']+TABLE[-1]['vertices']*3))
STRIDE = TABLE[-1]['offset'] + TABLE[-1]['vertices']*3
STATIC_ANCHOR = (g.ANCHOR + 1) * 16
HORNS = np.concatenate([np.arange(rec['offset']//3,rec['offset']//3+rec['vertices'])
                        for rec in TABLE if g.PARTS[rec['id']]['material']=='horn'])
FACETS = g.FACES[NECK]
RING = FACETS.min(1)//16
CAD_REST = np.vstack([g.VERTS[k] for k in g.DYN]).astype('<f4')
SEAMS_EXPECTED = {
    'P02-002 / P02-001':84,'P02-002 / P04-001':46,'P02-002 / P04-007':47,
    'P02-002 / P06-002':41,'P02-002 / P06-007':43,
}

def jwrite(path,obj):
    path.write_text(json.dumps(obj,ensure_ascii=False,separators=(',',':'))+'\n')

def decode(flat):
    z=flat.reshape(-1,3)
    return {x['id']:z[x['offset']//3:x['offset']//3+x['vertices']] for x in TABLE}

def pack(v):
    return np.vstack([v[k] for k in g.DYN]).astype('<f4')

def at_u(t):
    return CAD_REST if t <= 0. else pack(motion.pose_at_authored(t)[0])

def at_sec(t):
    lead = motion.warp(t)
    if lead <= 0.:
        return CAD_REST
    return pack(motion.pose_at_authored(lead, motion.warp(t-motion.FOLLOW_SECONDS))[0])

def group(t, A, s, B, depth=0):
    errs, candidates=ccd.scan(A.astype(float),B.astype(float))
    if errs:
        if depth>=KNOT_LIMIT:
            raise ValueError(f'cannot certify {t:.10f}–{s:.10f} sec at depth {depth}: {errs}')
        m=(t+s)*.5
        V=at_sec(m)
        more_l, n_l=group(t,A,m,V,depth+1)
        more_r, n_r=group(m,V,s,B,depth+1)
        return [*more_l,(m,V),*more_r], candidates+n_l+n_r
    return [],candidates

def read_keys(data,binary):
    config=json.loads(data.read_text())
    rows=np.fromfile(binary,dtype='<f4').reshape(-1,STRIDE//3,3)[config['key_rows']]
    return np.array(config['key_times']),rows

def float_path(T,V,t):
    ix=min(np.searchsorted(T,t,side='right')-1,len(T)-2)
    frac=np.float32((t-T[ix])/(T[ix+1]-T[ix]))
    # Godot computes a Float32 vertex vector lerp on these stored endpoints.
    return (V[ix]+(V[ix+1]-V[ix])*frac).astype(float)

def build(out):
    cfg=[]
    rows=[]
    n=0
    T=np.arange(481)/60
    V=np.array([at_sec(t) for t in T])
    batch,refs=[],{}
    A=perf_counter()
    for i,t in enumerate(T[:-1]):
        s=T[i+1]
        cfg.append((t,V[i]))
        more,cs=group(t,V[i],s,V[i+1])
        cfg.extend(more)
        n+=cs
        if i%60==0 or more:
            print(i, f'{t:.8f}..{s:.8f}', 'knots',len(more),f'{perf_counter()-A:.2f}s',flush=True)
    cfg.append((T[-1],V[-1]))
    for t,v in cfg:
        b=v.tobytes()
        h=sha256(b).digest()
        if h not in refs:
            refs[h]=len(batch)
            batch.append(b)
        rows.append(refs[h])
    raw=b''.join(batch)
    d=dict(schema='s20-cad-cage-1',units='m',axis='CAD X,Y,Z-up',dtype='float32-le',
           duration=8.,fps=60,dynamic=TABLE,stride=STRIDE,
           key_times=[float(t) for t,_ in cfg],key_rows=rows,
           frame_lookup=[refs[sha256(v.tobytes()).digest()] for v in V],
           sha256=sha256(raw).hexdigest(),cad_sha256=g.CAD_SHA256,
           certification=dict(interpolation='affine positions between adjacent keys',fixed_axis_min_m=ccd.GAP,
                              maximum_depth=ccd.DEPTH,intervals=len(cfg)-1,
                              inserted_knots=len(cfg)-481,interval_checks_considered_pairs=n))
    assert np.array_equal(V[0],CAD_REST) and np.array_equal(V[0],V[-1])
    assert np.array_equal(V[:,:STATIC_ANCHOR],np.broadcast_to(CAD_REST[:STATIC_ANCHOR],V[:,:STATIC_ANCHOR].shape))
    nozzle=beam(decode(at_u(g.HOLD_START).astype(float)))
    jwrite(out/'fire-route.json',nozzle)
    (out/'cage.f32').write_bytes(raw)
    jwrite(out/'cage.json',d)
    # The atlas builder consumes expanded keys with strictly ordered pose_times.
    path = out / "builder-compat"
    path.mkdir(exist_ok=True)
    data = b"".join(batch[i] for i in rows)
    (path/"poses.f32").write_bytes(data)
    jwrite(path/"poses.json",dict(dynamic=TABLE,stride=STRIDE,pose_times=d['key_times'],
                                 sha256=sha256(data).hexdigest()))
    print(len(batch), 'unique rows;', len(cfg), 'keys;', STRIDE//3, 'verts;', n,
          'broad-phase pairs across segment checks;', d['sha256'],flush=True)

@njit(cache=True)
def count_inside(P,T):
    # Ray parity on closed CAD meshes; independent oblique directions avoid
    # mistaking a triangulation edge for two crossings.
    D0=np.array([.45974,.51397,.88711])
    D1=np.array([-.61673,.53976,.65833])
    count=0
    for p in P:
        inside=0
        for v in range(2):
            D=D0 if v==0 else D1
            hits=0
            for t in T:
                u=t[1]-t[0]
                w=t[2]-t[0]
                cross_d_w=geom.cross(D,w)
                det=geom.dot(u,cross_d_w)
                if abs(det)<1e-10:
                    continue
                i_det=1./det
                o=p-t[0]
                a=geom.dot(o,cross_d_w)*i_det
                b=geom.dot(geom.cross(o,u),D)*i_det
                if 0<=a and 0<=b and a+b<=1 and geom.dot(w,geom.cross(o,u))*i_det>1e-7:
                    hits+=1
            inside+=hits%2
        count+=inside>0
    return count

def issue(h):
    z={}
    for key, v in h['head_to_neck'].items():
        p,n=key.split(" / ")
        if n==g.SHOULDER_ID and ((p in ('P03-001','P03-002') and v[1]>=20) or (p in ('P03-010','P03-018') and v[1]>=19)):
            continue
        z[key]=v
    if 'P03-001 / P02-002' not in h['head_to_neck']:
        z['missing skull attachment']=1
    return z

def audit_pose(t,d):
    h=geom.scan_pose(t,d)
    if issue(h) or h['moved_to_fixed'] or h['tube_self_hits'] or h['fixed_all']!=SEAMS_EXPECTED:
        raise ValueError(f'invalid pose t={t}: {h}; {issue(h)}')
    A=geom.soup(list(g.ATTACHED),d)
    N=geom.soup([NECK],d)
    b,h=geom.pairs(A,N)
    if any(not b[geom.IX[k],geom.IX[NECK]] for k in g.ATTACHED):
        raise ValueError(f'detached lower neck plate in pose t={t}: {geom.format_pairs(b)}')
    # Sweep certifies surface non-intersection. Independently check this
    # known old volume penetration rather than infer outside from no hits.
    inside = count_inside(d[NOSE],d[NECK][FACETS]) if 1.22<=float(motion.warp(t))<=1.42 else 0
    if inside:
        raise ValueError(f'{inside} nostril vertices inside neck at t={t}')
    return geom.format_pairs(b)

def audit(out):
    ts,rows=read_keys(out/'cage.json',out/'cage.f32')
    counts=Counter()
    failures=[]
    horn=[]
    hull=ConvexHull(g.VERTS['P01-001'][:,:2]).equations
    t0=perf_counter()
    for i,t in enumerate(np.arange(1921)/240):
        V=float_path(ts,rows,t)
        try:
            info=audit_pose(t,decode(V))
        except ValueError as e:
            failures.append(str(e))
            if len(failures)>25:
                break
        else:
            counts.update(info)
        edge=np.max(V[HORNS,:2]@hull[:,:2].T+hull[:,2])
        horn.append([float(t),float(edge)])
        if i%240==0:print('audit wall s',i//240, 'failures',len(failures),f'{perf_counter()-t0:.2f}s',flush=True)
    # Explicit higher rate CPU audit around both former hidden-contact sites.
    ugrid=np.arange(1.289,1.396,.00025)
    containment=0
    for u in ugrid:
        d=decode(at_u(u).astype(float))
        failure=count_inside(d[NOSE],d[NECK][FACETS])
        containment+=failure
    assert not containment
    e=np.array(horn)
    over=e[e[:,1]>1.e-4]
    data=dict(hz=240,samples=len(e),delivered_fps=60,failures=failures,
              former_nostril_region_authored_samples=len(ugrid),former_nostril_inside_vertices=containment,
              fixed_seams=SEAMS_EXPECTED,armor_seam_contact_counts=counts,
              horn_interval_s=over[[0,-1],0].tolist(),horn_max_overhang_m=float(np.max(e[:,1])),
              horn_gate_note='prior gate approved horn tips outside the tray when they do not intersect an object')
    jwrite(out/'pose-audit.json',data)
    if failures:
        raise ValueError(f'{len(failures)} defects; first {failures[0]}')
    print(data,flush=True)

if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('--out',type=Path,required=True)
    p.add_argument('--audit-only',action='store_true')
    p.add_argument('--build-only',action='store_true')
    args=p.parse_args()
    args.out.mkdir(parents=True,exist_ok=True)
    if not args.audit_only:build(args.out)
    if not args.build_only:audit(args.out)
