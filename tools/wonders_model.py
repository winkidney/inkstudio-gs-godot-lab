"""Blender 5.2 background authoring/verification of the frozen wonder assemblies."""
from __future__ import annotations

import argparse
from hashlib import sha256
import gzip
import json
import math
from pathlib import Path
import sys

import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree
import numpy as np

sys.dont_write_bytecode = True
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
from moon_surface import rectangular_samples, triangular_samples
from kukulcan_solar import director_path

RECEIVER_STANDOFF=.002
PERIOD=240
TWO_PI=2*math.pi
DESIGNS={'s16':'W01-A01','s17':'W02-A02'}
SURVEY=ROOT/'docs/design/world-wonders/production/W02-A02/survey-profile.json'


def record_root(scene):
    return ROOT/'records/world-wonders'/('final-s17' if scene=='s17' else '')


def load_cad(scene):
    return read_audited_cad(record_root(scene)/'cad'/DESIGNS[scene])


def read_audited_cad(work):
    b=(work/'mesh.json').read_bytes(); data=json.loads(b)
    proof=json.loads((work/'verification.json').read_text())
    if proof['geometry_sha256']!=sha256(b).hexdigest() or proof['dxf_errors'] or proof['max_roundtrip_mm']>.01:
        raise ValueError('the current CAD source has not passed the DXF roundtrip')
    return data,proof['geometry_sha256']


def geometry_bvh(parts):
    vertices,faces,owner=[],[],[]
    for p,v,f in parts:
        off=len(vertices); vertices.extend(v.tolist())
        faces.extend((f+off).tolist()); owner.extend([p]*len(f))
    return BVHTree.FromPolygons(vertices,faces,all_triangles=True),owner


def solar_vector(az,alt):
    a,e=math.radians(az),math.radians(alt)
    return (math.sin(a)*math.cos(e),-math.cos(a)*math.cos(e),math.sin(e))


def light_line(bvh,points,n,s):
    return np.array([bvh.ray_cast(p+RECEIVER_STANDOFF*n,s,40.)[0] is None for p in points])


def bright_runs(values,min_len=2,edge_margin=2):
    spans=np.flatnonzero(np.diff(np.r_[False,values,False]))
    return [(a,b) for a,b in zip(spans[::2],spans[1::2]) if
            b-a>=min_len and a>=edge_margin and b<=len(values)-edge_margin]


