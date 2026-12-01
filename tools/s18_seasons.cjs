#!/usr/bin/env node
'use strict';

// Rebuild seasonal render inputs from the frozen R01-A01 assembly. The CAD
// mesh JSON is read from stdin; native spring geometry and color stay untouched.
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { gzipSync, gunzipSync } = require('node:zlib');
const { readModel } = require('../scenes/world-wonders.cjs');
const { relight, sunVector, tracer } = require('../scenes/wonders-sun.cjs');

const ROOT = path.join(__dirname, '..');
const SOURCE = path.join(ROOT, 'scenes', 'rock-sakura-shrine-data');
const OUTPUT = path.join(SOURCE, 'seasons');
const CAD_SHA = '18dc3070874c6fa18f4b8a699ca52ffa138105523c9b664b6e5bbd7ba3e7adf8';
const WIDTH = 512;
const NATIVE_STRIDE = 17;
const FILES = { colors: 'colors.rgba.gz', groups: 'groups.r8.gz', snow: 'snow.f32.gz' };
const SOLAR = { summer: [-12, 70], autumn: [37, 32], winter: [-72, 24] };
const CROWN_ORDER = ['outer_fan', 'upper_right', 'apex', 'rear_apex', 'near_fork', 'left_spray'];
const GREEN = [0x25463c, 0x315746, 0x3c6548, 0x4b754c, 0x638b53, 0x80a360, 0x9eb575];
const RED = [0x732c31, 0x8f3030, 0xa73b32, 0xc74734, 0xdd592f, 0xef7045, 0xf68e64];
const OCHRE = [0x60633e, 0x707145, 0x85804d, 0x9c9455, 0xb2a564, 0xcbbe7c];
const SNOW = [0x66859e, 0x86a6bc, 0x97acc0, 0xb3c4d8, 0xc8d6e8, 0xd7e2ee];
const SUMMER_TERRAIN = new Set(['P01', 'P02', 'P03', 'P04', 'P06']);

const sha256 = bytes => crypto.createHash('sha256').update(bytes).digest('hex');
const hex = x => '#' + x.toString(16).padStart(6, '0');
const clamp = (x, lo = 0, hi = 1) => Math.max(lo, Math.min(hi, x));
const unpackLight = word => [word & 255, word >>> 8 & 255, word >>> 16 & 255];
const shade = (ramp, amount) => {
  const k = clamp(amount) * (ramp.length - 1), i = Math.floor(k);
  const a = ramp[i], b = ramp[Math.min(i + 1, ramp.length - 1)];
  return [16, 8, 0].map(s => {
    const c = a >>> s & 255, d = b >>> s & 255;
    return Math.round(c + (d - c) * (k - i));
  });
};
const wave = (x, z) => .52 * Math.cos(1.7 * x + .7 * z) + .24 * Math.sin(-.66 * x + 2.1 * z)
  + .24 * Math.sin(2.8 * x + 2.2 * z);

function geometryForWinter(parts) {
  // P12 crown meshes disappear in winter. Rebuild opaque occlusion from the
  // audited CAD, leaving every other receiver and blocker in its original pose.
  const tris = [];
  for (const part of parts) {
    if (part.object === 'P12') continue;
    const vertices = part.v.map(([x, y, z]) => [x, z, -y]);
    for (const f of part.f) {
      const pts = f.map(i => vertices[i]);
      const a = pts[0], b = pts[1], c = pts[2];
      const lo = a.map((v, axis) => Math.min(v, b[axis], c[axis]));
      const hi = a.map((v, axis) => Math.max(v, b[axis], c[axis]));
      tris.push({ pts, lo, hi });
    }
  }
  const nodes = [], packed = [];
  let depth = 0;
  function split(group, level) {
    depth = Math.max(depth, level);
    const index = nodes.length;
    nodes.push(null);
    const lo = [Infinity, Infinity, Infinity], hi = [-Infinity, -Infinity, -Infinity];
    const centerLo = lo.slice(), centerHi = hi.slice();
    for (const t of group) for (let axis = 0; axis < 3; axis++) {
      const a = t.lo[axis], b = t.hi[axis], c = (a + b) * .5;
      lo[axis] = Math.min(lo[axis], a);
      hi[axis] = Math.max(hi[axis], b);
      centerLo[axis] = Math.min(centerLo[axis], c);
      centerHi[axis] = Math.max(centerHi[axis], c);
    }
    let first, count;
    if (group.length <= 8) {
      first = packed.length / 12;
      count = group.length;
      for (const { pts: [a, b, c] } of group)
        packed.push(...a, 0, b[0] - a[0], b[1] - a[1], b[2] - a[2], 0, c[0] - a[0], c[1] - a[1], c[2] - a[2], 0);
    } else {
      const sizes = centerLo.map((v, i) => centerHi[i] - v), axis = sizes.indexOf(Math.max(...sizes));
      group.sort((a, b) => a.lo[axis] + a.hi[axis] - b.lo[axis] - b.hi[axis]);
      const m = group.length >> 1;
      first = -1 - split(group.slice(0, m), level + 1);
      count = split(group.slice(m), level + 1);
    }
    nodes[index] = [...lo, first, ...hi, count];
    return index;
  }
  split(tris, 1);
  assert.ok(depth < 31, 'winter BVH exceeds the bounded ray stack');
  return { nodes: Float32Array.from(nodes.flat()), triangles: Float32Array.from(packed), depth };
}

