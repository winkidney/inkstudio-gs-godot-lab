"""Editable Blender assembly and surface tables derived from verified CAD."""
import argparse
import json
from pathlib import Path
import sys

import bpy
import numpy as np

sys.dont_write_bytecode=True
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
from legendary_spec import DAYLIGHT, MOTION_TAGS, SETS
from moon_surface import rectangular_samples, triangular_samples
from wonders_model import (direct_bvh, evaluated, ink_axes, look, pack, read_audited_cad,
                           verify_assembly)

WORK=ROOT/'records/legendary-creatures'
ASSETS=ROOT/'scenes/legendary-data'
SPACING={
    'platform':.126,'rock':.100,'cloud':.134,'whale':.097,'flipper':.080,'fluke':.078,
    'dragon_breath':.091,'creature_stock':.095,'hearth_wall':.098,'coal':.073,
    'spider_body':.086,'spider_leg':.084,'silk':.057,'silk_anchor':.069,
}


def pigment(c, p, q, n):
    x,y,z=q.T
    role=p['role']
    if p['material']=='moonstone':
        # Stable, broad opal cells painted into the material, not a texture of dots.
        sw= .5+.5*np.cos(2.95*x-2.22*y+1.64*z)*np.cos(1.88*y+1.16*z)
        band=.5+.5*np.sin(1.77*x+1.32*y-2.22*z)
        return c + sw[:,None]*[13,-1,-6]+band[:,None]*[-9,20,15]+n[:,2,None]*5.
    if p['material']=='navy':
        a=4.4*np.cos(1.4*x+.87*y-1.02*z)+3.2*np.sin(2.12*z+.82*x)
    elif role in ('platform','rock','hearth_wall'):
        a=4.2*np.sin(1.7*x+.92*y+1.28*z)+3.1*np.cos(1.66*y-1.44*z)
    elif role=='cloud':
        a=2.8*np.cos(1.8*y+1.4*x)+2.2*np.sin(2.4*z-x)
    else:
        a=2.7*np.cos(1.9*x+1.8*y+1.7*z)+1.7*np.sin(3.02*z+y)
    return c+a[:,None]


def surface(data, meshes):
    rows, triangles, index = [], [], []
    offset=0
    for k,(part,v,f) in enumerate(meshes):
        role=part['role']
        triangles.append(ink_axes(v[f]))
        step=SPACING.get(role,.085)
        q,n,t,r,left=rectangular_samples(v,f,step)
        more=triangular_samples(v,left,step)
        q,n,t,r=[np.concatenate((a,b)) for a,b in zip((q,n,t,r),more)]
        if role=='platform':
            keep=(q[:,2]>.078)|(n[:,2]>-.9)
            q,n,t,r=[a[keep] for a in (q,n,t,r)]
        elif part['name'] in ('navy_dorsal_cast','ventral_shell'):
            # The two CAD halves share an exactly closed interior interface.
            # Skip the long, buried cap, but retain every external curved face.
            internal=n[:,2]<-.91 if part['name']=='navy_dorsal_cast' else n[:,2]>.91
            center=np.interp(q[:,0],[-5.4,-4.53,-3.57,-2.55,-1.31,.08,1.34,2.47,3.45,4.19,4.61],
                             [5.36,5.31,5.21,5.02,4.90,4.91,5.05,5.27,5.58,6.01,6.22])
            keep=~(internal & (abs(q[:,2]-center)<.075))
            q,n,t,r=[a[keep] for a in (q,n,t,r)]
        if not len(q):
            raise ValueError(f"{part['id']} has no exterior samples")
        if role in ('rock','platform','cloud','whale','flipper','fluke','spider_body'):
            r[:,:2]*=1.095
        base=np.array(list(bytes.fromhex(data['materials'][part['material']])),dtype=float)
        col=np.rint(np.clip(pigment(base,part,q,n),0,255)).astype(np.int32)
        packed=col[:,0]+256*col[:,1]+65536*col[:,2]
        a=np.column_stack((ink_axes(q),ink_axes(n),ink_axes(t),r,packed,np.full(len(q),k)))
        rows.append(a.astype('<f4'))
        index.append({**{key:part[key] for key in ('id','object','material','role')},
                      'row':offset,'rows':len(a),'motion_tag':MOTION_TAGS.get(role,0)})
        offset+=len(a)
    return np.concatenate(rows),np.concatenate(triangles),index


