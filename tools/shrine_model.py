"""Author and validate the editable shrine assembly in Blender from audited CAD."""
from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/'tools'))
from moon_surface import rectangular_samples, triangular_samples
from shrine_spec import APPROVED_SHA, CODE, SCENE, SUN
from wonders_model import (RECEIVER_STANDOFF, direct_bvh, evaluated, geometry_bvh, ink_axes, look,
                           pack, read_audited_cad, solar_vector, verify_assembly)

WORK = ROOT/'records/rock-sakura-shrine'
OUT = WORK/'model'/CODE
ASSETS = ROOT/'scenes/rock-sakura-shrine-data'
SPACING = {'deck':.128,'rock':.109,'moss':.102,'flowers':.115,'roof':.087,
           'tread':.072,'bearing':.097,'trunk':.065,'branch':.060,'detail':.065}


def samples(data, meshes):
    rows, triangles, parts = [], [], []
    offset = 0
    for i,(p,v,f) in enumerate(meshes):
        triangles.append(ink_axes(v[f]))
        role = p['role']; spacing = SPACING.get(role,.085)
        q,n,t,r,left = rectangular_samples(v,f,spacing)
        more = triangular_samples(v,left,spacing)
        q,n,t,r = [np.concatenate((a,b)) for a,b in zip((q,n,t,r),more)]
        # Keep geometric triangles for all visibility rays and Blender inspection.
        if role == 'deck':
            keep = (n[:,2]>-.97) | (q[:,2]>v[:,2].min()+.022)
            q,n,t,r = [a[keep] for a in (q,n,t,r)]
        if len(q) == 0:
            raise ValueError(f"{p['id']}: missing visible surface samples")
        if role in ('rock','deck','flowers'):
            r[:,:2] *= 1.09
        if role == 'tread':
            r[:,0] *= 1.12
        col = np.array(list(bytes.fromhex(data['materials'][p['material']])),dtype=np.float64)
        x,y,z = q.T
        # Material grain is continuous in world space. Real occlusion and rock
        # planes separate the large forms without isolated high-frequency dots.
        if role in ('rock','deck','moss'):
            mark = 3.9*np.sin(x*2.2+y*.9-z*1.65) + 2.1*np.cos(z*2.9-y*2.5)
            if role == 'rock':
                mark += 3.6*np.tanh(2.2*(n[:,2]*.6-n[:,0]))
        elif role == 'flowers':
            mark = 2.7*np.sin(4.6*x-y*2.6+1.8*z) + 2.9*np.cos(2.1*x+3.9*y)
        elif p['material'] == 'bark':
            mark = 5.2*np.sin(13.7*x+9.3*y-z*1.3)
        elif role == 'roof':
            mark = 3.1*np.cos(8.8*y+6.3*z)+1.6*np.sin(11.7*y)
        elif role in ('wood','post'):
            mark = 2.8*np.sin(12.1*x+8.0*y-.7*z)
        else:
            mark = 2.5*np.sin(x*4.8+y*2.3)
        col = np.rint(np.clip(col + mark[:,None],0,255)).astype(np.int32)
        rgb = col[:,0]+256*col[:,1]+65536*col[:,2]
        row = np.column_stack((ink_axes(q),ink_axes(n),ink_axes(t),r,rgb,np.full(len(q),i))).astype('<f4')
        rows.append(row)
        parts.append({**{k:p[k] for k in ('id','object','material','role')},'row':offset,'rows':len(row)})
        offset += len(row)
    return np.concatenate(rows),np.concatenate(triangles),parts


