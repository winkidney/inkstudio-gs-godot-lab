#!/usr/bin/env python3
"""Write the frozen mm-space assembly, per-part drawings and audited DXF packages."""
from __future__ import annotations

import argparse
from collections import Counter
import csv
from hashlib import sha256
from html import escape
import json
from pathlib import Path

import ezdxf
from ezdxf import units
import numpy as np

from wonders_geometry import BUILDERS

ROOT = Path(__file__).resolve().parents[1]
CONCEPTS = ROOT/'docs/design/world-wonders/concepts/r02'
APPROVED = {
    's16':'8eb567579880b4a56039c94a6046b6d6d41a6efbd0ba1c213927a5e03d1200d3',
    's17':'330f3f174aa0250b7a977ec5345219e14708c0c518bc28521c4b035edcb2dcfb',
}
COLORS = {'stone':'bdac94','stone_base':'9a8779','edge':'e6ccb0','paving':'ac9a85',
          'sand':'ccb394','seat':'b4a28c','turf':'82794f','stair':'a89984','rail':'ddc5a0',
          'carve':'d1b797','carve_edge':'a68f72'}
VIEWS = [('Top · +Z',0,1,2,1,1,1),('Front · −Y',0,2,1,1,1,-1),
         ('Rear · +Y',0,2,1,-1,1,1),('Left · −X',1,2,0,-1,1,-1),
         ('Right · +X',1,2,0,1,1,1)]


def compact(obj):
    return json.dumps(obj, ensure_ascii=False, separators=(',',':')).encode('utf-8')


def write_json(path,obj):
    path.write_bytes(compact(obj)+b'\n')


def doc():
    d=ezdxf.new('R2010'); d.units=units.MM
    return d


def bounds(parts):
    v=np.concatenate([p['world'] for p in parts]); return v.min(0),v.max(0)


def checked_pieces(design, palette):
    groups={g:[] for g in design.groups}
    for p in design.parts:
        v=np.asarray(p['v'])*1000.; f=np.asarray(p['f'])
        incidence=Counter(tuple(sorted((a,b))) for face in f for a,b in zip(face,np.roll(face,-1)))
        q=v[f]-v.mean(0)
        volume=np.einsum('ij,ij->i',q[:,0],np.cross(q[:,1]-q[:,0],q[:,2]-q[:,0])).sum()/6
        if not all(n==2 for n in incidence.values()) or volume<=0 or not np.isfinite(v).all():
            raise ValueError(f"{p['id']} is not a closed positive solid")
        lo=v.min(0); hi=v.max(0)
        center=(lo+hi)/2; origin=center.copy(); origin[2]=lo[2]
        p1={k:x for k,x in p.items() if k not in ('v','f')}
        p1.update(world=v,faces=f,center=center,origin=origin,local=v-origin,size=hi-lo,
                  color=palette[p['material']])
        groups[p['object']].append(p1)
    for i,parts in enumerate(groups.values()):
        lo,hi=bounds(parts); center=(lo+hi)/2
        for j,p in enumerate(parts):
            delta=.39*(p['center']-center)+np.array([0.,0.,60+19*(j%6)])
            p['explode']=delta
            # Whole-object separation is different from the per-object explosion.
            p['assembly_explode']=delta+[.28*center[0],.28*center[1],310*i]
    return groups


def add_mesh(space,p,shift=(0,0,0)):
    mesh=space.add_mesh()
    mesh.rgb=tuple(bytes.fromhex(p['color']))
    with mesh.edit_data() as data:
        data.vertices.extend((p['local']+np.asarray(shift)).tolist())
        data.faces.extend(p['faces'].tolist())


def audit(path):
    d=ezdxf.readfile(path); errors=d.audit()
    if errors.errors or errors.fixes or d.units!=units.MM:
        raise ValueError(f'invalid mm DXF: {path}')
    return d


