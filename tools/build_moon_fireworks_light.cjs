#!/usr/bin/env node
'use strict';

// Build visibility/irradiance on actual C01-A01 native rows, as ordered by
// tools/export-ply.cjs. This produces no new geometry and alters no old row.
const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { gzipSync, gunzipSync } = require('node:zlib');
const { tracer } = require('../scenes/wonders-sun.cjs');
const { spec: pool, wet } = require('../scenes/moon-court-state.cjs');

const ROOT = path.join(__dirname, '..');
const CAD = path.join(ROOT, 'docs', 'design', 'moon-court', 'c01', 'data', 'c01-mesh-data.json');
const DATA = path.join(ROOT, 'scenes', 'moon-court-data');
const OUT = path.join(ROOT, 'scenes', 'linked-fx-data');
const BINARY = 'moon_fireworks-light.rgba.gz';
const MANIFEST = 'moon_fireworks-light.json';
const WIDTH = 512;
const NATIVE_STRIDE = 17;
const SOURCE_COUNT = 230174;
const NATIVE_COUNT = 223064;
const MOON_COUNT = 690;
const EXPOSURE = [
  { channel: 'R', at: [-3.922296, 5.102927, -4.799207], first_frame: 49,
    radius: 9.25, knee: 5.2, particle_scale: 1.0, rgb: [0.77, 0.65, 0.46], tested_peak_gain: 1.30 },
  { channel: 'G', at: [1.22458, 4.95676, -3.50113], first_frame: 73,
    radius: 8.60, knee: 5.1, particle_scale: 0.67, rgb: [0.64, 0.71, 0.91], tested_peak_gain: 1.27 },
];
const RECEIVERS = { P03: .96, P04: .66, P05: .82, P06: .97, P07: .94, P08: .78, P09: 1, P10: .95, P13: .80 };
const D2R = Math.PI / 180;
const viewYaw = -20 * D2R, viewPitch = 35 * D2R;
const right = [Math.cos(viewYaw), 0, -Math.sin(viewYaw)];
const up = [-Math.sin(viewYaw) * Math.sin(viewPitch), Math.cos(viewPitch), -Math.cos(viewYaw) * Math.sin(viewPitch)];
const front = [Math.sin(viewYaw) * Math.cos(viewPitch), Math.sin(viewPitch), Math.cos(viewYaw) * Math.cos(viewPitch)];
// The brightest origin and the expanded upper/side/lower lobes of the
// actual firework packet, in world meters in the authored plate basis.
// Front/back width allows the airborne star shell to cast a soft EDGED
// shadow on the real meshes. The image itself uses hard PixelFX texels.
const EMITTER_OFFSETS = [
  [0, 0, 0, .24], [-1.76, .68, .35, .09], [1.70, .58, .35, .11],
  [-.28, 1.78, .32, .13], [.83, 1.24, 1.03, .12], [-.45, .82, 1.37, .10],
  [.91, -.86, .81, .08], [-1.03, -.68, .69, .07], [1.77, -.14, -.61, .06],
];
const sha = bytes => createHash('sha256').update(bytes).digest('hex');
const clamp = x => Math.max(0, Math.min(1, x));
const smooth = x => { const t = clamp(x); return t * t * (3 - 2 * t); };

