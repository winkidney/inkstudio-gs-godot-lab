#!/usr/bin/env python3
"""Compile deterministic 60 Hz world trajectories from the unchanged R01-A01 CAD."""
from __future__ import annotations

import argparse
import base64
from collections import Counter
from hashlib import sha256
import json
from math import ceil
from pathlib import Path
from zipfile import ZipFile
import zlib

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
ASSET = ROOT / "godot/shrine/season_wind.tres"
CAD = ROOT / "docs/design/rock-sakura-shrine/production/R01-A01-cad.zip"
MODEL = ROOT / "scenes/rock-sakura-shrine-data/model.json"
HZ = 60
AT = 2.03
FALL_CHECK_TICK = round(4.52 * HZ)
FIRST_AUTUMN_TICK = ceil(3.52 * HZ)
PETAL_SEED = 180102
LEAF_SEED = 180104
ROSE = (0xD59BB1, 0xE6A9BA, 0xF1BCCE, 0xF9CCC9, 0xFFDBD0, 0xFFEADC)
RED = (0x8F3030, 0xA73B32, 0xC74734, 0xDD592F, 0xEF7045, 0xF68E64, 0xD49D73)
HEADER = 14
LEAF_RELEASE = 5.42
HOLD_ROCK = ("P03", "rock")
HOLD_TREAD = ("P04", "tread"), ("P06", "tread"), ("P07", "tread")
SKIN = .030


def unit(x):
    return x / np.maximum(np.linalg.norm(x, axis=-1, keepdims=True), 1.e-9)


class Geometry:
    def __init__(self):
        source = json.loads(MODEL.read_text())
        with ZipFile(CAD) as z:
            raw = z.read("R01-A01/mesh.json")
        self.cad_sha = sha256(raw).hexdigest()
        if self.cad_sha != source["geometry_sha256"]:
            raise ValueError("wind must use exactly the released R01-A01 geometry")
        self.parts = json.loads(raw)["parts"]
        self.ids = np.repeat(np.arange(len(self.parts)), [len(p["f"]) for p in self.parts])
        self.tri = np.concatenate([
            (np.array(p["v"])[:, [0, 2, 1]] * [1., 1., -1.])[p["f"]] for p in self.parts
        ])
        self.a = self.tri[:, 0, :]
        self.u = self.tri[:, 1, :] - self.a
        self.v = self.tri[:, 2, :] - self.a
        normals = np.cross(self.u, self.v)
        self.area = np.linalg.norm(normals, axis=1) * .5
        self.normal = unit(normals)
        self.mid = np.mean(self.tri, axis=1)
        self.lo = np.ascontiguousarray(self.tri.min(1).T)
        self.hi = np.ascontiguousarray(self.tri.max(1).T)
        self.objects = np.array([self.parts[i]["object"] for i in self.ids])
        self.roles = np.array([self.parts[i]["role"] for i in self.ids])
        self.moves = {
            "rock": np.flatnonzero((self.objects == "P03") & (self.roles == "rock") &
                                   (self.normal[:, 1] > .66) & (self.mid[:, 1] > .67)),
            "tread": np.flatnonzero(np.isin(self.objects, [a[0] for a in HOLD_TREAD]) &
                                    (self.roles == "tread") & (self.normal[:, 1] > .84)),
        }

    def trace(self, start, end):
        """First CAD hit on the swept segment (Möller–Trumbore), in [0, 1]."""
        d = end - start
        lo, hi = np.minimum(start, end) - 1.e-9, np.maximum(start, end) + 1.e-9
        index = np.flatnonzero((self.lo[0] <= hi[0]) & (self.hi[0] >= lo[0]) &
                               (self.lo[1] <= hi[1]) & (self.hi[1] >= lo[1]) &
                               (self.lo[2] <= hi[2]) & (self.hi[2] >= lo[2]))
        if not len(index):
            return None
        e1, e2 = self.u[index], self.v[index]
        p = np.cross(d, e2)
        det = np.einsum('ij,ij->i', e1, p)
        inv = np.divide(1., det, out=np.zeros_like(det), where=np.abs(det) > 1.e-11)
        s = start - self.a[index]
        u = np.einsum('ij,ij->i', s, p) * inv
        q = np.cross(s, e1)
        v = (q @ d) * inv
        t = np.einsum('ij,ij->i', e2, q) * inv
        possible = (u >= -1.e-9) & (v >= -1.e-9) & (u + v <= 1.+1.e-9) & (t > 1.e-6) & (t <= 1.+1.e-9)
        if not np.any(possible):
            return None
        k = int(np.argmin(np.where(possible, t, np.inf)))
        return int(index[k]), float(t[k])

    def sample(self, rng, ids, probability=None):
        k = int(rng.choice(ids, p=probability))
        a, b = rng.random(2)
        if a + b > 1:
            a, b = 1-a, 1-b
        return k, self.a[k] + self.u[k]*a + self.v[k]*b

    def kind(self, face):
        part = self.parts[self.ids[face]]
        key = part["object"], part["role"]
        if key in HOLD_TREAD and self.normal[face, 1] > .65:
            return "tread"
        if key == HOLD_ROCK and self.normal[face, 1] > .50:
            return "rock"
        return None