def save_3d(path,parts,offset=None,single=False):
    d=doc(); model=d.modelspace()
    for p in parts:
        if single:
            add_mesh(model,p)
        else:
            pcode=p['id']; add_mesh(d.blocks.new(pcode),p)
            model.add_blockref(pcode,p['origin']+p[offset] if offset else p['origin'])
    if single:
        layout=d.layouts.new('PART_DRAWING_MM')
        draw_views(d,layout,parts,[0,1,4],local=True)
    d.saveas(path)
    read=audit(path); refs=list(read.modelspace().query('MESH' if single else 'INSERT'))
    if len(refs)!=len(parts):
        raise ValueError(f'missing CAD blocks in {path}')
    err=0.
    for entity,p in zip(refs,parts):
        e=entity if single else read.blocks[p['id']].query('MESH')[0]
        if not single and entity.dxf.name!=p['id']:
            raise ValueError(f"mislabelled CAD block {p['id']}")
        xyz=np.asarray(e.vertices)
        faces=np.asarray(list(e.faces),dtype=np.int32)
        if not np.array_equal(faces,p['faces']):
            raise ValueError(f"CAD topology changed for {p['id']}")
        if not single:
            xyz=xyz+np.asarray(entity.dxf.insert)-(p[offset] if offset else 0.)
        err=max(err,float(np.abs(xyz-(p['local'] if single else p['world'])).max()))
    if err>.01:
        raise ValueError(f'{path} roundtrip {err} mm')
    return err


def view_coords(v,view):
    _,x,y,z,sx,sy,sz=view
    return v[:,x]*sx,v[:,y]*sy,v[:,z]*sz


def draw_views(d,space,parts,indices,local=False):
    points=np.concatenate([p['local'] if local else p['world'] for p in parts]); cursor=0.
    lo,hi=bounds(parts)
    label_height=max(16.,float((hi-lo).max())*.020)
    for i in indices:
        view=VIEWS[i]; x,y,_=view_coords(points,view)
        w,h=np.ptp(x),np.ptp(y); u,v=cursor-x.min(),-y.min()
        layer=f'VIEW_{i+1}'; d.layers.new(layer)
        for p in parts:
            a,b,_=view_coords(p['local'] if local else p['world'],view)
            uv=np.column_stack((a+u,b+v)); edges=set()
            for tri in p['faces']:
                for a1,b1 in zip(tri,np.roll(tri,-1)):
                    ee=tuple(sorted((a1,b1)))
                    if ee not in edges and not np.array_equal(uv[a1],uv[b1]):
                        edges.add(ee); space.add_line(uv[a1],uv[b1],dxfattribs={'layer':layer})
        space.add_lwpolyline([(cursor,0),(cursor,h),(cursor+w,h),(cursor+w,0)],close=True,
                             dxfattribs={'layer':layer})
        space.add_text(f'{view[0]}  {w:.2f} x {h:.2f} mm',height=label_height,
                       dxfattribs={'insert':(cursor,h+label_height*1.35)})
        cursor+=max(w,label_height*14)+label_height*2


def projection_dxf(path,parts):
    d=doc(); draw_views(d,d.modelspace(),parts,range(5)); d.saveas(path); audit(path)


def svg_top(title,size):
    w,h=size
    return [f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">',
            f'<rect width="{w}" height="{h}" fill="#151e2d"/>',
            f'<text x="30" y="34" fill="#e9d6ac" font-family="sans-serif" font-size="21">{escape(title)}</text>']


def panel(lines,parts,xyz,box,scale,title,dimensions=True):
    x,y,w,h=box
    combined=np.concatenate(xyz); span=np.ptp(combined,axis=0)
    center=(combined.min(0)+combined.max(0))/2
    mid=np.array([x+w/2,y+h/2]); patches=[]
    for p,v in zip(parts,xyz):
        shape=v[p['faces']]; depth=shape[:,:,2].mean(1); xy=shape[:,:,:2].copy()
        front=(xy[:,1,0]-xy[:,0,0])*(xy[:,2,1]-xy[:,0,1])-(xy[:,1,1]-xy[:,0,1])*(xy[:,2,0]-xy[:,0,0])
        # Shading by projected orientation also separates bevels in the assembly views.
        color=tuple(bytes.fromhex(p['color']))
        rg=np.cross(shape[:,1]-shape[:,0],shape[:,2]-shape[:,0])
        mag=np.linalg.norm(rg,axis=1)
        shade=.67+.26*np.abs(rg[:,2])/np.maximum(mag,1.e-10)
        xy=(xy-center[:2])*[scale,-scale]+mid
        for q,z,s in zip(xy[np.abs(front)>.001],depth[np.abs(front)>.001],shade[np.abs(front)>.001]):
            rgb=''.join(f'{round(c*s):02x}' for c in color)
            path=' '.join(f'{px:.2f},{py:.2f}' for px,py in q)
            patches.append((z,f'<polygon points="{path}" fill="#{rgb}" stroke="#{rgb}" stroke-width=".32"/>'))
    lines.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="none" stroke="#37445a"/>')
    lines.extend(p for _,p in sorted(patches,key=lambda k:k[0]))
    label=title+(f'   {span[0]:.1f} × {span[1]:.1f} mm' if dimensions else '')
    lines.append(f'<text x="{x+13}" y="{y+21}" font-family="sans-serif" font-size="13" fill="#c9d6e8">{escape(label)}</text>')


