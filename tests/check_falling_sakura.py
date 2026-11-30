#!/usr/bin/env python3
"""Verify the isolated s18 petal captures against the no-effect CAD baseline."""
from hashlib import sha256
import json
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SCENE = ROOT/'records/rock-sakura-shrine'
TRIAL = SCENE/'petals'


def read(path):
    return json.loads(path.read_text())


def require(condition, error):
    if not condition:
        raise ValueError(error)


def rgb(path):
    with Image.open(path) as im:
        return np.asarray(im.convert('RGB'))


def main():
    style = read(ROOT/'godot/assets/s18/style.json')
    plan = style.pop('shrinePetals')
    require(style == read(TRIAL/'baseline-style.json'), 'petals altered the base scene style')
    for line in (TRIAL/'baseline.sha256').read_text().splitlines():
        digest,name = line.split(maxsplit=1)
        require(sha256((ROOT/name).read_bytes()).hexdigest()==digest, f'changed baseline asset {name}')
    model = read(ROOT/'scenes/rock-sakura-shrine-data/model.json')
    flower_parts = {p['id'] for p in model['parts'] if p['role']=='flowers'}
    drops = plan['drops']
    require(plan['firstFX']==model['rows'] and all(d['part'] in flower_parts for d in drops),
            'release points do not belong to the CAD blossoms')
    require(any(d['landed'] for d in drops) and all(d['velocity'][1]<0 and d['flight']>0 for d in drops),
            'there are no swept contacts or a petal does not fall')
    views = ['s18','s18-raw','s18-side','s18-back','s18-top']
    for stem in views:
        nofx = rgb(TRIAL/'no-fx'/f'{stem}.png')
        require(np.array_equal(nofx,rgb(SCENE/'final/native'/f'{stem}.png')), f'changed assembly {stem}')
        require(not np.array_equal(nofx,rgb(TRIAL/'native'/f'{stem}.png')), f'no visible effect {stem}')
    # GDGS can resolve the static PLY's overlapping splats in a different
    # order between runs. Check its capture, but compare bytes only in Native.
    require(rgb(TRIAL/'gdgs/s18.png').shape==(620,900,3), 'missing static GDGS view')

    combined = {'s18':read(TRIAL/'compare/scores.json')['s18']['match32'],
                **read(TRIAL/'compare/views/scores.json')}
    scores = read(TRIAL/'cycle/compare/scores.json')
    require(min(combined.values())>=.95 and scores['worst']['match32']>=.95,'Ink/Godot match32 below .95')
    ticks = list(range(plan['cycle']+1))
    require([x['tick'] for x in scores['frames']]==ticks,'incomplete loop comparison')
    seq = TRIAL/'cycle/native'
    frames = read(seq/'manifest.json')['frames']
    require([x['tick'] for x in frames]==ticks,'incomplete loop capture')
    require(np.array_equal(rgb(seq/frames[0]['file']),rgb(seq/frames[-1]['file'])), 'visible jump at loop seam')
    backdrop = rgb(TRIAL/'no-fx/s18.png')[1::2,1::2]
    occupied = np.zeros(backdrop.shape[:2],dtype=bool)
    motion = []
    for frame in frames:
        diff = np.any(rgb(seq/frame['file'])[1::2,1::2]!=backdrop,axis=2)
        motion.append(int(diff.sum()))
        occupied |= diff
    require(max(motion)>0 and occupied.sum()>max(motion),'the effect is not visibly moving')

    smoking = (TRIAL/'selftest.log').read_text()
    require(all(f'selftest s{k:02} ok' in smoking for k in range(1,19)), 'incomplete renderer switch smoke test')
    bench = read(TRIAL/'bench.json')['s18']
    bench_off = read(TRIAL/'bench-no-fx.json')['s18']
    require(all(b['timed_frames']>=900 and b['renderer']=='native' for b in (bench,bench_off)),
            'incomplete Forward+ performance run')
    result = {'cycle_ticks':plan['cycle'],'captures':len(ticks),'drops':len(drops),
              'source_parts':len({d['part'] for d in drops}),'contacts':sum(d['landed'] for d in drops),
              'views_match32':combined,'cycle_minimum':scores['worst'],
              'unchanged_nofx_views':views,'identical_loop_boundary':True,'gdgs_capture':True,
              'art_cells_changed_per_frame':[min(motion),max(motion)],'art_cells_in_motion_envelope':int(occupied.sum()),
              'selftest_scenes':18,'bench':bench,'bench_no_fx':bench_off}
    (TRIAL/'report.json').write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n')
    print(json.dumps(result,ensure_ascii=False))


if __name__=='__main__':
    main()
