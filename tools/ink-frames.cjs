#!/usr/bin/env node
'use strict';
// Render an Ink Studio scene with Ink's own CPU renderer frame by frame (PPM), from --t for --frames at --fps,
// stepping stateful anim systems at the same rate. Used for the Ink-vs-Godot motion comparison video.
// Usage: node tools/ink-frames.cjs <scene-id|scene.js> <outDir> [--t 2] [--frames 45] [--fps 15]
const fs = require('node:fs');
const path = require('node:path');
const studio = require(path.join(__dirname, '..', 'vendor/ink-studio'));
const args = process.argv.slice(2);
const flag = (name, def) => { const i = args.indexOf('--' + name); return i >= 0 ? Number(args[i + 1]) : def; };
const [source, outDir] = args;
const T = flag('t', 0), FRAMES = flag('frames', 45), FPS = flag('fps', 15);
const kit = studio.load();
let scene = kit.SCENES.find(s => s.id === source);
if (!scene) { const mod = require(path.resolve(source)); scene = typeof mod === 'function' ? mod(kit) : mod; }
const world = scene.build(scene.seed);
fs.mkdirSync(outDir, { recursive: true });
let t = 0;
if (world.anim) world.anim.update(0, 0);
const step = dt => { if (world.anim) world.anim.update(dt, t += dt); else t += dt; };
while (t < T - 1e-6) step(1 / 30);
for (let f = 0; f < FRAMES; f++) {
  const fr = studio.render(world, { w: 900, h: 620, t: T + f / FPS });
  fs.writeFileSync(path.join(outDir, `f${String(f).padStart(4, '0')}.ppm`),
    Buffer.concat([Buffer.from(`P6\n${fr.w} ${fr.h}\n255\n`), Buffer.from(fr.rgb.buffer, fr.rgb.byteOffset, fr.rgb.byteLength)]));
  for (let k = 0; k < 30 / FPS; k++) step(1 / 30);
}
console.log(`${source}: ${FRAMES} frames → ${outDir}`);