function forRows(source, fn) {
  source.model.parts.forEach((part, partIndex) => {
    const object = part.id.slice(0, 3);
    for (let i = part.row; i < part.row + part.rows; i++) fn(i, i * 14, part, object, partIndex);
  });
}

function seasonSky(model, name) {
  const [azimuth, altitude] = SOLAR[name];
  return { ...model.sun, azimuth, altitude };
}

function lightBytes(source, name, height, winter) {
  const { model, surface } = source, cold = name === 'winter';
  const spec = name === 'spring' ? model.sun : seasonSky(model, name);
  const ray = cold ? winter : source;
  const work = new Float32Array(model.rows * 16);
  relight(work, surface, ray.nodes, ray.triangles, spec, 0);
  const rgb = Buffer.alloc(WIDTH * height * 4);
  const stats = { azimuth: spec.azimuth, altitude: spec.altitude, hidden_rows: 0 };
  const summer = name === 'summer';
  const sun = summer ? sunVector(spec, 0) : null;
  const shadow = summer ? tracer(ray.nodes, ray.triangles, sun) : null;
  if (summer) Object.assign(stats, { terrain_rows: 0, sunlit_terrain_rows: 0 });
  forRows(source, (i, k, part, object) => {
    const [x, y, z, nx, ny, nz] = surface.subarray(k, k + 6);
    const off = i * 4;
    let lit = unpackLight(work[i * 16 + 7]), visible = 255;
    if (cold && object === 'P12') {
      visible = 0;
      stats.hidden_rows++;
    } else if ((object === 'P12' || object === 'P13') && (name === 'summer' || name === 'autumn')) {
      const tree = object === 'P12';
      const field = wave(x - .27 * y, z + .37 * y);
      const luma = .23 * lit[0] + .64 * lit[1] + .13 * lit[2];
      if (name === 'summer') {
        // Use the approved summer intensity. The last pink crown is held by
        // its transition group until the gust leaves, not in the summer hold.
        const amount = clamp(.67 * (luma - 72) / 130 + .21 * field + .23 + .16 * ny);
        lit = shade(GREEN, amount * (tree ? 1 : .75));
      } else {
        const amount = clamp(.65 * (luma - 65) / 143 + .24 * field + .19 + .16 * ny);
        lit = shade(tree ? RED : OCHRE, tree ? amount : clamp(amount * .85 + .13));
      }
    } else if (summer && SUMMER_TERRAIN.has(object)) {
      // Summer retains the actual CAD shadows but uses a whiter spectrum on
      // rock and exposed stone. The original warm sun leaks a rose pigment
      // into these rows through the shared pink blossom ramp.
      let direct = Math.max(0, nx * sun[0] + ny * sun[1] + nz * sun[2]);
      if (direct > 0 && shadow(x + nx * .002, y + ny * .002, z + nz * .002)) direct = 0;
      const sunlit = Math.sqrt(direct);
      const luma = .23 * lit[0] + .64 * lit[1] + .13 * lit[2];
      const bright = luma + 18 * sunlit;
      lit = [bright - 1 + 4 * sunlit, bright + 1, bright + 10 - 12 * sunlit]
        .map(c => Math.round(clamp(c, 0, 255)));
      stats.terrain_rows++;
      if (direct > 0) stats.sunlit_terrain_rows++;
    } else if (cold && object !== 'P05') {
      const up = clamp(ny);
      lit = [Math.round(lit[0] * (.91 - .08 * up)), Math.round(lit[1] * (.98 - .03 * up)),
        Math.round(clamp(lit[2] * (1.07 + .08 * up), 0, 255))];
    }
    rgb.set(lit, off);
    rgb[off + 3] = visible;
  });
  stats.sha256 = sha256(rgb);
  return { rgb, stats };
}

