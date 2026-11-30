#!/usr/bin/env node
'use strict';
// Reference checkpoints are recorded from Ink's solver and are never runtime inputs.
const fs = require('node:fs');
const path = require('node:path');
const { authoredBurn, save } = require('./export-burn.cjs');
const CameraLens = require('../vendor/ink-studio/src/camera-lens.js');

const [out, flag] = process.argv.slice(2);
if (!out || flag && flag !== '--click') throw Error('usage: node tools/ink-burn-fixture.cjs <outdir> [--click]');
fs.mkdirSync(out, { recursive: true });
const { world, scene, K } = authoredBurn();
const lens = CameraLens.frame(world, { w: 900, h: 620, t: 0 }, 900, 620);
const origin = Array.from(lens.pose.eye);
const { vx, fire, frost } = world.lab;
const tickHit = flag ? 15 : -1;
const expectedTicks = new Set([0, 15, 16, 27, 37, 39, 60, 90, 120, 150, 180]);
const meta = { version: 1, scene: 'burn', seed: scene.seed, hz: 30, count: world.count, event: null, checkpoints: [] };
const channels = ['fuel', 'heat', 'burnt', 'cool', 'frost', 'frostFar'];
for (let tick = 0; tick <= 180; tick++) {
  world.anim.update(tick ? 1 / 30 : 0, tick / 30);
  if (tick === tickHit) {
    // Choose a visible fuel-covered splat away from the authored campfire.
    for (let i = 0; i < world.count - 900; i++) {
      const p = Array.from(world.data.subarray(i * 16, i * 16 + 3)), c = vx.cellOf[i];
      if (p[0] < 3 || p[0] > 6 || p[1] > 1 || p[2] < 1 || c < 0 || !vx.layer('fuel')[c]) continue;
      const direction = K.V.norm(K.V.sub(p, origin));
      const candidate = K.pick(world.anim, origin, direction);
      if (!candidate || candidate.p[0] < 3 || candidate.p[1] > 1 || candidate.p[2] < 1) continue;
      const hit = world.anim.poke(origin, direction);
      if (hit?.i !== candidate.i || !fire.active.size) throw Error('Clicked fuel did not ignite');
      meta.event = { tick, origin, direction, row: hit.i, position: hit.p, active: fire.active.size };
      break;
    }
    if (!meta.event) throw Error('No visible fuel in reference');
  }
  if (!expectedTicks.has(tick)) continue;
  const file = `tick-${tick}.i32`, rows = `tick-${tick}.f32`;
  const all = new Int32Array(vx.nc * channels.length + 3 + fire.active.size + fire.healing.size + frost.active.size);
  channels.forEach((name, i) => all.set(vx.layer(name), i * vx.nc));
  all.set([fire.active.size, fire.healing.size, frost.active.size, ...fire.active, ...fire.healing, ...frost.active],
    vx.nc * channels.length);
  save(path.join(out, file), all);
  save(path.join(out, rows), world.data.subarray(0, world.count * 16));
  meta.checkpoints.push({ tick, file, rows, active: fire.active.size, frost: frost.active.size,
    burnt: vx.layer('burnt').reduce((count, amount) => count + (amount > 0), 0),
    grade: world.anim.grade ? Array.from(world.anim.grade.subarray(0, world.pal.length * 3)) : null });
}
fs.writeFileSync(path.join(out, 'fixture.json'), JSON.stringify(meta, null, 2) + '\n');
if (meta.event) {
  const { tick, origin, direction } = meta.event;
  fs.writeFileSync(path.join(out, 'events.json'), JSON.stringify([{ tick, origin, direction }], null, 2) + '\n');
}
console.log(`Burn · ${meta.checkpoints.length} checkpoints · click row ${meta.event?.row ?? 'none'} · active/burnt at 6s ${meta.checkpoints.at(-1).active}/${meta.checkpoints.at(-1).burnt}`);
