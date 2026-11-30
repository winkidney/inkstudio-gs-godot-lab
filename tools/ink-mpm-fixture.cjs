#!/usr/bin/env node
'use strict';
// Read the real Stuff solver's initialization and checkpoints from pinned Ink.
// Only fixtures use the future checkpoint states. The Godot scene uses the rest rows and authored controls.
const fs = require('node:fs');
const path = require('node:path');
const studio = require('../vendor/ink-studio');
const CameraLens = require('../vendor/ink-studio/src/camera-lens.js');

function nativeRows(data, ids) {
  const rows = new Float32Array(ids.length * 20);
  ids.forEach((id, i) => {
    const o = id * 16, rgb = data[o + 7] >>> 0;
    const xx = data[o + 4], xy = data[o + 5], xz = data[o + 6];
    const yy = data[o + 8], yz = data[o + 9], zz = data[o + 10];
    rows.set([xx, xy, xz, data[o], xy, yy, yz, data[o + 1], xz, yz, zz, data[o + 2],
      (rgb & 255) / 255, ((rgb >>> 8) & 255) / 255, ((rgb >>> 16) & 255) / 255,
      Math.min(data[o + 3] / 4, 1), 0, 0, 0, (data[o + 11] & 32) ? 50 : 0], i * 20);
  });
  return rows;
}

function nodeMask(options) {
  const [nx, ny, nz] = [69, 27, 33], lo = [-8.5, -.5, -4];
  const nodes = new Float32Array(nx * ny * nz * 4), h = options.cell, e = h * .5;
  if (h !== .25 || !options.sdf || options.floor !== 0) throw Error('Stuff grid changed');
  for (let k = 0; k < nz; k++) for (let j = 0; j < ny; j++) for (let i = 0; i < nx; i++) {
    const x = lo[0] + i * h, y = lo[1] + j * h, z = lo[2] + k * h;
    const sd = options.sdf;
    if (sd(x, y, z) >= 0) continue;
    const g = [sd(x + e, y, z) - sd(x - e, y, z), sd(x, y + e, z) - sd(x, y - e, z), sd(x, y, z + e) - sd(x, y, z - e)];
    const len = Math.hypot(...g) || 1;
    nodes.set([...g.map(n => n / len), 1], (i + nx * (j + ny * k)) * 4);
  }
  return nodes;
}

function cakeRay(kit, world, camera, ids) {
  const { mp } = world.lab;
  for (const i of ids) {
    const p = Array.from(world.data.subarray(i * 16, i * 16 + 3));
    const delta = p.map((v, j) => v - camera.eye[j]), len = Math.hypot(...delta);
    const direction = delta.map(v => v / len);
    const hit = kit.KIT.pick(world.anim, camera.eye, direction);
    if (hit && mp.bodyAt(hit.p)?.kind === 1) return { origin: camera.eye, direction, row: hit.i, position: hit.p };
  }
  throw Error('No visible cake ray in the reference at the scheduled tick');
}

function fixture(folder, clicked) {
  fs.mkdirSync(folder, { recursive: true });
  const save = (name, array) => fs.writeFileSync(path.join(folder, name), Buffer.from(array.buffer, array.byteOffset, array.byteLength));
  const kit = studio.load(), scene = kit.SCENES.find(row => row.id === 'stuff');
  const base = kit.KIT.mpm;
  const ids = [], kinds = [];
  let rest, grid;
  kit.KIT.mpm = (stage, options) => {
    const solver = base(stage, options), add = solver.add, step = solver.update;
    solver.add = (members, material) => {
      const body = add(members, material);
      for (const i of members) { ids.push(i); kinds.push(body.kind); }
      return body;
    };
    solver.update = dt => {
      if (solver.bodies.length === 4 && rest === undefined) {
        rest = Float32Array.from(stage.D.subarray(0, stage.N * 16));
        grid = nodeMask(options);
      }
      step(dt);
    };
    return solver;
  };
  let world;
  try { world = scene.build(scene.seed); }
  finally { kit.KIT.mpm = base; }
  const start = 46, length = 180;
  const lens = CameraLens.frame(world, { w: 900, h: 620, t: start / 30 }, 900, 620);
  const camera = { eye: Array.from(lens.pose.eye), target: Array.from(lens.framed), up: Array.from(lens.pose.up),
    fov: 2 * Math.atan(lens.tangent) * 180 / Math.PI, ortho: lens.ortho, size: 2 * lens.dist * lens.tangent };
  const frame = studio.render(world, { w: 900, h: 620, t: 0 });
  const checkpoints = new Set([0, 29, 30, 31, 59, 89, 119, 179]);
  const output = { version: 1, scene: scene.id, seed: scene.seed, start, hz: 30, camera, bg: world.bg,
    palette: Array.from(frame.palette ?? world.pal), pixel: frame.px, dither: world.dither, ticks: [], event: null };
  for (let i = 0; i < start + length; i++) {
    world.anim.update(i ? 1 / 30 : 0, i / 30);
    if (i < start) continue;
    if (!rest) throw Error('MPM activation tick changed');
    const t = i - start, { ball, mp } = world.lab;
    const item = { tick: t, center: ball.c.slice(), velocity: ball.v.slice(), substeps: mp.steps };
    if (clicked && t === 30) {
      const ray = cakeRay(kit, world, camera, ids.filter((_, j) => kinds[j] === 1));
      const count = mp.stats(mp.bodies[1]).n;
      const hit = world.anim.poke(ray.origin, ray.direction);
      const removed = count - mp.stats(mp.bodies[1]).n;
      if (!hit || hit.i !== ray.row || removed < 1) throw Error('Reference hit did not remove any cake');
      output.event = { tick: t, ...ray, removed };
    }
    if (checkpoints.has(t)) {
      item.expected = `expected-${t}.f32`;
      save(item.expected, nativeRows(world.data, ids));
    }
    output.ticks.push(item);
  }
  const idSet = new Set(ids);
  const background = Array.from({ length: world.count }, (_, i) => i)
    .filter(i => !idSet.has(i) && rest[i * 16 + 3] > 0);
  save('rest.f32', nativeRows(rest, ids));
  save('background.f32', nativeRows(rest, background));
  save('matter.i32', Int32Array.from(kinds));
  save('grid.f32', grid);
  save('row-ids.i32', Int32Array.from(ids));
  save('background-ids.i32', Int32Array.from(background));
  output.rows = ids.length;
  output.backgroundRows = background.length;
  fs.writeFileSync(path.join(folder, 'fixture.json'), JSON.stringify(output, null, 2) + '\n');
  console.log(`Stuff seed ${output.seed} · ${ids.length} MPM rows · ${background.length} scene rows · ${output.ticks.length} ticks · hit ${output.event?.row ?? 'none'}`);
}

if (require.main === module) {
  const [out, flag] = process.argv.slice(2);
  if (!out || flag && flag !== '--click') throw Error('usage: node tools/ink-mpm-fixture.cjs <outdir> [--click]');
  fixture(out, flag === '--click');
}
module.exports = { nativeRows, nodeMask };
