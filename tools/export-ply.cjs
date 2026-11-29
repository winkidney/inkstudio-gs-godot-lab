#!/usr/bin/env node
'use strict';
// Ink Studio world → standard 3DGS binary PLY (+ style.json for the Godot pixel pass).
// Usage: node tools/export-ply.cjs <scene-id|scene.js> <outDir> [--t 2.6] [--scale-mul 1] [--min-sigma 0.004]
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const studio = require(path.join(root, 'vendor/ink-studio'));

const args = process.argv.slice(2);
const flag = (name, def) => {
  const i = args.indexOf('--' + name);
  return i >= 0 ? Number(args[i + 1]) : def;
};
const [source, outDir] = args;
if (!source || !outDir) {
  console.error('usage: export-ply.cjs <scene-id|scene.js> <outDir> [--t s] [--scale-mul k] [--min-sigma s]');
  process.exit(2);
}
const T = flag('t', 0);
// --soft: plain 3DGS (widened sigma, opacity=density) for stock GDGS; default packs Ink coverage
// for the patched GDGS shaders (godot/addons/gdgs, ink_alpha).
const SOFT = args.includes('--soft');
const SCALE_MUL = flag('scale-mul', SOFT ? 0.75 : 1);
const MIN_SIGMA = flag('min-sigma', 0.004);
const SH0 = 0.28209479177387814;

const kit = studio.load();
let scene = kit.SCENES.find(s => s.id === source);
if (!scene) {
  const mod = require(path.resolve(source));
  scene = typeof mod === 'function' ? mod(kit) : mod;
}
const world = scene.build(scene.seed);
// Advance stateful systems (particles, snow, rain) with fixed steps to the frozen frame.
if (world.anim && T > 0) {
  world.anim.update(0, 0);
  const steps = Math.round(T * 30);
  for (let f = 1; f <= steps; f++) world.anim.update(1 / 30, f / 30);
}
const d = world.anim?.bones && world.rest ? world.data : world.data;
const n = world.count;

// Symmetric 3x3 eigen decomposition (cyclic Jacobi). Returns {vals, vecs(column-major 3x3)}.
function eigSym(a00, a01, a02, a11, a12, a22) {
  const A = [[a00, a01, a02], [a01, a11, a12], [a02, a12, a22]];
  const V = [[1, 0, 0], [0, 1, 0], [0, 0, 1]];
  for (let sweep = 0; sweep < 12; sweep++) {
    const off = Math.abs(A[0][1]) + Math.abs(A[0][2]) + Math.abs(A[1][2]);
    if (off < 1e-12) break;
    for (const [p, q] of [[0, 1], [0, 2], [1, 2]]) {
      if (Math.abs(A[p][q]) < 1e-15) continue;
      const theta = (A[q][q] - A[p][p]) / (2 * A[p][q]);
      const t = Math.sign(theta || 1) / (Math.abs(theta) + Math.sqrt(theta * theta + 1));
      const c = 1 / Math.sqrt(t * t + 1), s = t * c;
      for (let k = 0; k < 3; k++) {
        const akp = A[k][p], akq = A[k][q];
        A[k][p] = c * akp - s * akq;
        A[k][q] = s * akp + c * akq;
      }
      for (let k = 0; k < 3; k++) {
        const apk = A[p][k], aqk = A[q][k];
        A[p][k] = c * apk - s * aqk;
        A[q][k] = s * apk + c * aqk;
      }
      for (let k = 0; k < 3; k++) {
        const vkp = V[k][p], vkq = V[k][q];
        V[k][p] = c * vkp - s * vkq;
        V[k][q] = s * vkp + c * vkq;
      }
    }
  }
  return { vals: [A[0][0], A[1][1], A[2][2]], V };
}