function crownGroups(source, mesh, height) {
  const groups = Buffer.alloc(WIDTH * height);
  const counts = Array(6).fill(0), centers = Array(6).fill(null);
  const idMap = new Map(mesh.parts.map(p => [p.id, p]));
  const crown = /^(.*)_(main|lobe_\d+)$/;
  for (const part of source.model.parts) {
    const original = idMap.get(part.id);
    assert.equal(part.role, original?.role);
    if (original.object !== 'P12') continue;
    const match = original.name.match(crown), group = match ? CROWN_ORDER.indexOf(match[1]) + 1 : 0;
    assert.ok(group > 0, 'unrecognized crown part ' + part.id);
    groups.fill(group, part.row, part.row + part.rows);
    counts[group - 1] += part.rows;
    if (match[2] === 'main') {
      const v = original.v;
      const center = [0, 1, 2].map(axis => v.reduce((sum, p) => sum + p[axis], 0) / v.length);
      centers[group - 1] = [center[0], center[2], -center[1]].map(x => +x.toFixed(4));
    }
  }
  assert.ok(counts.every(n => n > 0) && centers.every(p => p !== null));
  assert.equal(counts.reduce((a, b) => a + b), 14640);
  return { groups, counts, centers };
}

function snowSurface(source, winter, spec) {
  const rows = [], witnesses = [], byObject = {}, byRole = {};
  const { surface } = source;
  const upClear = tracer(winter.nodes, winter.triangles, [0, 1, 0]);
  const sun = sunVector(spec, 0), sunRay = tracer(winter.nodes, winter.triangles, sun);
  const count = [0, 0, 0], low = [1, 1, 1], high = [0, 0, 0];
  let minLift = Infinity, maxLift = -Infinity;
  forRows(source, (id, k, part, object) => {
    const [x, y, z, nx, ny, nz, tx, ty, tz, r0, r1] = surface.subarray(k, k + 11);
    if (ny < .44) return;
    const role = part.role;
    const roof = role === 'roof' && (object === 'P08' || object === 'P05');
    const step = role === 'tread' && ['P04', 'P06', 'P07'].includes(object);
    const rock = role === 'rock' && ny > .62;
    const branch = object === 'P11' && ny > .62;
    const lantern = object === 'P10';
    if (!(roof || step || rock || branch || lantern)) return;
    const field = wave(x - .22 * y, z + .43 * y);
    const threshold = roof ? (object === 'P05' ? -.25 : -.48) : step ? -.42 : lantern ? -.53 : branch ? -.42 : .34;
    if (field < threshold || upClear(x, y + .006, z)) return;

    const lift = .035 + .033 * clamp(field + .4) + (roof ? .030 : step ? .013 : 0);
    const diffuse = Math.max(0, nx * sun[0] + ny * sun[1] + nz * sun[2]);
    const lit = !sunRay(x + nx * .009, y + .008, z + nz * .009);
    const color = shade(SNOW, .60 + .14 * ny + (lit ? .23 * diffuse : 0) + .03 * field).map(x => x / 255);
    const radius = roof ? 1.05 : step ? 1.04 : rock ? .94 : 1.13;
    const a = (r0 * radius) ** 2, b = (r1 * radius) ** 2, c = Math.max(.022, lift * .50) ** 2;
    const t = [tx, ty, tz], n = [nx, ny, nz];
    const v = [ny * tz - nz * ty, nz * tx - nx * tz, nx * ty - ny * tx];
    const cov = [[0, 0], [0, 1], [0, 2], [1, 1], [1, 2], [2, 2]]
      .map(([i, j]) => a * t[i] * t[j] + b * v[i] * v[j] + c * n[i] * n[j]);

    // At increasing snow level roof fills first and the lowest treads fill
    // last. The same thresholds reverse in the thaw without extra geometry.
    const kind = roof ? 1 : step ? 2 : 3;
    const order = .5 * (1 - clamp(y / (roof ? 6.4 : 3.71))) + .5 * (1 - clamp((field - threshold) / (1 - threshold)));
    const reveal = roof ? .05 + .34 * order : step ? .42 + .46 * order : .49 + .45 * order;
    rows.push(x + nx * .009, y + lift, z + nz * .009, 2.84, ...color, ...cov, 2000, reveal, kind, 0);
    count[kind - 1]++;
    low[kind - 1] = Math.min(low[kind - 1], reveal);
    high[kind - 1] = Math.max(high[kind - 1], reveal);
    minLift = Math.min(minLift, lift);
    maxLift = Math.max(maxLift, lift);
    if (!byObject[object]) witnesses.push({ object, part: part.id, source_row: id, center: [x, y, z], lift_m: lift });
    byObject[object] = (byObject[object] ?? 0) + 1;
    byRole[role] = (byRole[role] ?? 0) + 1;
  });
  assert.ok(count.every(n => n > 0));
  assert.ok(high[0] < low[1], 'roof and stair reveal ranges must not cross');
  for (const p of ['P04', 'P05', 'P06', 'P07', 'P08', 'P10', 'P11']) assert.ok(byObject[p] > 0, 'missing snow receiver ' + p);
  return { rows, byObject, byRole, witnesses, lift: [minLift, maxLift], limits: low.map((v, i) => [v, high[i]]), count };
}

