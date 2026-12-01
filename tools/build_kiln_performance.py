#!/usr/bin/env python3
"""Bind the audited kiln rig to the existing splats and prepare physical spark paths."""
from __future__ import annotations

import argparse
from collections import Counter
from hashlib import sha256
from pathlib import Path
from zipfile import ZipFile
import gzip
import json

import numpy as np

from kiln_geometry import bind_rows, illuminate, ink, ray_hit, tree, unit

ROOT = Path(__file__).resolve().parents[1]
MODEL_DIR = ROOT/'scenes/legendary-data/s20'
SOURCE = ROOT/'docs/design/legendary-creatures/production/L05-A01/L05-A01-cad.zip'
WIDTH = 512
FPS = 60


def aligned_rgba(values, image_height):
    out = np.zeros((image_height*WIDTH, 4), dtype=values.dtype)
    out[:len(values), :values.shape[1]] = values
    return out


def height_of(n):
    return (n+WIDTH-1)//WIDTH


def digest(b):
    return sha256(b).hexdigest()


def save_table(out, name, data):
    b = data.tobytes()
    (out/(name+'.gz')).write_bytes(gzip.compress(b, compresslevel=7, mtime=0))
    return {'file': name, 'bytes': len(b), 'sha256': digest(b)}


def read_pose(args, original):
    meta = json.loads(args.pose_manifest.read_text())
    dyn = meta['dynamic']
    stride = int(meta['stride'])
    rest = np.concatenate([np.asarray(original[p['id']]['v']).flatten() for p in dyn]).astype('<f4')
    keyframes = np.fromfile(args.poses, dtype='<f4').reshape(-1, stride)
    if not (np.array_equal(keyframes[0], rest) and np.array_equal(keyframes[-1], rest)):
        raise ValueError('S20 poses must close on the exact original CAD positions')
    if not np.isfinite(keyframes).all():
        raise ValueError('nonfinite kiln pose')
    times = np.asarray(meta.get('pose_times', np.arange(len(keyframes))/FPS))
    if len(times) != len(keyframes) or times[0] != 0 or abs(times[-1]-8.) > 1.e-9 or not np.all(np.diff(times) > 0):
        raise ValueError('Expected a continuous, ordered 0–8s pose table')
    offsets = {}
    cursor = 0
    for p in dyn:
        count = len(original[p['id']]['v'])
        if p['offset'] != cursor*3 or p['vertices'] != count:
            raise ValueError('Changed CAD vertex range for '+p['id'])
        offsets[p['id']] = (cursor, count)
        cursor += count
    if cursor*3 != stride or any(k.startswith(('P01','P04','P05','P06','P07','P08','P09','P10')) for k in offsets):
        raise ValueError('Only approved head and neck parts may have pose data')
    return ink(keyframes.reshape(len(times),-1,3)).astype('<f4'), times, offsets


def mesh_factory(original, moved):
    def at(verts=None):
        faces, owners = [], []
        for pid,p in original.items():
            if verts is not None and pid in moved:
                at,count = moved[pid]
                shape = verts[at:at+count]
            else:
                shape = ink(p['v'])
            t = shape[np.asarray(p['f'])]
            faces.append(t)
            owners += [pid]*len(t)
        return np.concatenate(faces).astype(np.float64), owners
    return at


def cast_bundle(spec, scene, owners):
    source = ink(spec['jet']['mouth_cad'])
    f = unit(ink(spec['jet']['unit_cad']))
    s = unit(np.cross(f,[0.,1.,0.]))
    u = np.cross(s, f)
    accel = tree(scene)
    seen = Counter()
    distance = []
    core = spec['jet']['tested_core_radius_m']
    for r,n in [(0.,1),(core*.5,64),(core,64)]:
        for angle in np.arange(n)*np.pi*2/n:
            origin = source+f*.045 + r*(s*np.cos(angle)+u*np.sin(angle))
            z, hit = ray_hit(origin, f, 3., scene, *accel)
            if hit < 0 or not owners[hit].startswith('P10-00') or owners[hit] == 'P10-001':
                raise ValueError('A posed muzzle ray no longer enters the original hearth: ' +
                                 ('missed' if hit < 0 else owners[hit]))
            seen[owners[hit]] += 1
            distance.append(z+.045)
    return {'first_hit_count':dict(seen),'center_hit_m':distance[0],'min_hit_m':min(distance),
            'mesh_jet_length_m':min(distance)-.016}


