"""Archive verified CAD, editable assembly and real Forward+ previews."""
import argparse
import json
from pathlib import Path
import shutil
from zipfile import ZIP_DEFLATED, ZipFile

from PIL import Image

from legendary_spec import SETS

ROOT=Path(__file__).resolve().parents[1]
WORK=ROOT/'records/legendary-creatures'
FINAL=WORK/'final'
DEST=ROOT/'docs/design/legendary-creatures/production'


def rgb(p, size=None):
    with Image.open(p) as im:
        image=im.convert('RGB')
        return image.resize(size,Image.Resampling.NEAREST) if size else image


def export(number,qa):
    sid,code,*_=SETS[number]
    src=WORK/'cad'/code; blender=WORK/'model'/code
    out=DEST/code; out.mkdir(parents=True,exist_ok=True)
    if qa['mesh_sha256']!=json.loads((src/'verification.json').read_text())['geometry_sha256']:
        raise ValueError('the verified capture does not use this assembly')
    target=out/(code+'-cad.zip')
    temp=out/(code+'-cad.tmp')
    with ZipFile(temp,'w',compression=ZIP_DEFLATED,compresslevel=6) as z:
        for p in sorted(src.rglob('*')):
            if p.is_file():
                z.write(p,p.relative_to(src.parent))
    with ZipFile(temp) as z:
        manifest=json.loads(z.read(f'{code}/manifest.json'))
        if (z.testzip() is not None or sum(n.endswith('.dxf') for n in z.namelist())!=qa['dxf']
            or sum(n.endswith('.svg') for n in z.namelist())!=qa['parts']+2*(qa['objects']+1)
            or any(f"{code}/{p['file']}" not in z.namelist() for p in manifest['parts'])):
            raise ValueError('the CAD package does not contain every drawing')
    temp.replace(target)
    for p in (blender/(code+'.blend'),blender/'model-check.json',src/'verification.json'):
        shutil.copy2(p,out/p.name)
    (out/'delivery.json').write_text(json.dumps(qa,ensure_ascii=False,indent=2)+'\n')

    paths=FINAL/'native'
    rgb(paths/(sid+'.png')).save(out/'hero.webp',lossless=True,method=6)
    rgb(blender/'blender-hero.png').save(out/'blender-hero.webp',lossless=True,method=6)
    sheet=Image.new('RGB',(900,620))
    for i,v in enumerate(('', '-side','-back','-top')):
        sheet.paste(rgb(paths/(sid+v+'.png'),(450,310)),(450*(i%2),310*(i//2)))
    sheet.save(out/'views.webp',lossless=True,method=6)
    loop=FINAL/'cycles'/sid/'native'
    timeline=(67,66,67)
    frames=[]; durations=[]
    for i in range((qa['motion_frames']-1)//2):
        frame=rgb(loop/f'f{2*i:04}.png',(450,310))
        ms=timeline[i%3]
        if frames and frames[-1].tobytes()==frame.tobytes():
            durations[-1]+=ms
        else:
            frames.append(frame); durations.append(ms)
    path=out/'motion.webp'
    frames[0].save(path,save_all=True,append_images=frames[1:],duration=durations,loop=0,lossless=True,method=4)
    with Image.open(path) as check:
        if check.n_frames!=len(frames):
            raise ValueError('lossless animation dropped frames')
        for i in range(check.n_frames):
            check.seek(i)
            if check.convert('RGB').tobytes()!=frames[i].tobytes():
                raise ValueError(f'lossless animation changed art pixels at {i}')
    print(code,qa['parts'],'solids',qa['dxf'],'DXFs',len(frames),'WebP frames',sum(durations),'ms',flush=True)


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('number',choices=SETS)
    args=parser.parse_args()
    verified=json.loads((FINAL/'delivery.json').read_text())
    export(args.number,verified[SETS[args.number][0]])
