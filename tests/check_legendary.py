"""Verify CAD, Blender and separate Ink/Forward+ capture evidence scene by scene."""
import argparse
import gzip
from hashlib import sha256
import json
from pathlib import Path

import numpy as np
from PIL import Image

ROOT=Path(__file__).resolve().parents[1]
WORK=ROOT/'records/legendary-creatures'
FINAL=WORK/'final'
SCENES={'s19':'03','s20':'05','s21':'07'}


def read(p):
    return json.loads(p.read_text())


def check(p,msg):
    if not p:
        raise ValueError(msg)


def rgb(p):
    with Image.open(p) as im:
        return np.asarray(im.convert('RGB'))


def triangles(pieces):
    return np.concatenate([np.asarray(p['v'])[p['f']] for p in pieces])


def intersects(t,u,v,a,b,axis):
    o=t[:,0]; p=t[:,1]-o; q=t[:,2]-o
    det=p[:,a]*q[:,b]-p[:,b]*q[:,a]
    good=np.abs(det)>1e-11
    den=np.where(good,det,1.)
    w=u-o[:,a]; h=v-o[:,b]
    s=(w*q[:,b]-h*q[:,a])/den; k=(p[:,a]*h-p[:,b]*w)/den
    m=good&(s>=-1e-8)&(k>=-1e-8)&(s+k<=1.+1e-8)
    return m,(o[:,axis]+p[:,axis]*s+q[:,axis]*k)[m]


def construction(number,geo,table):
    parts=geo['parts']
    if number=='03':
        actor=[p for p in parts if p['role'] in ('whale','flipper','fluke')]
        sea=[p for p in parts if p not in actor]
        clearance=min(v[2] for p in actor for v in p['v'])-max(v[2] for p in sea for v in p['v'])
        names={p['name'] for p in actor}
        check({'left_flipper','right_flipper','left_fluke','right_fluke'}<=names
              and clearance>.40,'whale has a missing fin or sweeps the cliffs')
        return {'left_right_fin_and_tail':True,'rest_clearance_m':clearance}
    if number=='05':
        t=triangles(parts)
        roles=np.concatenate([np.repeat(p['role'],len(p['f'])) for p in parts])
        direct=[]
        for x in np.linspace(1.63,2.60,13):
            for z in np.linspace(1.14,1.57,9):
                m,y=intersects(t,x,z,0,2,1)
                if len(y) and roles[m][np.argmin(y)]=='coal':
                    direct.append([float(x),float(z)])
        # A front ray first meets a coal solid inside the aperture, not a
        # dark blocking wall or a luminous sticker on the front of the kiln.
        check(len(direct)>5,'no visible open route to the coalbed')
        gain=table[:,16]; tag=table[:,15]
        receivers=int((gain>.1).sum()); skin=int(((gain>.05)&(tag==4)).sum())
        check(receivers>40 and skin>10,'the aperture fails to light the creature')
        return {'clear_front_coal_rays':len(direct),'warm_receivers':receivers,
                'warm_chest_and_neck_rows':skin,'first_open_xz_m':direct[0]}
    if number=='07':
        crags=triangles([p for p in parts if p['object']=='P02'])
        tips=[p for p in parts if p['name']=='pointed_tarsus']
        check(len(tips)==8 and len({p['object'] for p in tips})==8,'the eight leg assemblies are not distinct')
        contact={}
        for p in tips:
            x,y,z=np.asarray(p['v'][-8:]).mean(0)
            _,levels=intersects(crags,x,y,0,1,2)
            check(len(levels)>0,f'{p["id"]}: missing rock seat')
            above=float(levels.max()-z)
            check(-.009<=above<=.137,f'{p["id"]}: suspended or buried foot ({above:.3f} m)')
            contact[p['object']]=above
        spans=[p for p in parts if p['name']=='continuous_silk']
        check(len(spans)==3,'three separate silk solids are required')
        ends=[]
        for p in spans:
            for ring in (p['v'][:8],p['v'][-8:]):
                x,y,z=np.asarray(ring).mean(0)
                _,levels=intersects(crags,x,y,0,1,2)
                check(len(levels) and 0.015<levels.max()-z<.36,'a silk endpoint is detached from its crag')
                check(abs(x)>=3.90,'a silk anchor moves with the middle span')
                ends.append(float(levels.max()-z))
        return {'feet_into_seats_m':contact,'silk_anchors_embedded_m':ends}
    raise ValueError(number)


def camera_margin(geo,cameras):
    points=np.concatenate([p['v'] for p in geo['parts']])[:,[0,2,1]]*[1,1,-1]
    result={}
    for key,c in cameras.items():
        target=np.array(c['target']); back=np.array(c['eye'])-target
        back/=np.linalg.norm(back)
        up=np.array(c['up']); right=np.cross(up,back)
        xy=(points-target)@np.stack([right,up]).T
        extent=c['size']*.5*np.array([900/620,1])
        px=float(np.min((1-np.abs(xy/extent).max(0))*np.array([900,620])/2))
        check(c['ortho'] and px>0.,f'{key}: CAD outside capture ({px:.2f}px)')
        result[key]=px
    return result


