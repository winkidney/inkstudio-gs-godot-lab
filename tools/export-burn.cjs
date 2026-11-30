#!/usr/bin/env node
'use strict';
// Static authoring data for the GPU Burn world, not a timeline or a render capture.
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const studio = require('../vendor/ink-studio');

function authoredBurn() {
  const kit = studio.load(), K = kit.KIT;
  const scene = kit.SCENES.find(item => item.id === 'burn');
  const saved = { capture: K.light.capture, particles: K.particles, around: K.flow.around };
  let cap, height, sdf, particlePool;
  K.light.capture = (...args) => (cap = saved.capture(...args));
  K.particles = (stage, pool, opts) => {
    height = opts.ground;
    particlePool = { first: pool.first, count: pool.n };
    return saved.particles(stage, pool, opts);
  };
  K.flow.around = (flow, field, margin) => {
    sdf = field;
    return saved.around(flow, field, margin);
  };
  let world;
  try { world = scene.build(scene.seed); }
  finally {
    K.light.capture = saved.capture;
    K.particles = saved.particles;
    K.flow.around = saved.around;
  }
  if (!cap || !height || !sdf || particlePool?.count !== 900 ||
      particlePool.first + particlePool.count !== world.count || !world.lab?.vx)
    throw Error('Pinned Burn authoring inputs have changed');
  return { scene, world, cap, height, sdf, particlePool, K };
}

function save(file, ary) {
  fs.writeFileSync(file, Buffer.from(ary.buffer, ary.byteOffset, ary.byteLength));
}

function sample(lo, hi, step, fn) {
  const size = lo.map((n, i) => Math.ceil((hi[i] - n) / step) + 1);
  const [nx, ny, nz = 1] = size;
  const values = new Float32Array(nx * ny * nz);
  for (let k = 0, i = 0; k < nz; k++)
    for (let j = 0; j < ny; j++)
      for (let x = 0; x < nx; x++, i++)
        values[i] = fn(lo[0] + x * step, lo[1] + j * step, (lo[2] ?? 0) + k * step);
  return { info: { lo, size, step }, values };
}

function exportBurn(folder) {
  const { world, scene, cap, height, sdf, particlePool, K } = authoredBurn();
  const vx = world.lab.vx, index = K.palIndex(world.anim), n = world.count;
  fs.mkdirSync(folder, { recursive: true });
  const rest = world.anim.base.subarray(0, n * 16);
  save(path.join(folder, 'burn-rest.f32'), rest);
  const material = new Float32Array(n * 8);
  for (let i = 0; i < n; i++) material.set([
    vx.cellOf[i], vx.veg[i], index[i], (cap.ramp[i] ?? 0) - 1,
    cap.t[i] ?? 0, ...(cap.n[i] ?? [0, 0, 0]),
  ], i * 8);
  save(path.join(folder, 'burn-material.f32'), material);
  const cells = new Int32Array(vx.nc * 3 + n);
  cells.set(vx.occ, 0);
  cells.set(vx.layer('fuel'), vx.nc);
  cells.set(vx.grid.head, vx.nc * 2);
  cells.set(vx.grid.next, vx.nc * 3);
  save(path.join(folder, 'burn-voxels.i32'), cells);

  // Separate spatial sampling of the authored height field and obstacle SDF
  // allows live curl/ground collisions without evaluating the sculpt builder in Godot.
  const lo = vx.lo, hi = vx.grid.hi;
  const ground = sample([lo[0] - 2, lo[2] - 2], [hi[0] + 2, hi[2] + 2], .12, height);
  const obstacle = sample(lo.map(x => x - .8), hi.map(x => x + .8), .18,
    (x, y, z) => Math.min(1.2, sdf(x, y, z)));
  save(path.join(folder, 'burn-ground.f32'), ground.values);
  save(path.join(folder, 'burn-obstacle.f32'), obstacle.values);
  const meta = { version: 1, seed: scene.seed, cell: vx.cell, dim: vx.dim, lo: vx.lo,
    count: n, pool: particlePool, ignition: [.4, height(.4, .4) + .4, .4],
    frostCenter: [-6.2, .8, -1.4], ground: ground.info, obstacle: obstacle.info,
    palette: Array.from(world.pal), ramps: cap.ramps.map(ramp => Array.from(ramp)) };
  fs.writeFileSync(path.join(folder, 'burn.json'), JSON.stringify(meta) + '\n');
  return meta;
}

if (require.main === module) {
  const [folder] = process.argv.slice(2);
  if (!folder) {
    console.error('usage: node tools/export-burn.cjs <asset-dir>');
    process.exit(2);
  }
  const run = spawnSync(process.execPath, [path.join(__dirname, 'export-ply.cjs'), 'burn', folder], { stdio: 'inherit' });
  if (run.status !== 0) process.exit(run.status ?? 1);
  const burn = exportBurn(folder);
  const styleFile = path.join(folder, 'style.json');
  const style = JSON.parse(fs.readFileSync(styleFile));
  style.runtime = { kind: 'burn' };
  fs.writeFileSync(styleFile, JSON.stringify(style, null, 2) + '\n');
  console.log(`Burn seed ${burn.seed} · ${burn.count - burn.pool.count} surface splats · ${burn.pool.count} live particle slots`);
}

module.exports = { authoredBurn, exportBurn, save };