def ribbon(s, start, spread, shoulder):
    # The approved wide arc grows on the free east side, then bends down
    # toward the near terrace. Slower outer threads make a single rolling edge.
    a, b, c, angle = spread
    return start + np.array([
        4.21 * np.sin(np.pi*s) - 5.06*s + .62*a*np.sin(np.pi*s) - .82*shoulder*s**3,
        1.83 * np.sin(np.pi*s) - 3.36*s - .46*s*s +
            s*(.40+.46*s)*b + .32*s*np.sin(11.4*s+angle),
        4.35*s + s*(.5+1.68*s)*c + .46*s*np.cos(11.4*s+angle) - 2.98*shoulder*s**3,
    ])


def fall(s, start, target, phase, drift):
    # Curvature allows a low-speed separation and increasing fall speed
    # without snapping or re-positioning a leaf before it reaches the stone.
    q = s*s*(.42-.42*s) + .58*s + .42*s*s
    p = start + (target-start)*np.array([s, q, s])
    roll = np.sin(s*np.pi)
    p += [drift * roll * np.sin(5.4*s+phase),
          .16 * roll * np.sin(5.6*s+phase*.37),
          .48 * roll * np.cos(4.3*s+phase)]
    return p


def integrate(geo, path, count):
    """Every 1/60 s segment is tested up to the first real surface contact."""
    points = [path(0.)]
    for i in range(1, count + 1):
        nxt = path(i / count)
        p = points[-1]
        hit = geo.trace(p, nxt)
        if hit is None:
            points.append(nxt)
            continue
        face, mix = hit
        at = p+(nxt-p)*mix
        n = geo.normal[face]
        return points, dict(face=face, position=at.tolist(), hit_fraction=mix,
                            incoming=(nxt-p).tolist(),
                            normal=n.tolist(), part=geo.parts[geo.ids[face]]["id"],
                            segment=[p.tolist(), nxt.tolist()])
    return points, None


def spring_bounce(geo, pts, hit):
    normal = np.array(hit["normal"])
    initial = np.array(hit["incoming"]) * HZ
    direction = initial - normal * (initial @ normal)
    # A low-energy petal strikes, lifts briefly, and drifts back to the surface.
    p = np.array(hit["position"]) + normal*SKIN
    v = direction*.19 + normal*(.31 + .14*max(0., -initial @ normal))
    pts.append(p)
    for _ in range(26):
        v = v * .964 + [0., -5.8/HZ, 0.]
        nxt = p + v/HZ
        h = geo.trace(p, nxt)
        if h:
            k,t = h
            p = p + (nxt-p)*t
            hit["bounce_contact"] = {"part":geo.parts[geo.ids[k]]["id"], "position":p.tolist(),
                                     "normal":geo.normal[k].tolist()}
            pts.append(p+geo.normal[k]*SKIN)
            return geo.normal[k], geo.kind(k) is not None
        if nxt[1] < .28:
            break
        p = nxt
        pts.append(p)
    return normal, False


