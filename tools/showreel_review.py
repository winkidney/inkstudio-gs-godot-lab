#!/usr/bin/env python3
"""Build the showcase's continuous camera track and editable corner captions."""
import argparse
from copy import deepcopy
from functools import lru_cache
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BADGE_XY = (28, 24)
LOWER_XY = (32, 950)
WIDTH = 1920

SHOWCASE_CAPTIONS = {
    "A02":("羽蛇","春分落日，光影连成蛇身"),
    "A03":("龙与窑","一口火，点亮窑炉"),
    "A04":("樱花四季","一株樱，走完一年"),
    "A05":("烟花 / 落雷 / 法阵","244 种像素特效，放进盆景"),
    "A06":("斗兽场","日落，火把逐支点亮"),
    "A07":("蛛网","萤火撞上丝弦"),
    "A08":("鲲鹏巡日","鲲游过落日"),
    "A09":("月宫","窗里点灯，药光飞向月亮"),
}
BROWSER_CAPTIONS = [
    ("神龛","水漫石阶"),
    ("镜庭","三池照见岸景"),
    ("水道","薄水淌过湿石"),
    ("洞窟","转过地上地下"),
    ("灯塔","灯束扫过雾岸"),
    ("雪亭","风里雨雪交替"),
    ("雨池","檐雨落池起纹"),
    ("第四门","门心变换形状"),
    ("灯笼","光点沿灯架转"),
    ("夜柜","小兽一惊，烟浮起"),
    ("燃烧","火从一点蔓延"),
    ("石像","石头碎落一地"),
    ("软物","软块下沉变形"),
    ("庭院","篝火旁萤火飘动"),
]
IDS = {"A02":"s17","A03":"kiln","A04":"shrine","A05":"linked-fx",
       "A06":"arena-daynight","A07":"spider-harp","A08":"whale-eclipse","A09":"moonrise"}

@lru_cache
def load(stem):
    return json.loads((ROOT / "tools" / f"showreel-{stem}.json").read_text(encoding="utf-8"))

