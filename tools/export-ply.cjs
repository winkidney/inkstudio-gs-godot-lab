#!/usr/bin/env node
'use strict';
// Ink Studio world → standard 3DGS binary PLY (+ style.json for the Godot pixel pass).
// Usage: node tools/export-ply.cjs <scene-id|scene.js> <outDir> [--t 2.6] [--scale-mul 1] [--min-sigma 0.004]
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const studio = require(path.join(root, 'vendor/ink-studio'));
const Contribution = require('../vendor/ink-studio/src/contribution-rules.js');
const { captureEnvironment, environmentFor, precipitationSdf, writeSdf } = require('./ink-environment.cjs');
const { exportStuff } = require('./ink-stuff.cjs');
const { cabinetDefinition } = require('./ink-cabinet.cjs');
const { exportKilnAssets } = require('./export-kiln-assets.cjs');
const { exportShrineSeasons } = require('./export-shrine-seasons.cjs');
const { exportLinkedFx } = require('./export-linked-fx.cjs');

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
// --dyn-frames N: legacy animation sidecar for scenes without a native runtime yet.
const DYN_FRAMES = flag('dyn-frames', 0);
const SH0 = 0.28209479177387814;

const kit = studio.load();
const authoring = captureEnvironment(kit);
let scene = kit.SCENES.find(s => s.id === source);
const sceneInput = scene ? source : path.relative(root, path.resolve(source));
if (!scene) {
  const mod = require(path.resolve(source));
  scene = typeof mod === 'function' ? mod(authoring.kit) : mod;
}
const world = scene.build(scene.seed);
// Advance stateful systems (particles, snow, rain) with fixed steps to the frozen frame.
if (world.anim && (T > 0 || scene.id === 'stuff')) {
  world.anim.update(0, 0);
  const steps = Math.round(T * 30);
  for (let f = 1; f <= steps; f++) world.anim.update(1 / 30, f / 30);
}
world.waterDemo?.update(T);
const moonCourt = world.moonCourt ?? null;
const shrinePetals = world.shrinePetals ?? null;
const legendary = world.legendaryMotion ?? null;
const wonder = !SOFT ? world.wonderSun : null;
// Only the assembly enters the PLY / native CAD and BVH index. The recipe
// is evaluated on the scene clock and rendered as separate depth-tested rows.
const n = moonCourt?.firstFX ?? shrinePetals?.firstFX ?? world.count;
// Skinned rows (kinds 12/13) are posed by world.anim.bones at render time; the PLY gets the posed
// frame, the native rows keep rest data + bone indices so Godot can skin them on the GPU.
// Stuff's authored reveal hides every row on its first tick. Keep the unhidden
// rest model for the static GDGS comparison, while Ink scores the reveal frame.
const rest = Float32Array.from((scene.id === 'stuff' ? world.anim.base : (legendary?.rest ?? world.data)).subarray(0, n * 16));
const boatIds = new Set();
const boat = [];
let gardenWater = null;
if (!SOFT && scene.id === 'water-garden' && world.water && !world.water.layered) {
  const { pools, update } = world.waterDemo;
  const pack = world.water.pack();
  const u = pack.uniforms;
  if (u.u_waterCount !== 3 || !u.u_waterBodyBase || !u.u_waterStyleBase || !u.u_waterReflectionBase)
    throw new Error('Unexpected reflecting garden atlas');
  // Detect the authored boat's row ownership, never retain sampled animation frames.
  update(T + .71);
  for (let i = 0; i < n; i++) if (world.data[i * 16] !== rest[i * 16] || world.data[i * 16 + 2] !== rest[i * 16 + 2]) boatIds.add(i);
  update(T);
  const byId = new Map(world.reflections.map(row => [row.id, row]));
  gardenWater = { width: pack.width, height: pack.height, data: pack.data,
    bodies: u.u_waterCount, bodyBase: u.u_waterBodyBase, styleBase: u.u_waterStyleBase, reflectionBase: u.u_waterReflectionBase,
    planes: world.water.reflectionPlanes.map(id => byId.get(id).at[1]),
    boat: { origin: [pools[0].x, pools[0].y + .05, pools[0].z], rows: boatIds.size, stride: 17 } };
}
if (!SOFT && moonCourt) {
  const pack = world.water.pack(), u = pack.uniforms;
  if (u.u_waterCount !== 1 || !u.u_waterBodyBase || !u.u_waterStyleBase || !u.u_waterReflectionBase)
    throw new Error('C01 requires one intact optical column atlas');
  gardenWater = { width: pack.width, height: pack.height, data: pack.data,
    bodies: 1, bodyBase: u.u_waterBodyBase, styleBase: u.u_waterStyleBase, reflectionBase: u.u_waterReflectionBase,
    planes: [moonCourt.waterY], boat: { origin: [0,0,0], rows: 0, stride: 17 } };
}
const bones = world.anim?.bones;
const d = bones ? Float32Array.from(kit.KIT.bones.posed({ ...world, posedBuf: undefined }).subarray(0, n * 16)) : rest;
const cabinet = !SOFT && scene.id === 'cabinet' ? cabinetDefinition(world, rest) : null;
const boneFrames = bones && !cabinet && !moonCourt ? [Float32Array.from(bones)] : [];
// Sprite surfaces can be animated too (fourth-gate's diaphragm rewrites atlas.vertices each frame):
// snapshot them at --t and record per-frame positions below.
const spriteVerts = world.spriteSurfaces?.vertices ? Float32Array.from(world.spriteSurfaces.vertices) : null;
const spriteFrames = [];
const gatePool = !SOFT && scene.id === 'fourth-gate'
  ? world.anim.systems.find(s => s.count === 3100 && Number.isInteger(s.first)) : null;
const gearPool = !SOFT && scene.id === 'gear-lantern'
  ? world.anim.systems.find(s => s.count === 44 && Number.isInteger(s.first)) : null;