def ray_proof(meshes):
    """Witness actual cliff/torii/eave occluders on the model's own receivers."""
    tree,owner = geometry_bvh(meshes)
    sun = solar_vector(SUN['azimuth'],SUN['altitude'])
    report = {'direction_xyz':sun,'azimuth_altitude_deg':[SUN['azimuth'],SUN['altitude']],
              'program':'fixed spring daylight','witnesses':[],'receivers':{}}
    blockers = set()
    for p,v,f in meshes:
        if p['role'] not in ('tread','rock','flowers','wood') or p['object'] == 'P05':
            continue
        t = v[f]
        n = np.cross(t[:,1]-t[:,0],t[:,2]-t[:,0])
        n /= np.linalg.norm(n,axis=1)[:,None]
        points,normal = t[(n@sun)>.27],n[(n@sun)>.27]
        visible,occluded = 0,0
        for q,face_n in zip(points,normal):
            for bary in ((.34,.33,.33),(.20,.60,.20),(.20,.20,.60),(.62,.17,.21)):
                pt = np.asarray(bary) @ q
                _,_,hit,depth = tree.ray_cast(pt+RECEIVER_STANDOFF*face_n,sun,40.)
                receiver = p['object']
                blocker = None
                if hit is None:
                    visible += 1
                else:
                    blocker = owner[hit]['object']
                    occluded += 1
                tag = (receiver,blocker)
                if receiver in ('P04','P06','P07','P12') and blocker != receiver and tag not in blockers:
                    blockers.add(tag)
                    report['witnesses'].append({'receiver':p['id'],'blocker':owner[hit]['id'] if hit is not None else None,
                        'point_m':pt.round(5).tolist(),'normal':face_n.round(5).tolist(),'ray_m':depth})
        if visible+occluded:
            a = report['receivers'].setdefault(p['object'],{'sunlit':0,'occluded':0})
            a['sunlit'] += visible; a['occluded'] += occluded
    if not any(a['blocker'] is None and a['receiver'].startswith(('P04-','P06-')) for a in report['witnesses']):
        raise ValueError('the approach is entirely dark at the locked sun angle')
    if not any((a['blocker'] or '').startswith(('P02-','P05-','P08-')) and
               a['receiver'].startswith(('P04-','P06-','P07-')) for a in report['witnesses']):
        raise ValueError('no geometry casts a shadow onto the approach or porch')
    return report


def build(data,digest,preview):
    OUT.mkdir(parents=True,exist_ok=True)
    scene,objects = look(data,SUN,digest)
    for p,obj in objects:
        if p['role'] in ('flowers','trunk','branch'):
            for face in obj.data.polygons:
                face.use_smooth = True
    scene.world.name = 'Cool spring fill'
    scene.world.node_tree.nodes.get('Background').inputs[0].default_value = (.37,.48,.67,1.)
    scene.world.node_tree.nodes.get('Background').inputs[1].default_value = .68
    light = next(o for o in scene.objects if o.type == 'LIGHT')
    light.name = 'Spring key from left'
    light.data.name = 'Spring key'
    light.data.energy = 2.65
    light.data.color = (1.,.89,.77)
    light.data.angle = math.radians(1.25)
    scene.render.engine = 'CYCLES'
    scene.cycles.samples = 24
    scene.cycles.use_denoising = True
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(OUT/(CODE+'.blend')),compress=True)
    meshes = list(evaluated(objects))
    proof = ray_proof(meshes)
    (OUT/'sun-proof.json').write_text(json.dumps(proof,indent=2)+'\n')
    rows,tri,parts = samples(data,meshes)
    nodes,triangles,depth = direct_bvh(tri)
    ASSETS.mkdir(parents=True,exist_ok=True)
    model = {'schema':1,'scene':SCENE,'design':CODE,'name':data['name'],'geometry_sha256':digest,
             'concept_sha256':data['concept_sha256'],'camera':data['camera'],'sun':SUN,
             'rows':len(rows),'nodes':len(nodes),'triangles':len(triangles),'depth':depth,'stride':14,
             'parts':parts,'objects':data['objects'],'sizes':data['size_m'],
             'surface_sha256':pack(ASSETS,'surface',rows),'bvh_sha256':pack(ASSETS,'bvh',nodes),
             'triangle_sha256':pack(ASSETS,'triangles',triangles)}
    (ASSETS/'model.json').write_text(json.dumps(model,ensure_ascii=False,separators=(',',':'))+'\n')
    print(CODE,len(rows),'surface rows,',len(triangles),'occluder triangles, BVH depth',depth,flush=True)
    if preview:
        scene.render.filepath = str(OUT/'blender-hero.png')
        bpy.ops.render.render(write_still=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--verify',action='store_true')
    parser.add_argument('--preview',action='store_true')
    args = parser.parse_args(sys.argv[sys.argv.index('--')+1:])
    data,digest = read_audited_cad(WORK/'cad'/CODE)
    if data['scene'] != SCENE or data['design'] != CODE or data['concept_sha256'] != APPROVED_SHA:
        raise ValueError('wrong shrine CAD baseline')
    if args.verify:
        verify_assembly(data,digest,OUT)
    else:
        build(data,digest,args.preview)
