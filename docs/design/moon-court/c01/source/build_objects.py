"""Object/part CAD and orthographic drawings, derived from the frozen C01-A01 mesh."""
from __future__ import annotations
from collections import defaultdict
import csv
import hashlib
from html import escape
import json
from math import cos, radians, sin
from pathlib import Path
import re

import ezdxf
from ezdxf import units
import numpy as np
from shapely import Polygon, union_all

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "data/c01-mesh-data.json"
DESIGN = ROOT / "data/c01-datum.json"
SOURCE_HASH = "ce76b3ed2046999a28c83a55857b2524c45bbe427e7e4e01f8cdba7beb6f4435"
DATUM_HASH = "2cf15f085a177b8d880372a474722e839d924ad1538d19d2584833e20e1eca4b"
assert hashlib.sha256(SRC.read_bytes()).hexdigest() == SOURCE_HASH
assert hashlib.sha256(DESIGN.read_bytes()).hexdigest() == DATUM_HASH
meta = json.loads(DESIGN.read_text())
raw = json.loads(SRC.read_text())
assert hashlib.sha256((ROOT/"c01-concept.png").read_bytes()).hexdigest()==meta["concept_sha256"]
colors = raw["colors"]
axes = {
    "TOP": ((0,1),(1,1),2,1,"顶视  /  +Z"),
    "FRONT": ((0,2),(1,1),1,-1,"正视  /  −Y"),
    "REAR": ((0,2),(-1,1),1,1,"背视  /  +Y"),
    "LEFT": ((1,2),(-1,1),0,-1,"左视  /  −X"),
    "RIGHT": ((1,2),(1,1),0,1,"右视  /  +X"),
}
legend_colors = ["#95ABCB","#DFC38A","#AEC9B8","#B5A6C7","#8CBCCB","#C6A5B7","#DBC6AD"]

def n(value, decimal=2):
    value=float(value)
    return f"{value:.{decimal}f}".rstrip("0").rstrip(".") if abs(value)>=1e-10 else "0"

def box_origin(v):
    lo=v.min(0); hi=v.max(0)
    return ((lo[0]+hi[0])/2,(lo[1]+hi[1])/2,lo[2])

def vector2(v):
    a=np.asarray(v,dtype=float)
    L=np.linalg.norm(a)
    return a/L if L>1e-9 else np.zeros(2)