const smoke = !SOFT && scene.id === 'cabinet' ? world.lab?.smoke : null;
const smokeFirst = smoke ? n - 150 : n;
if (smoke?.puffs.some(p => p.i < smokeFirst || p.i >= n)) throw new Error('Unexpected Cabinet smoke pool');
const cabinetSmoke = smoke ? {
  origin: smoke.at, palette: [21, 21, 22, 23, 24].map(i => world.pal[i]),
} : null;
let fourthGate = null;
if (gatePool) {
  const shape = kit.KIT.procedural.geometry.fourD.cell24({ radius: 1.44 });
  const spriteFirst = spriteVerts.length / 5 - 144 * (10 + 3 + 1) * 6;
  if (spriteFirst < 0 || gatePool.first + gatePool.count > n) throw new Error('Unexpected Fourth Gate layout');
  // Static topology/half-spaces only. Godot runs the four-space slice and rewrites the iris at 10 Hz.
  fourthGate = { spriteFirst, vertices: shape.vertices, edges: shape.edges,
    cells: shape.cells.map(({ vertices, edges, normal, origin }) => ({
      vertices, edges, normal, support: origin.reduce((dot, value, i) => dot + value * normal[i], 0),
    })) };
}
let gearLantern = null;
if (gearPool) {
  const C = kit.KIT.curve;
  const traces = [
    { type: 'epitrochoid', fixedRadius: 1.13, fixedTeeth: 5, rollingTeeth: 2, pen: .60,
      origin: [0, 2.06, 0], axis: [0, 0, 1], phase: .33, segments: 168 },
    { type: 'hypotrochoid', fixedRadius: 1.55, fixedTeeth: 7, rollingTeeth: 3, pen: .83,
      origin: [0, 1.91, 0], axis: [.87, 0, .49], phase: .34, segments: 168 },
  ];
  const rail = { type: 'archimedeanSpiral', startRadius: 8.25, endRadius: 7.52, turns: .235,
    phase: -2.04, height: .92, origin: [0, 3.86, 0] };
  // Spatial polyline geometry, not sampled time or frame data.
  gearLantern = { traces: traces.map(def => ({ axis: def.axis, points: C.create(def).points })),
    rail: C.create(rail).points, colors: [8, 7, 13, 12].map(i => world.pal[i]),
    duration: 5, fov: .74 * 180 / Math.PI, target: [0, 1.35, 0] };
}

// Render the frozen frame with Ink's CPU renderer before simulating further: it decides the art-pixel
// size and the final palette (scene palette plus look/fog extras), and doubles as the reference image.
const frame = studio.render(world, { w: 900, h: 620, t: T });

const DYN_STRIDE = 17; // x y z density r g b c00 c01 c02 c11 c12 c22 kind phase speed range
const dynRows = [];
const dynFrames = [];
if (world.anim && DYN_FRAMES > 0 && !fourthGate && !gearLantern && !cabinet) {
  const start = Math.round(T * 30);
  if (start === 0) world.anim.update(0, 0);
  const changed = new Set();
  // Frame 0 is the --t state itself, so dyn rows, bones and sprite vertices share one index.
  dynFrames.push(Float32Array.from(rest));
  if (spriteVerts) spriteFrames.push(Float32Array.from(spriteVerts));
  for (let f = 1; f <= DYN_FRAMES; f++) {
    world.anim.update(1 / 30, (start + f) / 30);
    const cur = Float32Array.from(world.data.subarray(0, n * 16));
    for (let i = 0; i < smokeFirst; i++) {
      if (changed.has(i)) continue;
      for (let c = 0; c < 16; c++) if (cur[i * 16 + c] !== rest[i * 16 + c]) { changed.add(i); break; }
    }
    dynFrames.push(cur);
    if (bones) boneFrames.push(Float32Array.from(world.anim.bones));
    if (spriteVerts) spriteFrames.push(Float32Array.from(world.spriteSurfaces.vertices));
  }
  dynRows.push(...[...changed].sort((a, b) => a - b));
}
const dynSet = new Set(dynRows);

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
// Motion kinds Ink animates per frame in its renderer (2 falling rain, 3 rising smoke/embers,
// 15 fluttering flakes/leaves). They go to motion.bin and are replayed by a Godot shader.
const MOVING = new Set([2, 3, 15]);
const motion = [];
// Same rows for the Ink-native MultiMesh renderer in Godot (renderer toggle R): DYN_STRIDE layout.
const native = [];
let glassRows = 0;
// The unpatterned PIX resolve can use the existing native depth winner.
// Pattern evaluators and sprite-surface winners need their own metadata.
const pixRows = [];
const pixEnabled = !SOFT && world.look?.pixel && world.pix && world.ramps?.length &&
  !world.pats?.length && !world.spriteSurfaces?.vertices?.length && !world.surfaces?.length;
