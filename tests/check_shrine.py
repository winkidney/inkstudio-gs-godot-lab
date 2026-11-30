#!/usr/bin/env python3
"""Check the actual R01-A01 CAD, Blender, and Forward+ delivery in records/."""
from hashlib import sha256
import gzip
import json
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
WORK = ROOT/'records/rock-sakura-shrine'
CAD = WORK/'cad/R01-A01'
BLENDER = WORK/'model/R01-A01'
FINAL = WORK/'final'
ASSETS = ROOT/'scenes/rock-sakura-shrine-data'


def read(path):
    return json.loads(path.read_text())


def check(condition, msg):
    if not condition:
        raise ValueError(msg)


def aperture(pieces):
    # Intersect vertical lines in CAD space, not a render-depth approximation.
    triangles = np.concatenate([np.asarray(p['v'])[p['f']] for p in pieces])
    ids = np.concatenate([np.repeat(p['id'],len(p['f'])) for p in pieces])
    o,a,b = triangles.transpose(1,0,2)
    a,b = a-o,b-o
    det = a[:,0]*b[:,1]-a[:,1]*b[:,0]
    mask = np.abs(det)>1.e-8
    a,b,o,ids,det = [v[mask] for v in (a,b,o,ids,det)]

    def heights(x,y):
        dx,dy = x-o[:,0],y-o[:,1]
        u,v = (dx*b[:,1]-dy*b[:,0])/det,(a[:,0]*dy-a[:,1]*dx)/det
        keep = (u>=-1.e-6)&(v>=-1.e-6)&(u+v<=1+1.e-6)
        return ids[keep],(o[:,2]+u*a[:,2]+v*b[:,2])[keep]

    counts = {}
    for obj,count in [('P04',5),('P06',9)]:
        levels = []
        for k in range(1,count+1):
            pp = [p for p in pieces if p['object']==obj and p['role']=='tread' and
                  p['name'].startswith(f'{k:02}_')]
            check(len(pp)==2,f'missing paired tread {obj}/{k}')
            xyz = np.concatenate([p['v'] for p in pp])
            x,y,_ = (xyz.min(0)+xyz.max(0))/2
            top = float(xyz[:,2].max())
            # Sample either side of the intentional staggered paving joints.
            for dx in (-.40,.40):
                owner,hs = heights(x+dx,y)
                check(np.any((np.abs(top-hs)<.001)&np.isin(owner,[p['id'] for p in pp])),
                      f'missing foothold {obj}/{k}')
                check(not np.any((hs>top+.011)&(hs<top+.66)),f'blocked stair lane {obj}/{k}')
            levels.append(top)
        check(np.all(np.diff(levels)>.15),f'nonascending treads {obj}')
        counts[obj] = {'treads':count,'center_lane_probes':2*count,'tread_tops_m':levels}
    return counts


def camera_margin(cameras,pieces,window):
    verts = np.concatenate([p['v'] for p in pieces])[:,[0,2,1]]*[1,1,-1]
    edges = {}
    for name,cam in cameras.items():
        check(cam['ortho'],f'{name} must be orthographic')
        up,origin = np.array(cam['up']),np.array(cam['target'])
        back = np.array(cam['eye'])-origin; back /= np.linalg.norm(back)
        right = np.cross(up,back)
        xy = (verts-origin)@np.stack([right,up]).T
        limit = cam['size']/2*np.array([window[0]/window[1],1])
        margin = (1.-np.abs(xy/limit).max(axis=0))*np.array(window)/2
        check(np.min(margin)>0,f'CAD silhouette cropped in {name}: {margin}')
        edges[name] = [round(float(n),3) for n in margin]
    return edges


def rgb(path):
    with Image.open(path) as a:
        return np.asarray(a.convert('RGB'))