def one(sid,number):
    code=f'L{number}-A01'; cad=WORK/'cad'/code
    spec=ROOT/'scenes/legendary-data'/sid
    runtime=ROOT/'godot/assets'/sid
    asset=read(spec/'model.json'); style=read(runtime/'style.json')
    raw=(cad/'mesh.json').read_bytes(); digest=sha256(raw).hexdigest()
    geo=json.loads(raw)
    source=ROOT/'docs/design/legendary-creatures/concepts/r02'/geo['concept']
    check(sha256(source.read_bytes()).hexdigest()==geo['concept_sha256']==asset['concept_sha256'],
          f'{sid}: concept source mismatch')
    cad_check=read(cad/'verification.json')
    model_check=read(WORK/'model'/code/'model-check.json')
    check(all(r['geometry_sha256']==digest for r in (asset,cad_check,model_check,style['wonderSun'])),
          f'{sid}: source digest mismatch')
    parts=[p['id'] for p in geo['parts']]
    check(parts==[p['id'] for p in asset['parts']] and len(set(parts))==model_check['verified_ids']==
          cad_check['parts']==cad_check['closed_solids'],'an assembly ID is missing or differs')
    check(sum(1 for _ in cad.rglob('*.dxf'))==cad_check['dxf_audited'] and cad_check['dxf_errors']==0,
          'incomplete DXF roundtrip')
    check(max(cad_check['max_roundtrip_mm'],model_check['max_coordinate_difference_mm'])<=.01,
          'CAD and Blender registration differs by more than .01 mm')
    for name,hash_name,count,stride in (('surface','surface',asset['rows'],14),('bvh','bvh',asset['nodes'],8),
                                        ('triangles','triangle',asset['triangles'],12)):
        data=gzip.decompress((spec/f'{name}.f32.gz').read_bytes())
        check(len(data)==4*stride*count and sha256(data).hexdigest()==asset[f'{hash_name}_sha256'],
              f'{sid}: wrong packed {name}')
    table=np.fromfile(runtime/'native.bin',dtype='<f4').reshape(-1,17)
    check(len(table)==asset['rows'] and np.array_equal(table[:,14],np.arange(1,len(table)+1)),
          'runtime moved a geometry ray to a different sample')
    for p in asset['parts']:
        check(p['rows']>0 and np.all(table[p['row']:p['row']+p['rows'],15]==p['motion_tag']),
              'native tag rows do not match their Blender part')
    proof=construction(number,geo,table)
    hero=read(FINAL/'compare/scores.json')[sid]['match32']
    views={k:v for k,v in read(FINAL/'compare/views/scores.json').items() if k.startswith(sid+'-')}
    check(set(views)=={sid+'-'+v for v in ('side','back','top')} and min(hero,*views.values())>=.95,
          f'{sid}: four-view contrast check failed')
    cameras={'hero':style['camera'],**{v['stem']:v['camera'] for v in read(FINAL/'native/views.json')['views'] if v['scene']==sid}}
    margin=camera_margin(geo,cameras)
    loop=FINAL/'cycles'/sid
    compare=read(loop/'compare'/'scores.json')
    clock=style['legendaryMotion']; period=clock['period']
    check([f['tick'] for f in compare['frames']]==list(range(period+1))
          and compare['worst']['match32']>=.95,'not every motion tick meets the render gate')
    def image(at,name='native'):
        return rgb(loop/name/f'f{at:04}.png')
    base=image(0)
    check(np.array_equal(base,image(period)),'loop boundary changes the visible scene')
    disabled=image(1,'no-fx')
    check(np.array_equal(base,disabled),'disabled motion differs from the rest pose')
    changed=int(np.any(image(period//2)[1::2,1::2]!=disabled[1::2,1::2],axis=2).sum())
    check(changed>60,'the scene did not visibly change when the motion was enabled')
    bench=read(FINAL/'bench.json')[sid]
    check(bench['timed_frames']>=900 and bench['renderer']=='native' and bench['fps']>0.,
          'incomplete measurement of the production viewport')
    return {'id':code,'mesh_sha256':digest,'parts':len(parts),'objects':cad_check['objects'],
            'dxf':cad_check['dxf_audited'],'max_blender_error_mm':model_check['max_coordinate_difference_mm'],
            'match32':{sid:hero,**views},'camera_margin_px':margin,'motion_minimum':compare['worst'],
            'motion_frames':len(compare['frames']),'changed_art_cells':changed,'geometry_probes':proof,'bench':bench}


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('scenes',nargs='*',metavar='scene')
    a=p.parse_args()
    if set(a.scenes)-SCENES.keys():
        p.error('unknown legendary scene')
    result={sid:one(sid,SCENES[sid]) for sid in (a.scenes or SCENES)}
    (FINAL/'delivery.json').write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n')
    print(json.dumps(result,ensure_ascii=False))
