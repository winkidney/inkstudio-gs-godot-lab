"""Deterministic world-space mote field for the released s19 silhouette."""
from __future__ import annotations

import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import distance_transform_edt

import whale_swim as swim


PERIOD = swim.PERIOD
# Lateral marks use the authored reference basis once at build time. Camera
# movement never relocates a particle. Size is the Y/Z diameter in metres.
LAYERS = (
    dict(label="front", count=296, depth=(3.15,5.45), size=(.135,.173), opacity=(.750,.863)),
    dict(label="middle", count=266, depth=(-1.05,2.40), size=(.078,.110), opacity=(.807,.910)),
    dict(label="back", count=180, depth=(-5.65,-2.25), size=(.049,.069), opacity=(.847,.935)),
)
FORE_SHROUD = (50,12,0)
WAKE = 42


def _unit(x):
    return x / np.maximum(np.linalg.norm(x,axis=-1,keepdims=True),1.e-9)


def _envelope(t,a,b,c,d):
    return swim.smooth(a,b,t)*(1.-swim.smooth(c,d,t))


def _marker(xyz, poses, drive):
    pts=np.column_stack([xyz,np.ones(len(xyz))])
    return np.array([swim.pose(pts,p,r) for p,r in zip(poses,drive,strict=True)])


def _shroud(vertices, triangles, poses, drive, basis):
    """One fixed world sheet following the *swept* CAD corridor, not a camera overlay.

    Project onto the authored basin's up/side basis to sample density. The
    3D depths below are independent and the output is fixed world positions.
    """
    cells=.050
    start=np.array([-9.00,-.40])
    size=(393,204)
    use=triangles[vertices[triangles[:,0],3]>0]
    acc=np.zeros(size[::-1],dtype=np.float64)
    for f in range(110,212,11):
        p=swim.pose(vertices,poses[f],drive[f])
        xy=((p@basis[:2].T)-start)/cells
        image=Image.new("1",size)
        d=ImageDraw.Draw(image)
        for tri in xy[use]:
            d.polygon([tuple(c) for c in tri],fill=1)
        scene=np.asarray(image)
        dst=distance_transform_edt(~scene)*cells
        soft=np.exp(-((dst-.62)/.39)**2)*swim.smooth(.21,.45,dst)*(1.-swim.smooth(.96,1.30,dst))
        acc+=soft
    v=acc.ravel()**3.15
    gy,gx=np.mgrid[:size[1],:size[0]]
    points=start+np.column_stack([gx.ravel()+.5,gy.ravel()+.5])*cells
    return points,v/v.sum()


