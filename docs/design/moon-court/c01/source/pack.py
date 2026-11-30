"""Verify link coverage, file identities, and the standalone package."""
from collections import Counter
from hashlib import sha256
from html.parser import HTMLParser
import json
from pathlib import Path
from xml.etree import ElementTree
from zipfile import ZIP_DEFLATED, ZipFile

root=Path(__file__).resolve().parents[1]
catalog=json.loads((root/"manifest.json").read_text())
trays=json.loads((root/"data/part-trays.json").read_text())
report=json.loads((root/"verification.json").read_text())
assert report["validated_dxf_count"]==507 and report["exploded_diagrams"]==13
assert report["blender_readback"]["labeled_parts"]==report["unique_parts_on_trays"]==468

expected=set()
for g in catalog["objects"]:
    o=root/"objects"/g["id"]
    listed={p["id"] for p in g["parts"]}
    count=Counter(p for page in trays[g["id"]] for p in page["parts"])
    assert listed==set(count) and set(count.values())=={1}
    assert len(listed)==g["part_count"]
    for part in listed:
        expected.update([o/"parts"/f"{part}.svg",o/"parts"/f"{part}.dxf"])
    for name in ("index.html","cad.svg","assembled.dxf","exploded.dxf","projections.dxf","exploded.png",
                 "raw-assembled.png","raw-exploded.png"):
        expected.add(o/name)
    for tray in trays[g["id"]]:
        expected.add(o/tray["file"])
assert len(list(root.glob("objects/**/*.dxf")))==507
assert sum(p.suffix==".svg" for p in expected)==507  # 468 leaves, 13 CAD sheets, 26 trays
assert all(p.is_file() and p.stat().st_size>200 for p in expected)
class Links(HTMLParser):
    def __init__(self,p):
        super().__init__()
        self.p=p
    def handle_starttag(self,tag,attrs):
        for name,ref in attrs:
            if name not in ("href","src"): continue
            q=(self.p.parent/ref).resolve()
            assert q.is_relative_to(root) and q.is_file(),(self.p,ref)
for x in sorted(expected|{root/"index.html"}):
    if x.suffix==".html":
        Links(x).feed(x.read_text())
    if x.suffix==".svg":
        assert ElementTree.parse(x).getroot().tag.endswith("svg")
expected.update([root/x for x in ("index.html","style.css","README.md","manifest.json","verification.json","parts.csv",
                                 "c01-concept.png","c01-site-reference.png","c01-object-parts.blend")])
expected.update((root/"data").glob("*.json"))
expected.update((root/"source").glob("*.py"))
marks={str(p.relative_to(root)):sha256(p.read_bytes()).hexdigest() for p in expected}
assert marks["data/c01-mesh-data.json"]==report["source_mesh_sha256"]
assert marks["c01-concept.png"]==report["unchanged_concept_sha256"]
head=root/"SHA256SUMS"
head.write_text("".join(f"{h}  {f}\n" for f,h in sorted(marks.items())))
archive=root/"c01-object-cad.zip"
with ZipFile(archive,"w",compression=ZIP_DEFLATED,compresslevel=6) as z:
    for f in sorted(list(marks)+["SHA256SUMS"]):
        z.write(root/f,"c01-object-cad/"+f)
with ZipFile(archive) as z:
    assert z.testzip() is None
    assert all(sha256(z.read("c01-object-cad/"+k)).hexdigest()==h for k,h in marks.items())
print("C01 package",len(marks)+1,"files; offline links, SVG XML, CRC and SHA256 passed.")
