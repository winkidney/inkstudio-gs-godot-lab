"""Detailed P10 osmanthus surfaces, rooted in the C01 millimetre CAD assembly."""
from math import cos, pi, sin

import numpy as np


UP = np.array((0., 0., 1.))


def unit(vec):
    return vec / np.linalg.norm(vec)


def combine(pieces):
    verts, faces = [], []
    offset = 0
    for v, f in pieces:
        verts.append(v)
        faces.append(np.asarray(f, dtype=int) + offset)
        offset += len(v)
    return np.concatenate(verts), np.concatenate(faces)


def bezier(a, b, c, d, t):
    u = 1 - t
    return u**3*a + 3*u*u*t*b + 3*u*t*t*c + t**3*d


def tube(path, radii, sides, grain=0., phase=0.):
    path = np.asarray(path)
    ref = np.eye(3)[int(np.argmin(np.abs(unit(path[-1] - path[0]))))]
    vertices, triangles = [], []
    for i, (p, r) in enumerate(zip(path, radii)):
        t = i / (len(path)-1)
        tangent = unit(path[min(i+1, len(path)-1)] - path[max(0, i-1)])
        left = unit(np.cross(tangent, ref))
        up = np.cross(tangent, left)
        for j in range(sides):
            a = 2*pi*j/sides
            twist = a + .30*t + phase
            rib = 1 + grain*(.61*cos(5*twist) + .32*cos(3*twist + .3) + .15*sin(2*a))
            vertices.append(p + r*rib*(cos(a)*left + sin(a)*up))
            if i:
                k = (j+1) % sides
                n = i*sides
                triangles.extend(((n-sides+j,n-sides+k,n+k), (n-sides+j,n+k,n+j)))
    for j in range(1, sides-1):
        last = len(vertices)-sides
        triangles.extend(((0,j+1,j), (last,last+j,last+j+1)))
    return np.asarray(vertices), np.asarray(triangles)


def rod(a, b, c, d, r0, r1, sides=7, count=7, grain=.09, phase=0.):
    ts = np.linspace(0, 1, count)
    path = [bezier(a,b,c,d,t) for t in ts]
    radii = [r1 + (r0-r1)*(1-t)**1.15 for t in ts]
    return tube(path, radii, sides, grain, phase)


def ring_ends(row):
    rings = np.asarray(row["v"], dtype=float).reshape(2, -1, 3) * .001
    centers = rings.mean(axis=1)
    radius = np.linalg.norm(rings-centers[:, None], axis=2).mean(axis=1)
    return centers, radius


def bark_ridges(points, base, tip, count, phase):
    ridges = []
    for j in range(count):
        span = np.arange(1, len(points)-1)
        profile, sizes = [], []
        for k, i in enumerate(span):
            t = i / (len(points)-1)
            tangent = unit(points[i+1] - points[i-1])
            side = unit(np.cross(tangent, (0,1,0)))
            front = np.cross(tangent, side)
            a = phase + 2*pi*j/count + .65*t + .14*sin(6*t+1.3*j)
            r = (1-t)*base + t*tip
            profile.append(points[i] + r*.95*(cos(a)*side + sin(a)*front))
            sizes.append(r*(.035+.113*sin(pi*(k+.12)/(len(span)-.75))**2))
        ridges.append(tube(profile, sizes, 5))
    return combine(ridges)


