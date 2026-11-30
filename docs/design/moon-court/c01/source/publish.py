"""Publish the object studies, non-overlapping part plates, and offline index."""
from functools import lru_cache
from html import escape as h
import json
import os
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont
import numpy as np

from build_objects import ROOT, axes, colors, contours, n, polygons, raw, svg_open, svtxt

manifest=json.loads((ROOT/"manifest.json").read_text())
render=json.loads((ROOT/"data/render-cameras.json").read_text())
models={(x["part"],x["name"]):x for x in raw["meshes"]}
COLS=("#101628","#171f32","#354964","#eff1f4","#aebcd0","#e9ca92","#a6c8de")
BG,PANEL,BORDER,INK,SUB,GOLD,BLUE=COLS

@lru_cache(None)
def font(size,role="sans"):
    paths={
        "sans":("/usr/share/fonts/google-noto-sans-cjk-vf-fonts/NotoSansCJK-VF.ttc","Regular"),
        "serif":("/usr/share/fonts/google-noto-serif-cjk-vf-fonts/NotoSerifCJK-VF.ttc","Medium"),
        "mono":("/usr/share/fonts/google-noto/NotoSansMono-Regular.ttf",""),
    }
    path,weight=paths[role]
    path=os.environ.get("C01_"+role.upper(),path)
    f=ImageFont.truetype(path,size,index=2 if path.endswith(".ttc") else 0)
    if weight and path.endswith(".ttc"):
        f.set_variation_by_name(weight)
    return f

def dims(p):
    return " × ".join(n(k) for k in p["dimensions_mm"])

def crop_ok(path,dim):
    with Image.open(path) as im:
        assert im.mode=="RGBA" and im.size==tuple(dim),path
        b=im.getchannel("A").getbbox()
        assert b and min(b[0],b[1],im.width-b[2],im.height-b[3])>=7,(path,b)
        return list(b)