function quatFromMatrix(m) { // m[row][col], proper rotation → [w,x,y,z]
  const tr = m[0][0] + m[1][1] + m[2][2];
  let w, x, y, z;
  if (tr > 0) {
    const s = Math.sqrt(tr + 1) * 2;
    w = 0.25 * s; x = (m[2][1] - m[1][2]) / s; y = (m[0][2] - m[2][0]) / s; z = (m[1][0] - m[0][1]) / s;
  } else if (m[0][0] > m[1][1] && m[0][0] > m[2][2]) {
    const s = Math.sqrt(1 + m[0][0] - m[1][1] - m[2][2]) * 2;
    w = (m[2][1] - m[1][2]) / s; x = 0.25 * s; y = (m[0][1] + m[1][0]) / s; z = (m[0][2] + m[2][0]) / s;
  } else if (m[1][1] > m[2][2]) {
    const s = Math.sqrt(1 + m[1][1] - m[0][0] - m[2][2]) * 2;
    w = (m[0][2] - m[2][0]) / s; x = (m[0][1] + m[1][0]) / s; y = 0.25 * s; z = (m[1][2] + m[2][1]) / s;
  } else {
    const s = Math.sqrt(1 + m[2][2] - m[0][0] - m[1][1]) * 2;
    w = (m[1][0] - m[0][1]) / s; x = (m[0][2] + m[2][0]) / s; y = (m[1][2] + m[2][1]) / s; z = 0.25 * s;
  }
  const l = Math.hypot(w, x, y, z) || 1;
  return [w / l, x / l, y / l, z / l];
}

const props = ['x', 'y', 'z', 'nx', 'ny', 'nz', 'f_dc_0', 'f_dc_1', 'f_dc_2', 'opacity',
  'scale_0', 'scale_1', 'scale_2', 'rot_0', 'rot_1', 'rot_2', 'rot_3'];
const rows = [];
const sum = [0, 0, 0];
const lo = [Infinity, Infinity, Infinity], hi = [-Infinity, -Infinity, -Infinity];
let skipped = 0;
for (let i = 0; i < n; i++) {
  const o = i * 16;
  const density = d[o + 3];
  if (!(density > 0.02) || !Number.isFinite(d[o])) { skipped++; continue; }
  // Ink alpha = density·exp(-½m²) with a hard-ish edge at g≈0.5 for solids; match the radius where
  // that edge sits with a standard Gaussian whose 50% contour lands there.
  const edge = density > 0.5 ? Math.sqrt(2 * Math.log(2 * density)) : 1;
  const widen = (SOFT ? edge / Math.sqrt(2 * Math.log(2)) : 1) * SCALE_MUL;
  const { vals, V } = eigSym(d[o + 4], d[o + 5], d[o + 6], d[o + 8], d[o + 9], d[o + 10]);
  // ensure right-handed eigenbasis
  const det = V[0][0] * (V[1][1] * V[2][2] - V[1][2] * V[2][1]) - V[0][1] * (V[1][0] * V[2][2] - V[1][2] * V[2][0]) +
    V[0][2] * (V[1][0] * V[2][1] - V[1][1] * V[2][0]);
  if (det < 0) for (let k = 0; k < 3; k++) V[k][2] = -V[k][2];
  const q = quatFromMatrix(V);
  const sig = vals.map(v => Math.max(MIN_SIGMA, Math.sqrt(Math.max(v, 0)) * widen));
  const packed = d[o + 7] >>> 0;
  const rgb = [packed & 255, (packed >>> 8) & 255, (packed >>> 16) & 255].map(c => c / 255);
  const alpha = SOFT ? Math.min(0.995, Math.max(0.01, density))
    : density >= 1 ? 0.5 + Math.min(density, 3.96) / 8 : Math.max(0.002, Math.min(density, 0.99) * 0.5);
  const row = [d[o], d[o + 1], d[o + 2], 0, 0, 0,
    (rgb[0] - 0.5) / SH0, (rgb[1] - 0.5) / SH0, (rgb[2] - 0.5) / SH0,
    Math.log(alpha / (1 - alpha)),
    Math.log(sig[0]), Math.log(sig[1]), Math.log(sig[2]), q[0], q[1], q[2], q[3]];
  for (let k = 0; k < 3; k++) { lo[k] = Math.min(lo[k], d[o + k]); hi[k] = Math.max(hi[k], d[o + k]); }
  // GDGS recentres every cloud on its float32 mean at import; keep the mean so Godot can undo it.
  for (let k = 0; k < 3; k++) sum[k] += Math.fround(d[o + k]);
  rows.push(row);
}

