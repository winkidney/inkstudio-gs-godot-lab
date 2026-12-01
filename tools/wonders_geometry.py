"""Closed, numbered architectural solids for the two r02 dioramas (CAD metres, Z up)."""
from __future__ import annotations

from collections import Counter
from math import cos, pi, radians, sin
import json
from pathlib import Path

import numpy as np
from shapely import Polygon, constrained_delaunay_triangles, orient_polygons


def positive(vertices, faces):
    v = np.asarray(vertices, dtype=np.float64)
    f = np.asarray(faces, dtype=np.int32)
    q = v[f] - v.mean(0)
    area = np.cross(q[:, 1] - q[:, 0], q[:, 2] - q[:, 0])
    if np.any(np.linalg.norm(area, axis=1) < 1.e-10):
        raise ValueError('degenerate architectural face')
    if (q[:, 0] * area).sum() < 0:
        f = f[:, [0, 2, 1]]
    return v, f


def loft(rings):
    n = len(rings[0]); k = len(rings) - 1
    f = [(0, i + 1, i) for i in range(1, n - 1)]
    f += [(k*n, k*n+i, k*n+i+1) for i in range(1, n-1)]
    for level in range(k):
        for i in range(n):
            a, b = level*n+i, level*n+(i+1) % n
            f.extend(((a,b,b+n), (a,b+n,a+n)))
    return positive([p for ring in rings for p in ring], f)


def rect(x0, x1, y0, y1, z, cut=0.):
    if cut:
        return [(x0+cut,y0,z),(x1-cut,y0,z),(x1,y0+cut,z),(x1,y1-cut,z),
                (x1-cut,y1,z),(x0+cut,y1,z),(x0,y1-cut,z),(x0,y0+cut,z)]
    return [(x0,y0,z),(x1,y0,z),(x1,y1,z),(x0,y1,z)]


def box(x0,x1,y0,y1,z0,z1,cut=0.):
    return loft([rect(x0,x1,y0,y1,z0,cut),rect(x0,x1,y0,y1,z1,cut)])


def extruded(profile, transform):
    poly = orient_polygons(Polygon(profile))
    if not poly.is_valid or poly.area < 1.e-8:
        raise ValueError(f'invalid prism profile {profile}')
    p = list(poly.exterior.coords)[:-1]; n = len(p)
    idx = {point:i for i,point in enumerate(p)}
    f = []
    for tri in constrained_delaunay_triangles(poly).geoms:
        a,b,c = (idx[v] for v in list(tri.exterior.coords)[:-1])
        if (p[b][0]-p[a][0])*(p[c][1]-p[a][1]) < (p[b][1]-p[a][1])*(p[c][0]-p[a][0]):
            b,c=c,b
        f.extend(((a,c,b),(a+n,b+n,c+n)))
    for a in range(n):
        b = (a+1) % n
        f.extend(((a,b,b+n),(a,b+n,a+n)))
    return positive([transform(*xy,w) for w in (0,1) for xy in p], f)


def rim(a,b,r0,r1,z0,z1):
    # Every radial boundary agrees with its neighbouring bay.
    # Use a single chord per tread/block so the outer wall reads as ashlar.
    def ring(z):
        return [(1.20*r*cos(t),r*sin(t),z) for r,t in ((r0,a),(r1,a),(r1,b),(r0,b))]
    return loft([ring(z0),ring(z1)])


def disk(r1,z0,z1,r0=None,count=120):
    return loft([[(1.20*r*cos(t*2*pi/count),r*sin(t*2*pi/count),z) for t in range(count)]
                 for r,z in ((r0 or r1,z0),(r1,z1))])


class Design:
    def __init__(self, code, title, concept, size, cam):
        self.code,self.title,self.concept,self.size,self.cam = code,title,concept,size,cam
        self.groups={}
        self.parts=[]
        self.count=Counter()

    def object(self, name, zh):
        code=f'P{len(self.groups)+1:02}'
        self.groups[code]={'id':code,'name':name,'label':zh}
        return code

    def add(self,g,name,mesh,mat='stone',role='',bevel=.010):
        v,f=mesh
        self.count[g]+=1
        # Coordinates are never relative to the animated sun or the exploded drawing.
        part=f'{g}-{self.count[g]:03}'
        self.parts.append({'id':part,'object':g,'name':name,'material':mat,'role':role,
                           'bevel_m':bevel,'v':v.round(7).tolist(),'f':f.tolist()})


