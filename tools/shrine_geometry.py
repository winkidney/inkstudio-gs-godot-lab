"""R01-A01 solid assembly for the approved first Rock & Sakura concept (metres, Z up)."""
from __future__ import annotations

from math import cos, pi, sin

import numpy as np
from shapely import Polygon, constrained_delaunay_triangles, orient_polygons

from shrine_spec import CODE
from wonders_geometry import Design, box, loft, positive, rect

PALETTE = {
    'bedrock': '8d8c8b', 'granite': 'a5a4a5', 'slate': '777f89', 'cut': 'c0b8ad',
    'tread': 'b4a998', 'joint': '898784', 'moss': '808143', 'moss_light': 'a19e56',
    'red': 'cc401f', 'red_end': '9e3124', 'cedar': 'ad7350', 'cedar_light': 'c68d61',
    'cedar_dark': '784c36', 'roof': '4d4448', 'roof_edge': '665458',
    'rope': 'd6b582', 'paper': 'efe9d8', 'bark': '7f5e52',
    'petal': 'e4a5b8', 'petal_cream': 'ffc9c5', 'petal_shade': 'bf7d9c',
}


def prism(poly, z0, z1):
    return loft([[(x, y, z) for x, y in poly] for z in (z0, z1)])


def stone(levels, seed, count=9):
    """Irregular faulted rings, not scaled copies about one vertical axis."""
    rng = np.random.default_rng(seed)
    angle = np.arange(count) * (2 * pi / count) + rng.uniform(-.13, .13, count)
    radius = rng.uniform(.87, 1.10, count)
    slope = rng.uniform(-1., 1., count)
    rings = []
    for x, y, z, rx, ry, tilt, ragged in levels:
        ripple = rng.uniform(.94, 1.07, count)
        u = np.cos(angle) * rx * radius * ripple
        v = np.sin(angle) * ry * radius * ripple
        rings.append([(x+a, y+b, z + tilt*a + ragged*c) for a, b, c in zip(u, v, slope)])
    points = [p for r in rings for p in r]
    f = []
    # A radial cap avoids a long triangulation diagonal across a fractured crown.
    for i, ring in enumerate(rings):
        c = i*count
        for j in range(count):
            a,b = c+j,c+(j+1)%count
            if i<len(rings)-1:
                f.extend(((a,b,b+count),(a,b+count,a+count)))
            if i in (0,len(rings)-1):
                tip = len(rings)*count+int(i!=0)
                f.append((tip,b,a) if i==0 else (tip,a,b))
    return positive(points+[np.mean(rings[0],axis=0),np.mean(rings[-1],axis=0)],f)


def tube(nodes, n=10, phase=0.):
    xyz = np.asarray([p[:3] for p in nodes], dtype=float)
    overall = xyz[-1]-xyz[0]
    pole = np.eye(3)[np.argmin(abs(overall))]
    rings = []
    for i, (p, node) in enumerate(zip(xyz, nodes)):
        t = xyz[min(i+1,len(xyz)-1)]-xyz[max(0,i-1)]
        t /= np.linalg.norm(t)
        a = np.cross(pole,t); a /= np.linalg.norm(a)
        b = np.cross(t,a)
        rings.append([p+node[3]*(1+.075*cos(3*theta+phase))*(cos(theta)*a+sin(theta)*b)
                      for theta in (k*2*pi/n for k in range(n))])
    return loft(rings)