fs.mkdirSync(outDir, { recursive: true });
const header = 'ply\nformat binary_little_endian 1.0\nelement vertex ' + rows.length + '\n' +
  props.map(p => 'property float ' + p).join('\n') + '\nend_header\n';
const buf = Buffer.alloc(Buffer.byteLength(header) + rows.length * props.length * 4);
let off = buf.write(header, 0);
for (const r of rows) for (const v of r) { buf.writeFloatLE(v, off); off += 4; }
fs.writeFileSync(path.join(outDir, 'scene.ply'), buf);

// Sprite surfaces are pixel-art cards Ink places in 3D (garden turf, the gate's wheel, labels).
// They are not splats; write the RGBA atlas and (x,y,z,u,v) triangle list for a Godot ArrayMesh.
let sprites = null;
const ss = world.spriteSurfaces;
if (ss && ss.vertices && ss.vertices.length) {
  const vb = Buffer.from(Float32Array.from(ss.vertices).buffer);
  fs.writeFileSync(path.join(outDir, 'sprites.rgba'), Buffer.from(ss.pixels.buffer, ss.pixels.byteOffset, ss.pixels.byteLength));
  fs.writeFileSync(path.join(outDir, 'sprites.bin'), vb);
  sprites = { width: ss.width, height: ss.height, vertices: ss.vertices.length / 5 };
} else {
  for (const f of ['sprites.rgba', 'sprites.bin']) fs.rmSync(path.join(outDir, f), { force: true });
}
const hex = c => '#' + (c >>> 0).toString(16).padStart(6, '0');
// Render the same frozen frame with Ink's CPU renderer: it decides the art-pixel size and the final
// palette (scene palette plus look/fog extras), and doubles as the reference image for comparison.
const frame = studio.render(world, { w: 900, h: 620, t: T });
const ppm = Buffer.concat([Buffer.from(`P6\n${frame.w} ${frame.h}\n255\n`), Buffer.from(frame.rgb.buffer, frame.rgb.byteOffset, frame.rgb.byteLength)]);
const refDir = path.join(root, 'records/ink-ref');
fs.mkdirSync(refDir, { recursive: true });
fs.writeFileSync(path.join(refDir, path.basename(outDir) + '.ppm'), ppm);
const finalPal = frame.palette && frame.palette.length ? Array.from(frame.palette) : (world.pal || []);
const style = {
  source, id: scene.id, name: scene.name, seed: scene.seed, t: T, count: rows.length, skipped,
  bg: world.bg, pal: finalPal.slice(0, 63).map(hex), palName: world.palName, pixel: frame.px ?? 3,
  grid: [frame.w, frame.h],
  dither: world.dither ?? 0, fog: world.fog ?? null, outline: world.outline ?? null,
  detail: world.detail ?? 14, cam: world.cam, fov: 38, bounds: [lo, hi],
  center: sum.map(v => v / Math.max(1, rows.length)), sprites,
  export: { mode: SOFT ? 'soft' : 'ink-alpha', scaleMul: SCALE_MUL, minSigma: MIN_SIGMA }
};
fs.writeFileSync(path.join(outDir, 'style.json'), JSON.stringify(style, null, 2));
console.log(`${scene.id}: ${rows.length} splats (${skipped} skipped) → ${outDir}`);