function leFloats(values) {
  const out = Buffer.alloc(values.length * 4);
  values.forEach((v, i) => out.writeFloatLE(v, i * 4));
  return out;
}

function generate(bytes) {
  const source = readModel('s18', SOURCE), model = source.model;
  assert.equal(sha256(bytes), CAD_SHA, 'unexpected CAD mesh');
  assert.equal(model.geometry_sha256, CAD_SHA, 's18 surfaces are not from frozen CAD');
  const mesh = JSON.parse(bytes);
  assert.equal(mesh.design, 'R01-A01');
  assert.equal(model.rows, 140585);
  assert.equal(model.parts.length, mesh.parts.length);
  forRows(source, (i, k, part, object, partIndex) => assert.equal(source.surface[k + 13], partIndex, 'surface owner order changed at ' + i));
  const height = Math.ceil(model.rows / WIDTH);
  const winter = geometryForWinter(mesh.parts);
  const group = crownGroups(source, mesh, height);
  const spring = lightBytes(source, 'spring', height);
  const phases = Object.keys(SOLAR);
  const buffers = {}, stats = {};
  buffers.colors = Buffer.concat(phases.map(name => {
    const { rgb, stats: phase } = lightBytes(source, name, height, winter);
    stats[name] = { ...phase, id: phases.indexOf(name) + 1 };
    return rgb;
  }));
  buffers.groups = group.groups;
  const snow = snowSurface(source, winter, seasonSky(model, 'winter'));
  buffers.snow = leFloats(snow.rows);
  const manifest = {
    schema: 1,
    scene: 's18',
    design: mesh.design,
    cad_sha256: model.geometry_sha256,
    surface_sha256: model.surface_sha256,
    rows: model.rows,
    width: WIDTH,
    height: height * phases.length,
    row_height: height,
    phases,
    colors_file: FILES.colors,
    colors_sha256: sha256(buffers.colors),
    groups_file: FILES.groups,
    groups_sha256: sha256(buffers.groups),
    snow_file: FILES.snow,
    snow_sha256: sha256(buffers.snow),
    snow_rows: snow.rows.length / NATIVE_STRIDE,
    snow_stride: NATIVE_STRIDE,
    summer_palette: GREEN.map(hex),
    spring_sha256: spring.stats.sha256,
    phase_stats: stats,
    crown_groups: CROWN_ORDER.map((name, i) => ({ id: i + 1, name, rows: group.counts[i], center: group.centers[i] })),
    snow_stats: { by_object: snow.byObject, by_role: snow.byRole, reveal_ranges: snow.limits,
      lift_m: snow.lift, layer_counts: snow.count, airborne_rows: 0,
      winter_occluder_triangles: winter.triangles.length / 12, witness: snow.witnesses },
  };
  return { manifest, buffers, spring: spring.rgb, surface: source.surface };
}

