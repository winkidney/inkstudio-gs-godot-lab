#!/usr/bin/env python3
"""Ink CPU frames (records/inkmotion/sNN/fXXXX.ppm) | Godot --still frames (records/godotmotion/fNNNNNNNN.png)
→ records/sidebyside/frames/*.png, 1800x620 per frame, 45 frames per scene at 15 fps."""
import json
from pathlib import Path
from PIL import Image, ImageDraw

root = Path(__file__).resolve().parent.parent
out = root / "records/sidebyside/frames"
out.mkdir(parents=True, exist_ok=True)
scenes = sorted(p.parent.name for p in (root / "godot/assets").glob("s*/style.json"))
k = 0
for i, sid in enumerate(scenes):
    name = json.loads((root / f"godot/assets/{sid}/style.json").read_text())["name"]
    for f in range(45):
        ink = Image.open(root / f"records/inkmotion/{sid}/f{f:04d}.ppm").convert("RGB")
        px = round(900 / ink.width)
        ink = ink.resize((ink.width * px, ink.height * px), Image.NEAREST).crop((0, 0, 900, 620))
        gd = Image.open(root / f"records/godotmotion/f{i * 45 + f + 1:08d}.png").convert("RGB")
        frame = Image.new("RGB", (1800, 620))
        frame.paste(ink, (0, 0))
        frame.paste(gd, (900, 0))
        d = ImageDraw.Draw(frame)
        d.rectangle((0, 596, 1800, 620), fill=(0, 0, 0))
        d.text((8, 602), f"{sid} {name} - Ink Studio CPU renderer", fill=(255, 255, 255))
        d.text((908, 602), "Godot 4.7 (patched GDGS + Ink motion/fog/skinning)", fill=(255, 255, 255))
        frame.save(out / f"{k:05d}.png")
        k += 1
print(k, "frames")