def trunk(rows):
    endpoints = [ring_ends(rows[f"trunk_{i}"]) for i in range(5)]
    anchors = np.array([p[0][0] for p in endpoints] + [endpoints[-1][0][1]])
    radii = [.275, .215, .177, .135, .094, .058]
    # The main leader recoils towards the left before the long rightward fork.
    # All segment endpoints coincide with the original root and fork locations.
    offsets = np.array([[-.135,-.038,.01], [.012,.07,.028], [-.12,-.075,.12],
                        [.055,-.08,-.155], [.045,.07,.085]])
    path, widths = [], []
    steps, sides = 20, 20
    axis = np.empty_like(anchors)
    axis[1:-1] = (anchors[2:]-anchors[:-2])/2
    axis[0] = np.array((-.02,-.014,.60))
    axis[-1] = anchors[-1]-anchors[-2]
    for i in range(5):
        start, end = anchors[i:i+2]
        for t in np.linspace(0,1,steps+1)[int(i>0):]:
            # A smooth displacement bends each cubic while preserving the shared
            # tangent at its fork. Every ring uses the same transported frame.
            bow = 16*t*t*(1-t)*(1-t)
            p = bezier(start,start+axis[i]/3,end-axis[i+1]/3,end,t)
            path.append(p + offsets[i]*bow)
            widths.append((1-t)*radii[i]+t*radii[i+1])
    path, widths = np.array(path), np.array(widths)
    rings = tube(path,widths,sides,.30)[0].reshape(-1,sides,3)
    for i in range(5):
        start = steps*i
        end = start+steps
        for name, first, last in ((f"trunk_{i}",start,end-3),
                                  (f"trunk_joint_{i}",end-3,end)):
            shell = list(rings[first:last+1])
            # The short recessed lips close each owned piece *inside* its
            # neighbour. Visible rows keep uninterrupted longitudinal normals.
            if first:
                delta = unit(path[first]-path[first-1])*.012
                shell.insert(0,path[first]+.98*(rings[first]-path[first])-delta)
            if last<len(path)-1:
                delta = unit(path[last+1]-path[last])*.012
                shell.append(path[last]+.98*(rings[last]-path[last])+delta)
            faces = []
            for k in range(len(shell)-1):
                for j in range(sides):
                    h = (j+1)%sides
                    n = k*sides
                    faces.extend(((n+j,n+h,n+sides+h),(n+j,n+sides+h,n+sides+j)))
            cap = np.array([(0,j,j+1) for j in range(1,sides-1)])
            faces = np.vstack((faces,cap[:,::-1],cap+(len(shell)-1)*sides))
            yield name,"bark",np.concatenate(shell),faces,None
        cuts = []
        for j in (1,5,9,13,17):
            idx = np.arange(start,end+1)
            radial = rings[idx,j]-path[idx]
            vein = path[idx] + radial*.965
            size = widths[idx]*(.096+.037*np.sin(idx*.071+j))
            cuts.append(tube(vein,size,6))
        yield f"trunk_{i}","bark_knot",*combine(cuts),"bark_furrows"

def branches(rows):
    curves = {}
    offsets = [[-.06,.06,-.08], [.1,.01,-.08], [.02,-.08,-.09],
               [.19,-.2,-.08], [-.28,-.08,-.045], [.14,.10,-.25],
               [.17,.10,.18], [-.12,-.03,.18], [.05,-.07,-.13]]
    for i, offset in enumerate(offsets):
        name = f"branch_{i}"
        (a,d), (r0,r1) = ring_ends(rows[name])
        dr = d-a
        o = np.array(offset)
        b, c = a+.27*dr+o, a+.69*dr+o*.45
        if i < 3:
            # Exposed roots rise out of the root collar in an arch, then flatten
            # where the surveyed CAD roots meet the ground.
            a = a + UP*(.43-.07*i)
            b = b + UP*(.16-.025*i)
        pts = np.array([bezier(a,b,c,d,t) for t in np.linspace(0,1,14)])
        curves[name] = pts
        rr = np.linspace(r0*1.08,r1*.77,len(pts))
        yield name, "bark", *tube(pts,rr,12 if i<3 else 9,.18,.31*i), None
        if i < 3:
            yield name, "bark_knot", *bark_ridges(pts,rr[0],rr[-1],3,i*.9), "buttress_ribs"
    return curves


# A folded, closed lanceolate leaf with a midrib and a pair of curved margins.
LEAF_FACES = ((0,1,3),(0,3,2),(1,4,3),(2,3,4),
              (0,5,1),(0,2,5),(1,5,4),(2,4,5))


def leaf(p, direction, side, length, width):
    mid = p + direction*length*.51
    return np.array((p,mid+side*width,mid-side*width,mid+UP*width*.43,
                     p+direction*length,mid-UP*width*.25)), np.array(LEAF_FACES)[:, ::-1]


# A four-lobed osmanthus corolla cut from one closed shallow cup. Paired outer
# corners round each lobe. The four deep valleys leave the cross-shaped outline.
def blossom(p, radius, tilt, phase):
    n = unit(np.array((tilt[0],tilt[1],1.)))
    ex = unit(np.cross((0.,1.,0.), n))
    ey = np.cross(n,ex)
    verts = [p+n*radius*.05,p-n*radius*.46]
    for j in range(4):
        for a, r, h in ((-.61,.28,.10),(-.31,1.,.23),(.33,.95,.20)):
            th = phase+j*pi/2+a
            verts.append(p+radius*(r*cos(th)*ex+r*sin(th)*ey+h*n))
    faces = []
    for i in range(12):
        j = (i+1)%12
        faces.extend(((0,2+i,2+j),(1,2+j,2+i)))
    return np.asarray(verts), np.asarray(faces)


