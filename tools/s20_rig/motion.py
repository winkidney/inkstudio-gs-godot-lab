"""Author-corrected s20 cage route. Solid clearance is audited after float32 packing."""
import json

import numpy as np
from scipy.interpolate import PchipInterpolator

import rig as g

NECK = g.SHOULDER_ID
NOSE = "P03-015"
ORIGIN_NOSE = g.VERTS[NOSE] - g.BASE_MOUTH
root = json.loads((g.HERE / "track-controls.json").read_text())
corrections = json.loads((g.HERE / "corrections.json").read_text())


nodes=sorted((float(t),np.array(v)) for t,v in root.items())
time=[x[0] for x in nodes]
interp=PchipInterpolator(time,np.array([v for _,v in nodes]),axis=0)
# Outlet pose stays for 1.33 seconds. Time-remap only the approach and release;
# the original ordered rig configurations are traversed in both directions.
warp=PchipInterpolator([0.,.62,1.36,1.61,1.92,3.25,3.51,3.68,4.63,6.35,8.],
                       [0.,.62,.91,1.052,1.92,1.92,1.052,.9,.63,0.,0.])

def unadjusted_pose(u):
    t=float(np.clip(u,0.,1.92))
    x=interp(np.clip(t,time[0],time[-1]))
    return g.pose_params(g.INTERP(t).copy(),vars=x)

def reroute_collar(t, v, rule):
    lo, hi = rule["window"]
    feather = rule["feather"]
    fade = np.clip(min(t - lo, hi - t) / feather, 0., 1.)
    fade = fade**2 * (3 - 2 * fade)
    if fade == 0.:
        return v
    Mx, My, Mz, yaw, pitch, _, _ = g.INTERP(t)
    M = np.array([Mx, My, Mz])
    R = g.rz(yaw) @ g.ry(-pitch)
    h = np.array(rule["normal"])
    n = R @ h
    cut = float((ORIGIN_NOSE @ h).min() - rule["margin"] + M @ n)
    V = v[NECK].reshape(-1, g.RING_SIZE, 3).copy()
    rings = np.array(rule["rings"])
    ringweight = np.array(rule["weights"])
    displacement = np.maximum(V[rings] @ n - cut, 0.) * fade * ringweight[:, None]
    V[rings] -= displacement[:, :, None] * n[None, None, :]
    return {**v, NECK: V.reshape(-1, 3)}



def plate_frame(v, centers, part):
    """Use the posed rib tangent, outward radial and cross direction."""
    station = g.ATTACHED[part]
    tangent = g.unit(centers[station+1] - centers[station-1])
    raw = v[part].mean(0) - centers[station]
    outward = g.unit(raw - (raw @ tangent) * tangent)
    return v[part].mean(0), np.array([tangent, outward, np.cross(tangent, outward)])


def move_plate(x, vertices, frame):
    pivot, q = frame
    shift = x[:3] @ q
    rotation = x[3:] @ q
    return pivot + (vertices-pivot) @ g.rodrigues(rotation, np.linalg.norm(rotation)).T + shift


def pose_at_authored(t):
    v, centers = unadjusted_pose(t)
    v = reroute_collar(t, v, corrections["collar"])
    lower = corrections["lower_armor"]
    # Keep the start and range exactly as evaluated by the clearance solver.
    f = np.clip((t-lower["start"])/lower["fade"], 0., 1.)
    f = f*f*(3-2*f)
    if f > 0:
        v = {**v, **{p:move_plate(f*np.array(x), v[p], plate_frame(v, centers, p))
                    for p,x in lower["parts"].items()}}
    side = corrections["side_armor"]
    a,b = side["window"]
    f = np.clip(min((t-a)/side["fade"], (b-t)/side["fade"]), 0., 1.)
    f = f*f*(3-2*f)
    if f > 0:
        p = side["part"]
        v = {**v, p:move_plate(f*np.array(side["offset"]), v[p], plate_frame(v, centers, p))}
    return v, centers