def explode_board(g):
    ident=g["id"]; enc=ROOT/"objects"/ident
    s=render[ident]
    all_bounds={mode:crop_ok(enc/f"raw-{mode}.png",s[mode]["image_size"]) for mode in ["assembled","exploded"]}
    pins=s["exploded"]["pins"]
    by_id={sec["id"]:sec for sec in g["sections"]}
    assert {p["id"] for p in pins}==set(by_id)
    assert all(p["visible_by_pick_ray"] and p["part"] in by_id[p["id"]]["parts"] for p in pins)
    bmp=Image.new("RGB",(1600,1110),BG)
    d=ImageDraw.Draw(bmp)
    def text(x,y,label,size=17,fg=INK,role="sans",anchor="la"):
        d.text((x,y),label,font=font(size,role),fill=fg,anchor=anchor)
    def frame(x,y,w,ht):
        d.rounded_rectangle((x,y,x+w,y+ht),10,fill=PANEL,outline=BORDER,width=2)
    def show(mode,x,y,w):
        img=Image.open(enc/f"raw-{mode}.png").convert("RGBA")
        im=img.resize((w,round(w*img.height/img.width)),Image.Resampling.LANCZOS)
        bmp.paste(im,(x,y),im)
        return x,y,*im.size
    text(56,45,"MOON COURT   /   C01–A01     "+ident,20,GOLD,"mono")
    text(56,84,g["name"]+" · 独立拆件",49,INK,"serif")
    line="按装配坐标拆分，字母定位到实际可见表面；所有编号件另见铺排页。"
    if g["part_count"]==1:
        line="水面是一个带岛孔的标高体，本身没有子件。以下为单件图与定位。"
    text(56,160,line,20,SUB)
    text(1538,51,"OBJECT BREAKDOWN",21,BLUE,"mono",anchor="ra")
    text(1538,94,str(g["part_count"]).zfill(3)+" INDIVIDUAL PARTS",17,SUB,"mono",anchor="ra")
    d.line(((57,193),(1542,193)),fill=BORDER,width=2)
    frame(56,214,1067,834)
    frame(1140,214,402,834)
    text(80,236,"拆件轴测" if g["part_count"]>1 else "单件定位",23)
    text(1094,246,"DISPLAY OFFSETS / MM",15,SUB,"mono",anchor="ra")
    ox,oy,w,hh=show("exploded",85,271,1018)
    if g["part_count"]==1:
        text(93,986,"总体定位  Z650   /   水域外径上限 9360   /   厚 16 mm",18,BLUE)
    else:
        text(93,986,"画面中的分离量不用于回装。逐件位移和装配坐标见 CSV 与 DXF。",17,SUB)
    for side in (0,1):
        selected=sorted([p for p in pins if int(p["uv"][0]>.495)==side],key=lambda p:p["uv"][1])
        prev=254
        for i,p in enumerate(selected):
            attach=(ox+p["uv"][0]*w,oy+p["uv"][1]*hh)
            yy=min(972-35*(len(selected)-1-i),max(prev+43,round(attach[1])))
            prev=yy
            badge=89 if side==0 else 1089
            t=badge+17*(1 if side==0 else -1)
            bend=badge+47*(1 if side==0 else -1)
            col=by_id[p["id"]]["color"]
            d.line((attach,(bend,yy),(t,yy)),fill=col,width=2,joint="curve")
            a,b=attach
            d.ellipse((a-4,b-4,a+4,b+4),fill=col)
            d.rounded_rectangle((badge-16,yy-15,badge+16,yy+15),radius=5,fill=col)
            text(badge,yy,p["id"],19,BG,"mono",anchor="mm")
    text(1164,235,"回装位置",23)
    show("assembled",1150,277,379)
    d.line(((1163,530),(1517,530)),fill=BORDER)
    text(1164,550,"功能组与编号",23)
    for i,sec in enumerate(g["sections"]):
        y=594+i*59
        d.rounded_rectangle((1164,y+2,1191,y+27),5,fill=sec["color"])
        text(1178,y+14,sec["id"],16,BG,"mono",anchor="mm")
        text(1206,y-2,sec["name"],20)
        text(1206,y+27,f"{len(sec['parts'])} 件   /   图钉 {next(p['part'] for p in pins if p['id']==sec['id'])}",14,SUB)
    d.line(((1163,963),(1517,963)),fill=BORDER)
    text(1164,983,"包围尺寸  "+dims(g)+" mm",16,BLUE)
    text(57,1074,"X 右 · Y 后 · Z 上     /     毫米     /     几何试体，背景与材质另按 C01 定稿验收",17,SUB)
    bmp.save(enc/"exploded.png",optimize=True)
    return {"render_bounds":all_bounds,"visible_verified_callouts":len(pins),"no_cropped_views":True}

