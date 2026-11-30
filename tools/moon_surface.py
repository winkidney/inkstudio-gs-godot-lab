"""Edge-aware surface samples for the thin architectural parts of C01."""
from collections import defaultdict
import math

import numpy as np

# Art-grid scale of the C01 presentation. Thin-piece widths are authored in
# metres; leave one-third of an art pixel of margin for the EWA filter.
_METRES_PER_PIXEL = 16.65 / 450
_HALF_COVERAGE_RADIUS = math.sqrt(2 * math.log(2.83 / .23))


def _stripe(count, step):
    """Uniform centers and smaller lobes at the outside ends of a face."""
    val = np.full(count, .29 * step)
    margin = .012
    outer = (.5 * step + margin) / _HALF_COVERAGE_RADIUS
    val[[0, -1]] = min(val[0], math.sqrt(max(.004**2, outer**2 - (.5*_METRES_PER_PIXEL)**2)))
    return val


def rectangular_samples(v, f, spacing):
    """Pair genuine rectangular face halves; leave non-rectangles for sampling."""
    diagonal = defaultdict(list)
    for i, face in enumerate(f):
        edges = ((face[0], face[1]), (face[1], face[2]), (face[2], face[0]))
        key = tuple(sorted(max(edges, key=lambda a: np.dot(v[a[0]]-v[a[1]], v[a[0]]-v[a[1]]))))
        diagonal[key].append(i)

    taken = np.zeros(len(f), dtype=bool)
    positions, normals, axes, scales = [], [], [], []
    for (a, c), face_ids in diagonal.items():
        if len(face_ids) != 2:
            continue
        i, j = face_ids
        corners = (set(f[i]) | set(f[j])) - {a, c}
        if len(corners) != 2:
            continue
        b, d = sorted(corners)
        if np.linalg.norm(v[a]+v[c]-v[b]-v[d]) > .00015:
            continue
        u, w = v[b]-v[a], v[d]-v[a]
        lu, lw = np.linalg.norm(u), np.linalg.norm(w)
        if lu <= 1.e-5 or lw <= 1.e-5 or abs(np.dot(u,w)) > .002*lu*lw:
            continue
        u, w = u/lu, w/lw
        if lw > lu:
            u, w, lu, lw = w, u, lw, lu
        face = v[f[i]]
        n = np.cross(u,w)
        if np.dot(n,np.cross(face[1]-face[0], face[2]-face[0])) < 0:
            n = -n
        cols = max(1, math.ceil(lu/spacing-1e-9))
        rows = max(1, math.ceil(lw/spacing-1e-9))
        dx, dy = lu/cols, lw/rows
        x,y = np.meshgrid(np.arange(cols),np.arange(rows))
        x,y = x.ravel(),y.ravel()
        count = len(x)
        positions.append(v[a]+(x[:,None]+.5)*dx*u+(y[:,None]+.5)*dy*w)
        axes.append(np.broadcast_to(u,(count,3)))
        normals.append(np.broadcast_to(n,(count,3)))
        scales.append(np.column_stack([_stripe(cols,dx)[x],_stripe(rows,dy)[y],np.full(count,.0045)]))
        taken[[i, j]] = True
    result = tuple(np.concatenate(x) if x else np.empty((0,3)) for x in (positions,normals,axes,scales))
    return (*result,f[~taken])


def triangular_samples(v, f, spacing):
    """Lay a scan of fitted dabs inside each curved or non-rectangular facet."""
    faces = v[f]
    vec = np.roll(faces, -1, axis=1) - faces
    axis_id = np.argmax(np.sum(vec*vec, axis=2), axis=1)
    i = np.arange(len(faces))
    origin = faces[i, axis_id]
    vector = vec[i, axis_id]
    tip = faces[i, (axis_id+2)%3]-origin
    raw_n = np.cross(vector,tip)
    area2 = np.linalg.norm(raw_n,axis=1)
    keep = area2 > 1e-9
    origin, vector, tip, raw_n, area2 = (p[keep] for p in (origin,vector,tip,raw_n,area2))
    length = np.linalg.norm(vector,axis=1)
    axis = vector / length[:,None]
    normal = raw_n / area2[:,None]
    height = area2/length
    apex = np.sum(tip*axis,axis=1)

    bands = np.maximum(1,np.ceil(height/spacing-1e-9).astype(int))
    owner = np.repeat(np.arange(len(height)), bands)
    band = np.arange(len(owner)) - np.repeat(np.cumsum(bands)-bands,bands)
    fraction = (band+.5)/bands[owner]
    width = (1-fraction)*length[owner]
    xmin = fraction*apex[owner]
    dy = height[owner]/bands[owner]
    cols = np.maximum(1,np.ceil(width/spacing-1e-9).astype(int))
    scan = np.repeat(np.arange(len(owner)),cols)
    column = np.arange(len(scan)) - np.repeat(np.cumsum(cols)-cols,cols)
    face = owner[scan]
    dx = width[scan]/cols[scan]
    u = xmin[scan]+(column+.5)*dx
    h = fraction[scan]*height[face]
    side = np.cross(normal,axis)
    point = origin[face]+u[:,None]*axis[face]+h[:,None]*side[face]
    # Independent tangential radii avoid widening a thin face to fill a
    # long edge. The small overlap preserves the seams between real facets.
    radii = np.column_stack((np.maximum(.0041,.31*dx),
                            np.maximum(.0041,.32*dy[scan]),np.full(len(point),.0044)))
    return point, normal[face], axis[face], radii