def colosseum():
    d=Design('W01-A01','羅馬競技場','01-colosseum.png',[12,10],
             {'yaw_deg':15,'pitch_deg':27,'size':10.7,'target_y':1.88,'distance':24})
    foundation=d.object('ellipse_foundation','橢圓石基與外步道')
    arena=d.object('arena','內場地面')
    tiers=[d.object(f'arcade_{i+1}',f'第 {i+1} 層拱廊') for i in range(3)]
    attic=d.object('attic','頂牆與檐口')
    seats=d.object('cavea','弧形看台')
    aisles=d.object('vomitoria','放射通道與側階')
    breakwall=d.object('breach','缺口殘牆及斷面')
    d.add(foundation,'lower_foundation',disk(4.985,0,.29,4.91),'stone_base',bevel=.022)
    d.add(foundation,'upper_foundation',disk(5,.29,.402,4.985),'edge',bevel=.014)
    d.add(arena,'ochre_arena',disk(3.98,.399,.435),'sand','arena',bevel=0)
    count=32; arc=2*pi/count; r0,r1=4.02,4.78
    zl=.418; ht=1.165; za=zl+ht*3
    wall=[2,2,2,2,3,3,3,3,3,3,3,3,3,3,3,3,2,2,2,1,1,2,2,0,0,0,0,1,1,1,1,1]
    for j, levels in enumerate(wall):
        th=j*arc; a,b=th-arc/2,th+arc/2
        d.add(foundation,f'paving_{j:02}',rim(a+.001,b-.001,3.981,4.994,.4,.425),'paving',bevel=.009)
        if not levels:
            height=[.23,.26,.32,.41][j-23]
            d.add(breakwall,f'collapsed_bay_{j:02}',rim(a+.002,b-.002,4.49,4.779,zl,zl+height),
                  'stone_base',bevel=.018)
            d.add(breakwall,f'broken_coping_{j:02}',rim(a+.018,b-.012,4.45,4.817,zl+height,zl+height+.105),
                  'edge',bevel=.016)
        for level in range(levels):
            g=tiers[level]; zz=zl+level*ht
            # Aperture profile drawn at the impost. Stone voussoirs have radial joints.
            half=.342; spring=.565*ht; rise=.306*ht; high=1.129
            outer=half+.106; top_rise=rise+.109
            def polar(u,z,w):
                t=th+u*arc; r=r0+w*(r1-r0)
                return (r*1.20*cos(t),r*sin(t),zz+z)
            def add(name,prof,mat='stone',bevel=.006):
                d.add(g,f'{j:02}_{name}',extruded(prof,polar),mat,'arcade',bevel)
            for side in (-1,1):
                for course in range(2):
                    lo=course*spring/2; hi=(course+1)*spring/2
                    p,q=sorted((side*.499,side*half))
                    add(f'pier_{side:+}_{course}',[(p,lo),(q,lo),(q,hi),(p,hi)], 'stone' if level else 'stone_base')
                # Raised impost face emphasizes the depth of the passage, leaving the opening clear.
                p,q=sorted((side*.495,side*half))
                d.add(g,f'{j:02}_impost_{side:+}',rim(th+p*arc,th+q*arc,r0-.023,r1+.037,
                      zz+spring-.054,zz+spring+.010),'edge','arcade',.008)
            segments=21
            curve=[i*pi/segments for i in range(segments+1)]
            for wedge in range(7):
                aa=curve[wedge*3:wedge*3+4]
                face=[(outer*cos(t),spring+top_rise*sin(t)) for t in aa]
                face += [(half*cos(t),spring+rise*sin(t)) for t in reversed(aa)]
                add(f'voussoir_{wedge}',face,'edge' if wedge==3 else 'stone')
            for side,aa in enumerate((curve[:segments//2+1],curve[segments//2:])):
                trim=[(outer*cos(t),spring+top_rise*sin(t)) for t in aa]
                p=trim[0][0]; q=trim[-1][0]
                if side==0:
                    prof=[(.499,spring)]+trim+[(q,high),(.499,high)]
                else:
                    prof=trim+[(-.499,spring),(-.499,high),(p,high)]
                add(f'spandrel_{side}',prof,'stone')
            d.add(g,f'{j:02}_cornice',rim(a+.0007,b-.0007,r0-.035,r1+.066,zz+high,zz+ht),
                  'edge','arcade',.012)
        if 6<=j<=14 and levels==3:
            for course in range(3):
                lo=za+course*.221; hi=lo+.221
                bounds=((-0.499,-.073),(.073,.499)) if course==1 and j%2==0 else ((-.499,.499),)
                for i,(p,q) in enumerate(bounds):
                    d.add(attic,f'wall_{j:02}_{course}_{i}',rim(th+p*arc,th+q*arc,4.086,4.757,lo,hi),
                          'stone','attic',.008)
            d.add(attic,f'crowning_{j:02}',rim(a+.001,b-.001,4.045,4.82,za+.663,za+.77),
                  'edge','attic',.013)
        # A broad single section of seating reads from the breach; interrupted by radial stairs.
        if j in (28,29,30,31,0,1,2,3,4,5,6,7):
            for seat in range(5):
                r=2.88+seat*.222; h=.435+seat*.211
                ranges=[(a+.001,b-.001)] if j not in (31,3,7) else [(a+.001,th-arc*.20),(th+arc*.20,b-.001)]
                for k,(p,q) in enumerate(ranges):
                    d.add(seats,f'seat_{j:02}_{seat}_{k}',rim(p,q,r,r+.222,.418,h+.211),
                          'seat','seat',.010)
                if len(ranges)>1:
                    for step in range(2):
                        d.add(aisles,f'aisle_{j:02}_{seat}_{step}',rim(th-arc*.196,th+arc*.196,
                              r+.111*step,r+.111*(step+1),.418,h+.104*(step+1)),
                              'paving','stairs',.006)
    return d


def rotate(mesh,s):
    v,f=mesh
    x,y=v[:,0].copy(),v[:,1].copy()
    M=((1,0),(0,1),(-1,0),(0,-1))[s]
    v=v.copy(); v[:,0]=M[0]*x-M[1]*y; v[:,1]=M[1]*x+M[0]*y
    return v,f


KUKULCAN_SURVEY_PROFILE = Path(__file__).resolve().parents[1] / (
    'docs/design/world-wonders/production/W02-A02/survey-profile.json'
)


def kukulcan():
    """W02-A02 uses the adopted measured sections and unchanged base/part numbering."""
    profile = json.loads(KUKULCAN_SURVEY_PROFILE.read_text())
    d=Design(profile['design'],'庫庫爾坎金字塔','02-kukulcan.png',[12,12],
             {'yaw_deg':32,'pitch_deg':23,'size':12.23,'target_y':2.24,'distance':26})
    base=d.object('square_foundation','方形石基與土面')
    stacks=[d.object(f'terrace_{j+1}',f'第 {j+1} 層階台') for j in range(9)]
    stairs=[d.object(f'stair_{a}',b) for a,b in zip(('north','west','south','east'),
             ('北梯踏步','西梯踏步','南梯踏步','東梯踏步'))]
    rails=[d.object(f'balustrades_{a}',b) for a,b in zip(('north','west','south','east'),
             ('北梯連續側壁','西梯側壁','南梯側壁','東梯側壁'))]
    heads=d.object('carved_head','北梯石蛇首')
    temple=d.object('summit_temple','頂殿門壁與屋頂')
    g0 = .366  # Retained turf datum on the unchanged P01.
    d.add(base,'cut_stone_box',loft([rect(-5.97,5.97,-5.97,5.97,0,.08),
                                   rect(-6,6,-6,6,.066,.08),rect(-6,6,-6,6,.31,.08)]),
          'stone_base',bevel=.012)
    d.add(base,'dry_grass_cap',box(-6,6,-6,6,.31,g0,.088),'turf',bevel=.013)
    limits = profile['plan_axis_trim_px']
    center = sum(limits) * .5
    model_span = profile['base_reference_model_m']
    plan = model_span / (limits[1] - limits[0])
    site = model_span / profile['base_reference_site_m']
    landings = profile['section_landings_px']
    height = profile['roof_platform_site_m'] * site
    z = g0 + np.array([(landings[0]-p)/(landings[0]-landings[-1])*height for p in landings])
    half_extents = (center-np.asarray(profile['riser_toes_and_crests_px']))*plan
    rail = profile['cheek_edges_px']
    outer = .5*(rail[-1]-rail[0])*plan
    inner = .5*(rail[-2]-rail[1])*plan


    for j, (foot, crest) in enumerate(half_extents):
        inset = min(outer-.010, crest-.19)
        mass = loft([rect(inset, foot, inset, foot, z[j]),
                     rect(inset, crest, inset, crest, z[j+1])])
        for direction in range(4):
            d.add(stacks[j],f'platform_mass_{direction}',rotate(mass,direction),'stone','terrace',.012)

    y0, y1 = [(p-center)*plan for p in profile['stair_ends_px']]
    depth = profile['vertical_cheek_depth_model_m']
    lift = profile['cheek_lip_lift_model_m']
    toe = y0-profile['cheek_toe_extension_model_m']

    def grade(y):
        return g0+height*(y-y0)/(y1-y0)

    cross = y0+(depth-lift)/(height/(y1-y0))
    cheek_profile = [(toe,g0), (cross,g0), (y1,grade(y1)+lift-depth),
                     (y1,grade(y1)+lift), (toe,grade(toe)+lift)]
    for direction in range(4):
        for j in range(45):
            ya, yb = (y0+(y1-y0)*i/45 for i in (j,j+1))
            d.add(stairs[direction],f'tread_{j+1:02}',
                  rotate(box(-inner,inner,ya,yb,g0,grade(yb)),direction),'stair','stairs',.0035)
        for side, (lo, hi) in ((-1,(-outer,-inner)), (1,(inner,outer))):
            cheek = extruded(cheek_profile, lambda y,z0,k:(lo+(hi-lo)*k,y,z0))
            role = 'serpent_receiver' if direction==0 and side==1 else 'balustrade'
            d.add(rails[direction],f'continuous_cheek_{side:+}',rotate(cheek,direction),'rail',role,.011)

    # Temple and stone serpent profiles are retained shop dimensions, placed on the
    # survey's measurements. Quantize the local profiles before placement, as in B.
    top = g0+9*.467
    roof = z[-1]
    scale = half_extents[-1,-1]/1.89

    def add_temple(group, name, shape, *args, **kwargs):
        v, f = shape
        v = v.round(7)
        if name == 'central_core':
            v[:,2] = g0+(v[:,2]-g0)*height/(9*.467)
            v[:,:2] *= -y1/1.65
        elif name == 'summit_plaza':
            v[:,2] += roof-top
            v[:,:2] *= scale
        else:
            v[:,2] = roof+.082+(v[:,2]-(top+.082))*(profile['sanctuary_height_site_m']*site)/1.310
            v[:,:2] *= scale
        d.add(group,name,(v,f),*args,**kwargs)

    def add_head(group, name, shape, *args):
        v, f = shape
        v = v.round(7)
        side = np.sign(v[:,0].mean())
        v += [side*((inner+outer)*.5-1.120), toe+5.516, 0.]
        d.add(group,name,(v,f),*args)

    # Central solid spans the four stair ends; the top shrine is an actual hollow chamber.
    add_temple(temple,'central_core',box(-1.65,1.65,-1.65,1.65,g0,top),'stone_base',bevel=.006)
    add_temple(temple,'summit_plaza',box(-1.89,1.89,-1.89,1.89,top-.060,top+.082,.021),'edge')
    z=top+.082
    for a in range(4):
        spans=[(-1.50,1.50)] if a==2 else [(-1.50,-1.05),(-.185,.185),(1.05,1.50)]
        for k,(x0,x1) in enumerate(spans):
            add_temple(temple,f'shrine_wall_{a}_{k}',rotate(box(x0,x1,-1.54,-1.19,z,z+.855),a),
                  'stone','temple',.012)
        add_temple(temple,f'lintel_{a}',rotate(box(-1.55,1.55,-1.57,-1.18,z+.855,z+.995),a),
              'edge','temple',.010)
    add_temple(temple,'roof_lower',box(-1.64,1.64,-1.64,1.64,z+.995,z+1.099,.026),'edge',bevel=.013)
    add_temple(temple,'roof_wall',box(-1.56,1.56,-1.56,1.56,z+1.099,z+1.218,.018),'stone',bevel=.010)
    add_temple(temple,'roof_coping',box(-1.69,1.69,-1.69,1.69,z+1.218,z+1.310,.029),'edge',bevel=.013)
    for side in (-1,1):
        center=side*1.120
        def carve(prof,width):
            return extruded(prof,lambda y,z,w:(center+width*(w-.5),y,z))
        add_head(heads,f'lower_jaw_{side:+}',carve([(-5.916,g0+.020),(-5.93,g0+.13),
              (-5.45,g0+.185),(-5.20,g0+.176),(-5.24,g0+.013)],.525),'carve','serpent',.031)
        add_head(heads,f'eye_and_snout_{side:+}',carve([(-5.25,g0+.166),(-5.53,g0+.165),
              (-5.56,g0+.315),(-5.91,g0+.29),(-5.95,g0+.384),(-5.81,g0+.55),
              (-5.52,g0+.619),(-5.28,g0+.537),(-5.13,g0+.377)],.587),'carve','serpent',.028)
        for cheek in (-1,1):
            # Angular stone pupils and brow stand proud enough to still read after pixel quantization.
            def eye(u):
                x=center+cheek*(.288+u*.028)
                return [(x,-5.61+.065*cos(t*pi/4),g0+.458+.049*sin(t*pi/4)) for t in range(8)]
            add_head(heads,f'eye_relief_{side:+}_{cheek:+}',loft([eye(0),eye(1)]),'carve_edge','serpent',.004)
    return d


BUILDERS={'s16':colosseum,'s17':kukulcan}
