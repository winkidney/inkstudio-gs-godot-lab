"""Exact triangle tests used to prepare the kiln director's world-space effects."""
from __future__ import annotations

import numpy as np
from numba import njit


def ink(*a):
    p = np.asarray(a[0] if len(a) == 1 else a)
    return p[..., (0, 2, 1)] * [1, 1, -1]


def unit(v):
    return v / np.maximum(1.e-15, np.linalg.norm(v, axis=-1, keepdims=True))


def tree(triangles):
    lo, hi = triangles.min(1), triangles.max(1)
    bounds, links, order = [], [], []

    def add(ids):
        i = len(links)
        low, high = lo[ids].min(0), hi[ids].max(0)
        bounds.append([low, high])
        links.append(None)
        if len(ids) <= 8:
            start = len(order)
            order.extend(ids)
            links[i] = (-1, start, len(order))
        else:
            axis = int(np.argmax(high - low))
            pq = ids[np.argsort(lo[ids, axis] + hi[ids, axis], kind='stable')]
            k = len(pq) // 2
            links[i] = (add(pq[:k]), add(pq[k:]), -1)
        return i

    add(np.arange(len(triangles)))
    return np.asarray(bounds), np.asarray(links), np.asarray(order, dtype=np.int32)


@njit
def _box(origin, ray, limit, box):
    a, b = 0., limit
    for j in range(3):
        if abs(ray[j]) < 1.e-12:
            if origin[j] < box[0, j] - 1.e-8 or origin[j] > box[1, j] + 1.e-8:
                return False
        else:
            lo = (box[0, j] - origin[j] - 1.e-8) / ray[j]
            hi = (box[1, j] - origin[j] + 1.e-8) / ray[j]
            a, b = max(a, min(lo, hi)), min(b, max(lo, hi))
            if a > b:
                return False
    return True


@njit
def _dot(u, v):
    return u[0]*v[0] + u[1]*v[1] + u[2]*v[2]


@njit
def _cross(u, v):
    return np.array((u[1]*v[2]-u[2]*v[1], u[2]*v[0]-u[0]*v[2], u[0]*v[1]-u[1]*v[0]))


@njit
def ray_hit(origin, ray, limit, faces, bounds, links, leaves):
    stack = np.empty(48, dtype=np.int32)
    stack[0] = 0
    size, best = 1, -1
    while size:
        size -= 1
        i = stack[size]
        if not _box(origin, ray, limit, bounds[i]):
            continue
        a, b, end = links[i]
        if a >= 0:
            stack[size], stack[size+1] = a, b
            size += 2
            continue
        for j in range(b, end):
            index = leaves[j]
            p, q, r = faces[index]
            e1, e2 = q-p, r-p
            h = _cross(ray, e2)
            d = _dot(e1, h)
            if abs(d) < 1.e-10:
                continue
            s = origin-p
            u = _dot(s, h)/d
            if u < 0. or u > 1.:
                continue
            k = _cross(s, e1)
            v, t = _dot(ray, k)/d, _dot(e2, k)/d
            if v >= 0. and u+v <= 1. and 1.e-6 < t < limit:
                limit, best = t, index
    return limit, best


@njit
def illuminate(points, normals, lamp, radius, faces, bounds, links, leaves):
    out = np.zeros(len(points), dtype=np.float64)
    for i in range(len(points)):
        q = lamp - points[i]
        dist = np.sqrt(_dot(q, q))
        if dist < 1.e-5 or dist >= radius:
            continue
        d = q / dist
        cos = _dot(d, normals[i])
        if cos < .025:
            continue
        _, hit = ray_hit(points[i]+normals[i]*.007, d, dist-.01, faces, bounds, links, leaves)
        if hit < 0:
            out[i] = (1.-dist/radius)**1.28 * (.22+.78*np.sqrt(cos))
    return out


def bind_rows(points, normals, tris):
    """Nearest part-local face, retaining the true (unsnapped) tangent coordinates."""
    a, b, c = tris.transpose(1, 0, 2)
    u, v = b-a, c-a
    n = unit(np.cross(u, v))
    bases = np.array([u, v, n]).transpose(1, 2, 0)
    inverse = np.linalg.inv(bases)
    chosen, coord = [], []
    for i in range(0, len(points), 128):
        p = points[i:i+128]
        d = p[:, None] - a
        xyz = np.einsum('nkj,mnj->mnk', inverse, d)
        inside = (xyz[..., 0] >= 0.) & (xyz[..., 1] >= 0.) & ((xyz[..., 0]+xyz[..., 1]) <= 1.)
        closest = np.where(inside, xyz[..., 2]**2, np.inf)
        for start, end in ((a,b), (b,c), (c,a)):
            edge = end-start
            offset = p[:, None]-start
            t = np.clip(np.einsum('mnj,nj->mn', offset, edge)/np.sum(edge*edge, axis=1), 0., 1.)
            gap = offset-edge[None]*t[..., None]
            closest = np.minimum(closest, (gap*gap).sum(axis=2))
        # CAD edges can be coplanar or touch a neighbouring patch. Prefer
        # the face actually carrying the source sample's evaluated normal.
        score = closest + .00018 * (1.-normals[i:i+128] @ n.T)
        face = np.argmin(score, axis=1)
        chosen.extend(face)
        coord.extend(xyz[np.arange(len(p)), face])
    chosen, coord = np.asarray(chosen), np.asarray(coord)
    rebuilt = a[chosen]+np.einsum('nij,nj->ni', bases[chosen], coord)
    error = float(np.max(np.linalg.norm(rebuilt-points, axis=1)))
    return chosen, coord, inverse, error