function geometry(meshes) {
  const faces = [];
  let maxHeight = -Infinity;
  for (const mesh of meshes) {
    if (mesh.part === '02') continue; // A transparent optical datum is not a sun blocker.
    const vertices = mesh.v.map(([x, y, z]) => [x * .001, z * .001, -y * .001]);
    for (const v of vertices) maxHeight = Math.max(maxHeight, v[1]);
    for (const face of mesh.f) {
      const [a, b, c] = face.map(i => vertices[i]);
      const lo = a.map((v, i) => Math.min(v, b[i], c[i])), hi = a.map((v, i) => Math.max(v, b[i], c[i]));
      faces.push({ a, b, c, lo, hi });
    }
  }
  const nodes = [], tri = [];
  let maxDepth = 0;
  function fill(faces, depth) {
    const index = nodes.length;
    nodes.push(null);
    maxDepth = Math.max(maxDepth, depth);
    const lo = [Infinity, Infinity, Infinity], hi = [-Infinity, -Infinity, -Infinity];
    for (const f of faces) for (let i = 0; i < 3; i++) {
      lo[i] = Math.min(lo[i], f.lo[i]);
      hi[i] = Math.max(hi[i], f.hi[i]);
    }
    if (faces.length <= 8) {
      const first = tri.length / 12;
      for (const { a, b, c } of faces)
        tri.push(...a, 0, ...b.map((v, i) => v - a[i]), 0, ...c.map((v, i) => v - a[i]), 0);
      nodes[index] = [...lo, first, ...hi, faces.length];
    } else {
      const extent = hi.map((v, i) => v - lo[i]), axis = extent.indexOf(Math.max(...extent));
      faces.sort((a, b) => a.lo[axis] + a.hi[axis] - b.lo[axis] - b.hi[axis]);
      const mid = faces.length >> 1;
      const left = fill(faces.slice(0, mid), depth + 1), right = fill(faces.slice(mid), depth + 1);
      nodes[index] = [...lo, -1 - left, ...hi, right];
    }
    return index;
  }
  fill(faces, 1);
  assert.ok(maxDepth < 31);
  return {
    nodes: Float32Array.from(nodes.flat()), triangles: Float32Array.from(tri),
    counts: { nodes: nodes.length, triangles: faces.length, max_depth: maxDepth, highest_m: maxHeight },
  };
}

function protectedPart(part) {
  return part.group === 'P12' || part.group === 'P11' ||
    part.group === 'P08' && /^(lattice_|front_panel_|side_art_)/.test(part.source);
}

function point(p, q) {
  const delta = [q[0] - p[0], q[1] - p[1], q[2] - p[2]];
  const distance = Math.hypot(...delta);
  return { distance, dir: delta.map(x => x / distance) };
}

function transport(distance, facing, light) {
  const extent = 1 - smooth((distance - light.radius * .72) / (light.radius * .28));
  const falloff = extent / (1 + (distance / light.knee) ** 2);
  return falloff * (.79 * facing + .21 * Math.sqrt(facing));
}

function shadow(p, dir, d, geo) {
  return tracer(geo.nodes, geo.triangles, dir, Math.max(.001, d - .023))(
    p[0] + .006 * dir[0], p[1] + .006 * dir[1], p[2] + .006 * dir[2]);
}

const aperture = (light) => EMITTER_OFFSETS.map(([x, y, z, share]) => [
  light.at.map((p, i) => p + light.particle_scale * (x * right[i] + y * up[i] + z * front[i])), share,
]);
const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];

function surfaceFalloff(p, n, light, geo, group) {
  // Relative irradiance, accumulated from the finite spark cloud. Trim
  // positions that cannot receive any constituent light before tracing.
  if (Math.hypot(...light.at.map((x, i) => x - p[i])) > light.radius + 2.2) return [0, 0, 'outside'];
  const origin = [p[0] + .017 * n[0], p[1] + .017 * n[1], p[2] + .017 * n[2]];
  let direct = 0, bounce = 0, faced = false;
  for (const [q, share] of light.aperture) {
    const { distance, dir } = point(origin, q);
    const facing = dot(n, dir);
    if (distance > .05 && distance < light.radius && facing > 0) {
      faced = true;
      if (!shadow(origin, dir, distance, geo)) direct += transport(distance, facing, light) * share;
    }

    // A one-bounce candidate is the true intersection with the existing
    // mirror plane. Both legs must reach it, and the receiver must face it.
    // Limit to the basin's near rail, bridge and island rather than adding
    // ambient fill to the courtyard or repainting the background.
    if (!(group === 'P03' || group === 'P05' || group === 'P06') || origin[1] <= pool.waterY ||
        q[1] <= pool.waterY || origin[1] > 1.46 || n[1] > .48) continue;
    const image = [q[0], 2 * pool.waterY - q[1], q[2]];
    const trace = point(origin, image);
    if (trace.distance > light.radius || dot(n, trace.dir) <= 0 || trace.dir[1] >= 0) continue;
    const depth = (pool.waterY - origin[1]) / trace.dir[1];
    const surface = [origin[0] + trace.dir[0] * depth, pool.waterY, origin[2] + trace.dir[2] * depth];
    if (!wet(pool, surface[0], surface[2]) || shadow(origin, trace.dir, depth, geo)) continue;
    const next = point(surface, q);
    if (shadow(surface, next.dir, next.distance, geo)) continue;
    const reflection = .46 * (.12 + .88 * (1 - Math.abs(next.dir[1])) ** 5);
    bounce += transport(trace.distance, dot(n, trace.dir), light) * reflection * share;
  }
  return [direct, bounce, direct ? 'visible' : faced ? 'occluded' : 'backface'];
}

