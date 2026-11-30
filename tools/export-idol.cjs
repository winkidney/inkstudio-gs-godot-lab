#!/usr/bin/env node
'use strict';
// Export the authored rest scene, support cells and collider. No strike or animation is simulated.
const fs = require('node:fs');
const path = require('node:path');
const studio = require('../vendor/ink-studio');
const { capture, emit } = require('./idol-collider.cjs');

function write(out) {
  const kit = studio.load();
  const scene = kit.SCENES.find(s => s.id === 'idol');
  const { world, authored } = capture(kit.KIT, () => scene.build(scene.seed));
  const analytic = emit(authored, scene.seed);
  const { brk, sg } = world.lab;
  const base = world.anim.base;
  const count = world.count - 5200 - 360; // authored new-face and particle pools
  if (count <= 0 || base[count * 16 + 3] !== 0 || base[(count - 1) * 16 + 3] < 1)
    throw new Error('Unexpected Idol row/pool layout');
  fs.mkdirSync(out, { recursive: true });
  const put = (name, a) => fs.writeFileSync(path.join(out, name), Buffer.from(a.buffer, a.byteOffset, a.byteLength));
  put('idol-rest.f32', base.subarray(0, count * 16));
  const anchors = new Int32Array(count).fill(-1);
  const when = new Float32Array(count);
  const e = .02, anchorDistance = sg.cell * .75, field = brk.sdf;
  let yLo = Infinity, yHi = -Infinity;
  for (let i = 0; i < count; i++) {
    const q = i * 16, y = base[q + 1];
    if (y < -50) continue;
    yLo = Math.min(yLo, y);
    yHi = Math.max(yHi, y);
  }
  for (let i = 0; i < count; i++) {
    const q = i * 16, x = base[q], y = base[q + 1], z = base[q + 2];
    const bx = Math.floor(x / .5), by = Math.floor(y / .5), bz = Math.floor(z / .5);
    const reveal = .8 * (((by + .5) * .5 - yLo) / (yHi - yLo)) + .2 * kit.KIT.hash(bx, by, bz);
    when[i] = Math.max(0, Math.min(1, reveal)) * 1.5;
    if (y <= .06 || base[q + 3] < 1) continue;
    const d = field(x, y, z);
    const nx = field(x + e, y, z) - d, ny = field(x, y + e, z) - d, nz = field(x, y, z + e) - d;
    const k = anchorDistance / (Math.hypot(nx, ny, nz) || 1);
    anchors[i] = sg.at(x - nx * k, y - ny * k, z - nz * k);
  }
  put('idol-anchors.i32', anchors);
  put('idol-reveal.f32', when);

  const support = Float32Array.from({length: sg.nc}, (_, i) => field(...sg.centre(i)));
  put('idol-support.f32', support);
  const lo = [-10.1, -.70, -7.6], hi = [9.1, 8.7, 7.6], cell = .10;
  const dims = hi.map((v, i) => Math.ceil((v - lo[i]) / cell) + 1);
  const collider = new Float32Array(dims[0] * dims[1] * dims[2]);
  let i = 0;
  for (let x = 0; x < dims[0]; x++)
    for (let y = 0; y < dims[1]; y++)
      for (let z = 0; z < dims[2]; z++)
        collider[i++] = field(lo[0] + x * cell, lo[1] + y * cell, lo[2] + z * cell);
  put('idol-collider.f32', collider);
  put('idol-shape-lut.f32', analytic.table);
  fs.writeFileSync(path.join(out, 'idol-shapes.txt'), analytic.code);
  fs.writeFileSync(path.join(out, 'idol.json'), JSON.stringify({
    version: 2, source: scene.id, seed: scene.seed, count, sourceCount: world.count,
    palette: world.pal, support: { lo: sg.lo, dims: sg.dim, cell: sg.cell },
    collider: { lo, dims, cell, shapes: analytic.shapes, lut: analytic.table.length }, faces: 5200,
    auto: [[2.2, [2.1, 1.9, 1.2], .6], [3.4, [-2.4, 2.9, .5], .55],
      [4.6, [.5, 2.6, .9], .7], [5.8, [-.6, 3.2, .8], .65], [7.4, [0, 4.62, 0], .72]]
  }, null, 2) + '\n');
  const styleFile = path.join(out, 'style.json');
  const style = JSON.parse(fs.readFileSync(styleFile));
  style.runtime = { kind: 'idol' };
  fs.writeFileSync(styleFile, JSON.stringify(style, null, 2) + '\n');
  console.log('Idol rest:', count, 'splats,', sg.nc, 'support cells,', analytic.shapes, 'analytic collider shapes');
}

if (!process.argv[2]) throw new Error('usage: node tools/export-idol.cjs <asset directory>');
write(process.argv[2]);