def record(rng, points, kind, start, death, landed, normal, root, hit):
    # Majority 1–3 cells at 13.65 m / 270 cells. A few silhouette accents are
    # deliberately wider, without moving the shared art pixel grid.
    accent = rng.random() < (.17 if kind == "petal" else .1)
    length = float(rng.uniform(.060, .084) if accent else rng.uniform(.036, .063))
    width = float(length * rng.uniform(.59, .88))
    if kind == "leaf":
        width *= .93
    color = int(rng.choice(ROSE if kind=="petal" else RED))
    return dict(at=int(start), end=int(death), points=np.array(points, dtype='<f4'),
                rest=bool(landed), normal=np.array(normal),
                twist=float(rng.uniform(0, 2*np.pi)), spin=float(rng.uniform(3.5, 8.1)),
                leaf=kind=="leaf", width=width, length=length,
                color=[color>>16, color>>8 & 255, color&255], contact=hit, origin=root)


def make_gust(geo):
    rng = np.random.default_rng(PETAL_SEED)
    select = (geo.objects=="P12") & (geo.normal[:,0] > .28) & (geo.mid[:,0] > 4.90) & (geo.mid[:,0] < 6.45)
    ids=np.flatnonzero(select)
    centers=geo.mid[ids]
    w = geo.area[ids] * np.exp(-.5*np.sum(((centers-[5.57,6.07,-1.48])/[.77,.86,1.01])**2,axis=1))
    w /= w.sum()
    rows=[]
    for attempt in range(12000):
        contact_target = len(rows) < 32
        terrace_target = len(rows) < 12
        count=int(rng.integers(77,105))
        phase=float(rng.uniform(.09,.96) if not contact_target else rng.uniform(.46,.88))
        t0=max(.75,AT-count/HZ*phase)
        at=round(t0*HZ)
        spread=(*rng.triangular(-1,0,1,3), float(rng.uniform(-.6,.6)))
        i,p=geo.sample(rng,ids,w)
        q=p+geo.normal[i]*.052
        path=lambda s: ribbon(s,q,spread,1.0 if terrace_target else 0.0)
        if geo.trace(q, path(.071)) is not None:
            continue
        points,hit=integrate(geo,path,count)
        if len(points)<int(count*.57):
            continue
        if hit and geo.kind(hit["face"]) is None:
            # Reject roofs, branches and board edges: the cluster should tie
            # into step/shoulder landings, not read as clipping through stone.
            continue
        if contact_target and hit is None:
            continue
        if terrace_target and geo.kind(hit["face"]) != "tread":
            continue
        lands=False
        normal=[0.,1.,0.]
        if hit:
            normal,lands=spring_bounce(geo,points,hit)
        elif points[-1][1] > .36:
            # Non-contact petals remain airborne and cross out of gust volume
            # rather than hover at the last point.
            drift=(points[-1]-points[-2])
            p0=points[-1].copy()
            valid=True
            for f in range(1,15):
                q0=p0+drift*f+[0.,-.00068*f*f,0.]
                if geo.trace(points[-1],q0) is not None:
                    valid=False
                    break
                if q0[1]<.31:
                    break
                points.append(q0)
            if not valid:
                continue
        landed_tick=at+len(points)-1
        lifespan=max(1, int(rng.integers(8,26))) if lands else 1
        end=min(211, landed_tick+lifespan)
        rows.append(record(rng,points,"petal",at,end,lands,normal,
                           (geo.parts[geo.ids[i]]["id"], i, p.tolist(), q.tolist()),hit))
        if len(rows)==192:
            return rows
    raise RuntimeError(f"spring gust found only {len(rows)} paths")


