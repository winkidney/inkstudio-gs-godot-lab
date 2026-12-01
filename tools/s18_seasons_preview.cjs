#!/usr/bin/env node
'use strict';

// CPU quality check of the actual shipped inputs. Preview the palette and
// depth-tested geometry without Godot, frame interpolation, or particles.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { createHash } = require('node:crypto');
const studio = require('../vendor/ink-studio');
const definition = require('../scenes/rock-sakura-shrine.js');
const { loadSeasons } = require('./s18_seasons.cjs');

const kit = studio.load();
const base = definition(kit).build(1801);
const model = base.wonderSun.model;
const { manifest, colors, snow } = loadSeasons(model);
const count = manifest.rows, span = manifest.width * manifest.row_height;
const views = { front: 14, side: 104, back: 194 };
const names = ['spring', ...manifest.phases];
const output = process.argv[2];
if (!output) throw new Error('usage: node tools/s18_seasons_preview.cjs <output-dir>');

function shotWorld(season) {
  if (!season) return definition(kit).build(1801);
  const previewKit = Object.create(kit);
  Object.defineProperty(previewKit, 'makeBuilder', { value(seed, pal, settings) {
    const palette = season === 1 ? pal.concat(manifest.summer_palette.map(x => parseInt(x.slice(1), 16))) : pal;
    const B = kit.makeBuilder(seed, palette, settings), finish = B.finish;
    B.finish = meta => {
      if (season === 3) {
        // Reserve rows in the actual scene builder so render metadata is
        // complete; afterward copy the shipped anisotropic row verbatim.
        const first = B.count();
        for (let i = 0; i < manifest.snow_rows; i++)
          B.iso(0, 0, 0, .01, [0, 0, 0], 2.84);
        B.describeSplats(first, B.count(), { object: 'seasonal_snow', material: 'snow' });
      }
      return finish(meta);
    };
    return B;
  } });
  const world = definition(previewKit).build(1801), data = world.data;
  const colorPlane = (season - 1) * span * 4;
  for (let i = 0; i < count; i++) {
    const source = colorPlane + i * 4, row = i * 16;
    const r = colors[source], g = colors[source + 1], b = colors[source + 2];
    data[row + 7] = r + 256 * g + 65536 * b;
    data[row + 3] *= colors[source + 3] / 255;
  }
  const { firstFX, drops } = world.shrinePetals;
  assert.equal(firstFX, count);
  for (let i = firstFX; i < firstFX + drops.length; i++) data[i * 16 + 3] = 0;
  if (season === 3) {
    for (let i = 0; i < manifest.snow_rows; i++) {
      const source = i * manifest.snow_stride * 4;
      const row = (firstFX + drops.length + i) * 16;
      const f = j => snow.readFloatLE(source + j * 4);
      for (let k = 0; k < 4; k++) data[row + k] = f(k);
      const packed = channel => Math.round(f(channel) * 255);
      data[row + 7] = packed(4) + 256 * packed(5) + 65536 * packed(6);
      for (const [target, component] of [[4, 7], [5, 8], [6, 9], [8, 10], [9, 11], [10, 12]])
        data[row + target] = f(component);
    }
  }
  return world;
}

fs.mkdirSync(output, { recursive: true });
const w = 480, h = 270;
const hash = bytes => createHash('sha256').update(bytes).digest('hex');
const sheet = { grid: [w, h], casters: 'original CAD', mainOrthographicSize: 13.65,
  renderer: 'Ink CPU export of production season byte tables. No FX choreography.',
  scene_sha256: model.geometry_sha256, asset_sha256: [manifest.colors_sha256, manifest.snow_sha256],
  views, frames: {} };
const spring = {};
for (const [season, label] of names.entries()) {
  const world = shotWorld(season), allowed = new Set(world.pal), keys = {};
  for (const [view, yaw] of Object.entries(views)) {
    const f = studio.render(world, { w, h, px: 1, t: 0, lockCamera: true, composition: [.5, .5],
      target: base.cam.target, yaw: yaw * Math.PI / 180, pitch: 18.5 * Math.PI / 180,
      dist: 26, fov: 2 * Math.atan(13.65 / 52), ortho: true });
    assert.deepEqual([f.w, f.h, f.px], [w, h, 1]);
    const rgb = Buffer.from(f.rgb);
    if (!season) spring[view] = rgb;
    const baseline = spring[view];
    let changed = 0, offPalette = 0;
    for (let i = 0; i < rgb.length; i += 3) {
      const color = rgb[i] * 65536 + rgb[i + 1] * 256 + rgb[i + 2];
      if (!allowed.has(color)) offPalette++;
      const delta = Math.max(...[0, 1, 2].map(k => Math.abs(rgb[i + k] - baseline[i + k])));
      if (delta >= 16) changed++;
    }
    assert.equal(offPalette, 0, label + ' ' + view + ' off-palette output');
    const file = label + '-' + view + '.ppm';
    fs.writeFileSync(path.join(output, file), Buffer.concat([Buffer.from('P6\n480 270\n255\n'), rgb]));
    keys[view] = { file, rgb_sha256: hash(rgb), changed_vs_spring_delta16_percent: +(100 * changed / (w * h)).toFixed(3), off_palette_pixels: offPalette };
  }
  sheet.frames[label] = keys;
}
fs.writeFileSync(path.join(output, 'cpu-metrics.json'), JSON.stringify(sheet, null, 2) + '\n');