def build(vertices, triangles, poses, drive, basis, source, contacts):
    rng=np.random.default_rng(19081234)
    right,up,back=basis
    t=np.arange(PERIOD+1)
    angle=2*np.pi*((t%PERIOD)/PERIOD)
    points=[]
    knots=[]
    c=(vertices[:,3]==2)&(vertices[:,2]>.70)&(vertices[:,0]>4.08)
    tail=np.array([swim.pose(vertices[c],p,r).mean(axis=0) for p,r in zip(poses,drive,strict=True)])
    wake_anchor=tail + .53*back - 1.08*up + .23*right
    wake_base=wake_anchor[169]
    positions,probability=_shroud(vertices,triangles,poses,drive,basis)
    seeds=rng.choice(len(positions),p=probability,size=12000).tolist()
    spent=0
    taken=[]

    def add(at, spec, j, wake=0.):
        diameter=float(rng.uniform(*spec["size"]))
        # One mesh is flattened horizontally at runtime. Foreground pearls
        # stay faint even when they wander through the main volume.
        points.append([diameter,float(rng.uniform(*spec["opacity"])),j,float(rng.random()),wake])
        knots.append(at)

    for j,spec in enumerate(LAYERS):
        # A few quiet pearls start in the density corridor, not every mote.
        # Their illumination is still determined by the live light atlas.
        lit_count=(0,47,39)[j]
        if lit_count:
            for k in range(lit_count):
                c=contacts[k%len(contacts)]
                h=np.array(c["source"])
                d=np.array(c["dir"])
                stop=c["length"]
                reach=stop-(rng.uniform(.52,3.5) if j==1 else rng.uniform(3.7,6.6))
                root=h+d*reach + right*rng.uniform(-.23,.23) + up*rng.uniform(-.25,.25)
                add(root,spec,j)
        for k in range(spec["count"]-lit_count-(WAKE if j==1 else 0)-FORE_SHROUD[j]):
            if k%13==0:
                xy=np.array([rng.uniform(-7.2,8.4),rng.uniform(.2,4.9)])
            else:
                while True:
                    xy=positions[seeds[spent]]+rng.uniform(-.023,.023,size=2)
                    spent+=1
                    if not taken or np.min(np.sum((np.asarray(taken)-xy)**2,axis=1))>.100**2:
                        taken.append(xy)
                        break
            at=xy[0]*right+xy[1]*up+(1.30+rng.uniform(*spec["depth"]))*back
            add(at,spec,j)
        if j==1:
            # Ragged staggered tributaries. The independent radii and angular
            # gaps produce a wake, not an imposed glyph or closed ring.
            for k in range(WAKE):
                i,r=divmod(k,14)
                a=-.50+r*.279+i*.62+rng.uniform(-.29,.29)
                spread=.27+.24*i+rng.uniform(.035,.40)
                at=wake_base+spread*(np.cos(a)*right+.71*np.sin(a)*up)+(i-1)*.24*back
                add(at,spec,j,1.)

    # Off-centre, upstream shroud near the head and forward shoulder. The
    # earlier scattered tail and lower curtain remain exactly in place.
    solar=source@basis[:2].T
    radius=((positions[:,0]-solar[0])/3.12)**2+((positions[:,1]-solar[1])/2.96)**2
    fringe=(positions[:,0]>-5.30)&(positions[:,0]<-1.16)&(positions[:,1]>1.7)&(radius>1.04)
    dense=probability*np.where(fringe,1.,0.)
    selected=rng.choice(len(positions),p=dense/dense.sum(),size=2600)
    cursor=0
    for j,expected in enumerate(FORE_SHROUD):
        spec=LAYERS[j]
        for _ in range(expected):
            while True:
                xy=positions[selected[cursor]]+rng.uniform(-.021,.021,size=2)
                cursor+=1
                if np.min(np.sum((np.asarray(taken)-xy)**2,axis=1))>.096**2:
                    taken.append(xy)
                    break
            at=xy[0]*right+xy[1]*up+(1.30+rng.uniform(*spec["depth"]))*back
            add(at,spec,j)

    spec=np.asarray(points)
    rest=np.asarray(knots)
    salt=spec[:,3]*2*np.pi
    sway=(.095*np.sin(angle[:,None]+salt)+.032*np.sin(2*angle[:,None]-2*salt))
    rise=.077*np.cos(angle[:,None]+.7*salt)+.027*np.sin(3*angle[:,None]-1.2*salt)
    push=.113*np.sin(angle[:,None]*2-.75*salt)
    float_only=rest+sway[:,:,None]*right+rise[:,:,None]*up+push[:,:,None]*back

    sections=_marker([[-4.2,5.48,.04],[-2.6,4.92,.04],[-.5,4.91,-.19],
                      [1.3,5.15,-.22],[3.1,5.53,-.22],[4.2,5.95,-.22]],poses,drive)
    along=_unit(sections[:,-1]-sections[:,0])
    rel=float_only[:,:,None,:]-sections[:,None,:,:]
    norm=np.sqrt(((rel@up)/1.47)**2+((rel@back)/1.6)**2+((rel@right)/2.0)**2)
    weight=np.exp(-3.0*(norm*norm-np.min(norm*norm,axis=2,keepdims=True)))
    weight/=weight.sum(axis=2,keepdims=True)
    rel=np.sum(rel*weight[:,:,:,None],axis=2)
    norm=np.sum(norm*weight,axis=2)
    curtain=_envelope(t,27,68,225,264)[:,None]
    sweep=curtain*(1.-swim.smooth(.92,1.94,norm))*swim.smooth(.48,.83,norm)
    drift=.12 * (sections[:,0] - np.roll(sections[:,0],4,axis=0))
    drift[:4]=0
    swing=sweep*(.25+.12*np.sin(t[:,None]*.049+salt))
    offset=np.cross(along[:,None,:],rel)*np.sin(swing)[:,:,None]
    nplane=rel-along[:,None,:]*np.sum(rel*along[:,None,:],axis=2)[:,:,None]
    pressure=_envelope(t,51,106,195,244)[:,None]*sweep*.245
    offset+=nplane*(np.cos(swing)-1.)[:,:,None]+sweep[:,:,None]*(drift[:,None,:]+.13*along[:,None,:])
    offset+=_unit(nplane)*pressure[:,:,None]
    advected=float_only+offset

    w=spec[:,4]>0
    rest_shift=rest[w]-wake_base
    spin_angle=3.49*swim.smooth(137,211,t)[:,None]*(.78+.32*spec[w,3])
    grow=1.+.72*swim.smooth(151,208,t)
    whirl=_envelope(t,137,160,196,229)
    xx,yy,z=rest_shift@right,rest_shift@up,rest_shift@back
    cx=(xx*np.cos(spin_angle)-yy*np.sin(spin_angle))*grow[:,None]
    cy=(xx*np.sin(spin_angle)+yy*np.cos(spin_angle))*grow[:,None]
    follow=(wake_anchor-wake_base)*.56+(t[:,None]-169)*.0041*right
    wake_pos=(wake_base+follow[:,None,:]+cx[:,:,None]*right+cy[:,:,None]*up+z[None,:,None]*back)
    advected[:,w]=float_only[:,w]+whirl[:,None,None]*(wake_pos-rest[w])

    full=np.ones((PERIOD+1,len(spec),4),dtype="<f2")
    still=full.copy()
    full[:,:,:3]=advected
    still[:,:,:3]=float_only
    assert np.array_equal(full[0],full[-1]) and np.array_equal(still[0],still[-1])
    extra=np.linalg.norm(advected-float_only,axis=2)
    step=np.linalg.norm(np.diff(advected,axis=0),axis=2)
    front_z=(rest[spec[:,2]==0]@back)
    p=dict(layers=LAYERS,tail_seeds=int(w.sum()),
           ordinary_world_speed_max_m_s=float(np.max(np.linalg.norm(np.diff(float_only,axis=0),axis=2))*60),
           max_total_world_speed_m_s=float(step.max()*60),
           wrap_same=True,normal_gap_stats_m=[float(front_z.min()),float(front_z.max())],
           peak_tail_extra_m=float(extra[:,w].max()),peak_tail_frame=int(np.unravel_index(extra[:,w].argmax(),extra[:,w].shape)[0]),
           peak_body_extra_m=float(extra[:,~w].max()),
           wake_origin_f169=wake_base.tolist())
    return spec.tolist(),full,still,p
