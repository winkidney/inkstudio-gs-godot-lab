"""Generate the inspected DXF/part sheets before invoking Blender."""
import argparse
from hashlib import sha256
from pathlib import Path

from legendary_geometry import BUILD, COLORS
from legendary_spec import SETS
from wonders_cad import build_design

ROOT=Path(__file__).resolve().parents[1]
DESIGN=ROOT/'docs/design/legendary-creatures/concepts'

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('number',choices=BUILD)
    p.add_argument('--out',type=Path,default=ROOT/'records/legendary-creatures/cad')
    args=p.parse_args()
    scene,_,_,source,selection_sha,view_sha=SETS[args.number]
    if sha256((DESIGN/'r01'/source).read_bytes()).hexdigest()!=selection_sha:
        raise ValueError('selected art board has drifted')
    d=BUILD[args.number]()
    palette={m:COLORS[m] for m in sorted({part['material'] for part in d.parts})}
    build_design(scene,d,args.out,DESIGN/'r02',view_sha,palette)