function loadSeasons(model, directory = OUTPUT) {
  const manifest = JSON.parse(fs.readFileSync(path.join(directory, 'manifest.json')));
  assert.equal(manifest.schema, 1);
  assert.deepEqual([manifest.scene, manifest.design], ['s18', 'R01-A01']);
  assert.equal(manifest.cad_sha256, CAD_SHA);
  assert.equal(manifest.cad_sha256, model.geometry_sha256);
  assert.equal(manifest.surface_sha256, model.surface_sha256);
  assert.equal(manifest.rows, model.rows);
  assert.equal(manifest.width, WIDTH);
  assert.equal(manifest.row_height, Math.ceil(model.rows / WIDTH));
  assert.deepEqual(manifest.phases, Object.keys(SOLAR));
  assert.deepEqual(manifest.summer_palette, GREEN.map(hex));
  assert.equal(manifest.height, manifest.row_height * manifest.phases.length);
  assert.equal(manifest.snow_stride, NATIVE_STRIDE);
  assert.ok(Number.isInteger(manifest.snow_rows) && manifest.snow_rows > 0 && manifest.snow_rows <= model.rows);
  const lengths = { colors: manifest.width * manifest.height * 4, groups: manifest.width * manifest.row_height,
    snow: manifest.snow_rows * manifest.snow_stride * 4 };
  const buffers = {};
  for (const [kind, filename] of Object.entries(FILES)) {
    assert.equal(manifest[kind + '_file'], filename);
    const bytes = gunzipSync(fs.readFileSync(path.join(directory, filename)), { maxOutputLength: lengths[kind] });
    assert.equal(bytes.length, lengths[kind], kind + ' length mismatch');
    assert.equal(sha256(bytes), manifest[kind + '_sha256'], kind + ' SHA-256 mismatch');
    buffers[kind] = bytes;
  }
  return { manifest, ...buffers };
}

function atomicWrite(file, bytes) {
  const temp = file + '.' + process.pid + '.tmp';
  fs.writeFileSync(temp, bytes, { flag: 'wx' });
  fs.renameSync(temp, file);
}

function verifySpring(nativeFile, spring, surface, rows) {
  const bytes = fs.readFileSync(nativeFile);
  assert.equal(bytes.length, rows * NATIVE_STRIDE * 4, 'native baseline length changed');
  for (let i = 0; i < rows; i++) {
    const native = i * NATIVE_STRIDE * 4, o = i * 14, light = i * 4;
    for (let c = 0; c < 3; c++) {
      assert.equal(bytes.readFloatLE(native + c * 4), surface[o + c], 'native position mismatch at row ' + i);
      assert.equal(bytes.readFloatLE(native + (4 + c) * 4), Math.fround(spring[light + c] / 255), 'native spring RGB mismatch at row ' + i);
    }
    assert.equal(bytes.readFloatLE(native + 56), i + 1, 'native sun row is no longer stable at ' + i);
  }
  return { rows, equal_rgb_channels: rows * 3, exact_positions: rows * 3, stable_row_indices: rows, native_sha256: sha256(bytes) };
}

function main() {
  const [, , mode, ...args] = process.argv;
  const readFlag = (flag, alt) => {
    const i = args.indexOf(flag);
    if (i < 0) return alt;
    assert.ok(args[i + 1] && !args[i + 1].startsWith('--'), flag + ' needs a path');
    return path.resolve(args[i + 1]);
  };
  if (mode !== '--build' && mode !== '--check') {
    throw new Error('usage: unzip -p <R01-A01-cad.zip> R01-A01/mesh.json | node tools/s18_seasons.cjs {--build|--check} [--out DIR] [--native NATIVE.BIN]');
  }
  const output = readFlag('--out', OUTPUT), native = readFlag('--native', null);
  const { manifest, buffers, spring, surface } = generate(fs.readFileSync(0));
  if (mode === '--build') {
    fs.mkdirSync(output, { recursive: true });
    for (const [k, filename] of Object.entries(FILES))
      atomicWrite(path.join(output, filename), gzipSync(buffers[k], { level: 9 }));
    atomicWrite(path.join(output, 'manifest.json'), JSON.stringify(manifest, null, 2) + '\n');
  }
  const current = loadSeasons({ geometry_sha256: manifest.cad_sha256, surface_sha256: manifest.surface_sha256, rows: manifest.rows }, output);
  assert.deepEqual(current.manifest, manifest, 'shipped manifest differs from generated metadata');
  for (const key of Object.keys(buffers)) assert.ok(current[key].equals(buffers[key]), key + ' does not match generated bytes');
  const springBaseline = native && verifySpring(native, spring, surface, manifest.rows);
  console.log(JSON.stringify({
    result: mode === '--build' ? 'rebuilt and read back' : 'same bytes as fresh rebuild',
    ...manifest, native_spring_check: springBaseline,
  }, null, 2));
}

module.exports = { generate, loadSeasons, verifySpring, geometryForWinter };
if (require.main === module) main();
