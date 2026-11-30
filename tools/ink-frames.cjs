#!/usr/bin/env node
'use strict';
// Render the pinned Ink reference. Simulation always advances in 30 Hz integer ticks;
// --fps only controls which ticks become frames.
const fs = require('node:fs');
const path = require('node:path');
const { parseArgs } = require('node:util');
const studio = require(path.join(__dirname, '..', 'vendor/ink-studio'));
const CameraLens = require('../vendor/ink-studio/src/camera-lens.js');
const CameraImpulses = require('../vendor/ink-studio/src/camera-impulses.js');
const HZ = 30, WIDTH = 900, HEIGHT = 620;

function positiveInteger(value, name) {
  const n = Number(value);
  if (!Number.isSafeInteger(n) || n < 1) throw new Error(name + ' must be a positive integer');
  return n;
}

function readEvents(filename, lastTick) {
  if (!filename) return [];
  const events = JSON.parse(fs.readFileSync(filename, 'utf8'));
  if (!Array.isArray(events)) throw new Error('events must be a JSON array');
  const xyz = v => Array.isArray(v) && v.length === 3 && v.every(Number.isFinite);
  for (const { tick, origin, direction } of events) {
    if (!Number.isSafeInteger(tick) || tick < 0 || tick > lastTick ||
        !xyz(origin) || !xyz(direction) || Math.abs(Math.hypot(...direction) - 1) > 1e-5)
      throw new Error('each poke needs a replay tick, a finite origin and a unit direction');
  }
  return events.sort((a, b) => a.tick - b.tick);
}

function describeCamera(world, opts) {
  const lens = CameraLens.frame(world, opts, WIDTH, HEIGHT, { impulse: CameraImpulses.frame });
  return {
    eye: Array.from(lens.pose.eye), target: Array.from(lens.framed), up: Array.from(lens.pose.up),
    fov: 2 * Math.atan(lens.tangent) * 180 / Math.PI, ortho: lens.ortho,
    size: 2 * lens.dist * lens.tangent,
  };
}

function run() {
  const { positionals, values } = parseArgs({
    allowPositionals: true, options: {
      t: { type: 'string', default: '0' }, frames: { type: 'string', default: '45' },
      fps: { type: 'string', default: '15' }, scene: { type: 'string' },
      events: { type: 'string' }, posed: { type: 'boolean' }, state: { type: 'boolean' },
    },
  });
  if (positionals.length !== 2)
    throw new Error('usage: ink-frames.cjs <scene-id|scene.js> <outDir> [--scene s08] [--t 3] [--frames 193] [--fps 30] [--posed] [--events pokes.json] [--state]');
  const [source, outDir] = positionals;
  const time = Number(values.t), start = Math.round(time * HZ);
  const count = positiveInteger(values.frames, 'frames'), fps = positiveInteger(values.fps, 'fps');
  if (!Number.isFinite(time) || start < 0 || Math.abs(time * HZ - start) > 1e-6)
    throw new Error('--t must be a nonnegative multiple of 1/30 s');
  if (HZ % fps) throw new Error('--fps must divide 30');
  const stride = HZ / fps, lastTick = start + (count - 1) * stride;
  const events = readEvents(values.events, lastTick);
  const kit = studio.load();
  let scene = kit.SCENES.find(s => s.id === source);
  if (!scene) {
    const mod = require(path.resolve(source));
    scene = typeof mod === 'function' ? mod(kit) : mod;
  }
  const world = scene.build(scene.seed);
  if (events.length && typeof world.anim?.poke !== 'function') throw new Error(scene.id + ' has no poke handler');
  const manifest = {
    version: 1, scene: values.scene ?? path.basename(path.resolve(outDir)),
    source: scene.id, seed: scene.seed, width: WIDTH, height: HEIGHT, hz: HZ,
    posed: Boolean(values.posed), events, hits: [], frames: [],
  };
  fs.mkdirSync(outDir, { recursive: true });
  fs.rmSync(path.join(outDir, 'manifest.json'), { force: true });
  let eventIndex = 0;
  // Geometry-driven sunlight is a pure function of the requested tick. Do not
  // ray-trace intermediate frames when separate workers render disjoint spans.
  const direct = world.wonderSun && !events.length;
  for (let tick = direct ? start : 0; tick <= lastTick; tick += direct ? stride : 1) {
    const t = tick / HZ;
    world.anim?.update(tick ? 1 / HZ : 0, t);
    world.waterDemo?.update(t);
    while (eventIndex < events.length && tick === events[eventIndex].tick) {
      const { origin, direction } = events[eventIndex];
      const hit = world.anim.poke(origin, direction);
      manifest.hits.push({ event: eventIndex++, tick, hit: hit ? { row: hit.i, position: Array.from(hit.p) } : null });
    }
    if (tick < start || (tick - start) % stride) continue;
    const stem = 'f' + String(manifest.frames.length).padStart(4, '0');
    const opts = { w: WIDTH, h: HEIGHT, t };
    let active = world;
    if (values.posed && world.anim?.bones)
      active = { ...world, rest: world.data, data: kit.KIT.bones.posed(world) };
    const fr = studio.render(active, opts);
    const file = stem + '.ppm';
    fs.writeFileSync(path.join(outDir, file), Buffer.concat([
      Buffer.from('P6\n' + fr.w + ' ' + fr.h + '\n255\n'),
      Buffer.from(fr.rgb.buffer, fr.rgb.byteOffset, fr.rgb.byteLength),
    ]));
    const item = { tick, file, camera: describeCamera(world, opts) };
    if (values.state) {
      item.state = stem + '.f32';
      item.rows = world.count;
      fs.writeFileSync(path.join(outDir, item.state), Buffer.from(world.data.buffer, world.data.byteOffset, world.count * 16 * 4));
    }
    manifest.frames.push(item);
  }
  fs.writeFileSync(path.join(outDir, 'manifest.json'), JSON.stringify(manifest, null, 2) + '\n');
  console.log(scene.id + ': ' + count + ' frames at ' + fps + ' fps → ' + outDir);
}

try {
  run();
} catch (err) {
  console.error('ink-frames: ' + err.message);
  process.exitCode = 2;
}
