#!/usr/bin/env python3
"""Parallel, independent 241-frame Ink reference for s16 and s17."""
from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
import json
from pathlib import Path
import shutil
import subprocess

ROOT=Path(__file__).resolve().parents[1]
SCENES={'s16':'scenes/rome-colosseum.js','s17':'scenes/kukulcan.js'}


def render(item):
    scene,out,start,last=item
    target=out/f'chunk-{start:03}'; target.mkdir(parents=True,exist_ok=True)
    with (target/'ink.log').open('w') as log:
        subprocess.run(['node','tools/ink-frames.cjs',SCENES[scene],str(target),
            '--scene',scene,'--t',format(start/30,'.13g'),'--fps','30','--frames',str(last-start)],
            cwd=ROOT,stdout=log,stderr=subprocess.STDOUT,check=True)
    print(scene,start,last-1,flush=True)
    return scene,target


def merge(scene,root,dirs):
    output=root/scene/'ink'; output.mkdir(parents=True,exist_ok=True)
    head=None; frames=[]
    for part in sorted(dirs):
        data=json.loads((part/'manifest.json').read_text())
        items=data.pop('frames')
        if head is None:
            head=data
        if data!=head:
            raise ValueError(f'Inconsistent Ink manifests for {scene}')
        for frame in items:
            tick=frame['tick']
            if tick!=len(frames):
                raise ValueError(f'Missing or repeated tick for {scene}: {tick}')
            name=f'f{tick:04}.ppm'
            shutil.copyfile(part/frame['file'],output/name)
            frames.append({**frame,'file':name})
    if len(frames)!=241 or head is None:
        raise ValueError('Missing phases in full 8 second cycle')
    same=sha256((output/frames[0]['file']).read_bytes()).digest()==sha256((output/frames[-1]['file']).read_bytes()).digest()
    if not same:
        raise ValueError(f'{scene} Ink did not return to its first frame')
    (output/'manifest.json').write_text(json.dumps({**head,'frames':frames})+'\n')


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('out',type=Path)
    p.add_argument('--jobs',type=int,default=6,choices=range(1,13))
    p.add_argument('--only',choices=SCENES)
    a=p.parse_args()
    chosen=[a.only] if a.only else ['s16','s17']
    paths={s:[] for s in chosen}
    tasks=[(s,a.out/s/'source',i,min(241,i+30)) for s in chosen for i in range(0,241,30)]
    with ThreadPoolExecutor(max_workers=a.jobs) as ex:
        for scene,folder in ex.map(render,tasks):
            paths[scene].append(folder)
    for scene,folders in paths.items():
        merge(scene,a.out,folders)
