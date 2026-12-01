#!/usr/bin/env node
'use strict';

// Compare the C01 backing light alone at the exact same 480x270 camera.
// The production acceptance still uses Godot (same-frame control + live board).
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const studio = require('../vendor/ink-studio');
const scene = require('../scenes/moon-court.js');
const { generate, loadMoonFireworksLight } = require('./build_moon_fireworks_light.cjs');
const [, , nativePath, out, atlasDir] = process.argv;
assert.ok(nativePath && out, 'usage: node tools/check_moon_fireworks_light.cjs <native.bin> <output-dir> [atlas-dir]');
const data = generate(nativePath), shipped = loadMoonFireworksLight(atlasDir);
assert.ok(shipped.color.equals(data.color));
assert.deepEqual(shipped.meta, data.meta);
const { meta, color, sourceRow } = data;
const kit = studio.load();
const makeWorld = () => scene(kit).build(1501);
const w = 480, h = 270, dist = 25;
const frameOptions = { w, h, px: 1, t: 0, target: [0, 2.99, 0], lockCamera: true, ortho: true,
  yaw: -20 * Math.PI / 180, pitch: 35 * Math.PI / 180, dist, fov: 2 * Math.atan(12.617 / (2 * dist)), composition: [.5, .5] };
const audit = {}, base = {};
fs.mkdirSync(out, { recursive: true });
function apply(world, levels) {
  for (let i = 0; i < sourceRow.length && sourceRow[i] >= 0; i++) {
    const r = sourceRow[i] * 16 + 7, rgb = world.data[r] >>> 0;
    const a = levels[0] * color[i * 4], b = levels[1] * color[i * 4 + 1];
    const c = [rgb & 255, rgb >>> 8 & 255, rgb >>> 16].map((v, k) =>
      Math.min(255, Math.round(v + (1 - v * .30 / 255) * (meta.sources[0].rgb[k] * a + meta.sources[1].rgb[k] * b))));
    world.data[r] = c[0] + 256 * c[1] + 65536 * c[2];
  }
}
const [first, second] = meta.sources.map(source => source.tested_peak_gain);
const smooth = x => x * x * (3 - 2 * x);
for (const [name, levels] of Object.entries({ dark: [0, 0], 'first-f49': [first, 0],
  'second-f73': [first * (1 - smooth((73 - 51) / (98 - 51))), second], 'second-only': [0, second] })) {
  const world = makeWorld();
  apply(world, levels);
  audit[name] = {};
  for (const type of ['full', 'dry']) {
    const frame = studio.render(type === 'full' ? world : { ...world, water: null }, frameOptions);
    assert.deepEqual([frame.w, frame.h, frame.px], [w, h, 1]);
    const pixels = Buffer.from(frame.rgb);
    if (name === 'dark') base[type] = pixels;
    const allowed = new Set(world.pal), bounds = [w, h, -1, -1];
    let changed = 0, different = 0, paletteErrors = 0;
    for (let i = 0; i < pixels.length; i += 3) {
      const p = i / 3, x = p % w, y = Math.floor(p / w);
      const d = Math.max(Math.abs(pixels[i] - base[type][i]), Math.abs(pixels[i + 1] - base[type][i + 1]),
        Math.abs(pixels[i + 2] - base[type][i + 2]));
      const m = pixels[i] * 65536 + pixels[i + 1] * 256 + pixels[i + 2];
      if (!allowed.has(m)) paletteErrors++;
      if (d > 0) different++;
      if (d <= 32) continue;
      changed++;
      bounds[0] = Math.min(bounds[0], x);
      bounds[1] = Math.min(bounds[1], y);
      bounds[2] = Math.max(bounds[2], x);
      bounds[3] = Math.max(bounds[3], y);
    }
    assert.equal(paletteErrors, 0);
    audit[name][type] = { strong_cells: changed, strong_percent: 100 * changed / (w * h),
      changed_cells: different, bbox: bounds, off_palette: paletteErrors };
    fs.writeFileSync(path.join(out, name + '-' + type + '.ppm'),
      Buffer.concat([Buffer.from('P6\n480 270\n255\n'), pixels]));
  }
}
fs.writeFileSync(path.join(out, 'light-projection.json'), JSON.stringify({
  notes: 'CPU C01 site light alone. No PixelFX board during these draws. f49 and f73 use the live shader transfer and director gains; second-only isolates the second shot.',
  options: frameOptions, audit, source_atlas: meta.sha256,
}, null, 2) + '\n');
console.log(JSON.stringify(audit));