def make_leaves(geo):
    rng = np.random.default_rng(LEAF_SEED)
    ids = np.flatnonzero((geo.objects=="P12") & (geo.normal[:,1]<.36) &
                         (geo.mid[:,1] < 6.52) & (geo.mid[:,0] < 6.55))
    weights=geo.area[ids]
    weights=weights/weights.sum()
    rows=[]
    # The mixed path-and-stone landing field should not become a solid carpet.
    positions=[]
    for _ in range(15000):
        tread_slot=len(rows)%7 < 3
        subset=geo.moves["tread" if tread_slot else "rock"]
        mult=geo.area[subset] * np.exp(-.5*np.sum(((geo.mid[subset]-[1.83,2.42,.69])/[2.02,1.72,1.46])**2,axis=1))
        _, aim=geo.sample(rng, subset, mult/mult.sum())
        # Exposed CAD surface: covered rocks and past treads at neighboring
        # heights are not substituted for the actual destination.
        up=np.array([0.,1.,0.])
        if geo.trace(aim+.016*up, aim+12.*up) is not None:
            continue
        if positions and np.min(np.linalg.norm(np.array(positions)-aim,axis=1)) < .061:
            continue
        if tread_slot:
            # Treads sit left/front of this canopy. Seed from their windward
            # fringe rather than target an arbitrary outside launch point.
            ri = geo.mid[ids]
            wp=weights*np.exp(-.5*np.sum(((ri-[3.61,5.52,.27])/[.59,.85,.86])**2,axis=1))
        else:
            ri=geo.mid[ids]
            wp=weights*np.exp(-.5*((ri[:,0]-aim[0])/.83)**2)
        i,p=geo.sample(rng,ids,wp/wp.sum())
        q=p+geo.normal[i]*.056
        if q[1]-aim[1] < .82:
            continue
        span=float(np.linalg.norm(q-aim))
        length_sec=float(np.clip(.35+.091*span+rng.uniform(-.085,.075),.56,.95))
        count=round(length_sec*HZ)
        w=rng.uniform(0,2*np.pi)
        sep=rng.uniform(.18,.52)
        target=aim-np.array([0.,.10,0.])
        path=lambda s: fall(s,q,target,w,sep)
        if geo.trace(q, path(.12)) is not None:
            continue
        points,hit=integrate(geo,path,count)
        if hit is None or len(points) < count*.82 or geo.kind(hit["face"]) != ("tread" if tread_slot else "rock"):
            continue
        normal=np.array(hit["normal"])
        site=np.array(hit["position"])
        if positions and np.min(np.linalg.norm(np.array(positions)-site,axis=1))<.057:
            continue
        positions.append(site)
        points.append(site+normal*SKIN)
        # Most contacts have already happened at the autumn beat. The last
        # narrow wave is still falling in that same frame, then all settle.
        duration=len(points)-1
        if len(rows) < 151:
            launch=max(FIRST_AUTUMN_TICK, int(rng.integers(246,271))-duration)
        else:
            launch=max(round(3.76*HZ), int(rng.integers(274,313))-duration)
        hold=round(LEAF_RELEASE*HZ)+int(rng.integers(0,11))
        rows.append(record(rng,points,"leaf",launch,hold,True,normal,
                           (geo.parts[geo.ids[i]]["id"], i, p.tolist(),q.tolist()),hit))
        if len(rows)==174:
            schedule_leaves(rows[:151])
            return rows
    raise RuntimeError(f"autumn found only {len(rows)} grounded leaves")


def schedule_leaves(rows):
    # Place the longest descents first, then fill the least busy release ticks.
    # This avoids dumping the whole autumn colour wave on its first frame.
    used = Counter()
    for d in sorted(rows, key=lambda r:-len(r["points"])):
        last = FALL_CHECK_TICK - len(d["points"]) + 1
        d["at"] = min(range(FIRST_AUTUMN_TICK, last+1), key=lambda t:(used[t],abs(t-d["at"])))
        used[d["at"]] += 1