def moss_faces(d, group, source, size, prefix, mat):
    """Thin closed patches conform to the selected rock faces in every view."""
    v, f = source
    tri = v[f]
    n = np.cross(tri[:,1]-tri[:,0],tri[:,2]-tri[:,0])
    area = np.linalg.norm(n,axis=1)
    directions = n/area[:,None]
    scores = area*(.55+directions[:,2])**2*(1.1-.44*directions[:,1])
    valid = np.where((directions[:,2]>.44) & (tri[:,:,2].mean(axis=1)>.8))[0]
    for i, at in enumerate(valid[np.argsort(scores[valid])[-size:][::-1]]):
        t, normal = tri[at], directions[at]
        # Blunt irregular edge within the facet, only a few millimetres above
        # the rock so the moss reads as part of the fissure instead of a slab.
        if np.linalg.norm(t[2]-t[0]) > np.linalg.norm(t[1]-t[0]):
            t = t[[1,2,0]]
        poly = orient_polygons(Polygon([(.05,.11),(.13,.081),(.215,.055),(.43,.028),
            (.606,.054),(.69,.070),(.695,.164),(.56,.236),(.44,.274),(.315,.263),
            (.194,.193),(.115,.144)]))
        outline = list(poly.exterior.coords)[:-1]
        n = len(outline); idx = {p:k for k,p in enumerate(outline)}
        ring = np.array([t[0]*(1-u-v)+t[1]*u+t[2]*v for u,v in outline])
        faces = []
        for a in range(n):
            b = (a+1)%n
            faces.extend(((a,b,b+n),(a,b+n,a+n)))
        for piece in constrained_delaunay_triangles(poly).geoms:
            a,b,c = [idx[p] for p in list(piece.exterior.coords)[:-1]]
            if not piece.exterior.is_ccw:
                b,c = c,b
            faces.extend(((a,c,b),(a+n,b+n,c+n)))
        mesh = positive(np.concatenate((ring+.001*normal,ring+.007*normal)),faces)
        d.add(group, f'{prefix}_{i+1}', mesh, mat,'moss',0)


def stair(d, group, start, end, floor, top, count, width):
    """A rough stone tread and cheek stone over a supporting stepped core."""
    xs,ys = start; xe,ye = end
    for i in range(count):
        a,b = i/count,(i+1)/count
        y0,y1 = ys+(ye-ys)*a, ys+(ye-ys)*b
        x0,x1 = xs+(xe-xs)*a, xs+(xe-xs)*b
        z = floor+(top-floor)*b
        half = width/2
        block = [(x0-half,y0),(x0+half,y0),(x1+half,y1),(x1-half,y1)]
        p = np.asarray(block); mid = p.mean(0)
        d.add(group,f'{i+1:02}_bearing',prism(p,.50,z-.137),'joint','bearing',0)
        # Unequal joints keep the flight legible as broad horizontal bands rather than a grid.
        split = .51+.11*sin(i*2.3)
        def segment(u,v):
            a0,a1=(1-u)*p[0]+u*p[1],(1-v)*p[0]+v*p[1]
            b0,b1=(1-u)*p[3]+u*p[2],(1-v)*p[3]+v*p[2]
            return [mid+(r-mid)*.990 for r in (a0,a1,b1,b0)]
        for tag,u,v in (('left',0.,split-.006),('right',split+.006,1.)):
            d.add(group,f'{i+1:02}_{tag}_tread',prism(segment(u,v),z-.144,z),
                  'tread','tread',.021)


def cross_beam(x, half, ys, zs, depth, drop, lift):
    return loft([[(x+s*half, ys-depth/2, zs+lift*abs(s)**3),
                  (x+s*half, ys+depth/2, zs+lift*abs(s)**3),
                  (x+s*half, ys+depth/2, zs+lift*abs(s)**3+drop),
                  (x+s*half, ys-depth/2, zs+lift*abs(s)**3+drop)]
                 for s in np.linspace(-1.,1.,11)])


def roof_skin(xc,half,yz,depth,lift=.17):
    # X slices sweep a single gable profile. The curved long fascia isn't a pasted cutout.
    poly = orient_polygons(Polygon(list(yz)+[(y,z-depth) for y,z in reversed(yz)] if depth else yz))
    outline = list(poly.exterior.coords)[:-1]
    idx = {p:i for i,p in enumerate(outline)}
    n = len(outline)
    xsections = np.linspace(-1.,1.,13)
    vertices = [(xc+s*half,y,z+lift*abs(s)**4) for s in xsections for y,z in outline]
    last = (len(xsections)-1)*n
    faces = []
    for t in constrained_delaunay_triangles(poly).geoms:
        a,b,c = [idx[pt] for pt in list(t.exterior.coords)[:-1]]
        if not t.exterior.is_ccw:
            b,c = c,b
        faces.extend(((a,c,b),(a+last,b+last,c+last)))
    for k in range(len(xsections)-1):
        for i in range(n):
            a,b = k*n+i,k*n+(i+1)%n
            faces.extend(((a,b,b+n),(a,b+n,a+n)))
    return positive(vertices,faces)