ISO=np.array([[.835,-.550,0.],[.257,.390,.884],[-.486,-.738,.466]])


def sheet(path,title,parts,indices=range(5)):
    v=[p['world'] for p in parts]; dims=np.ptp(np.concatenate(v),axis=0)
    scale=min(459/max(dims[0],dims[1],1),303/max(dims[1],dims[2],1))
    lines=svg_top(title,(1536,790))
    for i,k in enumerate(indices):
        desc=VIEWS[k]
        xyz=[np.column_stack(view_coords(q,desc)) for q in v]
        panel(lines,parts,xyz,(20+(i%3)*505,58+(i//3)*350,490,331),scale,desc[0])
    xyz=[q@ISO.T for q in v]; span=np.ptp(np.concatenate(xyz),axis=0)
    panel(lines,parts,xyz,(1030,408,490,331),min(440/max(span[0],1),280/max(span[1],1)),
          'Assembly · AXON',False)
    lines.append(f'<text x="30" y="773" fill="#aebed3" font-family="sans-serif" font-size="13">'+
                 f'{len(parts)} solids   ·    X/Y/Z {dims[0]:.1f} / {dims[1]:.1f} / {dims[2]:.1f} mm</text></svg>')
    path.write_text('\n'.join(lines), encoding='utf-8')


def exploded(path,title,parts,mode):
    v=[(p['world']+p[mode])@ISO.T for p in parts]; dims=np.ptp(np.concatenate(v),axis=0)
    scale=min(1150/max(dims[0],1),680/max(dims[1],1))
    lines=svg_top(title,(1280,835))
    panel(lines,parts,v,(23,56,1234,750),scale,'拆件軸測  /  EXPLODED',False)
    # Labels are on object groups here; every piece has an individual indexed sheet.
    labels={}
    for p in parts:
        labels.setdefault(p['object'],[]).append((p['center']+p[mode])@ISO.T)
    whole=np.concatenate(v); center=(whole.min(0)+whole.max(0))/2
    for code,q in labels.items():
        x,y=(np.asarray(q).mean(0)-center)[:2]*[scale,-scale]+[640,431]
        lines.append(f'<text x="{x:.2f}" y="{y:.2f}" fill="#fff2ce" stroke="#151e2d" stroke-width=".5" '
                     f'font-family="sans-serif" font-size="18">{escape(code)}</text>')
    path.write_text('\n'.join(lines+['</svg>']),encoding='utf-8')


def index(dirpath,d,groups,parts):
    lines=['<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width">',
           f'<title>{d.code} {d.title}</title><h1>{d.code} {d.title}</h1>',
           '<p>毫米制 · <a href="multiview.svg">全場多視圖</a> · <a href="exploded.svg">總裝拆件</a> · '
           '<a href="assembled.dxf">總裝 CAD</a> · <a href="manifest.json">逐件定位</a> · '
           '<a href="verification.json">回讀驗證</a></p>']
    for g in groups:
        pp=groups[g]; p=f'objects/{g}'
        lines.extend([f'<details><summary>{g} {d.groups[g]["label"]} · {len(pp)} 件</summary><p>'
                      f'<a href="{p}/cad.svg">五向圖</a> · <a href="{p}/exploded.svg">拆件圖</a> · '
                      f'<a href="{p}/assembled.dxf">組裝 DXF</a> · <a href="{p}/projections.dxf">投影 DXF</a> · '
                      f'<a href="{p}/exploded.dxf">拆件 DXF</a></p><ul>'])
        for part in pp:
            ident=part['id']; base=f'{p}/parts/{ident}'
            lines.append(f'<li>{ident} {escape(part["name"])} · <a href="{base}.svg">三視</a> · '
                         f'<a href="{base}.dxf">單件 CAD</a></li>')
        lines.append('</ul></details>')
    (dirpath/'index.html').write_text('\n'.join(lines),encoding='utf-8')


def build(scene,out,geometry_only=False):
    build_design(scene, BUILDERS[scene](), out, CONCEPTS, APPROVED[scene], COLORS, geometry_only)


def build_design(scene,d,out,concepts,approved_sha,palette,geometry_only=False):
    h=sha256((concepts/d.concept).read_bytes()).hexdigest()
    if approved_sha!=h:
        raise ValueError(f'locked concept changed: {d.concept}')
    base=out/d.code; base.mkdir(parents=True,exist_ok=True)
    groups=checked_pieces(d,palette); parts=[p for pp in groups.values() for p in pp]
    geo={'schema':1,'scene':scene,'design':d.code,'name':d.title,'concept':d.concept,
         'concept_sha256':h,'camera':d.cam,'size_m':d.size,'objects':d.groups,'materials':palette,'parts':d.parts}
    src=base/'mesh.json'; write_json(src,geo)
    frozen=sha256(src.read_bytes()).hexdigest()
    if geometry_only:
        print(base, len(parts), frozen, flush=True)
        return
    sheet(base/'multiview.svg',f'{d.code}  {d.title}  ·  總裝',parts)
    exploded(base/'exploded.svg',f'{d.code}  {d.title}  ·  拆件',parts,'assembly_explode')
    max_error=max(save_3d(base/'assembled.dxf',parts),save_3d(base/'exploded.dxf',parts,'assembly_explode'))
    projection_dxf(base/'projections.dxf',parts); count=3
    rows=[]
    for g,pp in groups.items():
        o=base/'objects'/g; (o/'parts').mkdir(parents=True,exist_ok=True)
        title=f'{d.code} / {g} · {d.groups[g]["label"]}'
        sheet(o/'cad.svg',title,pp); exploded(o/'exploded.svg',title,pp,'explode')
        max_error=max(max_error,save_3d(o/'assembled.dxf',pp),save_3d(o/'exploded.dxf',pp,'explode'))
        projection_dxf(o/'projections.dxf',pp); count+=3
        for p in pp:
            path=o/'parts'/p['id']
            max_error=max(max_error,save_3d(path.with_suffix('.dxf'),[p],single=True)); count+=1
            sheet(path.with_suffix('.svg'),f'{d.code} / {p["id"]} · {p["name"]}',[p],[0,1,4])
            rows.append({**{k:p[k] for k in ('id','object','name','material','role')},
                         'size_mm':p['size'].round(6).tolist(),'origin_mm':p['origin'].round(6).tolist(),
                         'explode_offset_mm':p['explode'].round(6).tolist(),
                         'assembly_explode_mm':p['assembly_explode'].round(6).tolist(),
                         'file':f'objects/{g}/parts/{p["id"]}.dxf'})
        print(d.code,g,len(pp),'solids audited',flush=True)
    lo,hi=bounds(parts)
    write_json(base/'manifest.json',{'schema':1,'design':d.code,'coordinate_system':'X right, Y back, Z up, mm',
               'concept_sha256':h,'geometry_sha256':frozen,'bounds_mm':[lo.tolist(),hi.tolist()],
               'objects':list(d.groups.values()),'parts':rows})
    with (base/'parts.csv').open('w',encoding='utf-8',newline='') as f:
        w=csv.DictWriter(f,fieldnames=list(rows[0]),lineterminator='\n'); w.writeheader(); w.writerows(rows)
    report={'design':d.code,'objects':len(groups),'parts':len(parts),'closed_solids':len(parts),
            'dxf_audited':count,'dxf_errors':0,'max_roundtrip_mm':max_error,'geometry_sha256':frozen,
            'bbox_mm':(hi-lo).tolist()}
    write_json(base/'verification.json',report); index(base,d,groups,parts)
    print(report,flush=True)


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('scene',choices=BUILDERS)
    parser.add_argument('--out',type=Path)
    parser.add_argument('--geometry-only',action='store_true')
    a=parser.parse_args()
    default=ROOT/'records/world-wonders'/('final-s17/cad' if a.scene=='s17' else 'cad')
    build(a.scene,a.out or default,a.geometry_only)