def explode_rule(g,s,c):
    """Choose named functional stations and actual pure-translation explode offsets."""
    x,y,z=c
    if g=="01":
        return ("上层压边",(0,0,500)) if "coping" in s else ("下层盘体",(0,0,0))
    if g=="02":
        return "水面基准层",(0,0,0)
    if g=="03":
        if s=="waterfront_annulus":
            return "环岸石径",(0,0,0)
        water=s.startswith("pool")
        lane="池侧" if water else "外沿"
        moved=vector2((x,y))*(-475 if water else 610)
        base=380 if water else 520
        if s.endswith("_cap"):
            part,lift="柱帽",base+430
        elif s.endswith("_shoe"):
            part,lift="柱础",base
        elif "_post_" in s:
            part,lift="立柱",base+185
        elif "_plinth_" in s:
            part,lift="下横枋",base+140
        else:
            part,lift="上横枋",base+335
        return lane+"栏杆",(moved[0],moved[1],lift)
    if g=="04":
        if s.startswith("entry_tread"):
            j=int(s.rsplit("_",1)[-1])-1
            return "四级踏步",(0,(j-1.5)*180,j*90)
        h=280 if s.endswith("_cap") else 65 if s.endswith("_shoe") else 160
        return ("左栏与边梁" if x<0 else "右栏与边梁"),((-1 if x<0 else 1)*525,0,h)
    if g=="05":
        if s=="irregular_island_socket": return "岛体基座",(0,0,0)
        if s=="island_turf_cap": return "覆土盖层",(0,0,335)
        if s=="bridge_landing_curb": return "桥头落台",(-470,150,275)
        j=int(s.split("_")[-1])-1
        return "岛上踏石",((j-3.5)*94,(-1)**j*175,600+j*18)
    if g=="06":
        if s=="bridge_arch_deck": return "单孔拱身",(0,0,0)
        side=int(s.split("_")[1])
        label="南侧栏杆" if side<0 else "北侧栏杆"
        if s.endswith("_cap"): lift=365
        elif s.endswith("_shoe"): lift=65
        elif "_swept_rail_" in s: lift=245 if s.endswith("_327") else 105
        else: lift=165
        if s.endswith("_327"): side_offset=990
        elif s.endswith("_94"): side_offset=850
        else: side_offset=925
        return label,(0,side*side_offset,lift)
    if g=="07":
        k,ss=s.split("_",1)
        prefix="西廊" if k=="west" else "转角短廊"
        dx,dy=(-580,-110) if k=="west" else (750,255)
        if ss in ("base","cap"):
            return prefix+"廊基",(dx,dy,0 if ss=="base" else 110)
        if ss.startswith("guard_"):
            row=float(ss.split("_")[1])
            return prefix+"栏枋",(dx,dy+(390 if row>0 else -390),185 if ss.endswith("1215") else 265)
        return prefix+"柱梁",(dx,dy,410 if ss.startswith("eave") else 280 if ss.startswith("column_") else 135)
    if g=="08":
        a=radians(meta["hall"]["angle_deg"])
        def world(u,v,h):
            return (u*cos(a)-v*sin(a),u*sin(a)+v*cos(a),h)
        if s.startswith("hall_"): return "殿基与台面",world(0,0,0 if s=="hall_base" else 138)
        if s.startswith("lattice_"): return "正面窗格",world(0,-1110,260)
        if s.startswith("front_panel"): return "正面窗片",world(0,-690,200)
        if s.startswith("side_"):
            u=-1 if s.split("_")[-1]=="-1" else 1
            return "左右山墙与窗框",world(u*625,0,250 if "high_beam" in s else 160)
        if s=="rear_wall": return "背墙",world(0,660,180)
        v=-1 if "_-" in s else 1
        return "柱与主梁",world(0,v*185,410 if s.startswith("upper") else 255)
    if g=="09":
        u,ss=s.split("_",1)
        label,ax,ay,az={"west":("西廊瓦顶",-950,-110,25),
                       "return":("转折瓦顶",-60,920,360),
                       "hall":("小殿瓦顶",1020,-20,165)}[u]
        if ss=="eaves": return label,(ax,ay,az)
        if ss=="ridge": return label,(ax,ay,az+430)
        sign=int(ss.rsplit("_",1)[-1])
        return label,(ax+sign*190,ay,az+640)
    if g=="10":
        if s.startswith("trunk"):
            j=int(s.rsplit("_",1)[-1])
            return "主干与接合部",(0,0,j*130+(65 if "joint" in s else 0))
        v=vector2((x-meta["tree_root"][0],y-meta["tree_root"][1]))
        j=int(s.rsplit("_",1)[-1])
        if s.startswith("branch"): return "根须与主枝",(570*v[0],570*v[1],340 if j>2 else 65)
        return "分层桂冠",((x-420)*.31,(y-650)*.40+(-1)**j*115,1130+155*(j%3))
    if g=="11":
        if s=="rabbit_body": return "躯干",(0,0,0)
        if s=="rabbit_haunch": return "髋腹",(-122,-95,-30)
        if s=="rabbit_tail": return "尾",(-138,12,25)
        if s=="rabbit_head": return "头与眼",(165,0,135)
        side=int(s.rsplit("_",1)[-1])
        if s.startswith("foot"): return "左右前爪",(68,side*125,-24)
        if s.startswith("eye"): return "头与眼",(196,side*89,165)
        return "双耳",(145,side*84,315)
    if g=="12":
        return {
            "lantern_foot":("底座",(0,0,0)),
            "amber_diffuser":("发光罩",(0,0,128)),
            "lantern_cap":("顶盖",(0,0,256)),
            "lantern_hanger":("吊杆",(0,0,373)),
        }[s]
    if g=="13":
        u=vector2((x,y))
        if s.startswith("rock_plant_"):
            j=int(s.rsplit("_",1)[-1])
            return "低矮岸草",(u[0]*450+(j-1)*90,u[1]*450,440+j*70)
        return ("岛内景石" if abs(x)<2200 else "外缘景石"),(u[0]*185,u[1]*185,0)
    raise AssertionError((g,s))