def materials_and_stage(scene, objects, number):
    light=next(o.data for o in scene.objects if o.type=='LIGHT')
    light.energy=2.45
    light.color=(1.0,.89,.81) if number!='07' else (.82,.89,1.)
    backdrop=scene.world.node_tree.nodes.get('Background')
    fill={'03':(.39,.36,.48,1.),'05':(.42,.36,.37,1.),'07':(.29,.36,.51,1.)}
    backdrop.inputs[0].default_value=fill[number]
    backdrop.inputs[1].default_value=.67
    for p,obj in objects:
        if p['role'] in ('whale','flipper','fluke','cloud','silk') or p['material']=='moonstone':
            for f in obj.data.polygons:
                f.use_smooth=True
        if p['material'] in ('core','coal'):
            mat=obj.data.materials[0]
            sh=mat.node_tree.nodes.get('Principled BSDF')
            sh.inputs['Emission Color'].default_value=mat.diffuse_color
            sh.inputs['Emission Strength'].default_value=1.4 if p['role']=='coal' else .15
    if number=='05':
        fire=bpy.data.lights.new('Coal bed point source','POINT')
        fire.energy=155.
        fire.color=(1.,.34,.09)
        fire.shadow_soft_size=.49
        instance=bpy.data.objects.new('Hearth at rest',fire)
        scene.collection.objects.link(instance); instance.location=(2.13,-1.25,1.14)
    if number=='07':
        sh=bpy.data.materials['moonstone'].node_tree.nodes.get('Principled BSDF')
        sh.inputs['Roughness'].default_value=.32
        sh.inputs['Coat Weight'].default_value=.32


def build(number,data,digest,out,preview):
    out.mkdir(parents=True,exist_ok=True)
    sid,code,_,_,_,_=SETS[number]
    az,alt=DAYLIGHT[number]
    sun={'azimuth':az,'altitude':alt,'azimuth_sweep':0.,'altitude_sweep':0.,'period':240,'hz':30,'hero_tick':0}
    scene,objects=look(data,sun,digest)
    materials_and_stage(scene,objects,number)
    scene['candidate_number']=number
    scene['animation_contract']='hero rest pose, separate Ink and Godot runtime program'
    scene.render.engine='CYCLES'
    scene.cycles.samples=24
    scene.cycles.use_denoising=True
    bpy.context.preferences.filepaths.save_version=0
    bpy.ops.wm.save_as_mainfile(filepath=str(out/(code+'.blend')),compress=True)

    rows,tri,parts=surface(data,list(evaluated(objects)))
    nodes,occluders,depth=direct_bvh(tri)
    target=ASSETS/sid; target.mkdir(parents=True,exist_ok=True)
    model={'schema':1,'scene':sid,'design':code,'name':data['name'],'geometry_sha256':digest,
           'concept_sha256':data['concept_sha256'],'camera':data['camera'],'sun':sun,
           'rows':len(rows),'nodes':len(nodes),'triangles':len(occluders),'depth':depth,'stride':14,
           'parts':parts,'objects':data['objects'],'sizes':data['size_m'],
           'surface_sha256':pack(target,'surface',rows),'bvh_sha256':pack(target,'bvh',nodes),
           'triangle_sha256':pack(target,'triangles',occluders)}
    (target/'model.json').write_text(json.dumps(model,ensure_ascii=False,separators=(',',':'))+'\n')
    print(code,'surfaces',len(rows),'occluders',len(occluders),'depth',depth,flush=True)
    if preview:
        scene.render.filepath=str(out/'blender-hero.png')
        bpy.ops.render.render(write_still=True)


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('number',choices=SETS)
    parser.add_argument('--preview',action='store_true')
    parser.add_argument('--verify',action='store_true')
    args=parser.parse_args(sys.argv[sys.argv.index('--')+1:])
    sid,code,_,_,_,view_sha=SETS[args.number]
    data,digest=read_audited_cad(WORK/'cad'/code)
    if data['scene']!=sid or data['design']!=code or data['concept_sha256']!=view_sha:
        raise ValueError('wrong assembly or concept baseline')
    out=WORK/'model'/code
    if args.verify: verify_assembly(data,digest,out)
    else: build(args.number,data,digest,out,args.preview)
