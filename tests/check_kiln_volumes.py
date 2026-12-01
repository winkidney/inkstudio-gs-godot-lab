#!/usr/bin/env python3
"""Compare actual emitted flame triangles with the original L05-A01 posed CAD."""
import argparse
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
from struct import unpack_from
import sys

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools/s20_rig"))
import geometry_checks as check
import rig

MANIFEST = ROOT / "scenes/legendary-data/s20/performance/manifest.json"


def output_meshes(path):
    p = path.read_bytes()
    offset = 0
    while offset < len(p):
        time, = unpack_from("<d", p, offset)
        offset += 8
        entry = {}
        for key in ("jet", "vent"):
            n, = unpack_from("<I", p, offset)
            offset += 4
            assert n % 3 == 0 and offset+n*12 <= len(p)
            raw = np.frombuffer(p, dtype="<f4", offset=offset, count=n*3).reshape(-1,3,3).astype(float)
            entry[key] = raw[..., (0,2,1)] * [1.,-1.,1.]
            offset += n*12
        yield time, entry
    assert offset == len(p)


class Cage:
    def __init__(self, path):
        self.meta = json.loads((path/"cage.json").read_text())
        self.times = self.meta["key_times"]
        raw = (path/"cage.f32").read_bytes()
        assert sha256(raw).hexdigest() == self.meta["sha256"]
        assert self.meta["cad_sha256"] == rig.CAD_SHA256
        self.rows = np.frombuffer(raw, dtype="<f4").reshape(-1,self.meta["stride"])

    def data(self, time):
        i = min(max(0, np.searchsorted(self.times, time, side="right")-1),len(self.times)-2)
        t = np.float32((time-self.times[i])/(self.times[i+1]-self.times[i]))
        a,b = [self.rows[self.meta["key_rows"][j]] for j in (i,i+1)]
        v = a+(b-a)*t
        d = dict(rig.VERTS)
        for rec in self.meta["dynamic"]:
            u,n=rec["offset"],rec["vertices"]
            d[rec["id"]]=v[u:u+3*n].reshape(n,3).astype(float)
        return d


def mesh_orthogonal_extents(tri, spec, kind):
    x=np.reshape(tri,(-1,3))
    if kind=="jet":
        p=x-np.array(spec["jet"]["mouth_cad"])
        d=np.array(spec["jet"]["unit_cad"])
        s=p@d
        r=np.linalg.norm(p-s[:,None]*d,axis=1)
        w0=np.max(r[s < .665], initial=0.)
        w1=np.max(r[s >= .735], initial=0.)
        return [float(s.min()),float(s.max()),float(w0),float(w1)]
    p=x-np.array(spec["vent"]["origin_cad"])
    return [float(np.max(p[:,2])),float(np.max(np.linalg.norm(p[:,:2],axis=1)))]


def closed_mesh(tri):
    _, indices = np.unique(tri.reshape(-1, 3), axis=0, return_inverse=True)
    f = indices.reshape(-1, 3)
    edges = np.sort(np.concatenate((f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]])), axis=1)
    assert np.all(edges[:, 0] != edges[:, 1])
    assert np.all(np.unique(edges, axis=0, return_counts=True)[1] == 2)


def run(args):
    spec=json.loads(MANIFEST.read_text())
    cages=Cage(args.cage)
    fixed=check.FRAME_FIXED
    fa=check.ACC_FIXED
    touched=[]
    summary={"jet":[],"vent":[]}
    for t, items in output_meshes(args.dump):
        if not any(len(v) for v in items.values()):
            continue
        cad=cages.data(t)
        moving=check.soup(rig.DYN,cad)
        ma=check.accelerator(moving[0])
        for kind, tri in items.items():
            if not len(tri):
                continue
            closed_mesh(tri)
            label=np.full(len(tri),check.IX["P10-001"],dtype=np.int32)
            source=(tri,label,np.zeros(len(tri),dtype=np.int32),np.zeros((len(tri),3),dtype=np.int32))
            hp=np.zeros((len(check.IDS),len(check.IDS)),dtype=np.int64)
            for a,b in ((fixed,fa),(moving,ma)):
                hp+=check.pairs(source,a,b)[0]
            bad={p:c for p,c in check.format_pairs(hp).items()}
            if bad:
                touched.append(dict(time=t,kind=kind,parts=bad))
            summary[kind].append([t,len(tri),*mesh_orthogonal_extents(tri,spec,kind)])
    results=dict(witness_hz=120, all_emitted_sections_closed=True,
                 format={"jet":["time","facets","start_m","end_m","max_radius_before_portal_m","max_core_radius_m"],
                         "vent":["time","facets","max_rise_m","max_radius_m"]},
                 volumes=summary,nonempty_count={k:len(v) for k,v in summary.items()},intersections=touched)
    args.report.write_text(json.dumps(results,indent=2)+"\n")
    print("emitted meshes",results["nonempty_count"],"touches",len(touched))
    if touched:
        print("intersections by parts",dict(Counter(k for s in touched for k in s["parts"])))
        print("first",touched[:5])
        raise SystemExit(1)


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--dump",type=Path,required=True)
    p.add_argument("--cage",type=Path,required=True)
    p.add_argument("--report",type=Path,required=True)
    run(p.parse_args())