def contours(v, f, kind):
    inds,sign,*_=axes[kind]
    p=v[:,inds]*sign
    pp=p[f]
    aa=pp[:,1]-pp[:,0]; bb=pp[:,2]-pp[:,0]
    nonzero=np.abs(aa[:,0]*bb[:,1]-aa[:,1]*bb[:,0])>1e-8
    geom=union_all([Polygon(t) for t in pp[nonzero]],grid_size=1e-7)
    assert not geom.is_empty and geom.is_valid,(kind,f.shape)
    return geom

def polygons(g):
    if g.geom_type=="Polygon":
        yield g
    else:
        for x in g.geoms:
            yield from polygons(x)

def projected(v,kind):
    inds,sign,*_=axes[kind]
    return v[...,list(inds)]*sign

def color_hex(s):
    return tuple(int(s[i:i+2],16) for i in (1,3,5))

def new_dxf():
    d=ezdxf.new("R2013")
    d.units=units.MM
    d.header["$MEASUREMENT"]=1
    d.appids.new("C01_A01")
    return d

def mmesh(dst, p, v):
    m=dst.add_mesh()
    m.rgb=color_hex(colors[p["material"]])
    with m.edit_data() as data:
        data.vertices=[tuple(q) for q in v]
        data.faces=[tuple(ff) for ff in p["_f"]]
    return m

def mmap(m,p,V):
    tags=[(1000,p["id"]),(1000,p["source"]),(1010,tuple(V))]
    m.set_xdata("C01_A01",tags)

def audit(path):
    d=ezdxf.readfile(path)
    a=d.audit()
    assert d.units==units.MM and not a.errors and not a.fixes,(path,len(a.errors),len(a.fixes))
    return d

def expect_mesh(m,p,v):
    q=np.asarray([tuple(x) for x in m.vertices])
    assert np.array_equal(q,v),(p["id"],q.shape,v.shape)
    assert np.array_equal(np.asarray([tuple(k) for k in m.faces]),p["_f"]), p["id"]

def group_dxf(g, name, directory, expl):
    path=directory/("exploded.dxf" if expl else "assembled.dxf")
    d=new_dxf()
    m=d.modelspace()
    upper=0
    for p in g["_pieces"]:
        table=p["id"].replace("-","_")
        lay=d.layers.new(table,dxfattribs={"color":7})
        lay.rgb=color_hex(colors[p["material"]])
        blk=d.blocks.new(table)
        q=mmesh(blk,p,p["_local"])
        q.dxf.layer=table
        pi=np.asarray(p["datum_world_mm"])-np.asarray(g["datum_world_mm"])
        if expl:
            pi+=p["explode_offset_mm"]
        ob=m.add_blockref(table,pi,dxfattribs={"layer":table})
        mmap(ob,p,p["datum_world_mm"])
        upper=max(upper,np.abs((p["_local"]+pi)[:,:2]).max())
    d.set_modelspace_vport(max(upper*2.65,15),center=(0,0))
    d.saveas(path)
    read=audit(path)
    obs={o.dxf.name:o for o in read.modelspace().query("INSERT")}
    assert len(obs)==len(g["_pieces"])
    error=0.0
    for p in g["_pieces"]:
        label=p["id"].replace("-","_")
        [e]=read.blocks[label].query("MESH")
        expect_mesh(e,p,p["_local"])
        z=np.asarray(obs[label].dxf.insert)+g["datum_world_mm"]
        if expl:
            z-=p["explode_offset_mm"]
        err=np.max(np.abs((np.asarray([tuple(k) for k in e.vertices])+z)-p["_v"]))
        assert err<1e-8,(p["id"],err)
        error=max(error,float(err))
    return error