def proof_lines(data):
    if data['scene']=='s16':
        def points(a):
            t=math.radians(a); sx,sy=math.sin(t),-math.cos(t)
            for band in (.55,.96,1.36,1.70,2.02,2.29,2.47):
                r=math.sqrt(2.85**2-band**2); u=np.linspace(-r,r,140)
                yield np.column_stack((sx*band-sy*u,sy*band+sx*u,np.full(len(u),.435))), np.array([0,0,1.])
        return points
    p=next(p for p in data['parts'] if p['role']=='serpent_receiver')
    w=np.asarray(p['v']); w=w[len(w)//2:]
    f=np.linalg.lstsq(np.c_[w[:,1:],np.ones(len(w))],w[:,0],rcond=None)[0]
    n=np.array([1.,-f[0],-f[1]]); n/=np.linalg.norm(n)
    y0,y1=w[:,1].min(),w[:,1].max()
    lower=[w[np.isclose(w[:,1],y),2].min() for y in (y0,y1)]
    upper=[w[np.isclose(w[:,1],y),2].max() for y in (y0,y1)]
    p=np.linspace(.019,.974,280)
    y=y0+(y1-y0)*p
    lo=lower[0]+(lower[1]-lower[0])*p; hi=upper[0]+(upper[1]-upper[0])*p
    def points(_az):
        depths=(.017,.021,.025,.032,.041,.055,.072,.095,.12,.15,.19,.23,.31)
        for offset in depths:
            z=np.maximum(lo+.009,hi-offset)
            x=f[0]*y+f[1]*z+f[2]
            yield np.column_stack((x,y,z)),n
    return points


def find_sun(data,parts):
    bvh,owners=geometry_bvh(parts); points=proof_lines(data)
    rome=data['scene']=='s16'; min_runs=3 if rome else 5
    if rome:
        config=((-57.,17.),range(-83,-35,2),range(10,29), (13.,-5.))
    else:
        survey=json.loads(SURVEY.read_text())
        sun=survey['regression_sun']
        def direction(name):
            position=sun[name]
            return ((survey['north_axis_true_deg']-position['true_azimuth_deg'])%360,
                    position['altitude_deg'])
        a,e=direction('start'); b,f=direction('mid')
        # An 8 s witness for the legacy conformance pipeline, not the director's edit.
        config=((a,e),(a,),(e,),(b-a,f-e))
    center,azimuths,altitudes,sweep=config
    camera=data['camera']
    view=solar_vector(camera['yaw_deg'],camera['pitch_deg'])
    best=None
    # Favour an actual visible strip with enough distinct apertures/shadow wedges.
    for a in azimuths:
        sections=[(line,n,light_line(bvh,line,n,view)) for line,n in points(a)]
        for e in altitudes:
            s=solar_vector(a,e)
            for line,normal,visible in sections:
                lit=light_line(bvh,line,normal,s)
                spans=bright_runs(lit & visible,3,3)
                if visible.mean()<.67:
                    continue
                if not spans or not (.12 < lit.mean() < .87):
                    continue
                run_count=len(spans)
                score=(min(run_count,min_runs+1), -abs(lit.mean()-.5),
                       -abs(a-center[0])-1.5*abs(e-center[1]))
                if best is None or score>best[0]:
                    best=(score,a,e,line,normal,lit,visible,spans)
    if best is None or len(best[-1])<min_runs:
        raise ValueError(f"{data['design']} has insufficient real shadow crossings: {None if best is None else best[0]}")
    _,a,e,line,normal,lit,visible,spans=best; source=solar_vector(a,e)
    samples=[]
    indices=sorted({k for lo,hi in spans for k in (lo-1,(lo+hi)//2)})
    for i in indices:
        p=line[i]; hit=bvh.ray_cast(p+normal*RECEIVER_STANDOFF,source,40.)
        samples.append({'at':p.tolist(),'normal':normal.tolist(),'lit':bool(lit[i]),
                        'blocker':None if hit[0] is None else owners[hit[2]]['id']})
    plus=light_line(bvh,line,normal,solar_vector(a+sweep[0],e+sweep[1]))
    if np.count_nonzero(lit!=plus)<4:
        raise ValueError('sun swept no part of the hero receiver')
    return {'azimuth':a,'altitude':e,'azimuth_sweep':sweep[0],'altitude_sweep':sweep[1],
            'period':PERIOD,'hz':30,'hero_tick':0,'min_crossings':min_runs,
            'crossings':len(spans),'line_m':line.tolist(),'normal':normal.tolist(),
            'hero_visibility':lit.astype(int).tolist(),'mid_visibility':plus.astype(int).tolist(),
            'from_hero_camera':visible.astype(int).tolist(),'sun_standoff_m':RECEIVER_STANDOFF,'probes':samples}


def ink_axes(v):
    return v[..., [0,2,1]] * np.array([1.,1.,-1.])


def direct_bvh(tris):
    mn=tris.min(1); mx=tris.max(1); centers=(mn+mx)*.5
    nodes=[]; triangles=[]; max_depth=0
    def build(ids,depth):
        nonlocal max_depth
        max_depth=max(max_depth,depth)
        i=len(nodes); nodes.append(None)
        lo=mn[ids].min(0); hi=mx[ids].max(0)
        if len(ids)<=8:
            a=len(triangles); b=len(ids)
            triangles.extend(tris[ids])
        else:
            dim=np.ptp(centers[ids],axis=0).argmax()
            ids=ids[np.argsort(centers[ids,dim],kind='stable')]; mid=len(ids)//2
            a=-1-build(ids[:mid],depth+1); b=build(ids[mid:],depth+1)
        nodes[i]=[*lo,a,*hi,b]
        return i
    build(np.arange(len(tris)),1)
    if max_depth>=31:
        raise ValueError('CAD BVH exceeds the bounded shader traversal stack')
    tri=np.asarray(triangles)
    packed=np.zeros((len(tri),12),dtype='<f4')
    packed[:,:3]=tri[:,0]; packed[:,4:7]=tri[:,1]-tri[:,0]; packed[:,8:11]=tri[:,2]-tri[:,0]
    return np.asarray(nodes,dtype='<f4'),packed,max_depth


def to_linear(x):
    u=x/255
    return u/12.92 if u<=.04045 else ((u+.055)/1.055)**2.4


def look(data,hero,mesh_sha):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene=bpy.context.scene
    scene.unit_settings.system='METRIC'
    mats={}
    for name,color in data['materials'].items():
        m=bpy.data.materials.new(name); rgb=[to_linear(x) for x in bytes.fromhex(color)]
        m.diffuse_color=(*rgb,1.)
        m.use_nodes=True
        p=m.node_tree.nodes.get('Principled BSDF'); p.inputs['Base Color'].default_value=(*rgb,1.)
        p.inputs['Roughness'].default_value=.85; mats[name]=m
    groups={}
    for ident,g in data['objects'].items():
        c=bpy.data.collections.new(f"{ident} · {g['name']}"); groups[ident]=c; scene.collection.children.link(c)
    result=[]
    for p in data['parts']:
        v=np.asarray(p['v'],dtype=np.float64); f=np.asarray(p['f'],dtype=np.int32)
        lo=v.min(0); hi=v.max(0); center=(lo+hi)/2; center[2]=lo[2]
        m=bpy.data.meshes.new(f"{p['id']} mesh"); m.from_pydata((v-center).tolist(),[],f.tolist()); m.update()
        obj=bpy.data.objects.new(f"{p['id']} · {p['name']}",m)
        groups[p['object']].objects.link(obj); obj.location=center
        for k,vv in [('cad_id',p['id']),('cad_object',p['object']),('role',p['role']),('source_sha256',mesh_sha)]:
            obj[k]=vv
        m.materials.append(mats[p['material']]); result.append((p,obj))
        if p['bevel_m']>=.003 and len(f)<160 and p['role']!='arcade':
            mod=obj.modifiers.new('Cut-stone arris · not a separate part','BEVEL')
            mod.width=p['bevel_m']; mod.segments=1; mod.limit_method='ANGLE'; mod.angle_limit=.35
    stage=bpy.data.collections.new('Review camera and sun'); scene.collection.children.link(stage)
    camera=bpy.data.objects.new('Hero orthographic',bpy.data.cameras.new('Hero')); stage.objects.link(camera)
    spec=data['camera']; y,p=math.radians(spec['yaw_deg']),math.radians(spec['pitch_deg']); distance=spec['distance']
    target=Vector((0.,0.,spec['target_y']))
    camera.location=target+Vector((math.sin(y)*math.cos(p),-math.cos(y)*math.cos(p),math.sin(p)))*distance
    camera.rotation_euler=(target-camera.location).to_track_quat('-Z','Y').to_euler()
    camera.data.type='ORTHO'; camera.data.ortho_scale=spec['size']*900/620; scene.camera=camera
    sun=bpy.data.objects.new('Sun at hero tick',bpy.data.lights.new('Setting sun','SUN')); stage.objects.link(sun)
    direction=Vector(solar_vector(hero['azimuth'],hero['altitude']))
    sun.rotation_euler=(-direction).to_track_quat('-Z','Y').to_euler(); sun.data.energy=2.7
    sun.data.color=(1.,.823,.610); sun.data.angle=math.radians(.55)
    scene.world=bpy.data.worlds.new('Quiet dusk')
    scene.world.use_nodes=True
    node=scene.world.node_tree.nodes.get('Background'); node.inputs[0].default_value=(.232,.315,.47,1.)
    node.inputs[1].default_value=.38*hero.get('ambient_scale',1.)
    scene['baseline']=data['design']; scene['cad_mesh_sha256']=mesh_sha
    scene['concept_sha256']=data['concept_sha256']; scene['units_contract']='CAD mm, Blender m, +Z up'
    scene['hero_sun_azimuth_altitude']=(hero['azimuth'],hero['altitude'])
    scene.render.resolution_x=900; scene.render.resolution_y=620; scene.render.resolution_percentage=100
    scene.view_settings.view_transform='AgX'
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type=='VIEW_3D':
                area.spaces.active.region_3d.view_perspective='CAMERA'
                area.spaces.active.shading.color_type='MATERIAL'
    return scene,result


def evaluated(parts):
    dg=bpy.context.evaluated_depsgraph_get()
    for p,obj in parts:
        q=obj.evaluated_get(dg); m=q.to_mesh(); m.calc_loop_triangles()
        try:
            v=np.empty((len(m.vertices),3),dtype=np.float32)
            m.vertices.foreach_get('co',v.ravel()); v=(v.astype(np.float64)+np.asarray(q.location))
            f=np.array([f.vertices[:] for f in m.loop_triangles],dtype=np.int32)
            area=np.linalg.norm(np.cross(v[f[:,1]]-v[f[:,0]],v[f[:,2]]-v[f[:,0]]),axis=1)
            yield p,v,f[area>1.e-10]
        finally:
            q.to_mesh_clear()


def sample_mesh(data,parts):
    surfs=[]; triangles=[]; packed=[]; stat={}
    row=0
    pyramid=data['scene']=='s17'
    for i,(p,v,f) in enumerate(parts):
        triangles.append(ink_axes(v[f]))
        spacing=.091 if data['scene']=='s16' else .088
        if p['role']=='serpent_receiver': spacing=.034
        if p['role']=='stairs' and pyramid: spacing=.075
        if p['role']=='serpent': spacing=.052
        q,n,t,r,left=rectangular_samples(v,f,spacing)
        qq,nn,tt,rr=triangular_samples(v,left,spacing)
        q,n,t,r=[np.concatenate((a,b)) for a,b in zip((q,n,t,r),(qq,nn,tt,rr))]
        keep=q[:,2]>.015
        if p['name']=='lower_foundation':
            keep &= (n[:,2]<.60)|(np.hypot(q[:,0]/1.2,q[:,1])>4.98)
        if p['role']=='arcade' and ('pier' in p['name'] or 'voussoir' in p['name'] or 'spandrel' in p['name']):
            rr=np.hypot(q[:,0]/1.2,q[:,1]); theta=np.arctan2(q[:,1],q[:,0]/1.2)
            arc=2*math.pi/32; bay=int(p['name'][:2]); mid=bay*arc
            u=(theta-mid+math.pi)%(2*math.pi)-math.pi
            exterior=(rr<4.025)|(rr>4.764)
            terminal=bay in (4,15,16,18,20,21,22,27,31,0)
            aperture=np.abs(u)<(.346 if 'pier' in p['name'] else .357)*arc
            if 'spandrel' in p['name']:
                aperture=np.zeros(len(q),dtype=bool)
            keep &= exterior|aperture|terminal
        if pyramid and p['role']=='stairs':
            # The touching stair stacks hide their internal lower riser faces.
            turn=list(data['objects'][p['object']]['name'].split('_'))[-1]
            face={'north':(0,-1),'west':(1,0),'south':(0,1),'east':(-1,0)}[turn]
            keep &= (n[:,2]>.30)|((n[:,:2]@face > .39)&(q[:,2]>v[:,2].max()-.096))
        if not np.any(keep):
            raise ValueError(f"no visible surface samples for {p['id']}")
        q,n,t,r=[a[keep] for a in (q,n,t,r)]
        if pyramid and p['role']=='stairs':
            # Approach the stair tread as one graphic band across its length.
            # Fill perpendicular speckle without widening the short riser axis.
            r[:,0]*=1.30
        if p['role'] in ('arena','seat') or p['material'] in ('turf','stone_base','sand'):
            # Broad closed surfaces need interior coverage without widening the arch and railing edges.
            r[:,:2]*=1.105
        seed=sha256(p['id'].encode()).digest()[0]; jitter=(seed%11)-5
        base=np.array(list(bytes.fromhex(data['materials'][p['material']])),dtype=np.int32)+jitter
        col=np.broadcast_to(base,(len(q),3)).copy()
        if p['material'] in ('turf','sand','stone_base'):
            # Large and quiet pigment variation, anchored in the ground rather than camera noise.
            uv=q[:,:2]; mark=(3.2*np.sin(uv[:,0]*1.8+uv[:,1]*2.1)+
                            2.3*np.cos(uv[:,1]*3.9-uv[:,0]*1.12)).astype(int)
            col+=mark[:,None]
        if p['role']=='arcade':
            radius=np.hypot(q[:,0]/1.2,q[:,1]); inner=(radius>4.09)&(radius<4.7)
            col[inner]=np.rint(col[inner]*.84).astype(np.int32)
        col=np.clip(col,0,255)
        ints=col[:,0]+256*col[:,1]+65536*col[:,2]
        values=np.column_stack((ink_axes(q),ink_axes(n),ink_axes(t),r,ints,np.full(len(q),i)))
        packed.append(values.astype('<f4'))
        stat[p['id']]=len(values)
        surfs.append({'id':p['id'],'object':p['object'],'material':p['material'],'role':p['role'],
                      'row':row,'rows':len(values)})
        row+=len(values)
    return np.concatenate(packed),np.concatenate(triangles),surfs,stat


def pack(out,name,data):
    b=data.tobytes(order='C')
    (out/(name+'.f32.gz')).write_bytes(gzip.compress(b,compresslevel=6,mtime=0))
    return sha256(b).hexdigest()


def angular_proof(bvh,line,n,proof,camera):
    h=light_line(bvh,line,n,solar_vector(proof['azimuth'],proof['altitude']))
    t=light_line(bvh,line,n,solar_vector(proof['azimuth']+proof['azimuth_sweep'],
                                       proof['altitude']+proof['altitude_sweep']))
    visible=light_line(bvh,line,n,solar_vector(camera['yaw_deg'],camera['pitch_deg']))
    spans=bright_runs(h & visible,3,3)
    if len(spans)<proof['min_crossings'] or np.count_nonzero(h!=t)<4:
        raise ValueError(f'refined mesh broke the CAD sunlight pattern ({len(spans)} spans)')
    return h.astype(int).tolist(),t.astype(int).tolist(),len(spans)


def build(scene_id,preview=False):
    data,digest=load_cad(scene_id); code=data['design']
    out=record_root(scene_id)/'model'/code; out.mkdir(parents=True,exist_ok=True)
    cad=[(p,np.asarray(p['v']),np.asarray(p['f'])) for p in data['parts']]
    hero=find_sun(data,cad)
    solar_keys=['azimuth','altitude','azimuth_sweep','altitude_sweep','period','hz','hero_tick']
    if scene_id=='s17':
        survey=json.loads(SURVEY.read_text())
        hero.update(ambient_scale=survey['ambient_scale'],director_path=director_path(survey))
        solar_keys.extend(('ambient_scale','director_path'))
    print(code,'CAD hero sun',hero['azimuth'],hero['altitude'],hero['crossings'],flush=True)
    scene,objects=look(data,hero,digest)
    meshes=list(evaluated(objects))
    bvh,_=geometry_bvh(meshes)
    line=np.asarray(hero['line_m']); n=np.asarray(hero['normal']);
    h,t,cross=angular_proof(bvh,line,n,hero,data['camera'])
    hero['model_hero_visibility']=h; hero['model_mid_visibility']=t; hero['model_crossings']=cross
    (out/'sun-proof.json').write_text(json.dumps(hero,indent=2)+'\n')
    bpy.context.preferences.filepaths.save_version=0
    bpy.ops.wm.save_as_mainfile(filepath=str(out/(code+'.blend')),compress=True)
    if preview:
        scene.render.engine='BLENDER_EEVEE'; scene.render.filepath=str(out/'model-preview.png')
        bpy.ops.render.render(write_still=True)
    rows,tri,surf,counts=sample_mesh(data,meshes)
    nodes,triangles,depth=direct_bvh(tri)
    assets=ROOT/'scenes/world-wonders-data'/scene_id; assets.mkdir(parents=True,exist_ok=True)
    model={'schema':1,'scene':scene_id,'design':code,'name':data['name'],'geometry_sha256':digest,
           'concept_sha256':data['concept_sha256'],'camera':data['camera'],
           'sun':{k:hero[k] for k in solar_keys},
           'rows':len(rows),'nodes':len(nodes),'triangles':len(triangles),'depth':depth,'stride':14,
           'parts':surf,'objects':data['objects'],'sizes':data['size_m'],
           'surface_sha256':pack(assets,'surface',rows),'bvh_sha256':pack(assets,'bvh',nodes),
           'triangle_sha256':pack(assets,'triangles',triangles)}
    (assets/'model.json').write_text(json.dumps(model,ensure_ascii=False,separators=(',',':'))+'\n')
    print(code,'surface rows',len(rows),'BVH',len(nodes),len(triangles),'depth',depth,flush=True)


def verify(scene_id):
    data,digest=load_cad(scene_id)
    verify_assembly(data,digest,record_root(scene_id)/'model'/data['design'])


def verify_assembly(data,digest,here):
    objects={}
    for obj in bpy.context.scene.objects:
        if obj.type=='MESH':
            key=obj.get('cad_id')
            if not key or key in objects:
                raise ValueError(f'unaudited Blender mesh {obj.name}')
            objects[key]=obj
    if set(objects)!=set(p['id'] for p in data['parts']):
        raise ValueError('Blender and the CAD part manifest are not bijective')
    max_err=0.
    for p in data['parts']:
        o=objects[p['id']]
        if o['source_sha256']!=digest or o['cad_object']!=p['object']:
            raise ValueError(f"wrong assembly ID or source for {p['id']}")
        v=np.array([(o.matrix_world@q.co)[:] for q in o.data.vertices]); o.data.calc_loop_triangles()
        if not np.array_equal([s.vertices[:] for s in o.data.loop_triangles],p['f']):
            raise ValueError(f"Blender topology drift from CAD {p['id']}")
        max_err=max(max_err,float(np.max(np.abs(v-np.asarray(p['v']))))*1000)
    if max_err>.01:
        raise ValueError(f'Blender roundtrip {max_err} mm')
    print(data['design'],len(objects),'parts verified',max_err,'mm')
    (here/'model-check.json').write_text(json.dumps({'design':data['design'],'geometry_sha256':digest,
        'verified_ids':len(objects),'max_coordinate_difference_mm':max_err},indent=2)+'\n')


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('scene',choices=DESIGNS); p.add_argument('--verify',action='store_true')
    p.add_argument('--preview',action='store_true')
    a=p.parse_args(sys.argv[sys.argv.index('--')+1:])
    if a.verify: verify(a.scene)
    else: build(a.scene,a.preview)


if __name__=='__main__': main()
