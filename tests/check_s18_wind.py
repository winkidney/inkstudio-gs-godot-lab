#!/usr/bin/env python3
"""Read the runtime recipe back and audit the R01-A01 world-space routes."""
from __future__ import annotations

import argparse
import base64
from hashlib import sha256
import json
from pathlib import Path
import re
import sys
import zlib

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import s18_wind as wind


def extract(text):
    expected = re.search(r'raw_sha256 = "([0-9a-f]{64})"', text)[1]
    payload = text.split("chunks = PackedStringArray(", 1)[1]
    raw = zlib.decompress(base64.b64decode(''.join(re.findall(r'"([^"]+)"', payload))))
    assert sha256(raw).hexdigest() == expected
    return raw


def camera():
    yaw, pitch = np.radians([14., 18.5])
    back = np.array([np.sin(yaw)*np.cos(pitch),np.sin(pitch),np.cos(yaw)*np.cos(pitch)])
    right = wind.unit(np.cross([0.,1.,0.],back))
    return np.vstack([right,np.cross(back,right)]) * (270./13.65)


def screen_stats(rows):
    projection = camera()
    # Transform the actual five vertices of the render mesh at the wide reveal.
    tick = round(wind.AT * wind.HZ)
    outline = np.array([[0,1,.05],[1,.09,-.15],[0,-1,.05],[-.96,-.17,-.10],[0,.08,.65]])
    centers, size = [], []
    for d in rows:
        if tick < d["at"] or tick >= d["end"] or d["leaf"]:
            continue
        age=min(tick-d["at"],len(d["points"])-1)
        angle=d["twist"] + d["spin"] * age/wind.HZ
        along=wind.unit(np.array([np.cos(angle),.63*np.sin(angle*.73),np.sin(angle)]))
        n0=wind.unit(np.cross(along,[0,1,0]))
        normal=n0*np.cos(angle)+np.cross(along,n0)*np.sin(angle)
        side=wind.unit(np.cross(along,normal))
        geom=np.array([side*d["width"],along*d["length"],normal*.013])
        size.append(np.max(np.ptp(outline @ geom @ projection.T,axis=0)))
        centers.append(d["points"][age] @ projection.T)
    # Remove the unavoidable 1–3-cell gaps between petals while testing for
    # a separate detached cloud. This is a centerline metric, not render QA.
    xy=np.array(centers)
    linked=np.sum((xy[:,None]-xy[None,:])**2,axis=2)<=13.0**2
    remaining=set(range(len(xy)))
    groups=[]
    while remaining:
        q=[remaining.pop()]
        n=0
        while q:
            i=q.pop()
            n+=1
            j=remaining.intersection(np.flatnonzero(linked[i]))
            q.extend(j); remaining.difference_update(j)
        groups.append(n)
    return dict(one_to_three_cell_lengths=round(float(np.mean((np.array(size) >= 1.)&(np.array(size) <= 3.))),5),
                largest_band_fraction=max(groups)/len(xy), band_center_link_radius_cells=13,
                p10_median_p90_cells=np.quantile(size,[.1,.5,.9]).tolist())


def spot_on_triangle(p, face):
    edges=face[1:]-face[0]
    coeff=np.linalg.lstsq(edges.T,p-face[0],rcond=None)[0]
    return np.linalg.norm(face[0]+coeff@edges-p) < 1.e-6 and np.all(coeff>=-1.e-7) and coeff.sum() <= 1.000001


def verify(geo, rows):
    rejected=[]
    replayed=0
    for i,d in enumerate(rows):
        p=np.array(d["points"])
        assert len(p) > 0 and d["end"]>d["at"]
        _,face,release,start=d["origin"]
        assert geo.objects[face]=="P12" and spot_on_triangle(release,geo.tri[face])
        assert 0.049 < np.linalg.norm(np.array(start)-release) < .061
        assert np.linalg.norm(p[0]-start)<1.e-6
        assert d["at"] >= (211 if d["leaf"] else 45)
        assert d["end"] <= (336 if d["leaf"] else 211)
        for k,(a,b) in enumerate(zip(p,p[1:])):
            if (hit:=geo.trace(a,b)) is not None:
                rejected.append([i,k,geo.parts[geo.ids[hit[0]]]["id"]])
        if not d["contact"]:
            continue
        hit=d["contact"]
        a,b=np.array(hit["segment"])
        rec=geo.trace(a,b)
        assert rec[0]==hit["face"] and abs(rec[1]-hit["hit_fraction"])<1.e-7
        assert spot_on_triangle(np.array(hit["position"]),geo.tri[hit["face"]])
        assert geo.kind(hit["face"]) in ("tread","rock")
        replayed+=1
        if d["leaf"]:
            assert np.linalg.norm(p[-1]-np.array(hit["position"])-wind.SKIN*np.array(hit["normal"]))<1.e-6
    return dict(replayed_actual_contacts=replayed, between_recorded_centers_intersections=rejected)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--evidence",type=Path,required=True)
    parser.add_argument("--report",type=Path)
    args=parser.parse_args()
    fixture=json.loads(args.evidence.read_text())
    geo=wind.Geometry()
    raw=extract(wind.ASSET.read_text())
    assert fixture["cad_sha256"]==geo.cad_sha
    fixture["samples"]=[{**d,"normal":np.array(d["normal"]),"points":np.array(d["points"],dtype="<f4")} for d in fixture["samples"]]
    assert wind.raw_data(fixture["samples"])==raw
    assert fixture["recipe_sha256"]==sha256(raw).hexdigest()
    checks=verify(geo,fixture["samples"])
    assert not checks["between_recorded_centers_intersections"], checks
    band=screen_stats(fixture["samples"])
    assert band["one_to_three_cell_lengths"]>.80 and band["largest_band_fraction"]>.90, band
    assert sum(fixture["spring"]["first_cad_contacts"][kind] for kind in ("P06","P07"))>=10
    assert 140 <= fixture["autumn"]["beat_4_52"]["settled"] <= 158
    assert 15 <= fixture["autumn"]["beat_4_52"]["airborne"] <= 30
    report=dict(runtime_f32_sha256=fixture["recipe_sha256"],cad_sha256=fixture["cad_sha256"],
                sample_hz=wind.HZ,checks=checks,spring_projected_dimensions=band,
                focus_receipts={k:fixture[k] for k in ["spring","autumn"]})
    output=json.dumps(report,indent=2)+"\n"
    if args.report:
        args.report.write_text(output)
    print(output,end="")


if __name__=="__main__":
    main()