def spark_paths(spec, faces, owners, duration):
    rng = np.random.default_rng(spec['spark_seed'])
    accel = tree(faces)
    normals = unit(np.cross(faces[:,1]-faces[:,0], faces[:,2]-faces[:,0]))
    g = np.array([0.,-spec['spark_gravity_m_s2'],0.])
    frames = [[] for _ in range(duration*FPS+1)]
    receipts, hit_owners = Counter(), Counter()
    samples = []
    dt = 1./(2*FPS)
    for burst in spec['bursts']:
        for i in range(burst['count']):
            vent = burst['source']=='vent'
            t0 = round((burst['time_sec']+rng.uniform(0,burst['spread_sec']))/dt)
            if vent:
                start = [2.12+rng.uniform(-.26,.26), -.27+rng.uniform(-.24,.24), rng.uniform(2.52,2.68)]
                launch = [rng.uniform(-2.55,2.55), rng.uniform(-2.05,2.05), rng.uniform(3.1,6.5)]
            else:
                start = [2.12+rng.uniform(-.48,.39),rng.uniform(-2.14,-1.99),rng.uniform(1.16,1.59)]
                launch = [rng.uniform(-1.85,3.),rng.uniform(-3.55,-1.02),rng.uniform(-.12,2.15)]
            p, v = ink(start), ink(launch)
            width, life = rng.uniform(.048,.105), rng.uniform(.9,1.85) if vent else rng.uniform(.66,1.58)
            records = []
            peak = p.copy()
            receipts['emitted_'+burst['source']] += 1
            old = p.copy()
            for tick in range(t0, min(duration*FPS*2, t0+round(life/dt))):
                v = v+g*dt
                wait = dt
                for bounce in range(3):
                    speed = float(np.linalg.norm(v))
                    if speed < .11:
                        break
                    d = v/speed
                    dist, ti = ray_hit(p, d, speed*wait, faces, *accel)
                    if ti < 0:
                        p = p+v*wait
                        break
                    n = normals[ti].copy()
                    if n@v > 0.:
                        n *= -1.
                    wall = p+d*dist
                    if owners[ti].startswith('P01') and n[1] > .6:
                        receipts['floor_bounces'] += 1
                        receipts['floor_bounces_'+burst['source']] += 1
                    hit_owners[owners[ti]] += 1
                    vn = n@v
                    v = .69*(v-n*vn)-.42*n*vn
                    wait -= dist/speed
                    p = wall+n*.007
                    records.append([tick,owners[ti],wall.round(5).tolist(),v.round(5).tolist()])
                    if wait <= 1.e-6:
                        break
                if p[1] > peak[1]:
                    peak = p.copy()
                if p[1] < .31:
                    break
                if tick%2 == 0:
                    age = (tick-t0)*dt/life
                    if tick > t0:
                        # At a bounce, the previous visible point is the one
                        # immediately preceding the bounce, not a trail through stone.
                        trail = old if not records or records[-1][0] < tick-2 else old*.24+p*.76
                        frames[tick//2].append(np.r_[trail,p,width,max(.04,1-age)])
                    old = p.copy()
            if records and len(samples)<45:
                samples.append({'source':burst['source'],'start_tick':t0,'contacts':records[:5],
                                'peak_ink':peak.round(4).tolist()})
    indices = [0]
    for row in frames:
        indices.append(indices[-1]+len(row))
    data = np.concatenate([np.asarray(o).reshape(-1,8) for o in frames]).astype('<f4')
    return data, indices, {'counts':dict(receipts),'contact_part_ids':dict(hit_owners),'contact_examples':samples,
                           'peak_visible_sparks':max(np.diff(indices)).item(),'physics_hz':2*FPS}


def main(args):
    source_bytes = ZipFile(SOURCE).read('L05-A01/mesh.json')
    cad = json.loads(source_bytes)
    original = {p['id']:p for p in cad['parts']}
    model = json.loads((MODEL_DIR/'model.json').read_text())
    surface_bytes = gzip.decompress((MODEL_DIR/'surface.f32.gz').read_bytes())
    if model['geometry_sha256'] != digest(source_bytes) or digest(surface_bytes) != model['surface_sha256']:
        raise ValueError('Rig, CAD, and original splat sampling must share provenance')
    surface = np.frombuffer(surface_bytes, dtype='<f4').reshape(-1,14)
    spec = json.loads((MODEL_DIR/'performance-spec.json').read_text())
    points, normals = surface[:,:3].astype(np.float64), surface[:,3:6].astype(np.float64)
    poses, pose_time, moved = read_pose(args, original)
    n_rows = len(surface)
    row_h, pose_h = height_of(n_rows), height_of(poses.shape[1])
    bind = np.zeros((n_rows,4), dtype='<f4')
    out = args.out
    out.mkdir(parents=True, exist_ok=True)
    table, indices, inverse, shape_error = [], [], [], {}
    for part in model['parts']:
        pid = part['id']
        if pid not in moved:
            continue
        o,count = moved[pid]
        start,end = part['row'],part['row']+part['rows']
        pi = np.asarray(original[pid]['f'])+o
        a,c,r,error = bind_rows(points[start:end], normals[start:end], poses[0][pi].astype(np.float64))
        bind[start:end,0] = a+len(indices)+1
        bind[start:end,1:4] = c
        t = np.zeros((len(pi),4,4),dtype='<f4')
        t[:,0,:3] = pi
        t[:,1:,:3] = np.transpose(r,(0,2,1))
        table.extend(t.reshape(-1,4))
        indices.extend(pi)
        inverse.extend(r)
        shape_error[pid]=error
    ind,inv = np.asarray(indices),np.asarray(inverse)
    lut = np.asarray(table,dtype='<f4')
    tri_h = height_of(len(lut))
    assert max(shape_error.values()) < 1.e-6
    animated = bind[:,0]>0
    face_id = bind[animated,0].astype(int)-1
    bc = bind[animated,1:4].astype(np.float64)
    unique, atlas_idx = {}, []
    pose_atlas = []
    for verts in poses:
        key = digest(verts.tobytes())
        if key not in unique:
            unique[key] = len(pose_atlas)
            pose_atlas.append(aligned_rgba(verts,pose_h))
        atlas_idx.append(unique[key])
    mesh = mesh_factory(original,moved)
    light = []
    ray_evidence = None
    part_coverage = []
    for seconds in spec['light_pose_sec']:
        # Every light proof uses the actual continuous scene time, not a nearest view.
        curr = np.searchsorted(pose_time, seconds, side='right')-1
        frac = (seconds-pose_time[curr])/(pose_time[curr+1]-pose_time[curr])
        vv = poses[curr].astype(np.float64)*(1-frac)+poses[curr+1].astype(np.float64)*frac
        mesh_faces,owners = mesh(vv)
        if ray_evidence is None:
            ray_evidence = cast_bundle(spec, mesh_faces, owners)
        table_pose = vv[ind]
        a,b,c = np.transpose(table_pose,(1,0,2))
        n = unit(np.cross(b-a,c-a))
        basis = np.array([b-a,c-a,n]).transpose(1,2,0)
        new_points,new_normals = points.copy(),normals.copy()
        new_points[animated] = a[face_id]+np.einsum('nij,nj->ni',basis[face_id],bc)
        F = basis @ inv
        normal_matrix = np.linalg.inv(F).transpose(0,2,1)
        new_normals[animated] = unit(np.einsum('nij,nj->ni',normal_matrix[face_id],normals[animated]))
        accel = tree(mesh_faces)
        l = np.array([illuminate(new_points,new_normals,ink(p['cad']),p['radius_m'],mesh_faces,*accel)
                      for p in spec['point_lights']]).T
        light.append(aligned_rgba(np.rint(l.clip(0.,1.)*255).astype('u1'),row_h))
        part_coverage.append({'pose_sec':seconds,'lit_source_rows':np.count_nonzero(l>.08,axis=0).tolist()})
    # Fixed scene collisions for airborne embers persist across the pose; the
    # original body is excluded because the pose-dependent shader depth masks it.
    static = [p for p in original.values() if p['id'] not in moved]
    static_mesh = mesh_factory({x['id']:x for x in static}, {})
    faces,ids = static_mesh()
    sparks,spark_frames,spark_proof = spark_paths(spec, faces, ids, int(spec['period_sec']))
    if spark_proof['counts'].get('floor_bounces_portal',0) < 10:
        raise ValueError('No readable real rebound off the tray')
    files={
        'bind': save_table(out,'bind.rgba32f',aligned_rgba(bind,row_h)),
        'tri': save_table(out,'tri.rgba32f',aligned_rgba(lut,tri_h)),
        'pose': save_table(out,'pose.rgba32f',np.concatenate(pose_atlas)),
        'heat': save_table(out,'heat.rgba8',np.concatenate(light)),
        'spark': save_table(out,'sparks.f32',sparks),
    }
    manifest={
        'schema': 1,'cad_sha256': model['geometry_sha256'],'surface_sha256':model['surface_sha256'],
        'files':files,'rows':n_rows,'width':WIDTH,'row_height':row_h,'triangle_height':tri_h,
        'pose_height':pose_h,'pose_layer_count':len(unique),'pose_time':pose_time.tolist(),'pose_layer':atlas_idx,
        'heat_time':spec['light_pose_sec'],'spark_offsets':spark_frames,
        'period':spec['period_sec'],'pose_return':spec['pose_return_sec'],
        'jet': spec['jet'],'vent':spec['vent'],
        'jet_end':ray_evidence['mesh_jet_length_m'],
        'pose_sha256':digest(args.poses.read_bytes()),
    }
    (out/'manifest.json').write_text(json.dumps(manifest,ensure_ascii=False,separators=(',',':'))+'\n')
    result={'cast':ray_evidence,'rigged_splats':int(animated.sum()),'pose_keys':len(poses),
            'pose_layers':len(unique),'binding_error_m':max(shape_error.values()),'lighting':part_coverage,'sparks':spark_proof}
    args.proof.parent.mkdir(parents=True, exist_ok=True)
    args.proof.write_text(json.dumps(result,indent=2)+'\n')
    print('s20',result['rigged_splats'],'rigged splats,',len(poses),'keys,',len(unique),'unique,',
          spark_proof['counts'],'and',sum(ray_evidence['first_hit_count'].values()),'coal rays')


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--poses',type=Path,required=True)
    p.add_argument('--pose-manifest',type=Path,required=True)
    p.add_argument('--out',type=Path,required=True)
    p.add_argument('--proof',type=Path,required=True)
    main(p.parse_args())