def main():
    raw = (CAD/'mesh.json').read_bytes()
    geo = json.loads(raw); cad = read(CAD/'verification.json')
    manifest = read(CAD/'manifest.json')
    model_check = read(BLENDER/'model-check.json')
    model = read(ASSETS/'model.json')
    style = read(ROOT/'godot/assets/s18/style.json')
    digest = sha256(raw).hexdigest()
    check(all(m['geometry_sha256']==digest for m in (cad,manifest,model_check,model,style['wonderSun'])),
          'CAD, Blender, exported asset or runtime geometry digest differs')
    concept = ROOT/'docs/design/rock-sakura-shrine/concepts/r01/rock-sakura-shrine.png'
    check(sha256(concept.read_bytes()).hexdigest()==geo['concept_sha256']==manifest['concept_sha256']
          ==model['concept_sha256'],'production did not use the first concept')
    pieces = geo['parts']; codes = [p['id'] for p in pieces]
    check(len(set(codes))==len(codes)==cad['closed_solids']==model_check['verified_ids']==cad['parts'],
          'CAD-to-Blender manifest is missing or duplicates parts')
    check(cad['dxf_errors']==0 and max(cad['max_roundtrip_mm'],model_check['max_coordinate_difference_mm'])<=.01,
          'CAD or Blender readback is outside the millimetre contract')
    check(codes==[p['id'] for p in model['parts']] and set(codes)=={p['id'] for p in manifest['parts']},
          'CAD-to-pixel part IDs differ')
    check(sum(1 for _ in CAD.rglob('*.dxf'))==cad['dxf_audited']==len(codes)+3*(1+cad['objects']) and
          all((CAD/p['file']).is_file() and (CAD/p['file']).with_suffix('.svg').is_file()
              for p in manifest['parts']),'missing or stale per-part CAD drawings')
    for name,key,hash_key,cols in [('surface','rows','surface',14),('bvh','nodes','bvh',8),
                                    ('triangles','triangles','triangle',12)]:
        b = gzip.decompress((ASSETS/f'{name}.f32.gz').read_bytes())
        check(len(b)==cols*4*model[key] and sha256(b).hexdigest()==model[f'{hash_key}_sha256'],
              f'changed packed {name} lookup')
        if name=='surface':
            rows = np.frombuffer(b,dtype='<f4').reshape(-1,cols)
            for i,p in enumerate(model['parts']):
                check(p['rows']>0 and np.all(rows[p['row']:p['row']+p['rows'],13]==i),
                      f"no one-to-one point range for {p['id']}")
    rays = read(BLENDER/'sun-proof.json')
    check(all(w['receiver'] in codes and (w['blocker'] is None or w['blocker'] in codes) for w in rays['witnesses']),
          'shadow witness references unaudited geometry')
    hero = read(FINAL/'compare/scores.json')['s18']['match32']
    views = read(FINAL/'compare/views/scores.json')
    check(set(views)=={'s18-side','s18-back','s18-top'} and min(hero,*views.values())>=.95,
          'static Ink-vs-Native pixel gate failed')
    cameras = {'hero':style['camera'],**{v['stem']:v['camera'] for v in read(FINAL/'native/views.json')['views']}}
    margins = camera_margin(cameras,pieces,(900,620))
    a,b,c = [rgb(FINAL/path/'s18.png') for path in ('native','no-sun','gdgs')]
    check(a.shape==b.shape==c.shape==(620,900,3),'incorrect screenshot dimensions')
    delta = np.abs(a[1::2,1::2].astype(np.int16)-b[1::2,1::2]).max(axis=2)
    check(int((delta>32).sum())>500 and not delta[:,:25].any(),'GPU sun toggle did not only affect the assembly')
    bench = read(FINAL/'bench.json')['s18']
    check(bench['timed_frames']>=900 and bench['renderer']=='native' and bench['splats']==model['rows'],
          'invalid performance sample')
    smoke = (FINAL/'selftest.log').read_text()
    check(all(f'selftest s{i:02} ok' in smoke for i in range(1,19)),'incomplete 18-scene smoke test')
    phase_spec = read(FINAL/'phase/ink/manifest.json')
    ticks = [p['tick'] for p in phase_spec['frames']]
    check(ticks==list(range(0,241,30)),'fixed sun samples did not cover a full period')
    frames = sorted((FINAL/'phase/native').glob('f????.png'))
    check(len(frames)==9 and all(np.array_equal(rgb(frames[0]),rgb(p)) for p in frames[1:]),
          'the fixed-sun appearance changed with scene time')
    gate = aperture(pieces)
    result = {'design':geo['design'],'mesh_sha256':digest,'match32':{'s18':hero,**views},
              'camera_edge_margin_xy_px':margins,'stair_path':gate,
              'sun_changed_art_cells':int((delta!=0).sum()),'sun_changed_art_cells_over_32':int((delta>32).sum()),
              'bench':bench,'selftest_scenes':18,'identical_native_sun_samples':ticks}
    (FINAL/'delivery.json').write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n')
    print(json.dumps(result,ensure_ascii=False))


if __name__=='__main__':
    main()