def raw_data(rows):
    f = []
    offset=0
    for d in rows:
        ct=len(d["points"])
        f += [d["at"], d["end"], offset, ct, d["rest"], d["twist"], d["spin"], d["width"], d["length"],
              *d["normal"], d["leaf"], d["color"][0]*65536 + d["color"][1]*256 + d["color"][2]]
        offset += ct
    return np.array([len(rows), HEADER, *f], dtype='<f4').tobytes() + np.vstack([d["points"] for d in rows]).tobytes()


def asset_text(raw, cad_sha):
    encoded=base64.b64encode(zlib.compress(raw,9)).decode()
    chunks='",\n"'.join(encoded[i:i+4096] for i in range(0,len(encoded),4096))
    return f'''[gd_resource type="Resource" load_steps=2 format=3]

[ext_resource type="Script" path="res://shrine/season_wind_data.gd" id="1"]

[resource]
script = ExtResource("1")
geometry_sha256 = "{cad_sha}"
raw_size = {len(raw)}
raw_sha256 = "{sha256(raw).hexdigest()}"
chunks = PackedStringArray("{chunks}")
'''


def evidence(geo, rows, raw):
    springs=[x for x in rows if not x["leaf"]]
    fall=[x for x in rows if x["leaf"]]
    def at(t,d):
        if not d["at"]<=t<d["end"]:
            return "outside"
        return "settled" if d["rest"] and t-d["at"]>=len(d["points"])-1 else "airborne"
    def focus(t,subset):
        return dict(Counter(at(t,d) for d in subset))
    def zone(d):
        p = d["points"][min(round(AT*HZ)-d["at"],len(d["points"])-1)]
        if p[1]<4.54 or p[2]>2.08:
            return "descending toward the terrace"
        return "right-side air" if p[0] > 6.05 else "canopy fringe/rolling tail"
    def payload(d):
        return {**d,"normal":d["normal"].tolist(),"points":d["points"].tolist()}
    return dict(cad_sha256=geo.cad_sha, recipe_sha256=sha256(raw).hexdigest(), sample_hz=HZ,
                spring=dict(seed=PETAL_SEED, planned=len(springs), beat_2_03=focus(round(AT*HZ),springs),
                            beat_zones=dict(Counter(zone(d) for d in springs if at(round(AT*HZ),d)=="airborne")),
                            first_cad_contacts=dict(Counter(d["contact"]["part"][:3] for d in springs if d["contact"])),
                            bounce_cad_recontacts=sum("bounce_contact" in d["contact"] for d in springs if d["contact"])),
                autumn=dict(seed=LEAF_SEED,planned=len(fall), beat_4_52=focus(FALL_CHECK_TICK,fall),
                            first_cad_contacts=dict(Counter(d["contact"]["part"][:3] for d in fall)),
                            supports=dict(Counter(geo.kind(d["contact"]["face"]) for d in fall)),
                            release_from_tick=round(LEAF_RELEASE*HZ)),
                samples=[payload(x) for x in rows])


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--asset",type=Path,default=ASSET)
    p.add_argument("--evidence",type=Path,required=True)
    args=p.parse_args()
    geo=Geometry()
    spring=make_gust(geo)
    print("spring",len(spring),flush=True)
    fall=make_leaves(geo)
    print("autumn",len(fall),flush=True)
    tracks=[*spring,*fall]
    raw=raw_data(tracks)
    proof=evidence(geo,tracks,raw)
    args.asset.write_text(asset_text(raw,geo.cad_sha))
    args.evidence.parent.mkdir(parents=True,exist_ok=True)
    args.evidence.write_text(json.dumps(proof,separators=(',',':'))+'\n')
    print(json.dumps({k:v for k,v in proof.items() if k!="samples"},indent=2),flush=True)


if __name__=='__main__':
    main()