def crowns(rows, curves):
    # Physical woody attachments for the twelve independently numbered crowns.
    mounts = [(3,10),(3,8),(4,9),(4,8),(5,11),(5,9),
              (7,9),(8,11),(7,8),(6,10),(5,5),(6,4)]
    bearings = [3.2,2.5,2.8,2.30,.9,.35,-.04,-.25,-.45,-.4,3.65,-.18]
    for i, (branch, knot) in enumerate(mounts):
        name = f"canopy_mass_{i:02}"
        rng = np.random.default_rng(43129+i)
        raw = np.asarray(rows[name]["v"])*.001
        lo, hi = raw.min(0), raw.max(0)
        c, ext = (lo+hi)/2, (hi-lo)/2
        c[2] -= (.02,.06,.025,-.045,-.055,.09,.065,.07,.055,.08,.045,.035)[i]
        if i == 7:
            c[0] -= .013
        # Grow sprays outwards in fans. Each interval retains open air between
        # adjacent shoots; there is no underlying solid crown envelope.
        angle = bearings[i]
        axis = np.array((cos(angle), sin(angle),0.))
        cross = np.cross(UP,axis)
        axis_length = np.linalg.norm(ext[:2]*axis[:2])
        across = np.linalg.norm(ext[:2]*cross[:2])
        hub = c - axis*axis_length*.56 - UP*ext[2]*.56
        mount = curves[f"branch_{branch}"][knot]
        limbs = [rod(mount, mount + (hub-mount)*.45 + UP*.11,
                     hub-(axis*.14+UP*.13), hub, .042,.021,6)]
        foliage, flowers, light, buds = [], [], [], []
        for j, s in enumerate(np.linspace(-.99,.99,6)):
            out = unit(axis + cross*(s*1.45+.09*rng.normal()))
            tip = c + axis*(axis_length*(.69-.63*abs(s)) + rng.uniform(-.09,.08))
            tip += cross*across*s*.80 + UP*ext[2]*(.30-.63*s*s+rng.uniform(-.25,.25))
            b = hub + (tip-hub)*.31 + UP*(.104 + .024*sin(i+j))
            d = tip - (tip-hub)*.30 + UP*(.06 + .035*cos(j*3))
            limbs.append(rod(hub,b,d,tip,.019,.005,5,6))
            for k, t in enumerate(np.linspace(.38,.99,5)):
                anchor = bezier(hub,b,d,tip,t)
                side = np.cross(UP, out)*(1 if (k+j)%2 else -1)
                direction = unit(out*.31 + side*.90 + UP*rng.uniform(-.55,.25))
                reach = rng.uniform(.085,.16)
                spur = anchor + direction*reach
                limbs.append(rod(anchor,anchor+direction*reach*.32+UP*.012,
                                 spur-direction*reach*.22,spur,.008,.003,4,3))
                for sign in (-1,1):
                    leaf_direction = unit(direction*.63 + out*sign*.81 - UP*rng.uniform(.08,.48))
                    foliage.append(leaf(spur+UP*.012, leaf_direction,
                                        unit(np.cross(UP,leaf_direction)),
                                        rng.uniform(.105,.17),rng.uniform(.033,.050)))
                if (k+2*j+i)%7 == 0:
                    continue
                # Umbels are offset from their axillary shoots, facing both the
                # hero camera and sky. Scatter in depth as well as height.
                for h in range(2 if (k+j+i)%4 else 1):
                    ph = rng.uniform(-pi,pi)
                    off = rng.uniform(.014,.059)
                    center = spur + np.array((cos(ph)*off,sin(ph)*off,.032 + .017*h))
                    radius = rng.uniform(.055,.09)*(1.07 if i in (2,3,4) else 1.)
                    tilt = (rng.uniform(-1.,1.), rng.uniform(-1.3,.40))
                    bank = light if rng.random()<(.68+.12*s) else flowers
                    bank.append(blossom(center,radius,tilt,ph))
                center = spur + UP*.052 + side*.037
                bud_dir = unit(side*.45+UP*.72)
                buds.append(leaf(center,bud_dir,unit(np.cross(UP,bud_dir)),.038,.018))
        base_mat = rows[name]["color"]
        for mat, bank, detail in (("bark",limbs,"flowering_shoots"),
                                  ("leaf",foliage,"foliage"),("flower",flowers,"ivory_corollas"),
                                  ("flower_lit",light,"pale_corollas"),("bud",buds,"buds")):
            v, f = combine(bank)
            # Only outer shoots near the CAD depth limits turn in. The limbs
            # attached to the surveyed branches all start inside these limits.
            for sign, threshold, margin in ((1,1.20,.184),(-1,.30,.156)):
                excess = np.maximum(0, sign*v[:,1]-threshold)
                v[:,1] += sign*(margin*np.tanh(excess/margin)-excess)
            yield name, mat, v, f, None if mat==base_mat else detail


def refine(rows):
    """Yield one mesh per CAD part plus deterministic, source-owned detail."""
    by_name = {row["name"]: row for row in rows}
    if len(by_name) != 31:
        raise ValueError("P10 expects 31 individually named C01 CAD components")
    yield from trunk(by_name)
    curves = yield from branches(by_name)
    yield from crowns(by_name,curves)