const pixInk = pixEnabled && world.look.ink?.crease?.shadow ? world.look.ink : null;
const renderMotion = [];
const LIVE_KINDS = new Set([1, 5, 6, 7, 8, 9, 11, 14]);
const coverageMode = Contribution.coverageMode(world.look?.splatCoverage ?? 'legacy');
// Wet Spillway's static, authored capillary field and target palette. Evaluate
// the mask at each wall splat in world space; no reference pixels are sampled.
const spillwayLook = scene.id === 'wet-spillway' && world.look?.paletteConstraints ? (() => {
  const PixelLook = require('../vendor/ink-studio/src/pixel-look.js');
  const plan = PixelLook.preparePaletteConstraints(world.look.paletteConstraints, {
    palette: world.pal, roles: world.paletteRoles, context: world.surfaceEffects,
  });
  const slots = plan.slots(world);
  return (row, p, rgb) => {
    const look = plan.palettes[slots[row] - 1];
    if (!look?.mapOnly || !look.mask) return rgb;
    const amount = look.mask({ position: p, worldPosition: p, time: T });
    if (!(amount > 0)) return rgb;
    const dark = look.swatches[PixelLook.paletteIndex(look, rgb, 0, 0, { useDither: false })];
    return rgb.map((color, k) => color + (dark[k] - color) * amount);
  };
})() : null;
// Surface reflection layers (K.surface.material layers {type:'reflection'}), applied per splat in the
// native shader: row → layer via surfaceData[i*8] (binding) and the splat normal surfaceData[i*8+1..3].
const reflLayers = [];
const reflOf = new Map();
(world.surfaces || []).forEach((surf, si) => {
  for (const layer of Object.values(surf?.settings?.layers || {})) {
    if (layer?.type !== 'reflection' || reflLayers.length >= 4) continue;
    const wave = surf.settings.normal;
    if (layer.source === 'scene' && (wave?.type !== 'waves' || !world.skyEnvironment?.defaults)) continue;
    reflOf.set(si + 1, reflLayers.length);
    // source 'scene' reflects the scene sky (skyEnvironment gradient) instead of the layer's three colours.
    const skyDef = layer.source === 'scene' ? world.skyEnvironment?.defaults : null;
    const sparks = Object.values(surf.settings.layers).find(item => item?.type === 'glints');
    reflLayers.push({ sky: hexRgb0(skyDef?.zenith ?? layer.sky ?? '#ffffff'), horizon: hexRgb0(skyDef?.horizon ?? layer.horizon ?? '#808080'),
      ground: hexRgb0(skyDef?.ground ?? layer.ground ?? '#202020'), f0: layer.f0 ?? 0.04, power: layer.power ?? 5,
      strength: layer.strength ?? 1, scene: Boolean(skyDef),
      ...(skyDef && { water: { wave: [wave.amplitude ?? 0, wave.scale ?? .3, wave.speed ?? 0], radius: world.radius ?? 14,
        light: surf.light, spark: [sparks?.scale ?? .12, sparks ? sparks.strength ?? 1 : 0, sparks?.density ?? .45, sparks?.tilt ?? .5],
        sparkShape: [...(sparks?.roughness ?? [.085, .085]), sparks?.radius ?? .37, sparks?.response ?? .65],
        sparkColor: hexRgb0(sparks?.color ?? '#ffffff') } }) });
  }
});
function hexRgb0(h) { return [1, 3, 5].map(k => parseInt(String(h).slice(k, k + 2), 16) / 255); }
// A compact recipe and receiving geometry, not sampled ripple frames. Godot
// derives contacts from the native emitters and weather that already move rain.
const rainCoatOf = new Map();
const rainOpticalRows = [];
// The normal occupies two float components, leaving a stable optical-row ID
// in custom.z. It travels with the splat when the transparent group is sorted.
function octNormal(x, y, z) {
  const inv = 1 / (Math.abs(x) + Math.abs(y) + Math.abs(z));
  const a = x * inv, b = y * inv;
  return z < 0 ? [(1 - Math.abs(b)) * (a < 0 ? -1 : 1),
    (1 - Math.abs(a)) * (b < 0 ? -1 : 1)] : [a, b];
}
const rainRipple = scene.id === 'rain-cistern' && !SOFT ? (() => {
  const water = world.surfaces.findIndex(s => s.settings.rainRipple);
  const pool = world.surfaces[water]?.settings.rainRipple;
  const slot = reflOf.get(water + 1);
  const { receivers, maxSources, lookback, ringLife, ripple, paving, runoff } =
    require('../vendor/ink-studio/cli/rain-impacts.js').settings(world.rainImpacts);
  const coats = [];
  world.surfaces.forEach(({ settings }, index) => {
    const effects = Object.values(settings.layers ?? {}).filter(layer => layer.mask?.type === 'rainImpact');
    if (!effects.length) return;
    const coat = {};
    for (const layer of effects) {
      const { channel, receiver } = layer.mask;
      // The rain-cistern authors flat directional colour coats, first wetting
      // the stone and then painting bright splashes over it.
      if (layer.type !== 'directionalColor' || layer.crossColor !== layer.color || (layer.steps ?? settings.steps ?? 0) ||
          coat[channel] || !receivers.some(r => r.id === receiver && r.kind === (channel === 'runoff' ? 'roof' : 'paving')))
        throw new Error('Unsupported rain-cistern impact coat');
      coat[channel] = [...hexRgb0(layer.color), layer.strength ?? 1];
    }
    coats.push(coat);
    rainCoatOf.set(index + 1, coats.length);
  });
  const waterSurface = world.surfaces[water];
  const layer = Object.values(waterSurface.settings.layers).find(layer => layer.type === 'specular');
  const specular = layer && (() => {
    const rough = Array.isArray(layer.roughness) ? layer.roughness : [layer.roughness, layer.roughness];
    return { file:'rain-optical.bin', color:hexRgb0(layer.color), light:waterSurface.light,
      params:[...rough, layer.rotation ?? 0, layer.strength ?? 1], shadow:layer.shadow !== false };
  })();
  return { pool, slot, maxSources, lookback, ringLife, ripple, paving, runoff, receivers, coats, specular,
    rain: world.precipitation.rain ?? 1 };
})() : null;
// Skinned rows (kinds 12/13) in rest pose with bone indices: drawn by the Godot splat shader in both
// renderers so the creatures animate; they are left out of the PLY.
const skin = [];

// Homogeneous media from world.atmosphere, baked into splat colour for the authored camera:
// T = exp(-density·L), L = ray length inside [near, far] ∩ the volume's slab or box.
// Ink's resolved camera (auto framing, per-scene fov, orthographic dioramas), not just world.cam.
const lens = require(path.join(root, 'vendor/ink-studio/src/camera-lens.js'))
  .frame(world, { w: 900, h: 620, t: T }, 900, 620, {});
const eye = Array.from(lens.pose.eye);
// Authored camera moves (world.cameraRig, e.g. gear-lantern): 8 s at 30 fps of eye/target/fov.
let cameraTrack = null;
if (world.cameraRig && !gearLantern) {
  const camLens = require(path.join(root, 'vendor/ink-studio/src/camera-lens.js'));
  const flat = [];
  for (let f = 0; f < 240; f++) {
    const c = camLens.frame(world, { w: 900, h: 620, t: T + f / 30 }, 900, 620, {});
    flat.push(...c.pose.eye, ...c.framed, 2 * Math.atan(c.tangent) * 180 / Math.PI);
  }
  cameraTrack = { fps: 30, stride: 7, data: flat.map(v => +v.toFixed(4)) };
}
const camera = { eye, target: Array.from(lens.framed), up: Array.from(lens.pose.up),
  fov: 2 * Math.atan(lens.tangent) * 180 / Math.PI, ortho: Boolean(lens.ortho), size: 2 * lens.dist * lens.tangent };
