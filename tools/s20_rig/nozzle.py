"""Verify the approved throat, mouth, and fire hull against the unmodified kiln."""
from math import pi

import numpy as np

import geometry_checks as c
import rig as g


def rays(o,d,T,gmask=None,limit=80.):
    p=T[:,0]
    u=T[:,1]-p
    w=T[:,2]-p
    d=np.asarray(d)
    n=np.cross(d,w)
    det=(u*n).sum(1)
    far=o-p
    with np.errstate(divide='ignore',invalid='ignore'):
        inv=np.where(np.abs(det)>1e-10,1/det,np.nan)
    s=(far*n).sum(1)*inv
    q=np.cross(far,u)
    t=(q*d).sum(1)*inv
    x=(w*q).sum(1)*inv
    mask=(s>=0)&(t>=0)&(s+t<=1)&(x>1e-5)&(x<limit)
    if gmask is not None:mask &= gmask
    if not np.any(mask):return None,None
    index=int(np.argmin(np.where(mask,x,1e99)))
    return float(x[index]),index

def beam(v_p):
    M=g.PEAK
    D=g.JET
    N=g.unit(np.cross([0,0,1],D))
    B=np.cross(D,N)
    T,I,_,_=c.soup(c.IDS,{**g.VERTS,**v_p})
    cast=[]
    for rr,count in [(0,1),(.055,64),(.11,64)]:
        for p in np.arange(count)*2*pi/count:
            origin=M+.045*D+rr*(N*np.cos(p)+B*np.sin(p))
            dist,tri=rays(origin,D,T,limit=6.)
            hit=None if tri is None else c.IDS[I[tri]]
            cast.append(dict(radius=rr,dist=dist,part=hit,hits_at=None if dist is None else (origin+D*dist).tolist()))
    band=[h for h in cast if h['part'] and h['part'].startswith('P10-') and g.PARTS[h['part']]['role']=='coal']
    if len(band)!=len(cast):
        print('invalid fire rays',len(band),len(cast),[h for h in cast if h not in band][:2])
        raise ValueError('the graybox cannot use this nozzle')
    tip=float(min(p['dist']+.045 for p in band))-.017
    outer=[[.045,.078],[.14,.126],[.28,.218],[.42,.325],[.58,.292],
           [.73,.105],[.86,.103],[.96,.101],[1.09,.087],[1.24,.096],[tip,.073]]
    inner=[[.045,.057],[.14,.078],[.28,.103],[.42,.125],[.58,.138],[.73,.092],
           [.86,.094],[.96,.085],[1.09,.072],[1.24,.079],[tip,.059]]
    assert tip>1.24
    count=24
    ts=np.arange(count)*2*pi/count
    rings=[]
    meshes=[]
    indices=[]
    for idx in range(len(outer)-1):
        for j in range(count):
            a=idx*count+j;b=idx*count+(j+1)%count
            indices.extend([(a,b,b+count),(a,b+count,a+count)])
    ids=np.array(indices,dtype=int)
    accel=c.accelerator(T)
    shape_checks=[]
    for i,shape in enumerate([outer,inner]):
        rings.append([])
        verts=[]
        for row,(off,r) in enumerate(shape):
            # Pixel-scale silhouette streaks do not exceed the checked hull.
            rr=r*(.88+.09*np.sin(3*ts+row*.82)+.03*np.cos(7*ts-row*.2))
            basis=N[None,:]*np.cos(ts)[:,None]+B[None,:]*np.sin(ts)[:,None]
            ray=M+off*D
            delta=rr[:,None]*basis
            verts.extend(ray+delta)
            rings[-1].append(dict(center=ray.tolist(),radial=delta.tolist(),offset=off))
        vertices=np.array(verts)
        faces=vertices[ids]
        # An envelope that remains outside solid geometry also covers every
        # audited time slice: render animation only clips the tip and shrinks radius.
        H=np.zeros((len(faces),3),dtype=np.int32)
        J=np.full(len(faces),c.IX['P10-001'],dtype=np.int32)
        _out,touch=c.many_pairs(faces,J,H,T,I,np.zeros((len(T),3),dtype=np.int32),*accel,False,len(c.IDS))
        lookup=sorted(set(c.IDS[I[j]] for _,j in touch))
        shape_checks.append(dict(geometry='shell' if i==0 else 'core',intersected_parts=lookup,
                                 surface_triangle_count=len(faces)))
        if lookup: raise ValueError('fire envelope touched '+','.join(lookup))
    return dict(origin=M.tolist(),direction=D.tolist(),end=tip,rings=rings,triangles=ids.flatten().tolist(),
        air_m=g.TARGET_AIR,center_to_coal_m=cast[0]['dist']+.045,proof=cast,shape_checks=shape_checks,
        lights=[dict(name='coal flash',p=(M+min(tip-.08,1.43)*D).tolist(),color='ffa942',range=3.4,energy=7.4),
                dict(name='outer plume and front lip',p=(M+.41*D).tolist(),color='ffbc57',range=5.2,energy=6.8),
                dict(name='bounce at hot mouth',p=(M+.76*D).tolist(),color='f09634',range=4.9,energy=5.6)])