def crown(center, size, seed):
    x,y,z = center; a,b,c = size
    return stone([(x-.10*a,y,z-.76*c,.26*a,.30*b,.045,.05*c),
                  (x-.06*a,y,z-.48*c,.68*a,.71*b,.033,.10*c),
                  (x,y,z-.09*c,.94*a,.89*b,.040,.125*c),
                  (x+.06*a,y,z+.26*c,a,b,.035,.14*c),
                  (x-.06*a,y-.03*b,z+.64*c,.72*a,.69*b,.040,.10*c),
                  (x-.16*a,y,z+.93*c,.36*a,.34*b,-.043,.08*c)],seed,11)


def shrine():
    d = Design(CODE, '岩樱参道', 'rock-sakura-shrine.png', [12.6,8.0],
               {'yaw_deg':14.,'pitch_deg':18.5,'size':10.96,'target_y':3.65,'distance':26.})
    deck = d.object('chamfered_bedrock_deck','切边岩座')
    cliff = d.object('granite_cleft','斜岩与背岩')
    shelf = d.object('root_shelf','根盘岩台与山脚')
    lower = d.object('lower_flight_and_landing','前段石阶与转折台')
    gate = d.object('myojin_torii','朱鸟居')
    upper = d.object('upper_flight','上段石阶')
    body = d.object('single_bay_honden','小木社与石基')
    roof = d.object('flowing_cedar_roof','流造屋面与檐木')
    shimenawa = d.object('rope_and_folded_shide','注连绳与纸垂')
    lantern = d.object('unlit_stone_lantern','未点亮石灯')
    tree = d.object('trunk_roots_and_forks','樱树根干与承重枝')
    flowers = d.object('six_sakura_canopy_masses','六组花冠')
    moss = d.object('moss_on_rock','坡面苔衣')
    add = d.add

    outline = [(-5.70,-3.64),(-4.86,-4.36),(-2.79,-4.55),(.82,-4.42),
               (3.96,-4.14),(5.46,-3.44),(5.86,-1.31),(5.77,2.16),
               (4.10,3.40),(-1.84,3.57),(-4.97,3.03),(-5.95,1.83)]
    add(deck,'main_cut_bedrock',loft([[(x*s,y*s,z) for x,y in outline]
        for s,z in ((.979,.035),(1.0,.12),(.993,.53),(.975,.62))]),'bedrock','deck',0)
    add(deck,'arrival_slab',box(-4.12,-.99,-4.18,-3.59,.59,.68,.12),'cut','tread',.026)

    # The long planes lean toward the upper courtyard. The companion slab remains behind
    # the path, so the deep dark seam is a real opening, not a painted decal.
    peak = stone([(-4.05, .25,.55,1.57,2.40,0.,.00),
                  (-4.32, .45,1.83,1.55,2.14,-.21,.20),
                  (-4.13, .72,3.78,1.49,1.92,-.03,.34),
                  (-3.73,1.24,5.63,1.50,1.64, .26,.35),
                  (-3.25,1.57,7.12,1.32,1.27, .45,.27),
                  (-3.11,1.65,7.69,.64,.83, .27,.19)],167)
    add(cliff,'leaning_granite_monolith',peak,'granite','rock',0)
    face = stone([(-5.06,-.87,.55,.80,1.11,0.,0.),(-5.05,-.89,1.88,.84,1.13,-.28,.15),
                  (-4.88,-.68,3.25,.83,.80,.21,.22),(-4.58,-.24,4.52,.64,.58,.32,.30),
                  (-4.28,.10,5.19,.38,.34,.38,.14)],80,7)
    add(cliff,'lower_fault_wedge',face,'cut','rock',0)
    back = stone([(-1.31,2.62,.55,1.51,.92,0.,0.),(-1.38,2.62,2.62,1.50,1.01,-.24,.18),
                  (-1.45,2.62,4.65,1.33,.92,.23,.29),(-1.52,2.64,5.91,.87,.68,.31,.23),
                  (-1.64,2.68,6.26,.46,.40,.07,.17)],62,8)
    add(cliff,'rear_cleft_wall',back,'slate','rock',0)
    buttress = stone([(-2.84,2.41,.57,1.44,1.08,0.,0.),(-2.45,2.34,2.37,1.40,1.03,.13,.19),
                  (-2.18,2.64,3.79,1.30,.90,.14,.22),(-2.24,2.80,5.16,1.13,.72,.27,.17),
                  (-2.31,2.91,5.87,.89,.51,.20,.12)],63,8)
    add(cliff,'shadowed_cleft_backing',buttress,'slate','rock',0)
    fracture = stone([(-4.61,-1.78,.58,.83,.66,0.,0.),(-4.53,-1.65,2.35,.84,.71,-.18,.15),
                  (-4.27,-1.34,3.76,.75,.65,.15,.20),(-3.73,-.81,5.17,.57,.45,.22,.12),
                  (-3.36,-.36,5.95,.31,.27,.25,.08)],571,7)
    add(cliff,'diagonal_seam_plate',fracture,'granite','rock',0)
    toe = stone([(-4.65,-2.45,.56,.83,.94,0.,0.),(-4.63,-2.28,1.10,.84,.83,.10,.10),
                 (-4.44,-2.03,2.03,.37,.51,.45,.10)],53,7)
    add(cliff,'monolith_toe',toe,'slate','rock',0)

    tree_rock = stone([(3.86,.35,.55,1.91,1.77,0.,0.),(4.14,.29,1.15,1.53,1.82,-.22,.10),
                       (4.07,.40,2.03,1.61,1.71,-.20,.21),(3.82,.50,2.59,1.11,1.16,-.28,.17),
                       (3.77,.54,2.65,.71,.78,-.13,.07)],47,9)
    add(shelf,'sloping_root_shelf',tree_rock,'granite','rock',0)
    prow = stone([(2.22,-1.25,.53,1.15,1.54,0.,0.),(2.35,-1.16,.97,1.26,1.58,.14,.14),
                  (2.86,-.67,1.81,1.28,.99,.30,.24),(3.20,-.32,2.20,.65,.49,.23,.10)],81,8)
    add(shelf,'sunlit_broken_prow',prow,'cut','rock',0)
    foot = stone([(1.79,-2.72,.54,2.20,.90,0.,0.),(1.92,-2.75,.89,2.10,.88,.13,.09),
                  (1.99,-2.59,1.18,1.48,.54,.16,.09)],25,9)
    add(shelf,'low_granite_apron',foot,'granite','rock',0)
    heel = stone([(4.89,1.71,.56,.83,1.22,0.,0.),(5.01,1.64,1.14,.72,1.03,-.26,.16),
                  (4.72,1.57,1.85,.59,.67,-.20,.14)],94,7)
    add(shelf,'rear_heel_of_shelf',heel,'slate','rock',0)
    # Natural shoulders meet the stair-bearing stone, rather than exposing
    # the wall under the upper flight as a large rectangular pedestal.
    ribs = []
    for i,(cx,cy,w,h,z) in enumerate(((.23,-1.54,.97,.70,1.32),
                                     (1.22,-.57,1.06,.89,1.92),
                                     (2.40,.30,1.21,.93,2.83),
                                     (2.60,1.26,1.09,.73,3.37))):
        rib = stone([(cx,cy,.56,w,h,0.,0.),(cx+.12,cy,z*.77+.15,w*1.06,h*1.02,-.22,.12),
                     (cx+.23,cy+.21,z-.07,w*.71,h*.68,-.20,.15),
                     (cx+.27,cy+.26,z,w*.46,h*.51,-.12,.08)],344+i*7,8)
        add(shelf,f'stairside_fault_{i+1}',rib,'granite' if i%2 else 'cut','rock',0)
        ribs.append(rib)
    for source,num,prefix,m in ((peak,4,'cliff','moss'),(face,2,'wedge','moss_light'),
         (toe,2,'toe','moss'),(back,2,'rear','moss'),(tree_rock,3,'root','moss_light'),
         (prow,2,'prow','moss_light'),(foot,2,'apron','moss'),(heel,2,'heel','moss'),
         (ribs[1],1,'stairs_lower','moss'),(ribs[2],1,'stairs_upper','moss')):
        moss_faces(d,moss,source,num,prefix,m)

    stair(d,lower,(-2.59,-3.75),(-2.30,-2.03),.66,1.49,5,2.42)
    landing = [(-3.66,-2.06),(-1.12,-2.06),(-.56,-1.53),(-.78,-1.01),
               (-2.98,-.99),(-3.63,-1.27)]
    add(lower,'gate_terrace_bearing',prism(landing,.56,1.355),'joint','bearing',0)
    for i,p in enumerate([[landing[0],(-2.51,-2.06),(-2.32,-1.00),landing[4],landing[5]],
                          [(-2.49,-2.06),landing[1],landing[2],landing[3],(-2.30,-1.00)]]):
        add(lower,f'terrace_paving_{i+1}',prism(p,1.34,1.49),'cut','tread',.024)
    stair(d,upper,(-1.95,-1.08),(.72,1.01),1.49,3.46,9,2.06)

    gx, gy = -2.26,-1.68
    for side,key in ((-1,'left'),(1,'right')):
        x = gx+side*.89
        add(gate,key+'_plinth',box(x-.27,x+.27,gy-.25,gy+.25,1.48,1.58,.045),'cut','stonework',.012)
        add(gate,key+'_shoe',box(x-.207,x+.207,gy-.200,gy+.200,1.58,1.73,.025),'tread','stonework',.012)
        tx = gx+side*.80
        add(gate,key+'_tapered_post',tube([(x,gy,1.72,.168),(x,gy,1.91,.169),
            (tx+side*.024,gy,3.36,.131),(tx,gy,3.71,.144)],12,.2),'red','post',0)
        add(gate,key+'_upper_collar',tube([(tx,gy,3.525,.157),(tx,gy,3.62,.159)],12),
            'red_end','detail',0)
    add(gate,'nuki_straight_tie',box(gx-1.30,gx+1.30,gy-.11,gy+.11,3.057,3.235,.021),'red','wood',.012)
    add(gate,'gakuzuka_center_block',box(gx-.115,gx+.115,gy-.128,gy+.128,3.221,3.60,.01),
        'red_end','wood',.012)
    add(gate,'shimaki_swept_red_beam',cross_beam(gx,1.48,gy,3.50,.398,.174,.157),'red','wood',.008)
    add(gate,'kasagi_dark_crown',cross_beam(gx,1.63,gy,3.668,.480,.110,.195),'roof','roof',.006)

    x0,x1,y0,y1 = -.83,2.46,.93,3.13
    xc = (x0+x1)/2
    add(body,'continuous_substructure',box(x0,x1,y0,y1,2.25,3.28,.15),'slate','bearing',.038)
    add(body,'lithic_podium',box(x0-.07,x1+.04,y0-.03,y1+.07,3.25,3.57,.095),'tread','stonework',.024)
    add(body,'stone_porch_cap',box(x0-.07,x1+.04,y0-.03,y1+.07,3.56,3.67,.094),'cut','tread',.026)
    for i in range(3):
        ys = .99+i*.23
        add(body,f'porch_step_{i+1}',box(xc-.75,xc+.75,ys,ys+.235,3.43,3.53+i*.102,.038),
            'cut','tread',.018)
    add(body,'floor_and_veranda',box(x0+.08,x1-.07,1.48,3.13,3.65,3.80,.035),'cedar_dark','wood',.018)
    for tag,x in (('left',x0+.44),('right',x1-.43)):
        for end,y in (('front',1.54),('rear',2.98)):
            add(body,f'{end}_{tag}_column',box(x-.12,x+.12,y-.12,y+.12,3.68,5.23,.025),
                'cedar_light','post',.012)
    for tag,y in (('front',1.55),('rear',2.96)):
        add(body,tag+'_entablature',box(x0+.08,x1-.08,y-.148,y+.148,5.07,5.30,.025),
            'cedar_dark','wood',.015)
    for tag,x in (('west',x0+.35),('east',x1-.36)):
        add(body,tag+'_wall_plate',box(x-.11,x+.11,1.55,3.08,5.14,5.33,.018),'cedar_dark','wood',.012)
        add(body,tag+'_closed_wall',box(x-.072,x+.072,2.02,3.02,3.796,5.25,.019),'cedar','wood',.014)
        for i,y in enumerate((2.04,2.52,2.96)):
            add(body,f'{tag}_stile_{i+1}',box(x-.103,x+.103,y-.044,y+.044,3.82,5.18,.01),
                'cedar_dark','detail',.008)
    add(body,'back_panel', box(x0+.36,x1-.38,2.92,3.05,3.79,5.15,.026),'cedar','wood',.018)
    for tag,l,r in (('left',x0+.42,xc-.61),('right',xc+.61,x1-.40)):
        add(body,tag+'_front_panel',box(l,r,1.97,2.11,3.79,5.15,.015),'cedar','wood',.014)
    for i in (-1,1):
        cx = xc+i*.305
        add(body,('left' if i<0 else 'right')+'_door',box(cx-.296,cx+.296,1.90,2.039,3.79,5.14,.020),
            'cedar_light','wood',.013)
        for j,z in enumerate((3.91,4.42,4.96)):
            add(body,f'door_{i:+}_rail_{j+1}',box(cx-.283,cx+.283,1.865,1.916,z,z+.061,.010),
                'cedar_dark','detail',.009)
    profile = [(1.08,5.28),(1.31,5.29),(1.66,5.38),(1.98,5.56),(2.26,5.84),
               (2.45,6.15),(2.66,5.88),(2.86,5.66),(3.11,5.48),(3.38,5.39)]
    for tag,xx in (('west',x0+.35),('east',x1-.35)):
        gable = [(1.59,5.14)]+[(y,z-.177) for y,z in profile if 1.59<y<3.12]+[(3.11,5.14)]
        add(roof,tag+'_gable_infill',roof_skin(xx,.074,gable,0.,.011),'cedar_dark','roof',0)
    add(roof,'bark_roof_shell',roof_skin(xc,1.92,profile,.152),'roof','roof',0)
    add(roof,'curved_front_fascia',roof_skin(xc,1.95,[(1.032,5.288),(1.232,5.293)],.150),
        'roof_edge','roof',0)
    add(roof,'curved_rear_fascia',roof_skin(xc,1.91,[(3.21,5.42),(3.42,5.399)],.122),
        'roof_edge','roof',0)
    add(roof,'ridge_capping',roof_skin(xc,1.98,[(2.275,5.994),(2.373,6.183),(2.48,6.226),
        (2.60,6.004)],.110,.204),'roof_edge','roof',0)
    for i in range(11):
        x = xc+(i-5)*.305
        add(roof,f'front_rafter_{i+1:02}',box(x-.051,x+.051,1.18,1.62,5.075,5.20,.012),
            'cedar','detail',.008)
    a,b = x0+.43,x1-.43
    add(shimenawa,'sagging_straw_rope',tube([(a+(b-a)*i/8,1.396,4.93+.284*((i-4)/4)**2,
        .052+.006*cos(i*pi/4)) for i in range(9)],8,.65),'rope','detail',0)
    for i,x in enumerate((xc-.47,xc,xc+.47)):
        add(shimenawa,f'folded_shide_{i+1}',loft([rect(x+s-.040,x+s+.040,1.369,1.421,z)
            for s,z in ((-.039,4.625),(.036,4.71),(-.032,4.82),(.017,4.963))]),'paper','detail',0)

    lx,ly = -4.08,-2.88
    def lantern_square(name, r, z, rr, zz, mat):
        add(lantern,name,loft([rect(lx-a,lx+a,ly-a,ly+a,b,.20*a) for a,b in ((r,z),(rr,zz))]),
            mat,'stonework',.009)
    lantern_square('foot',.33,.66,.28,.84,'cut')
    lantern_square('shaft',.195,.835,.135,1.367,'tread')
    lantern_square('lamp_lower_table',.278,1.355,.268,1.463,'cut')
    for i,(u,v) in enumerate(((-1,-1),(1,-1),(1,1),(-1,1))):
        x,y = lx+.163*u,ly+.163*v
        add(lantern,f'window_post_{i+1}',box(x-.049,x+.049,y-.05,y+.05,1.457,1.765,.008),
            'tread','stonework',.006)
    lantern_square('unlit_inner_basin',.095,1.451,.105,1.502,'slate')
    lantern_square('roof_eave',.342,1.742,.334,1.839,'cut')
    lantern_square('pitched_hood',.321,1.836,.15,1.978,'tread')
    lantern_square('finial',.099,1.974,.031,2.104,'cut')

    main = [(3.76,.53,2.57,.47),(3.75,.52,2.92,.40),(3.57,.50,3.36,.343),
            (3.62,.62,3.80,.30),(3.85,.76,4.19,.259),(3.97,.89,4.68,.198),
            (3.92,1.01,5.14,.150),(4.23,1.19,5.53,.107),(4.40,1.28,6.08,.058),
            (4.71,1.44,6.45,.036)]
    add(tree,'living_trunk',tube(main,13,.2),'bark','trunk',0)
    forks = [
        [(3.63,.61,3.80,.233),(4.10,.35,4.12,.207),(4.59,.26,4.51,.159),
         (5.05,.33,4.86,.121),(5.58,.32,4.97,.085),(6.21,.39,5.16,.047)],
        [(4.64,.26,4.56,.130),(5.00,.05,4.61,.117),(5.42,-.34,4.53,.089),
         (5.89,-.59,4.72,.060),(6.36,-.53,4.80,.030)],
        [(3.92,.88,4.66,.155),(4.47,1.05,4.87,.123),(4.93,1.28,5.31,.096),
         (5.25,1.44,5.65,.063),(5.79,1.35,5.87,.031)],
        [(3.93,1.01,5.12,.112),(3.63,.81,5.42,.100),(3.37,.57,5.62,.074),
         (3.06,.25,5.78,.044),(2.78,.22,5.93,.027)],
        [(4.25,1.21,5.56,.08),(4.30,1.64,5.94,.068),(4.27,1.86,6.24,.042),(4.00,2.06,6.51,.023)],
        [(4.39,1.25,5.99,.062),(4.56,.93,6.28,.058),(4.89,.72,6.53,.036),(5.19,.70,6.70,.022)],
        [(4.50,.30,4.46,.094),(4.52,-.09,4.82,.082),(4.35,-.46,5.04,.052),(4.21,-.74,5.17,.026)],
    ]
    for i,fork in enumerate(forks):
        add(tree,f'primary_fork_{i+1}',tube(fork,9,i*.43),'bark','branch',0)
    roots = [(2.73,.37,2.28),(3.23,-.53,2.00),(3.83,-.73,1.96),
             (4.78,.03,1.79),(4.53,1.17,2.30),(3.21,1.35,2.36)]
    for i,(x,y,z) in enumerate(roots):
        a = np.array((3.76,.53,2.81)); b = np.array((x,y,z))
        vals = [(a+(b-a)*t+[0,0,.13*sin(pi*t)]).tolist()+[r] for t,r in
                ((0.,.19),(.31,.155),(.64,.095),(.86,.054),(1.,.027))]
        add(tree,f'exposed_root_{i+1}',tube(vals,8,i),'bark','branch',0)

    clusters = [
        # Layered fans, with open windows around the forks and above the roof.
        ((4.65,1.40,6.80),(1.18,.83,.50),15,'apex'),
        ((4.02,2.03,6.54),(.74,.75,.49),31,'rear_apex'),
        ((3.43,.47,5.96),(.69,.62,.43),47,'left_spray'),
        ((5.51,1.27,6.02),(1.08,.85,.58),65,'upper_right'),
        ((4.30,-.49,5.28),(.83,.70,.47),18,'near_fork'),
        ((5.98,-.21,5.10),(1.08,.84,.54),51,'outer_fan'),
    ]
    for p,s,seed,tag in clusters:
        x,y,z = p; a,b,c = s
        add(flowers,tag+'_main',crown(p,(a*.83,b*.87,c),seed),'petal','flowers',0)
        lobes = ((-.61,.02,.31,.48),(-.33,-.48,.21,.57),(.23,-.42,.25,.50),
                 (.41,.28,.61,.51),(-.27,.20,.69,.48),(.64,-.04,.04,.46),(.13,.53,-.29,.51))
        for j,(u,v,w,r) in enumerate(lobes):
            add(flowers,f'{tag}_lobe_{j+1}',crown((x+u*a,y+v*b,z+w*c),(a*r,b*r,c*r*1.23),seed+100+j),
                'petal_cream' if j in (3,4) else 'petal','flowers',0)
    return d