// Encode exposure in the pre-quantization sRGB strength used by the linked
// ink material. The input remains geometric irradiance, exactly zero in shadow.
function exposureCurve(x) {
  return x <= .0031308 ? x * 12.92 : 1.055 * x ** (1 / 2.4) - .055;
}

function generate(nativePath) {
  const cadBytes = fs.readFileSync(CAD), native = fs.readFileSync(nativePath);
  const model = JSON.parse(fs.readFileSync(path.join(DATA, 'model.json')));
  assert.equal(model.design, 'C01-A01');
  assert.equal(model.schema, 2);
  assert.equal(model.stride, 14);
  assert.equal(model.splat_rows, SOURCE_COUNT);
  assert.equal(native.length, NATIVE_COUNT * NATIVE_STRIDE * 4, 'native no longer has the exact C01-A01 row layout');
  assert.equal(model.cad_sha256, sha(cadBytes));
  const samples = gunzipSync(fs.readFileSync(path.join(DATA, 'static-surfaces.f32.gz')));
  assert.equal(model.surface_sha256, sha(samples));
  assert.equal(samples.length, model.splat_rows * model.stride * 4);
  const surf = new Float32Array(samples.buffer, samples.byteOffset, samples.length / 4);
  const { meshes } = JSON.parse(cadBytes);
  assert.equal(meshes.length, model.parts.length);
  model.parts.forEach((m, i) => {
    assert.equal(m.source, meshes[i].name);
    assert.equal(m.group.slice(1), meshes[i].part);
  });
  const geo = geometry(meshes);
  const height = Math.ceil(NATIVE_COUNT / WIDTH), color = Buffer.alloc(WIDTH * height * 4);
  const lights = EXPOSURE.map(l => ({ ...l, aperture: aperture(l) }));
  const totals = { matched_samples: 0, excluded_rabbit_skin: 0, protected_splats: 0,
    protected_moon: MOON_COUNT, nonreceivers: 0, lit_rows: [0, 0], bounce_rows: [0, 0], trace: [{}, {}], by_part: {} };
  const sourceRow = new Int32Array(NATIVE_COUNT).fill(-1);
  const zero = [];
  for (let i = 0, j = 0; i < model.splat_rows; i++) {
    const k = i * model.stride;
    const part = model.parts[surf[k + 13]], group = part.group;
    if (group === 'P11') { totals.excluded_rabbit_skin++; continue; }
    assert.ok(j < NATIVE_COUNT - MOON_COUNT, 'unexpected row before the emissive moon');
    const offset = j * NATIVE_STRIDE * 4;
    const rgb = surf[k + 12] >>> 0, p = surf.subarray(k, k + 3), n = surf.subarray(k + 3, k + 6);
    for (let axis = 0; axis < 3; axis++) {
      assert.equal(native.readFloatLE(offset + axis * 4), p[axis], 'native position diverged at row ' + j);
      assert.equal(native.readFloatLE(offset + (4 + axis) * 4), Math.fround((rgb >>> (16 - 8 * axis) & 255) / 255),
        'native base RGB diverged at row ' + j);
    }
    totals.matched_samples++;
    sourceRow[j] = i;
    const current = j++;
    if (protectedPart(part)) { totals.protected_splats++; zero.push(current); continue; }
    const response = RECEIVERS[group] ?? (part.source === 'circular_upper_coping' ? .68 : 0);
    if (!response) { totals.nonreceivers++; continue; }
    const stats = totals.by_part[group] ?? (totals.by_part[group] = [0, 0]);
    const highest = Math.max(rgb & 255, rgb >>> 8 & 255, rgb >>> 16);
    const preserveWhite = Math.min(1, (255 - highest) / 56);
    lights.forEach((light, k) => {
      const [direct, bounce, result] = surfaceFalloff(p, n, light, geo, group);
      const w = Math.round(255 * clamp(exposureCurve(direct + bounce) * response * preserveWhite));
      totals.trace[k][result] = (totals.trace[k][result] ?? 0) + 1;
      if (bounce > 0) totals.bounce_rows[k]++;
      if (!w) return;
      color[current * 4 + k] = w;
      stats[k]++;
      totals.lit_rows[k]++;
    });
  }
  assert.equal(totals.excluded_rabbit_skin, 7800);
  assert.equal(totals.matched_samples, NATIVE_COUNT - MOON_COUNT);
  // Export preserves an independent emissive tail after all static CAD rows.
  // Test its exact size, position and emitter flag instead of only assuming it.
  const moon = require('../scenes/moon-court-state.cjs').spec;
  const moonAt = [5.287737, 3.593971, -3.642615];
  assert.equal(moon.design, model.design);
  for (let i = NATIVE_COUNT - MOON_COUNT; i < NATIVE_COUNT; i++) {
    const off = i * NATIVE_STRIDE * 4;
    const center = [0, 1, 2].map(j => native.readFloatLE(off + j * 4));
    assert.ok(Math.abs(Math.hypot(...center.map((x, a) => x - moonAt[a])) - .584) < .001);
    assert.equal(Math.round(native.readFloatLE(off + 13 * 4)) % 100, 50);
    zero.push(i);
  }
  for (const k of zero) assert.equal(color.readUInt32LE(k * 4), 0);
  const meta = {
    schema: 1,
    scene: 's15',
    design: model.design,
    rows: NATIVE_COUNT,
    width: WIDTH,
    height,
    channels: 'RGBA8 (R first, G second, B/A zero)',
    sha256: sha(color),
    native_sha256: sha(native),
    surface_sha256: sha(samples),
    cad_sha256: sha(cadBytes),
    sources: lights,
    visibility_geometry: geo.counts,
    stats: totals,
  };
  return { meta, color, sourceRow };
}

