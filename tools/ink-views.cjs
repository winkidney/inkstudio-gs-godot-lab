#!/usr/bin/env node
'use strict';
// Re-render the exact non-authored cameras recorded by Godot --capture --views.
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname, '..');
const studio = require('../vendor/ink-studio');
const CameraLens = require('../vendor/ink-studio/src/camera-lens.js');

function sameVector(a, b) {
  return a.length === b.length && a.every((v, i) => Math.abs(v - b[i]) < .002);
}

function main(manifest, out) {
  if (!manifest || !out) throw new Error('usage: node tools/ink-views.cjs <views.json> <outDir>');
  const info = JSON.parse(fs.readFileSync(manifest, 'utf8'));
  const { width, height } = info;
  if (info.version !== 1 || info.renderer !== 'native' || info.hz !== 30 || width !== 900 || height !== 620 || !info.views?.length)
    throw new Error('expected a version 1 native views manifest');
  fs.mkdirSync(out, { recursive: true });
  const kit = studio.load();
  const worlds = new Map();
  for (const { stem, source, input, seed, tick, camera } of info.views) {
    if (!/^[a-z0-9_-]+$/.test(stem) || !Number.isSafeInteger(tick) || tick < 0) throw new Error('invalid view: ' + stem);
    const key = JSON.stringify([input, tick]);
    let world = worlds.get(key);
    if (!world) {
      const loadScene = () => {
        const file = path.resolve(root, input);
        const def = require(file);
        return typeof def === 'function' ? def(kit) : def;
      };
      const scene = kit.SCENES.find(item => item.id === input) ?? loadScene();
      if (scene.id !== source || scene.seed !== seed) throw new Error('source or seed mismatch for ' + stem);
      world = scene.build(seed);
      // Match the exporter at tick zero as well as the fixed-step nonzero exports.
      if (world.anim && tick) for (let i = 0; i <= tick; i++) world.anim.update(i ? 1 / 30 : 0, i / 30);
      world.waterDemo?.update(tick / 30);
      worlds.set(key, world);
    }
    const fov = camera.fov * Math.PI / 180;
    const off = camera.eye.map((v, i) => v - camera.target[i]);
    const eyeDistance = Math.hypot(...off);
    const dist = camera.ortho ? camera.size / (2 * Math.tan(fov / 2)) : eyeDistance;
    const opts = { w: width, h: height, t: tick / 30, lockCamera: true,
      camera: { pose: undefined }, composition: [.5, .5], target: camera.target,
      yaw: Math.atan2(off[0], off[2]), pitch: Math.asin(off[1] / eyeDistance), dist, fov, ortho: camera.ortho };
    const lens = CameraLens.frame(world, opts, width, height);
    if (!sameVector(lens.pose.eye, camera.eye) || !sameVector(lens.pose.up, camera.up))
      throw new Error('cannot reproduce recorded camera for ' + stem);
    const fr = studio.render(world, opts);
    fs.writeFileSync(path.join(out, stem + '.ppm'), Buffer.concat([
      Buffer.from(`P6\n${fr.w} ${fr.h}\n255\n`), Buffer.from(fr.rgb),
    ]));
    console.log(stem, fr.w + 'x' + fr.h);
  }
}

try { main(process.argv[2], process.argv[3]); }
catch (error) { console.error('ink-views: ' + error.message); process.exitCode = 2; }