def lines_dim(target,x0,x1,y0,y,label,layer="DIMENSION"):
    def line(a,b): target.add_line(a,b,dxfattribs={"layer":layer})
    line((x0,y),(x1,y))
    delta=max((x1-x0)*.012, .35)
    for x in (x0,x1):
        line((x,y0),(x,y+delta))
        line((x-delta,y-delta),(x+delta,y+delta))
    target.add_text(label,height=max((x1-x0)*.025,.7),dxfattribs={"layer":layer}).set_placement(((x0+x1)/2,y+delta*.65))

def dxf_dim_pages(doc,m,pieces,source_shift,views,frame_mm):
    doc.layers.new("DIMENSION",dxfattribs={"color":8})
    doc.layers.new("DATUM",dxfattribs={"color":6})
    for order,kind in enumerate(views):
        v=np.concatenate([projected(p["_v"]-source_shift,kind) for p in pieces])
        low=v.min(0)
        hi=v.max(0)
        # Same real unit scale in all cells, models are translated into a drafting grid.
        shift=np.array([(order%3)*frame_mm,-(order//3)*frame_mm])-(low+hi)*.5
        for p in pieces:
            layer="V_"+p["id"].replace("-","_")
            if layer not in doc.layers:
                q=doc.layers.new(layer,dxfattribs={"color":7})
                q.rgb=color_hex(colors[p["material"]])
            # Frozen plan footprint of the machined disks is truly circular.
            if kind=="TOP" and p["owner"]=="P01":
                m.add_circle(shift+(projected(p["_v"]-source_shift,kind).min(0)+projected(p["_v"]-source_shift,kind).max(0))/2,6000,
                             dxfattribs={"layer":layer})
            else:
                diff=shift-projected(source_shift,kind)
                for poly in polygons(p["_contours"][kind]):
                    for q in (poly.exterior,*poly.interiors):
                        m.add_lwpolyline([(x+diff[0],y+diff[1]) for x,y in list(q.coords)[:-1]],close=True,
                                          dxfattribs={"layer":layer})
        lx,ly=low+shift
        hx,hy=hi+shift
        amount=frame_mm*.036
        lines_dim(m,lx,hx,ly,ly-amount,n(hx-lx)+" mm")
        m.add_text(kind+"   /   "+n(hx-lx)+" x "+n(hy-ly)+" mm",
                   height=frame_mm*.028,dxfattribs={"layer":"DATUM"}).set_placement((lx,hy+amount))
        # Axis marker and actual vertical dimension alongside each view.
        xx=hx+amount
        m.add_line((xx,ly),(xx,hy),dxfattribs={"layer":"DIMENSION"})
        for yp in (ly,hy):
            m.add_line((hx,yp),(xx+amount*.23,yp),dxfattribs={"layer":"DIMENSION"})
        m.add_text(n(hy-ly),height=frame_mm*.022,dxfattribs={"layer":"DIMENSION","rotation":90}).set_placement((xx+amount*.22,(ly+hy)/2))
    return len(m)

def export_piece(g,p,directory):
    fn=directory/"parts"/f"{p['id']}.dxf"
    d=new_dxf()
    m=mmesh(d.modelspace(),p,p["_local"])
    mmap(m,p,p["datum_world_mm"])
    d.set_modelspace_vport(max(p["dimensions_mm"])*1.42,center=(0,0))
    layout=d.layouts.new("PART_DRAWING_MM")
    stride=max(p["dimensions_mm"])*1.40
    count=dxf_dim_pages(d,layout,[p],np.asarray(p["datum_world_mm"]),["TOP","FRONT","RIGHT"],stride)
    assert count>=18
    d.saveas(fn)
    re=audit(fn)
    [e]=re.modelspace().query("MESH")
    expect_mesh(e,p,p["_local"])
    tags=e.get_xdata("C01_A01")
    assert tags[0].value==p["id"] and tuple(tags[2].value)==tuple(p["datum_world_mm"])
    assert len(re.layouts.get("PART_DRAWING_MM"))==count

def svg_open(w,h):
    return [f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">',
        """<style>text{font-family:system-ui,'Noto Sans CJK SC',sans-serif;fill:#edf1f7}.small{fill:#adbed4}
        .mono{font-family:ui-monospace,monospace;letter-spacing:.04em}.dim{fill:#bcd8ea}.accent{fill:#eac889}</style>""",
        f'<rect width="{w}" height="{h}" fill="#11192a"/>']

def svtxt(out,x,y,word,size=14,cls="",align="start"):
    out.append(f'<text x="{x}" y="{y}" text-anchor="{align}" font-size="{size}" class="{cls}">{escape(word)}</text>')

def svline(out,pts,color="#687c9b",width=1):
    coords=" ".join(f"{x:.2f},{y:.2f}" for x,y in pts)
    out.append(f'<polyline points="{coords}" fill="none" stroke="{color}" stroke-width="{width}"/>')

def svdim(out,a,b,xaxis,label):
    svline(out,[a,b],"#9bb9d0")
    for x,y in (a,b):
        svline(out,[(x-4,y+4),(x+4,y-4)],"#b7d5e8")
    cx=(a[0]+b[0])/2; cy=(a[1]+b[1])/2
    if xaxis:
        svtxt(out,cx,cy-6,label,14,"dim","middle")
    else:
        svtxt(out,cx+7,cy+4,label,14,"dim")

def svpanel(out,pieces,kind,box,scale,subtext=""):
    x,y,w,h=box
    out.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="10" fill="#182237" stroke="#364966"/>')
    svtxt(out,x+20,y+28,axes[kind][-1],17)
    if subtext:
        svtxt(out,x+w-18,y+29,subtext,12,"mono small","end")
    whole=np.concatenate([projected(p["_v"],kind) for p in pieces])
    lo=whole.min(0); hi=whole.max(0)
    mid=(lo+hi)/2
    ctr=(x+w*.46,y+h*.535)
    def px(q):
        return (ctr[0]+(q[0]-mid[0])*scale,ctr[1]-(q[1]-mid[1])*scale)
    _,_,depth,sgn,_=axes[kind]
    for p in sorted(pieces,key=lambda j:j["_center"][depth]*sgn):
        g=p["_contours"][kind]
        paths=[]
        for poly in polygons(g):
            for ring in (poly.exterior,*poly.interiors):
                pts=[px(q) for q in list(ring.coords)[:-1]]
                paths.append("M"+" L".join(f"{a:.3f},{b:.3f}" for a,b in pts)+" Z")
        out.append(f'<path d="{" ".join(paths)}" fill="{colors[p["material"]]}" fill-rule="evenodd" stroke="#40516c" stroke-width=".68"/>')
    (lx,tt),(rx,bb)=px((lo[0],hi[1])),px((hi[0],lo[1]))
    dy=bb+30; dx=rx+20
    svline(out,[(lx,bb),(lx,dy+5)],"#526786")
    svline(out,[(rx,bb),(rx,dy+5)],"#526786")
    svdim(out,(lx,dy),(rx,dy),True,n(hi[0]-lo[0]))
    svline(out,[(rx,tt),(dx+4,tt)],"#526786")
    svline(out,[(rx,bb),(dx+4,bb)],"#526786")
    svdim(out,(dx,tt),(dx,bb),False,n(hi[1]-lo[1]))

def write_leaf_svg(p,dest):
    out=svg_open(1200,515)
    svtxt(out,40,38,"C01-A01  /  PART DATUM  /  "+p["id"],17,"mono accent")
    svtxt(out,40,77,p["label"],32)
    svtxt(out,40,104,p["source"],15,"mono small")
    sz=max(p["dimensions_mm"])
    scale=min(265/sz,220/sz)
    for i,k in enumerate(["TOP","FRONT","RIGHT"]):
        svpanel(out,[p],k,(35+i*385,126,365,310),scale,p["id"])
    svtxt(out,40,468,"装配原点  ("+", ".join(n(q,3) for q in p["datum_world_mm"])+") mm",16,"dim")
    svtxt(out,40,493,"尺寸为装配轴向包围尺寸。该网格为最小单件，不再人工拆分。",15,"small")
    out.append("</svg>")
    dest.write_text("\n".join(out),encoding="utf-8")

def write_group_svg(g,directory):
    out=svg_open(1680,906)
    svtxt(out,53,42,"C01-A01  /  OBJECT CAD  /  "+g["id"],20,"mono accent")
    svtxt(out,53,90,g["name"]+" · 单对象 CAD",40)
    svtxt(out,53,125,f'{len(g["_pieces"])} 件 · 五向同尺度投影 · 真值坐标与分件编号见 DXF',18,"small")
    units_span=max(g["dimensions_mm"])
    scale=min(405/units_span,228/units_span)
    for i,kind in enumerate(axes):
        xx=53+(i%3)*535;y=151+(i//3)*350
        svpanel(out,g["_pieces"],kind,(xx,y,512,326),scale,g["id"])
    x,y=1123,501
    out.append(f'<rect x="{x}" y="{y}" width="512" height="326" rx="10" fill="#182237" stroke="#364966"/>')
    svtxt(out,x+24,y+38,"装配原点与接续",24)
    svtxt(out,x+24,y+80,"X 右 · Y 后 · Z 上  /  mm",17,"small")
    svtxt(out,x+24,y+109,"世界原点  ("+", ".join(n(j,3) for j in g["datum_world_mm"])+")",16,"dim")
    svtxt(out,x+24,y+140,"包围尺寸  "+" × ".join(n(a) for a in g["dimensions_mm"]),18,"dim")
    for i,seg in enumerate(g["assembly_notes"]):
        svtxt(out,x+24,y+181+i*33,seg,16,"small")
    svtxt(out,53,872,"轮廓来自冻结的 C01 几何。着色用于识别部件，真实遮挡可对照独立轴测。",18,"small")
    out.append("</svg>")
    (directory/"cad.svg").write_text("\n".join(out),encoding="utf-8")

NOTES={
 "01":["上层压边复位后外径仍为 Ø12000。","盘底世界 Z0，顶面 Z460。","两层均保留圆盘外缘。"],
 "02":["安装面世界 Z650，厚 16。","水域扣除桂岛，外缘上限 Ø9360。","单件标高体，倒影和波纹不在 CAD 中拆分。"],
 "03":["环道标称径向 920，走面 Z1060。","台阶、拱桥处按总装保留栏杆开口。","栏杆按池侧/外沿编号，再逐柱逐枋查尺寸。"],
 "04":["四个踏板按正门轴 X0 排列。","各级升 150，顶步接 Z1060 环道。","开口宽 2160，踏板宽 1980。"],
 "05":["基体、覆土、落台及踏石各自独立。","西端桥头在 Z1060 接入。","桂树、玉兔与岛内石按相邻装配件复位。"],
 "06":["桥两端 Z1060，中心距 2760。","宽 1040，拱顶 Z1590。","两侧栏件保留方向，桥下为真孔。"],
 "07":["西廊与转角段各有廊基、柱梁和栏枋。","回装后西端承接环岸，东端接小殿。","瓦顶属于 P09，不混入本图。"],
 "08":["立柱、梁、侧/背墙与正面窗格独立。","本体轴线按总装保持 −22°。","P09 殿瓦顶、P12 檐灯另件回装。"],
 "09":["西廊、转折、殿为仨屋面模块。","每段都有瓦面包络、主脊和两脊头。","瓦片纹理尚未逐瓦建模。"],
 "10":["主干、接合体、根须/主枝与桂冠分组。","接口以试体几何为准，冠层是体积包络。","回装树根世界点 (−820, 295, 1020)。"],
 "11":["只装一只。躯干、头、耳、尾和双前爪拆开。","定位世界点 (1260, −795, 1020)。","头向右侧开水面，不是绑定或动画资产。"],
 "12":["底座 → 发光罩 → 顶盖 → 吊杆。","发光罩与结构件独立。","装回小殿檐下，只保留这一处暖灯。"],
 "13":["岸边景石、岛内景石和低矮岸草分组。","每块石、每团草都有独立 ID 和位置。","从顶视核对没有扩出圆盘外缘。"],
}
PIECE_LABELS={
 "circular_lower_base":"下层盘体","circular_upper_coping":"上层压边","water_surface_datum":"静水面基准",
 "waterfront_annulus":"环岸承台","irregular_island_socket":"桂岛基体","island_turf_cap":"桂岛覆土盖层",
 "bridge_landing_curb":"岛侧桥头落台","bridge_arch_deck":"单孔拱桥本体",
 "rabbit_body":"玉兔躯干","rabbit_head":"玉兔头","rabbit_haunch":"玉兔髋腹","rabbit_tail":"玉兔尾",
 "amber_diffuser":"暖色发光罩","lantern_cap":"灯笼顶盖","lantern_foot":"灯笼底座","lantern_hanger":"灯笼吊杆",
}
def leaf_label(source, section):
    if source in PIECE_LABELS:return PIECE_LABELS[source]
    for key,word in [
        ("_ridge_tip","脊头"),("_ridge","主脊"),("_eaves","瓦面包络"),
        ("island_paver","踏石"),("entry_tread","踏板"),("flanking_stringer","边梁"),
        ("_post_","立柱"),("eave_beam","檐梁"),("foot_beam","下梁"),("upper_beam","上梁"),
        ("column_","柱"),("wall","墙片"),("lattice_vertical","窗格竖梃"),("lattice_horizontal","窗格横档"),
        ("front_panel","门窗板"),("_guard_","栏枋"),("trunk_joint","主干衔接体"),
        ("trunk_","主干段"),("branch_","根须／枝"),("canopy_mass","冠层簇"),
        ("ear_","耳"),("foot_","前爪"),("eye_","眼"),("rock_plant","岸草簇"),("rock_","景石"),
        ("_plinth_","下横枋"),("_rail_","横栏"),("_base","基础"),("_cap","盖层"),
    ]:
        if key in source:
            if source.endswith("_cap") and "_post_" in source:
                word="柱帽"
            if source.endswith("_shoe") or "_shoe_" in source:
                word="柱础"
            return section+" · "+word
    return section

def collapse(part):
    return {k:v for k,v in part.items() if not k.startswith("_")}

def main():
    count=0
    report={"version":"C01-A01 object CAD/1","source_mesh_sha256":SOURCE_HASH,
            "source_datum_sha256":DATUM_HASH,"unchanged_concept_sha256":meta["concept_sha256"],
            "ezdxf":ezdxf.__version__,"objects":{}}
    result=[]
    rows=[]
    for design in meta["parts"]:
        nn=design["id"]; ident="P"+nn
        source=[r for r in raw["meshes"] if r["part"]==nn]
        dd=ROOT/"objects"/ident
        (dd/"parts").mkdir(parents=True,exist_ok=True)
        whole=np.concatenate([np.asarray(r["v"]) for r in source])
        G={
            "id":ident,"name":design["name"],"name_en":design["en"],"datum_world_mm":box_origin(whole),
            "bounds_world_mm":[whole.min(0).tolist(),whole.max(0).tolist()],
            "dimensions_mm":np.ptp(whole,axis=0).tolist(),"assembly_notes":NOTES[nn],
            "part_count":len(source),"_pieces":[],
        }
        sections={}
        for j,node in enumerate(source,start=1):
            v=np.asarray(node["v"]);f=np.asarray(node["f"]);center=(v.min(0)+v.max(0))*.5
            L=np.asarray(box_origin(v)); label,dx=explode_rule(nn,node["name"],center)
            if label not in sections:
                sections[label]={"id":chr(65+len(sections)),"name":label,"color":legend_colors[len(sections)%len(legend_colors)],"parts":[]}
            ix=f"{ident}-{j:03d}"
            sect=sections[label]
            sect["parts"].append(ix)
            P={
                "id":ix,"source":node["name"],"owner":ident,"material":node["color"],"section":sect["id"],
                "label":leaf_label(node["name"],label),"datum_world_mm":L.tolist(),"center_world_mm":center.tolist(),
                "dimensions_mm":np.ptp(v,axis=0).tolist(),"explode_offset_mm":[float(k) for k in dx],"_v":v,"_center":center,
                "_local":v-L,"_f":f,"_contours":{k:contours(v,f,k) for k in axes},
                "mesh_sha256":hashlib.sha256(json.dumps([node["v"],node["f"]],separators=(",",":")).encode()).hexdigest(),
            }
            G["_pieces"].append(P)
            export_piece(G,P,dd)
            write_leaf_svg(P,dd/"parts"/f"{ix}.svg")
            rows.append((ix,ident,sect["id"],label,P["label"],node["name"],node["color"],
                         *[n(a,5) for a in P["dimensions_mm"]],
                         *[n(a,5) for a in P["datum_world_mm"]],
                         *[n(a,5) for a in P["explode_offset_mm"]]))
        G["sections"]=list(sections.values())
        unique=len({tuple(p["explode_offset_mm"]) for p in G["_pieces"]})
        assert unique>1 or len(source)==1,ident
        er=group_dxf(G,G["name"],dd,False)
        ex=group_dxf(G,G["name"],dd,True)
        d=new_dxf()
        stride=max(G["dimensions_mm"])*1.36
        en=dxf_dim_pages(d,d.modelspace(),G["_pieces"],np.asarray(G["datum_world_mm"]),list(axes),stride)
        d.set_modelspace_vport(stride*2.45,center=(stride,-stride*.48))
        d.saveas(dd/"projections.dxf")
        vro=audit(dd/"projections.dxf")
        assert len(vro.modelspace())==en
        write_group_svg(G,dd)
        G["parts"]=[collapse(p) for p in G["_pieces"]]
        result.append(collapse(G))
        report["objects"][ident]={"parts":len(source),"functional_groups":len(sections),"unique_explode_offsets":unique,
            "max_assembled_world_reconstruction_error_mm":er,"max_exploded_reverse_error_mm":ex,
            "object_projection_entities":en,"object_axis_dimensions_mm":G["dimensions_mm"],
            "object_dxf_readbacks":3,"part_dxf_readbacks":len(source),
            "leaf_represented_as_single_piece":len(source)==1}
        count+=len(source)
        print(ident,"•",len(source),"part DXFs / SVGs; group and reverse reassembly pass",flush=True)
    assert count==len(raw["meshes"])==sum(p["objects"] for p in meta["parts"])==468
    (ROOT/"manifest.json").write_text(json.dumps({"revision":"C01-A01","units":"mm","source_mesh_sha256":SOURCE_HASH,
        "axes":meta["axes"],"objects":result},ensure_ascii=False,indent=2)+"\n",encoding="utf-8")
    with (ROOT/"parts.csv").open("w",encoding="utf-8-sig",newline="") as f:
        w=csv.writer(f); w.writerow(["part_id","object_id","section","functional_group","name_cn","source_mesh","material",
            "x_size_mm","y_size_mm","z_size_mm","world_x_mm","world_y_mm","world_z_mm","explode_dx_mm","explode_dy_mm","explode_dz_mm"])
        w.writerows(rows)
    report["object_count"]=len(result)
    report["minimum_part_count"]=count
    report["validated_dxf_count"]=count+3*len(result)
    report["dimensioned_drawing_count"]=count+len(result)
    report["dxf_audit_errors"]=0
    (ROOT/"verification.json").write_text(json.dumps(report,ensure_ascii=False,indent=2)+"\n",encoding="utf-8")
    print(f"{len(result)} objects, {count} parts, {report['validated_dxf_count']} DXFs independently read back.",flush=True)

if __name__=="__main__":
    main()