// Media are integrated directly on sRGB values: against Ink's renderer this scored s05 0.81 vs 0.48
// for linear-light integration (tools/compare.py match32).
// Ink's legacy depth fog (world.fog {c, start, max}): mix toward palette colour c by
// smoothstep(start, 1, dn)·max, dn = clamp((view depth - (eyeD - R)) / 2R); glowing rows (kind & 32) are exempt.
const lfog = world.fog && world.fog.max > 0 && world.fog.start < 1 ? {
  color: [(world.pal[world.fog.c] >> 16) & 255, (world.pal[world.fog.c] >> 8) & 255, world.pal[world.fog.c] & 255].map(c => c / 255),
  start: world.fog.start, max: world.fog.max, near: lens.distance - lens.radius, span: 2 * lens.radius, back: Array.from(lens.pose.back)
} : null;
function legacyFog(p) {
  const depth = (eye[0] - p[0]) * lfog.back[0] + (eye[1] - p[1]) * lfog.back[1] + (eye[2] - p[2]) * lfog.back[2];
  const dn = Math.min(1, Math.max(0, (depth - lfog.near) / lfog.span));
  const u = Math.min(1, Math.max(0, (dn - lfog.start) / (1 - lfog.start)));
  return u * u * (3 - 2 * u) * lfog.max;
}
const hexRgb = h => [1, 3, 5].map(k => parseInt(String(h).slice(k, k + 2), 16) / 255);
const media = (world.atmosphere || []).flatMap(v => {
  if (v.type === 'fog') return [{ density: v.density, color: hexRgb(v.color), near: v.near ?? 0, far: v.far ?? Infinity,
    lo: [-Infinity, v.bottom ?? -Infinity, -Infinity], hi: [Infinity, v.top ?? Infinity, Infinity] }];
  // Density fields (lighthouse-mist): ray-marched with Ink's step through field.sample at --t.
  // Lit fields only see ambient light here (lamp/spot in-scattering is not ported).
  if (v.type === 'field' && v.field?.sample && v.min && v.max) {
    return [{ type: 'field', density: v.density, color: hexRgb(v.color), near: v.near ?? 0,
      far: v.far ?? Infinity, lo: v.min, hi: v.max, step: v.step ?? 0.3, sample: v.field.sample,
      anisotropy: v.anisotropy ?? 0, lit: v.lit !== false,
      profile: scene.id === 'lighthouse-mist' ? 'lighthouse' : null }];
  }
  return [];
});
// Light reaching a lit medium (src/volume-light.js illuminate, without shadows or cookies):
// ambient + Σ intensity · spot cone smoothstep · (1 - r/radius)² · Henyey-Greenstein phase · colour.
const vl = world.volumeLighting;
const atT = v => typeof v === 'function' ? v(T) : v;
const unit = v => { const l = Math.hypot(...v) || 1; return v.map(c => c / l); };
const volLights = vl ? [
  ...(vl.points || []).map(l => ({ at: atT(l.at), rgb: hexRgb(l.color ?? '#ffd095'), intensity: atT(l.intensity ?? 1), radius: l.radius ?? 3, castsShadow: l.castsShadow !== false })),
  ...(vl.spots || []).map(l => {
    const outer = l.outerAngle ?? 24, inner = l.innerAngle ?? outer * 0.65;
    return { at: atT(l.at), rgb: hexRgb(l.color ?? '#ffd095'), intensity: atT(l.intensity ?? 1), radius: l.radius ?? 3,
      dir: unit(atT(l.direction)), dirFn: l.direction, innerCos: Math.cos(inner * Math.PI / 180), outerCos: Math.cos(outer * Math.PI / 180),
      castsShadow: l.castsShadow !== false,
      sweep: scene.id === 'lighthouse-mist' ? { base: [1, -.04, .045], sin: [0, .09, 0], cos: [0, 0, .16], omega: Math.PI / 2 } : null };
  })] : [];