def plate_tiles(g, part_batch, page, total):
    out=svg_open(1450,1340)
    svtxt(out,45,48,"C01 / DISASSEMBLY TRAY  /  "+g["id"]+f"   {page:02d}/{total:02d}",22,"mono accent")
    svtxt(out,45,98,g["name"]+" · 逐件铺排",37)
    ids=[]
    labels={s["id"]:s for s in g["sections"]}
    for i,p in enumerate(part_batch):
        x=45+(i%4)*342
        y=136+(i//4)*191
        w,ht=332,180
        out.append(f'<rect x="{x}" y="{y}" width="{w}" height="{ht}" rx="8" fill="#182237" stroke="#364966"/>')
        raw_part=models[(g["id"][1:],p["source"])]
        v=np.asarray(raw_part["v"]);f=np.asarray(raw_part["f"])
        gc={k:contours(v,f,k) for k in ["TOP","FRONT","RIGHT"]}
        kind=max(gc,key=lambda k:gc[k].area)
        geom=gc[kind]
        lx,ly,hx,hy=geom.bounds
        factor=min((w-62)/(hx-lx),(ht-81)/(hy-ly))
        cx=x+w*.50;cy=y+ht*.52
        paths=[]
        for poly in polygons(geom):
            for ring in (poly.exterior,*poly.interiors):
                paths.append("M"+" L".join(f"{cx+(a-(lx+hx)/2)*factor:.3f},{cy-(b-(ly+hy)/2)*factor:.3f}" for a,b in list(ring.coords)[:-1])+" Z")
        sw=labels[p["section"]]["color"]
        out.append(f'<path d="{" ".join(paths)}" fill="{colors[p["material"]]}" fill-rule="evenodd" stroke="#43546e" stroke-width="1.1"/>')
        out.append(f'<rect x="{x+9}" y="{y+9}" width="24" height="24" rx="4" fill="{sw}"/>')
        out.append(f'<text x="{x+21}" y="{y+26}" text-anchor="middle" font-family="monospace" font-size="14" style="fill:#101628">{p["section"]}</text>')
        svtxt(out,x+40,y+27,p["id"],16,"mono")
        svtxt(out,x+w-11,y+26,axes[kind][-1].split("/")[0].strip(),12,"small","end")
        svtxt(out,x+12,y+149,p["label"],13,"small")
        svtxt(out,x+12,y+169,dims(p)+" mm",13,"dim")
        ids.append(p["id"])
    svtxt(out,45,1305,"铺排采用单件自动缩放，仅用于逐件点数与辨形。实际尺寸及回装坐标仍以单件图为准。",17,"small")
    out.append("</svg>")
    return "\n".join(out),ids

CSS=""":root{color-scheme:dark;--bg:#101628;--panel:#181f32;--ink:#f0f1f2;--muted:#b0bdd1;--edge:#344661;--accent:#edca8e;--cool:#b9d6e9}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--ink);font:16px/1.64 system-ui,'Noto Sans CJK SC',sans-serif}
main{max-width:1420px;width:95vw;margin:auto;padding:2.4rem 0 5rem}a{color:var(--cool);text-underline-offset:.2em}a:hover{color:var(--accent)}
b,strong{color:var(--ink)}h1{font:600 clamp(2rem,5vw,4rem)/1.12 'Noto Serif CJK SC',serif;margin:.4em 0}
h2,h3,p{margin:.42em 0 .68em}h2{font-size:1.43rem}h3{font-size:1.08rem}p,li,small{color:var(--muted)}
.mini,small,.spec{letter-spacing:.074em}.spec{font-family:ui-monospace,monospace;color:var(--accent);font-size:.86rem}
header{border-block:1px solid var(--edge);padding:1.2rem 0 1.35rem}nav.buttons{display:flex;flex-wrap:wrap;gap:.55rem;margin-top:1rem}
nav.buttons a{border:1px solid var(--edge);border-radius:.26rem;text-decoration:none;padding:.39rem .70rem}
.grid,.object-grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:1rem;margin:1.25rem 0}
.object-grid{grid-template-columns:repeat(3,minmax(0,1fr))}
article,.box{background:var(--panel);border:1px solid var(--edge);border-radius:.48rem;padding:1rem}
img{width:100%;display:block;height:auto}img.tile{height:215px;object-fit:contain;background:#111a2a;border-radius:.24rem}
.hero{aspect-ratio:138/100;object-fit:contain;background:#111a2a;border-radius:.25rem}.span{margin:1.25rem 0}
label{color:var(--muted);display:inline-flex;flex-wrap:wrap;gap:.72em;align-items:center;margin:.5em 0}.table-holder{overflow:auto}
input,select{color:var(--ink);background:var(--panel);border:1px solid var(--edge);border-radius:.26em;padding:.43em .58em}
table{border-collapse:collapse;width:100%;min-width:700px;font-size:.93em}th,td{border-bottom:1px solid var(--edge);padding:.48em .56em;text-align:left}
td:first-child{font:500 1em ui-monospace,monospace;white-space:nowrap;color:var(--accent)}tr:hover td{background:#1b2841}
details{margin:1rem 0;padding:.65rem 1rem;border:1px solid var(--edge);border-radius:.4rem;color:var(--cool)}
summary{cursor:pointer}sup{font-size:.8em}a:focus-visible,summary:focus-visible,input:focus-visible{outline:2px solid var(--accent)}
@media(max-width:920px){.object-grid{grid-template-columns:repeat(2,minmax(0,1fr))}}
@media(max-width:620px){.grid,.object-grid{grid-template-columns:1fr}main{padding-top:1.15rem}}
"""
FILTER="""<script>
const box=document.querySelector('input[data-filter]'), group=document.querySelector('select[data-filter]');
const status=document.querySelector('[data-status]');
function filter() {
  const q=box?box.value.toLowerCase().trim():'', s=group?group.value:'';
  let count=0;
  for(const item of document.querySelectorAll('[data-item]')) {
    let found=item.dataset.match.toLowerCase().includes(q) && (!s||item.dataset.group===s);
    item.hidden=!found;
    count+=found;
  }
  if(status)status.textContent=count+' 项';
}
box?.addEventListener('input',filter); group?.addEventListener('change',filter);
filter();
</script>
"""
def page_open(title,css):
    return (f'<!doctype html><html lang="zh-Hans"><head><meta charset="utf-8">'
            f'<meta name="viewport" content="width=device-width,initial-scale=1"><title>{h(title)}</title>'
            f'<link rel="stylesheet" href="{css}"></head><body><main>')

def buttons(items):
    return '<nav class="buttons">'+"".join(f'<a href="{h(t)}">{h(label)}</a>' for t,label in items)+"</nav>"

def thumb(src,label,classes="hero"):
    return f'<a href="{h(src)}"><img class="{classes}" src="{h(src)}" alt="{h(label)}" loading="lazy"></a>'

def object_index(g,plates):
    ident=g["id"]
    section_by_id={s["id"]:s for s in g["sections"]}
    out=[page_open(ident+" · "+g["name"],"../../style.css")]
    out.append('<header><a href="../../index.html">← 逐对象总览</a>')
    out.append(f'<div class="spec">OBJECT / {ident} • C01–A01</div><h1>{h(g["name"])}</h1>')
    out.append(f'<p>{g["part_count"]} 件 · 包围尺寸 {h(dims(g))} mm · Z 向上</p>')
    out.append(buttons([("assembled.dxf","3D 装配 CAD"),("projections.dxf","2D 五向 CAD"),("exploded.dxf","拆件姿态 CAD"),
                        ("cad.svg","带尺寸多视图"),("exploded.png","编号拆件图")]))
    out.append('</header><section class="grid">')
    out.append('<article><h2>装配状态</h2>'+thumb("raw-assembled.png",g["name"]+"原位装配")+
               '<ul>'+"".join(f'<li>{h(k)}</li>' for k in g["assembly_notes"])+"</ul></article>")
    out.append('<article><h2>拆件状态</h2>'+thumb("exploded.png",g["name"]+"拆件轴测及编号索引")+
               '<p>拆件位移只用于读图。按 CAD 和零件清单中的原位坐标回装。</p></article></section>')
    out.append('<article><h2>五向尺寸图</h2>'+thumb("cad.svg",g["name"]+"的五向尺寸基准","")+"</article>")
    out.append('<section class="span"><h2>全零件铺排</h2><p>所有编号件不遮挡地铺开。每页最多 24 件，详细尺寸见单件图。</p>')
    out.append(buttons([(q["file"],f'第 {q["page"]} 页 · {len(q["parts"])} 件') for q in plates]))
    out.append('<details><summary>展开第一页预览</summary>'+thumb(plates[0]["file"],g["name"]+"零件排布第一页","")+'</details></section>')
    out.append(f'<section><h2>逐件清单 <small data-status>{g["part_count"]} 项</small></h2>')
    out.append('<label>按编号 / 名称搜索 <input data-filter placeholder="如 P03-015、柱帽"></label> ')
    out.append('<label>功能组 <select data-filter><option value="">全部</option>'+
               "".join(f'<option value="{s["id"]}">{s["id"]} · {h(s["name"])}</option>' for s in g["sections"])+"</select></label>")
    out.append('<div class="table-holder"><table><thead><tr><th>零件 ID</th><th>功能组与零件</th><th>世界轴包围尺寸 mm</th><th>独立文件</th></tr></thead><tbody>')
    for p in g["parts"]:
        ident=p["id"]; s=p["section"]; label=p["label"]
        match=h(" ".join([ident,label,p["source"],section_by_id[s]["name"]]),quote=True)
        out.append(f'<tr data-item data-match="{match}" data-group="{s}"><td>{ident}</td><td>{s} · {h(label)}<br><small>{h(p["source"])}</small></td>'
                   f'<td>{h(dims(p))}</td><td><a href="parts/{ident}.svg">三视图</a> · <a href="parts/{ident}.dxf">零件 DXF</a></td></tr>')
    out.append("</tbody></table></div></section>"+FILTER+"</main></body></html>")
    return "\n".join(out)

def root_index(objects,pages,proof):
    out=[page_open("桂岛环水 · 逐对象 CAD","style.css")]
    out.append('<header><div class="spec">C01–A01 · OBJECT STUDIES</div><h1>桂岛环水 · 逐对象 CAD</h1>')
    out.append(f'<p>{len(objects)} 个场景对象各有 CAD 与拆件图。{proof["minimum_part_count"]} 个最小件都有编号、独立 CAD、尺寸图和回装坐标。'
               '装配沿用 C01 定稿，背景照原图，不把雾、月影做成 CAD 零件。</p>')
    out.append(buttons([("parts.csv","全零件清单 CSV"),("manifest.json","坐标与拆件位移"),("verification.json","验收记录"),
                        ("c01-object-parts.blend","Blender 可编辑试体"),("README.md","图纸使用说明")]))
    out.append('</header><section class="grid"><article><h2>背景定稿</h2>'+thumb("c01-concept.png","不变的月宫圆盆景定稿")+
               '</article><article><h2>总装参照</h2>'+thumb("c01-site-reference.png","C01-A01现场总装参考投影")+"</article></section>")
    out.append(f'<h2>逐对象索引 <small data-status>{len(objects)} 项</small></h2><label>按对象编号和名称查找 <input data-filter placeholder="如 P09 或 三段瓦顶"></label>')
    out.append('<section class="object-grid">')
    for g in objects:
        k=g["id"]; label=g["name"]; p=f"objects/{k}/"
        terms=h(k+" "+label+" "+g["name_en"],quote=True)
        out.append(f'<article data-item data-match="{terms}"><div class="spec">{k} · {g["part_count"]} 件 · {len(pages[k])} 张铺排图</div>'
                   f'<h3><a href="{p}index.html">{h(label)} ↗</a></h3>'
                   f'<a href="{p}index.html"><img class="tile" src="{p}raw-assembled.png" alt="{h(label)}"></a>'
                   f'{buttons([(p+"cad.svg","多视图"),(p+"exploded.png","拆件图"),(p+"assembled.dxf","3D CAD")])}</article>')
    out.append('</section>'+FILTER+'</main></body></html>')
    return "\n".join(out)

def main():
    proof=json.loads((ROOT/"verification.json").read_text())
    result={}
    count=0
    observed=set()
    for g in manifest["objects"]:
        ident=g["id"]; folder=ROOT/"objects"/ident
        result[ident]=[]
        proof["objects"][ident].update(explode_board(g))
        total=(g["part_count"]+23)//24
        for i in range(total):
            svg,ids=plate_tiles(g,g["parts"][i*24:(i+1)*24],i+1,total)
            file=f"plate-{i+1:02d}.svg"
            (folder/file).write_text(svg,encoding="utf-8")
            assert not (observed&set(ids))
            observed.update(ids)
            result[ident].append({"page":i+1,"file":file,"parts":ids})
            count+=1
        (folder/"index.html").write_text(object_index(g,result[ident]),encoding="utf-8")
    assert observed=={p["id"] for g in manifest["objects"] for p in g["parts"]}
    proof["exploded_diagrams"]=len(manifest["objects"])
    proof["part_tray_pages"]=count
    proof["unique_parts_on_trays"]=len(observed)
    proof["ray_verified_exploded_callouts"]=sum(o["visible_verified_callouts"] for o in proof["objects"].values())
    (ROOT/"verification.json").write_text(json.dumps(proof,ensure_ascii=False,indent=2)+"\n")
    (ROOT/"data/part-trays.json").write_text(json.dumps(result,ensure_ascii=False,indent=2)+"\n")
    (ROOT/"style.css").write_text(CSS)
    (ROOT/"index.html").write_text(root_index(manifest["objects"],result,proof),encoding="utf-8")
    print(f"C01 published {len(result)} independent exploded sheets and {count} non-overlapping part tray pages ({len(observed)} IDs).")

if __name__=="__main__":
    main()
