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

# Keep the root and the five collar rings at the approved contact positions.
# Solve one curvature regularizer across the intervening nine rings instead of
# distributing the turn according to a single shoulder or skull rotation.
FREE_RINGS = np.arange(g.ANCHOR+1,19+1)
BEND = np.diff(np.eye(len(g.RINGS)), n=2, axis=0)
BEND_FREE = BEND[:, FREE_RINGS]
BEND_STRENGTH = 1.60
BEND_GAIN = -BEND_STRENGTH * np.linalg.solve(
    np.eye(len(FREE_RINGS)) + BEND_STRENGTH * (BEND_FREE.T @ BEND_FREE),
    BEND_FREE.T @ BEND,
)
FOLLOW_SECONDS = 0.063
FOLLOW_TRAVEL = 0.026
FOLLOW_WEIGHT = np.sin(np.pi*np.arange(1,len(FREE_RINGS)+1)/(len(FREE_RINGS)+1))**2

# Pace by travel of the whole head (position, rotation, and jaw), not by
# the uneven parameter along the authored route. The two lip-of-tray
# crossings retain the existing roughly two-second horn excursion.
PARAMETERS = np.linspace(0., g.HOLD_START, 961)
TRACK = g.INTERP(PARAMETERS)[:, :6] * [1.,1.,1.,.016,.016,.006]
PATH_LENGTH = np.r_[0., np.cumsum(np.linalg.norm(np.diff(TRACK,axis=0),axis=1))]
PATH_PARAMETER = PchipInterpolator(PATH_LENGTH, PARAMETERS, extrapolate=False)
TRAY_SPLIT = float(np.interp(1.055, PARAMETERS, PATH_LENGTH))
TRAVEL = float(PATH_LENGTH[-1])
TUCK_AT, UNTUCK_AT, REST_AT = 1.58, 3.55, 6.35


def _travel_curve(times, shape, begin, end, distance):
    """Integrate positive velocity with matched slope and acceleration at joins."""
    times = np.asarray(times)
    dt = np.diff(times)

    def area(velocity):
        return np.r_[0., np.cumsum(dt*(velocity[1:]+velocity[:-1])*.5)]

    fixed = np.r_[begin,np.zeros(len(times)-2),end]
    weight = np.r_[0.,shape,0.]
    velocity = fixed + weight*((distance-area(fixed)[-1])/area(weight)[-1])
    cumulative = area(velocity)

    def sample(t):
        if t <= times[0]:
            return 0.
        if t >= times[-1]:
            return distance
        i = np.searchsorted(times,t,side="right")-1
        u = (t-times[i])/dt[i]
        return cumulative[i] + dt[i]*(velocity[i]*u+(velocity[i+1]-velocity[i])*u**3*(1.-.5*u))

    return sample


_LIFT = _travel_curve([0.,.30,.65,1.17,1.405,TUCK_AT],[.86,1.15,.80,1.00],0.,2.3,TRAY_SPLIT)
_DIP = _travel_curve([TUCK_AT,1.672,1.835,g.HOLD_START],[1.,1.],2.3,0.,TRAVEL-TRAY_SPLIT)
_RELEASE = _travel_curve([g.HOLD_END,3.34,3.468,UNTUCK_AT],[1.,1.],0.,3.0,TRAVEL-TRAY_SPLIT)
_SETTLE = _travel_curve([UNTUCK_AT,3.73,4.35,5.58,REST_AT],[1.50,.68,.48],3.0,0.,TRAY_SPLIT)


def warp(seconds):
    """Head-led route, with the existing mouth target and fire plateau."""
    if seconds <= 0. or seconds >= REST_AT:
        return 0.
    if seconds < TUCK_AT:
        return float(PATH_PARAMETER(_LIFT(seconds)))
    if seconds < g.HOLD_START:
        return float(PATH_PARAMETER(TRAY_SPLIT+_DIP(seconds)))
    if seconds <= g.HOLD_END:
        return g.HOLD_START
    if seconds < UNTUCK_AT:
        return float(PATH_PARAMETER(TRAVEL-_RELEASE(seconds)))
    return float(PATH_PARAMETER(max(0.,TRAY_SPLIT-_SETTLE(seconds))))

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


def _clearance_pose(t):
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


def pose_at_authored(t, follow=None):
    """Relax the bend, transport plates with their rings, retain exact contacts."""
    v, _ = _clearance_pose(t)
    rings = v[NECK].reshape(-1, g.RING_SIZE, 3)
    original = rings.mean(1)
    if t <= 0.:
        return v, original
    fade = float(np.clip(t/.62, 0., 1.))
    delta = fade**2 * (3.-2.*fade) * (BEND_GAIN @ original)
    if follow is not None and t != follow:
        # A small delayed response of the middle neck follows the head on
        # both descent and release. Fade it out at the shoulder and collar.
        previous, _ = _clearance_pose(follow)
        track = previous[NECK].reshape(-1, g.RING_SIZE, 3).mean(1)
        travel = (track-original)[FREE_RINGS]
        limit = FOLLOW_TRAVEL * np.tanh(np.linalg.norm(travel,axis=1)/FOLLOW_TRAVEL)
        side_seat = min((t-.52)/.10,(1.08-t)/.10)
        side_seat = float(np.clip(side_seat, 0., 1.))
        clear = 1.-side_seat**2*(3.-2.*side_seat)
        delta += fade * clear * (FOLLOW_WEIGHT*limit)[:,None] * g.unit(travel)
    centers = original.copy()
    centers[FREE_RINGS] += delta
    tangent_before = np.gradient(original, axis=0)
    tangent_after = np.gradient(centers, axis=0)
    skin = rings.copy()
    v = dict(v)
    turns = {}
    for i in FREE_RINGS:
        turns[i] = g.align(tangent_before[i], tangent_after[i])
        skin[i] = centers[i] + (rings[i]-original[i]) @ turns[i].T
    for part,i in g.ATTACHED.items():
        if i in turns:
            v[part] = centers[i] + (v[part]-original[i]) @ turns[i].T
    v[NECK] = skin.reshape(-1,3)
    # Preserve the lower plate's seating as its backing rib turns. The final
    # 15 mm translation is in the local tangent-frame binormal, not outward lift.
    plate = "P02-004"
    seat = float(np.clip((t-1.70)/.16, 0., 1.))
    if seat:
        adjust = [0.,0.,.015*seat**2*(3.-2.*seat),0.,0.,0.]
        v[plate] = move_plate(np.asarray(adjust),v[plate],plate_frame(v,centers,plate))
    return v, centers