const hg = (g, c) => (1 - g * g) / Math.pow(1 + g * g - 2 * g * c, 1.5);
function illum(m, q, rayDir) {
  if (!m.lit) return [1, 1, 1];
  // Lit media without volumeLighting still get an ambient term; 0.25 matched flooded-shrine best.
  const amb = vl ? (vl.ambient ?? 0.35) : 0.25; // Ink's volume-light default is 0.35
  const out = [amb, amb, amb];
  for (const L of volLights) {
    const dx = L.at[0] - q[0], dy = L.at[1] - q[1], dz = L.at[2] - q[2], r = Math.hypot(dx, dy, dz);
    if (r >= L.radius || r <= 1e-6) continue;
    const to = [dx / r, dy / r, dz / r];
    let w = 1;
    if (L.dir) {
      const c = -(to[0] * L.dir[0] + to[1] * L.dir[1] + to[2] * L.dir[2]);
      if (c < L.outerCos) continue;
      const u = c < L.innerCos ? (c - L.outerCos) / (L.innerCos - L.outerCos) : 1;
      w = u * u * (3 - 2 * u);
    }
    const ph = m.anisotropy ? hg(m.anisotropy, rayDir[0] * to[0] + rayDir[1] * to[1] + rayDir[2] * to[2]) : 1;
    const a = L.intensity * w * (1 - r / L.radius) ** 2 * ph;
    for (let k = 0; k < 3; k++) out[k] += L.rgb[k] * a;
  }
  return out;
}
function fogAt(p) {
  const dir = [p[0] - eye[0], p[1] - eye[1], p[2] - eye[2]];
  const len = Math.hypot(...dir);
  let col = null, trans = 1;
  for (const m of media) {
    let a = Math.max(0, m.near), b = Math.min(len, m.far);
    for (let k = 0; k < 3 && b > a; k++) {
      const dk = dir[k] / len;
      if (Math.abs(dk) < 1e-9) { if (eye[k] < m.lo[k] || eye[k] > m.hi[k]) b = a; continue; }
      let t0 = (m.lo[k] - eye[k]) / dk, t1 = (m.hi[k] - eye[k]) / dk;
      if (t0 > t1) [t0, t1] = [t1, t0];
      a = Math.max(a, t0); b = Math.min(b, t1);
    }
    if (b <= a) continue;
    if (m.sample) {
      // Front-to-back march: colour seen = Σ T·(1-τ)·c, then the splat is attenuated by T.
      let tr = 1, acc = [0, 0, 0];
      for (let s = a + m.step * 0.5; s < b; s += m.step) {
        const q = [eye[0] + dir[0] / len * s, eye[1] + dir[1] / len * s, eye[2] + dir[2] / len * s];
        const tau = Math.exp(-m.density * m.sample(q[0], q[1], q[2], T) * m.step);
        if (tau > 0.99999) continue;
        const li = illum(m, q, [dir[0] / len, dir[1] / len, dir[2] / len]);
        acc = acc.map((c, k) => c + tr * (1 - tau) * m.color[k] * li[k]);
        tr *= tau;
      }
      col = col ? col.map((c, k) => c * tr + acc[k]) : acc;
      trans *= tr;
      continue;
    }
    const t = Math.exp(-m.density * (b - a));
    col = col ? col.map((c, k) => c * t + m.color[k] * (1 - t)) : m.color.map(c => c * (1 - t));
    trans *= t;
  }
  return { trans, col };
}
const lo = [Infinity, Infinity, Infinity], hi = [-Infinity, -Infinity, -Infinity];
let skipped = 0;
for (let i = 0; i < n; i++) {
  const o = i * 16;
  if (i >= smokeFirst) continue;
  if (gatePool && i >= gatePool.first && i < gatePool.first + gatePool.count) continue;
  if (gearPool && i >= gearPool.first && i < gearPool.first + gearPool.count) continue;
  if (dynSet.has(i)) continue;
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
  let rgb = [packed & 255, (packed >>> 8) & 255, (packed >>> 16) & 255].map(c => c / 255);
  const kind = Math.round(d[o + 11]) % 16;
  if (MOVING.has(kind)) {
    // Precipitation rows follow cli/precipitation.js pose(): kind + 20 marks them for the shader.
    const precip = (world.precipitationRanges || []).some(r => i >= r.first && i < r.end);
    motion.push(d[o], d[o + 1], d[o + 2], d[o + 12], d[o + 13], d[o + 14], d[o + 15], kind + (precip ? 20 : 0),
      rgb[0], rgb[1], rgb[2], density, Math.max(Math.sqrt(Math.max(d[o + 4], d[o + 10], 0)), MIN_SIGMA),
      Math.max(Math.sqrt(Math.max(d[o + 8], 0)), MIN_SIGMA));
    continue;
  }
  if (spillwayLook) rgb = spillwayLook(i, [d[o], d[o + 1], d[o + 2]], rgb);
  const raw = rgb;
  const flags = Math.round(rest[o + 11]);
  const glows = (flags & 32) !== 0;
  const glass = (flags & 256) !== 0;
  const authoredCoverage = Contribution.materialCoverage(world.materialPixelStyles?.[i * 4] ?? 0, coverageMode);
  const continuous = Contribution.continuous(authoredCoverage, density, flags, world.opticalSplats?.[i * 12 + 3]);
  // The glass resolve distinguishes depth-writing splats from solid-density ghost rows.
  const glassGhost = cabinet && (flags & 16) !== 0;
  const nativeFlags = (glows ? 50 : 0) + (glass ? 1000 : 0) + (continuous ? 2000 : 0) + (glassGhost ? 4000 : 0);
  if (glass) glassRows++;
  if (lfog && !glows) {
    const f = legacyFog([d[o], d[o + 1], d[o + 2]]);
    rgb = rgb.map((c, k) => c + (lfog.color[k] - c) * f);
  }
  if (media.length) {
    const f = fogAt([d[o], d[o + 1], d[o + 2]]);
    if (f.col) rgb = rgb.map((c, k) => c * f.trans + f.col[k]);
  }
  const alpha = SOFT ? Math.min(0.995, Math.max(0.01, density))
    : density >= 1 ? 0.5 + Math.min(density, 3.96) / 8 : Math.max(0.002, Math.min(density, 0.99) * 0.5);
  const row = [d[o], d[o + 1], d[o + 2], 0, 0, 0,
    (rgb[0] - 0.5) / SH0, (rgb[1] - 0.5) / SH0, (rgb[2] - 0.5) / SH0,
    Math.log(alpha / (1 - alpha)),
    Math.log(sig[0]), Math.log(sig[1]), Math.log(sig[2]), q[0], q[1], q[2], q[3]];
  // Native rows keep the unfogged colour: the Godot splat shader applies the media live (view-correct).
  const restKind = Math.round(rest[o + 11]) % 16;
  if (bones && (restKind === 12 || restKind === 13)) {
    skin.push(rest[o], rest[o + 1], rest[o + 2], density, raw[0], raw[1], raw[2],
      rest[o + 4], rest[o + 5], rest[o + 6], rest[o + 8], rest[o + 9], rest[o + 10], restKind + nativeFlags, rest[o + 12], rest[o + 13], rest[o + 14]);
    continue;
  }
  const sd = world.surfaceData, si = sd ? Math.round(sd[i * 8]) : 0;
  const ri = reflOf.get(si), rainCoat = rainCoatOf.get(si) ?? 0;
  if (ri !== undefined || rainCoat) {
    // custom xyz = surface normal. The three existing 1000-place flags use
    // the low bits; fixed surface coat IDs start at 8000.
    const packedKind = kind + nativeFlags + (ri === undefined ? 0 : 100 * (ri + 1)) + 8000 * rainCoat;
    const offset = i * 8;
    let surface = [sd[offset + 1], sd[offset + 2], sd[offset + 3]];
    if (rainRipple?.specular && ri === rainRipple.slot) {
      surface = [...octNormal(...surface), rainOpticalRows.length / 4];
      rainOpticalRows.push(sd[offset + 5], sd[offset + 6], sd[offset + 7],
        rainRipple.specular.shadow ? sd[offset + 4] : 1);
    }
    native.push(d[o], d[o + 1], d[o + 2], density, raw[0], raw[1], raw[2],
      d[o + 4], d[o + 5], d[o + 6], d[o + 8], d[o + 9], d[o + 10], packedKind, ...surface);
  }
  else {
    let motionIndex = wonder ? i + 1 : 0;
    if (LIVE_KINDS.has(kind)) {
      motionIndex = renderMotion.length / 4 + 1;
      renderMotion.push(d[o + 12], d[o + 13], d[o + 14], d[o + 15]);
    }
    let pixId = 0;
    if (pixEnabled && density >= 1 && world.pix[i * 8] && !(Math.round(rest[o + 11]) & (16 | 32768))) {
      const at = i * 8;
      pixId = pixRows.length / 12 + 1;
      const meta = world.renderMetadata;
      const material = meta?.materialIds?.[i] ?? 0;
      const object = meta?.objectIds?.[i] ?? 0;
      const materialName = meta?.materials?.[material];
      const crease = pixInk?.materials?.[materialName]?.crease !== false;
      const label = (1 + material + 1024 * object) * (crease ? 1 : -1);
      pixRows.push(world.pix[at], world.pix[at + 1], world.pix[at + 3], world.pix[at + 4],
        world.pix[at + 5], d[o], d[o + 1], d[o + 2], ...raw, label);
    }
    const out = boatIds.has(i) ? boat : native;
    const row = [d[o], d[o + 1], d[o + 2], density, raw[0], raw[1], raw[2],
      d[o + 4], d[o + 5], d[o + 6], d[o + 8], d[o + 9], d[o + 10], kind + nativeFlags, motionIndex,
      legendary?.tags[i] ?? 0, legendary?.heat?.[i] ?? pixId];
    if (out === boat) {
      const [ox, oy, oz] = gardenWater.boat.origin;
      const a = T * .28, angle = .3 - a, c = Math.cos(angle), s = Math.sin(angle);
      const x = row[0] - ox - .85 * Math.cos(a), z = row[2] - oz - .65 * Math.sin(a);
      row[0] = x * c + z * s;
      row[1] -= oy + .015 * Math.sin(T * 2);
      row[2] = -x * s + z * c;
    }
    out.push(...row);
  }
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
fs.writeFileSync(path.join(outDir, 'native.bin'), Buffer.from(Float32Array.from(native).buffer));
let wonderSky = null;
if (wonder) {
  const { model, surface, nodes, triangles } = wonder;
  if (native.length !== model.rows * DYN_STRIDE || rows.length !== model.rows || renderMotion.length)
    throw new Error('World wonders require a one-to-one static spline/sun row index');
  const packed = new Float32Array(model.rows * 8);
  for (let i = 0; i < model.rows; i++) {
    const s=i*14, p=i*8;
    packed.set(surface.subarray(s,s+3),p);
    packed[p+3]=surface[s+12];
    packed.set(surface.subarray(s+3,s+6),p+4);
  }
  for (const [file, table] of Object.entries({'sun-surfaces':packed,'sun-bvh':nodes,'sun-triangles':triangles}))
    fs.writeFileSync(path.join(outDir,file+'.bin'),Buffer.from(table.buffer,table.byteOffset,table.byteLength));
  const bands = world.look.horizonBands.bands.slice().sort((a,b) => b.radius-a.radius);
  const {width:w,height:h} = bands[0].image;
  if (bands.length !== 2 || bands.some(b => b.image.width !== w || b.image.height !== h))
    throw new Error('World wonders horizon requires two equally sized bands');
  fs.writeFileSync(path.join(outDir,'wonder-horizon.rgba'),Buffer.concat(bands.map(b => Buffer.from(b.image.pixels))));
  wonderSky = {w,h,orthoFov:world.skyEnvironment?.sky?.orthoFov ?? 38,
    bands:bands.map(b => [b.radius,b.height[0],b.height[1]-b.height[0],b.opacity])};
}
if (rainRipple?.specular) {
  fs.writeFileSync(path.join(outDir, rainRipple.specular.file), Buffer.from(Float32Array.from(rainOpticalRows).buffer));
}
if (gardenWater) {
  const { data } = gardenWater;
  fs.writeFileSync(path.join(outDir, 'water-columns.bin'), Buffer.from(data.buffer, data.byteOffset, data.byteLength));
  fs.writeFileSync(path.join(outDir, 'water-boat.bin'), Buffer.from(Float32Array.from(boat).buffer));
  delete gardenWater.data;
}
if (cabinet) fs.writeFileSync(path.join(outDir, 'cabinet-pick.bin'), Buffer.from(cabinet.pick.buffer));
else fs.rmSync(path.join(outDir, 'cabinet-pick.bin'), { force: true });
if (pixRows.length) fs.writeFileSync(path.join(outDir, 'pix.bin'), Buffer.from(Float32Array.from(pixRows).buffer));
else fs.rmSync(path.join(outDir, 'pix.bin'), { force: true });
if (renderMotion.length) fs.writeFileSync(path.join(outDir, 'render-motion.bin'), Buffer.from(Float32Array.from(renderMotion).buffer));
else fs.rmSync(path.join(outDir, 'render-motion.bin'), { force: true });
if (skin.length) fs.writeFileSync(path.join(outDir, 'skin.bin'), Buffer.from(Float32Array.from(skin).buffer));
else fs.rmSync(path.join(outDir, 'skin.bin'), { force: true });
if (dynRows.length) {
  const out = new Float32Array(dynFrames.length * dynRows.length * DYN_STRIDE);
  let k = 0;
  for (const cur of dynFrames) for (const i of dynRows) {
    const o = i * 16, packed = cur[o + 7] >>> 0;
    out.set([cur[o], cur[o + 1], cur[o + 2], cur[o + 3], (packed & 255) / 255, ((packed >>> 8) & 255) / 255,
      ((packed >>> 16) & 255) / 255, cur[o + 4], cur[o + 5], cur[o + 6], cur[o + 8], cur[o + 9], cur[o + 10],
      Math.round(cur[o + 11]) % 16 + ((Math.round(cur[o + 11]) & 32) ? 50 : 0), cur[o + 12], cur[o + 13], cur[o + 14]], k);
    k += DYN_STRIDE;
  }
  fs.writeFileSync(path.join(outDir, 'dyn.bin'), Buffer.from(out.buffer));
} else fs.rmSync(path.join(outDir, 'dyn.bin'), { force: true });
// Sample each density field on a grid for the Godot sky shader (background rays).
media.forEach((m, mi) => {
  if (!m.sample) return;
  if (m.profile === 'lighthouse' && !SOFT) {
    fs.rmSync(path.join(outDir, 'field' + mi + '.bin'), { force: true });
    return;
  }
  const dims = [0, 1, 2].map(k => Math.min(64, Math.max(4, Math.ceil((m.hi[k] - m.lo[k]) / 0.5))));
  const g = new Float32Array(dims[0] * dims[1] * dims[2]);
  for (let z = 0; z < dims[2]; z++) for (let y = 0; y < dims[1]; y++) for (let x = 0; x < dims[0]; x++) {
    const p = [x, y, z].map((c, k) => m.lo[k] + (c + 0.5) / dims[k] * (m.hi[k] - m.lo[k]));
    g[(z * dims[1] + y) * dims[0] + x] = m.sample(p[0], p[1], p[2], T);
  }
  fs.writeFileSync(path.join(outDir, `field${mi}.bin`), Buffer.from(g.buffer));
  m.dims = dims;
  m.file = `field${mi}.bin`;
});
// Ink paints sky, weather haze and fog bands even with no splats (rain-cistern's overcast sky is
// (81,103,122) while world.bg is (22,38,61)). Render that empty world as a screen-space backdrop.
// Scenes with volume lights keep the live sky shader instead, so their beams can move.
let backdrop = null;
if (!volLights.length) {
  const empty = studio.render({ ...world, count: 0, spriteSurfaces: undefined }, {
    w: 900, h: 620, t: T, ...(moonCourt ? {water:false,reflections:false} : {}),
  });
  fs.writeFileSync(path.join(outDir, 'backdrop.rgb'), Buffer.from(empty.rgb.buffer, empty.rgb.byteOffset, empty.rgb.byteLength));
  backdrop = { w: empty.w, h: empty.h };
} else fs.rmSync(path.join(outDir, 'backdrop.rgb'), { force: true });
if (boneFrames.length) {
  const nb = boneFrames[0].length / 12;
  const out = new Float32Array(boneFrames.length * nb * 12);
  boneFrames.forEach((b, f) => out.set(b, f * nb * 12));
  fs.writeFileSync(path.join(outDir, 'bones.bin'), Buffer.from(out.buffer));
} else fs.rmSync(path.join(outDir, 'bones.bin'), { force: true });
// Precipitation occlusion (Ink hides rain/snow whose fall is blocked by roofs): a top-surface height
// map over the falling rows' xz footprint from small solid static splats (clouds and other big,
// soft blobs are ignored). Godot hides a particle once it drops below the map.
let occluder = null;
if (motion.length) {
  const M = 14, N = 96;
  let x0 = Infinity, x1 = -Infinity, z0 = Infinity, z1 = -Infinity, top = -Infinity;
  for (let k = 0; k < motion.length; k += M) {
    x0 = Math.min(x0, motion[k]); x1 = Math.max(x1, motion[k]);
    z0 = Math.min(z0, motion[k + 2]); z1 = Math.max(z1, motion[k + 2]); top = Math.max(top, motion[k + 1]);
  }
  const h = new Float32Array(N * N).fill(-1e3);
  for (let i = 0; i < n; i++) {
    const o = i * 16, kind = Math.round(d[o + 11]) % 16;
    if (d[o + 3] < 1 || MOVING.has(kind) || dynSet.has(i)) continue;
    const sig = Math.sqrt(Math.max(d[o + 4], d[o + 8], d[o + 10], 0));
    if (sig > 0.3 || d[o + 1] > top - 0.2) continue;
    const cx = Math.floor((d[o] - x0) / (x1 - x0) * N), cz = Math.floor((d[o + 2] - z0) / (z1 - z0) * N);
    if (cx < 0 || cz < 0 || cx >= N || cz >= N) continue;
    h[cz * N + cx] = Math.max(h[cz * N + cx], d[o + 1] + sig);
  }
  fs.writeFileSync(path.join(outDir, 'occluder.bin'), Buffer.from(h.buffer));
  occluder = { lo: [x0, z0], hi: [x1, z1], n: N };
} else fs.rmSync(path.join(outDir, 'occluder.bin'), { force: true });
const MOTION_STRIDE = 14; // x y z phase speed range extra kind r g b density sigmaXZ sigmaY
const environment = environmentFor(world, authoring, motion, MOTION_STRIDE);
const flightSdf = precipitationSdf(outDir, world, authoring, environment, motion, MOTION_STRIDE);
if (!flightSdf) fs.rmSync(path.join(outDir, 'flight-sdf.bin'), { force: true });
const shadowOptions = authoring.occluders.get(vl?.shadow);
const litField = media.find(m => m.lit && m.type === 'field');
const lightSdf = shadowOptions && litField && vl.localShadows !== false
  ? writeSdf(outDir, 'light-sdf.bin', vl.shadow, shadowOptions,
      litField.lo.map(v => v - .1), litField.hi.map(v => v + .1), .14) : null;
if (!lightSdf) fs.rmSync(path.join(outDir, 'light-sdf.bin'), { force: true });
if (motion.length) fs.writeFileSync(path.join(outDir, 'motion.bin'), Buffer.from(Float32Array.from(motion).buffer));
else fs.rmSync(path.join(outDir, 'motion.bin'), { force: true });
let sprites = null;
const ss = world.spriteSurfaces;
if (ss && spriteVerts && spriteVerts.length) {
  const vb = Buffer.from(spriteVerts.buffer);
  fs.writeFileSync(path.join(outDir, 'sprites.rgba'), Buffer.from(ss.pixels.buffer, ss.pixels.byteOffset, ss.pixels.byteLength));
  fs.writeFileSync(path.join(outDir, 'sprites.bin'), vb);
  sprites = { width: ss.width, height: ss.height, vertices: spriteVerts.length / 5 };
  // Animated vertices: keep only the vertex range that ever moves, positions only.
  let vlo = Infinity, vhi = -1;
  for (const f of spriteFrames) for (let v = 0; v < spriteVerts.length / 5; v++)
    for (let c = 0; c < 3; c++) if (f[v * 5 + c] !== spriteVerts[v * 5 + c]) { vlo = Math.min(vlo, v); vhi = Math.max(vhi, v + 1); break; }
  if (vhi > 0) {
    const span = vhi - vlo, out = new Float32Array(spriteFrames.length * span * 3);
    spriteFrames.forEach((f, k) => { for (let v = 0; v < span; v++) for (let c = 0; c < 3; c++) out[(k * span + v) * 3 + c] = f[(vlo + v) * 5 + c]; });
    fs.writeFileSync(path.join(outDir, 'sprites_dyn.bin'), Buffer.from(out.buffer));
    sprites.dyn = { first: vlo, count: span, frames: spriteFrames.length, fps: 30 };
  } else fs.rmSync(path.join(outDir, 'sprites_dyn.bin'), { force: true });
} else {
  for (const f of ['sprites.rgba', 'sprites.bin', 'sprites_dyn.bin']) fs.rmSync(path.join(outDir, f), { force: true });
}
const hex = c => '#' + (c >>> 0).toString(16).padStart(6, '0');
const ppm = Buffer.concat([Buffer.from(`P6\n${frame.w} ${frame.h}\n255\n`), Buffer.from(frame.rgb.buffer, frame.rgb.byteOffset, frame.rgb.byteLength)]);
const refDir = path.join(root, 'records/ink-ref');
fs.mkdirSync(refDir, { recursive: true });
fs.writeFileSync(path.join(refDir, path.basename(outDir) + '.ppm'), ppm);
const finalPal = frame.palette && frame.palette.length ? Array.from(frame.palette) : (world.pal || []);
const kilnPerformance = !SOFT && scene.id === 'kiln-guardian-dragon' && T === 0 &&
  exportKilnAssets(root, outDir, rows.length, wonder?.model);
const shrineSeasons = !SOFT && scene.id === 'rock-sakura-shrine' && T === 0 &&
  exportShrineSeasons(root, outDir, rows.length, wonder?.model);
const linkedFx = !SOFT && T === 0 ? exportLinkedFx(root, outDir, scene.id, native.length / DYN_STRIDE) : '';
const style = {
  source: sceneInput, id: scene.id, name: scene.name, seed: scene.seed, t: T, count: rows.length, skipped,
  bg: world.bg, pal: finalPal.slice(0, 63).map(hex), palName: world.palName, pixel: frame.px ?? 3,
  grid: [frame.w, frame.h],
  dither: world.dither ?? 0, fog: world.fog ?? null, outline: world.outline ?? null,
  detail: world.detail ?? 14, cam: world.cam, camera, cameraTrack, bounds: [lo, hi],
  center: sum.map(v => v / Math.max(1, rows.length)), sprites, fourthGate, gearLantern, cabinetSmoke,
  cabinetRig: cabinet?.program ?? null,
  native: { rows: native.length / DYN_STRIDE, stride: DYN_STRIDE },
  renderMotion: renderMotion.length / 4,
  pix: pixRows.length ? { rows: pixRows.length / 12, ramps: world.ramps.map(row => row.map(i => world.pal[i])),
    ink: pixInk ? { light: unit(pixInk.light ?? [-.5, .8, .45]), gap: pixInk.depthGap ?? .09,
      litAt: pixInk.litAt ?? .38, cosine: pixInk.creaseCosine ?? .72, shadow: hexRgb0(pixInk.crease.shadow) } : null } : null,
  glassBend: glassRows ? world.refract ?? 4 : 0,
  glassResolve: cabinet != null && glassRows > 0,
  skin: skin.length ? { rows: skin.length / DYN_STRIDE, stride: DYN_STRIDE } : null,
  bones: boneFrames.length ? { count: boneFrames[0].length / 12, frames: boneFrames.length, fps: 30 } : null,
  dyn: dynRows.length ? { frames: dynFrames.length, rows: dynRows.length, fps: 30, stride: DYN_STRIDE } : null,
  // Lamps that light falling rain/snow (cli/precipitation.js lighting): colour += Σ c·I·(1-d/r)²·strength.
  lamps: motion.length && world.precipitation && world.lights?.length
    ? { strength: world.precipitation.lightStrength ?? 0.65, lights: world.lights.map(l => ({ p: l.p, radius: l.radius, intensity: l.intensity, color: l.color })) }
    : null,
  // Depth-based line passes from Ink's pixel stage (Godot draws them in the native renderer, which writes depth):
  // legacy outline (cli/render.js: far side of a depth break, max(2dc-dl-dr, 2dc-du-dd) > edge/2R, colour pal[c])
  // and look.ink silhouettes (near side of a depth gap > depthGap, shadow colour).
  lines: {
    near: lens.distance - lens.radius, span: 2 * lens.radius,
    outline: world.outline?.edge > 0 ? { edge: world.outline.edge / (2 * lens.radius),
      color: [(world.pal[world.outline.c] >> 16) & 255, (world.pal[world.outline.c] >> 8) & 255, world.pal[world.outline.c] & 255].map(c => c / 255) } : null,
    silhouette: world.look?.ink?.silhouette?.shadow ? { gap: world.look.ink.depthGap ?? 0.18, litAt: world.look.ink.litAt ?? 1,
      color: hexRgb(world.look.ink.silhouette.shadow) } : null
  },
  // Weather track (skyEnvironment profiles, e.g. the squall's flakes → sleet → rain cycle): 12 s at 10 Hz of
  // [rain gain, snow gain, windX, windZ]; gains are normalised by weatherBinding like Ink's rainGain/snowGain.
  weather: motion.length && world.skyEnvironment?.sample && !environment?.weather ? (() => {
    const wb = world.weatherBinding || {}, data = [];
    for (let f = 0; f < 120; f++) {
      const v = world.skyEnvironment.sample(f / 10);
      data.push(Math.min(1, (v.rain ?? 0) / (wb.rainFull ?? 1)), Math.min(1, (v.snowfall ?? 0) / (wb.snowFull ?? 1)),
        v.windX ?? 0, v.windZ ?? 0);
    }
    // Cumulative wind displacement W(t) over [-12 s, 12 s] at 10 Hz: Ink drifts drops by the integral
    // of the wind over their fall (cli/precipitation.js windPath), not by the current wind × age.
    const cum = [0, 0];
    for (let f = 1; f < 240; f++) {
      const a = world.skyEnvironment.sample(-12 + (f - 1) / 10), b = world.skyEnvironment.sample(-12 + f / 10);
      cum.push(cum[cum.length - 2] + 0.05 * ((a.windX ?? 0) + (b.windX ?? 0)), cum[cum.length - 1] + 0.05 * ((a.windZ ?? 0) + (b.windZ ?? 0)));
    }
    return { hz: 10, stride: 4, data: data.map(x => +x.toFixed(4)), cumT0: -12, cum: cum.map(x => +x.toFixed(4)) };
  })() : null,
  // Screen-space ambient occlusion of Ink's final pass (world.ao {k, range}), on normalised depth.
  ao: world.ao ? { k: world.ao.k ?? 0.5, range: (world.ao.range || 0.6) / (2 * lens.radius) } : null,
  occluder, flightSdf, lightSdf,
  reflections: reflLayers.length ? reflLayers : null,
  gardenWater,
  ...(moonCourt ? { moonCourt } : {}),
  ...(shrinePetals && !SOFT ? { shrinePetals } : {}),
  ...(shrineSeasons ? { shrineSeasons } : {}),
  ...(legendary && !SOFT ? { legendaryMotion:{schema:legendary.schema,kind:legendary.kind,hz:legendary.hz,period:legendary.period} } : {}),
  ...(kilnPerformance ? { kilnPerformance } : {}),
  ...(linkedFx ? { linkedFx } : {}),
  ...(wonder ? { wonderSun: Object.fromEntries(['schema','geometry_sha256','rows','nodes','triangles','depth','sun']
    .map(k => [k,wonder.model[k]])) } : {}),
  ...(wonderSky ? { wonderSky } : {}),
  externalFx: world.externalFx ?? null,
  runtime: scene.id === 'stuff' ? exportStuff(kit, scene, outDir) : null,
  legacyFog: lfog ? { color: lfog.color, start: lfog.start, max: lfog.max, near: lfog.near, span: lfog.span } : null,
  motion: motion.length ? { count: motion.length / MOTION_STRIDE, stride: MOTION_STRIDE,
    ...(scene.id === 'lantern-squall' ? { ewa: true } : {}) } : null,
  media: media.map(({ sample, ...m }) => ({ ...m, lo: m.lo.map(v => Number.isFinite(v) ? v : -1e6), hi: m.hi.map(v => Number.isFinite(v) ? v : 1e6), far: Number.isFinite(m.far) ? m.far : 1e6 })),
  sky: world.skyEnvironment?.defaults ?? null,
  environment,
  ...(rainRipple ? { rainRipple } : {}),
  backdrop,
  volumeLights: volLights.length ? { ambient: vl.ambient ?? 0.35, lights: volLights.map(({ dirFn, ...L }) => ({ ...L,
    // 4 s of spot direction at 30 fps so Godot can sweep the beam (lighthouse).
    dirTrack: !L.sweep && typeof dirFn === 'function' ? Array.from({ length: 120 }, (_, f) => unit(dirFn(T + f / 30))).flat().map(v => +v.toFixed(4)) : undefined })) } : null,
  export: { mode: SOFT ? 'soft' : 'ink-alpha', scaleMul: SCALE_MUL, minSigma: MIN_SIGMA }
};
fs.writeFileSync(path.join(outDir, 'style.json'), JSON.stringify(style, null, 2));
console.log(`${scene.id}: ${rows.length} splats, ${motion.length / MOTION_STRIDE} moving, ${media.length} media, ${dynRows.length}×${dynFrames.length} dyn, ${skin.length / DYN_STRIDE} skinned (${skipped} skipped) → ${outDir}`);