def save(path, doc):
    path.write_text(json.dumps(doc, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")


def p(f,a,b,entry,exit):
    """Integrated smoothstep speed ramp, nearly linear between ramps (C2 endpoints)."""
    z=float(max(0.,min(b-a,f-a)))
    area=b-a-(entry+exit)/2
    def integral(t):
        return t**3*(1-.5*t)
    if z<entry:
        return entry*integral(z/entry)/area
    if z>b-a-exit:
        return 1-exit*integral((b-a-z)/exit)/area
    return (z-entry/2)/area

def posed(key):
    return {k:key[k] for k in ("yaw","pitch","zoom","pan") if k in key}

def blend(a,b,w):
    v={k:a[k]+(b[k]-a[k])*w for k in ("yaw","pitch")}
    v["zoom"] = math.exp(math.log(a["zoom"])*(1.-w)+math.log(b["zoom"])*w)
    v["pan"] = [i+(j-i)*w for i,j in zip(a["pan"],b["pan"])]
    return v

def arc(f,n,peak,extent):
    duration=n-1
    ramp=min(50.,duration*.22)
    return extent*(p(f,0,duration,ramp,ramp)-p(peak,0,duration,ramp,ramp))

def camera(f,d,key):
    return dict(frame=f,**{k: [round(x,9) for x in v] if isinstance(v,list) else round(v,9)
                           for k,v in d.items() if k!="frame"}, **key)

def cam_array(shot,f0,fn):
    shot["camera"]=[camera(i,fn(i+f0),{}) for i in range(shot["frames"])]

def s17(f):
    shots=load("s17")["shots"]
    wide,near=posed(shots[0]["camera"][0]),posed(shots[2]["camera"][0])
    q=p(f,18,224,47,48)-p(f,334,558,52,59)
    v=blend(wide,near,q)
    v["yaw"]+=arc(f,582,240,32.)
    return v

def s20(f):
    shots=load("kiln")["shots"]
    wide,near=posed(shots[0]["camera"][0]),posed(shots[1]["camera"][0])
    v=blend(wide,near,p(f,5,145,31,36)-p(f,153,264,36,42))
    v["yaw"]+=arc(f,480,146,27.)
    return v

def s15(f):
    s=load("moonrise")["shots"][0]["camera"]
    wide,near=posed(s[0]),posed(s[2])
    near_weight=p(f,67,162,41,31)-p(f,194,313,32,43)
    v=blend(wide,near,near_weight)
    # Keep the window aim and rabbit pose nearly fixed where they read best.
    # Yaw continues through both tracks, rather than stepping at phase boundaries.
    v["yaw"]+=(-8.+8.*p(f,0,77,24,23)) + near_weight * (f-164)/24. + 9.*p(f,344,479,38,39)
    return v

def whale(f):
    target=134
    v=dict(yaw=arc(f,480,target,-181.),pitch=-3,zoom=1.296,pan=[0,.7,0])
    v["zoom"]=1.18+(1.296-1.18)*p(f,30,133,28,29)-.046*p(f,248,430,40,48)
    # Endpoint rounding must not shift the accepted eclipse by a camera sample.
    if f==target:
        v["zoom"]=1.296
    return v

def orbit(shot,target,extent):
    base=posed(shot["camera"][0])
    def evaluate(f):
        return dict(base,yaw=base["yaw"]+arc(f,shot["frames"],target,extent))
    cam_array(shot,0,evaluate)

def build_axis():
    shots=[]
    groups=[]
    totals=0
    for id_,stem in IDS.items():
        old=load(stem)
        curr=deepcopy(old["shots"])
        if id_=="A02":
            offset=0
            for shot in curr:
                cam_array(shot,offset,s17)
                offset+=shot["frames"]
        elif id_=="A03":
            curr[0]["frames"]=sum(s["frames"] for s in curr)
            curr[0]["id"]="s20-breath-continuous"
            assert not any(x.get("events") for x in curr)
            curr=curr[:1]
            cam_array(curr[0],0,s20)
        elif id_=="A08":
            curr[0]["performance"]="whale_sunward"
            curr[0]["frames"]=480
            cam_array(curr[0],0,whale)
        elif id_=="A09":
            curr[0]["performance"]="moonrise_orbit"
            cam_array(curr[0],0,s15)
        elif id_=="A05":
            for shot,peak,extent in zip(curr,[73,81,136],[15.,22.,25.]):
                orbit(shot,peak,extent)
        else:
            peak,ext={"A04":271,"A06":214,"A07":196}[id_],{"A04":34.,"A06":26.,"A07":23.}[id_]
            orbit(curr[0],peak,ext)
        start=totals
        totals+=sum(s["frames"] for s in curr)
        groups.append(dict(id=id_,source=f"tools/showreel-{stem}.json",start_frame=start,frames=totals-start,shots=[s["id"] for s in curr]))
        shots.extend(curr)

    master=dict(version=1,fps=60,grid=[480,270],shots=shots)
    return master, groups

def caption_manifest():
    entries = dict(SHOWCASE_CAPTIONS)
    entries.update({f"B{i:02d}": lines for i, lines in enumerate(BROWSER_CAPTIONS, 1)})
    return {
        code: {
            "title": title,
            "line": line,
            "badge_xy": BADGE_XY,
            "caption_margin_x": LOWER_XY[0],
            "caption_y": LOWER_XY[1],
            "caption_align": "right" if code == "A02" else "left",
        }
        for code, (title, line) in entries.items()
    }


def write_overlays(out, captions, cjk, mono, cjk_index):
    from PIL import Image, ImageDraw, ImageFilter

    def paint_bitmap(base, text, at, font, ink):
        # Rasterize at the native art grid, then enlarge hard square cells.
        mask = Image.new("L", base.size)
        ImageDraw.Draw(mask).text(at, text, font=font, fill=255, anchor="lt")
        mask = mask.point(lambda p: 255 if p >= 113 else 0)
        base.paste(Image.new("RGBA", base.size, "#121720"), mask=mask.filter(ImageFilter.MaxFilter(3)))
        base.paste(Image.new("RGBA", base.size, ink), mask=mask)

    from PIL import ImageFont

    mono8 = ImageFont.truetype(str(mono), 8)
    title_font = ImageFont.truetype(str(cjk), 13, index=cjk_index)
    line_font = ImageFont.truetype(str(cjk), 10, index=cjk_index)
    title_font.set_variation_by_name(b"Bold")
    line_font.set_variation_by_name(b"Medium")
    for code, entry in captions.items():
        folder = out / code
        folder.mkdir(parents=True, exist_ok=True)
        color = "#DEF1DE" if code.startswith("A") else "#F4DEC0"
        badge = Image.new("RGBA", (20, 10), (11, 17, 24, 225))
        paint_bitmap(badge, code, (3, 2), mono8, color)
        name, line = entry["title"], entry["line"]
        width = max(int(title_font.getlength(name)), int(line_font.getlength(line))) + 9
        lower = Image.new("RGBA", (width, 28), (13, 18, 25, 207))
        ImageDraw.Draw(lower).line((0, 0, 0, 27), fill=color)
        paint_bitmap(lower, name, (4, 2), title_font, "#F2F5F4")
        paint_bitmap(lower, line, (4, 17), line_font, color)
        for image, file in ((badge, "badge.png"), (lower, "lower.png")):
            image.resize((image.width * 4, image.height * 4), Image.Resampling.NEAREST).save(folder / file)
        x = entry["caption_margin_x"]
        if entry["caption_align"] == "right":
            x = WIDTH - x - lower.width * 4
        entry["caption_xy"] = (x, entry["caption_y"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--cjk-font", type=Path, help="Noto Sans CJK variable font for optional PNG overlays")
    parser.add_argument("--mono-font", type=Path, help="Noto Sans Mono Bold for optional PNG overlays")
    parser.add_argument("--cjk-index", type=int, default=2, help="index of the Simplified Chinese face in the TTC")
    args = parser.parse_args()
    if bool(args.cjk_font) != bool(args.mono_font):
        parser.error("Pass both font paths to render overlays, or omit both")
    args.output.mkdir(parents=True, exist_ok=True)
    axis, groups = build_axis()
    captions = caption_manifest()
    if args.cjk_font:
        write_overlays(args.output / "captions", captions, args.cjk_font, args.mono_font, args.cjk_index)
    save(args.output / "review-axis.json", axis)
    save(args.output / "review-groups.json", groups)
    save(args.output / "review-captions.json", captions)


if __name__ == "__main__":
    main()