function loadMoonFireworksLight(directory = OUT) {
  const meta = JSON.parse(fs.readFileSync(path.join(directory, MANIFEST)));
  assert.equal(meta.schema, 1);
  assert.equal(meta.scene, 's15');
  assert.equal(meta.width, WIDTH);
  assert.equal(meta.height, Math.ceil(NATIVE_COUNT / WIDTH));
  assert.equal(meta.rows, NATIVE_COUNT);
  const length = meta.width * meta.height * 4;
  const color = gunzipSync(fs.readFileSync(path.join(directory, BINARY)), { maxOutputLength: length });
  assert.equal(color.length, length);
  assert.equal(sha(color), meta.sha256, 'moon firework light atlas SHA mismatch');
  return { meta, color };
}

function main() {
  const [, , command, nativePath, destination] = process.argv;
  if (!['--build', '--check'].includes(command) || !nativePath)
    throw new Error('usage: node tools/build_moon_fireworks_light.cjs {--build|--check} <native.bin> [output-dir]');
  const output = destination ? path.resolve(destination) : OUT;
  const { meta, color } = generate(nativePath);
  if (command === '--build') {
    fs.mkdirSync(output, { recursive: true });
    fs.writeFileSync(path.join(output, BINARY), gzipSync(color, { level: 9 }));
    fs.writeFileSync(path.join(output, MANIFEST), JSON.stringify(meta, null, 2) + '\n');
  }
  const shipped = loadMoonFireworksLight(output);
  assert.deepEqual(shipped.meta, meta);
  assert.ok(shipped.color.equals(color));
  console.log(JSON.stringify(meta, null, 2));
}

module.exports = { generate, loadMoonFireworksLight, geometry, NATIVE_COUNT, WIDTH };
if (require.main === module) main();
