#!/usr/bin/env python3
"""Witness the s21 limb and the incoming firefly against released L07-A01 CAD."""
import json
from collections import Counter
from pathlib import Path
import sys
import zipfile

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
# Same triangle SAT and broad-phase implementation as the approved kiln witness.
sys.path.insert(0, str(ROOT / "tools/s20_rig"))
from geometry_checks import accelerator, many_pairs

CAD = ROOT / "docs/design/legendary-creatures/production/L07-A01/L07-A01-cad.zip"
SWING = ("P12-004", "P12-007", "P12-008")
PIVOT_SEAT, TARGET = "P02-010", "P15-001"


def load():
    with zipfile.ZipFile(CAD) as source:
        mesh = json.loads(source.read("L07-A01/mesh.json"))
    parts = {}
    for part in mesh["parts"]:
        v = np.asarray(part["v"], dtype=float)[:,[0,2,1]] * [1.0, 1.0, -1.0]
        faces = np.asarray(part["f"], dtype=np.int32)
        parts[part["id"]] = v[faces], faces
    return parts


def ray(a, b, tris, labels):
    source, end = np.asarray(a), np.asarray(b)
    d = end-source
    edge1 = tris[:,1] - tris[:,0]
    edge2 = tris[:,2] - tris[:,0]
    cross_d = np.cross(d,edge2)
    det = np.einsum("ij,ij->i",edge1,cross_d)
    inv = np.divide(1,det,out=np.zeros_like(det),where=np.abs(det)>1e-12)
    t = source-tris[:,0]
    u = np.einsum("ij,ij->i",t,cross_d)*inv
    cross_t = np.cross(t,edge1)
    v = np.einsum("ij,j->i",cross_t,d)*inv
    z = np.einsum("ij,ij->i",edge2,cross_t)*inv
    ids = np.flatnonzero((u>=0)&(v>=0)&(u+v<=1)&(z>1e-6)&(z<=1.00001))
    return sorted((float(z[i]),str(labels[i])) for i in ids)


def main():
    samples = json.loads(Path(sys.argv[1]).read_text())
    parts = load()
    ids = list(parts)
    index = {name:i for i,name in enumerate(ids)}
    assert len(samples) == 648 and [s["f"] for s in samples] == [i*.5 for i in range(648)]
    fixed = [k for k in ids if not k.startswith("P12-") and k != TARGET]
    all_tris = np.concatenate([parts[k][0] for k in ids])
    all_labels = np.concatenate([np.repeat(k,len(parts[k][0])) for k in ids])
    B = np.concatenate([parts[k][0] for k in fixed])
    B_id = np.concatenate([np.full(len(parts[k][0]),index[k],np.int32) for k in fixed])
    B_ind = np.concatenate([parts[k][1] for k in fixed])
    A_id = np.concatenate([np.full(len(parts[k][0]),index[k],np.int32) for k in SWING])
    A_ind = np.concatenate([parts[k][1] for k in SWING])
    acc = accelerator(B)
    bad, seats, contacts = [], [], []
    for sample in samples:
        frame = sample["f"]
        if not 30 < frame < 124:
            continue
        A = []
        for j,k in enumerate(SWING):
            x = np.asarray(sample["bones"][3*j:3*j+3])
            A.append(parts[k][0]@x[:,:3].T+x[:,3])
        cnt, _ = many_pairs(np.concatenate(A),A_id,A_ind,B,B_id,B_ind,*acc,False,len(ids))
        for a,b in np.argwhere(cnt):
            event = {"at":frame,"pair":[ids[a],ids[b]],"faces":int(cnt[a,b])}
            if ids[a]=="P12-008" and ids[b]==PIVOT_SEAT and (frame < 36 or frame > 113):
                seats.append(event)
            else:
                bad.append(event)
    for a,b in zip(samples,samples[1:]):
        if 136 <= a["f"] < 196:
            first = ray(a["firefly_m"],b["firefly_m"],all_tris,all_labels)
            if first:
                contacts.append({"at":a["f"]+first[0][0]*.5,"part":first[0][1]})
    rebound = []
    select = all_labels != "P14-001"
    for a,b in zip(samples,samples[1:]):
        if 203.5 <= a["f"] < 268:
            first = ray(a["firefly_m"],b["firefly_m"],all_tris[select],all_labels[select])
            if first:
                rebound.append({"at":a["f"]+first[0][0]*.5,"part":first[0][1]})
    errors = [s["length_error_m"] for s in samples]
    reach = [s["requested_reach_m"]-s["maximum_reach_m"] for s in samples]
    report = {
        "sample_hz":120, "samples":len(samples), "parts":len(ids),
        "cad_triangles":len(all_tris), "distal_surfaces":len(A_id),
        "fixed_compared":len(B), "maximum_segment_length_error_m":max(errors),
        "any_reach_clamp_m":max(0.,max(reach)),
        "external_limb_intersections":bad, "original_seat_takeoff_and_touchdown":seats,
        "first_new_firefly_surface":contacts[0] if contacts else None,
        "unexpected_flight_hits":[c for c in contacts if c["part"]!="P14-001"],
        "rebound_hits":rebound,
    }
    Path(sys.argv[2]).write_text(json.dumps(report,indent=2)+"\n")
    print("s21 CAD",len(samples),"poses, unexpected limb",dict(Counter(tuple(x["pair"]) for x in bad)),
          "first flight hit",report["first_new_firefly_surface"],"rebound",len(rebound))
    return bool(bad or report["unexpected_flight_hits"] or rebound or not contacts or max(errors)>2e-6 or max(reach)>0)


if __name__ == "__main__":
    sys.exit(main())
