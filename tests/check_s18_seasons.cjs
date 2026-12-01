'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { createHash } = require('node:crypto');
const { gzipSync } = require('node:zlib');
const { test } = require('node:test');
const { readModel } = require('../scenes/world-wonders.cjs');
const { relight } = require('../scenes/wonders-sun.cjs');
const { loadSeasons, verifySpring } = require('../tools/s18_seasons.cjs');

const source = path.resolve(__dirname, '../scenes/rock-sakura-shrine-data');
const { model, surface, nodes, triangles } = readModel('s18', source);
const { manifest: m, colors, groups, snow } = loadSeasons(model);
const span = m.width * m.row_height;
const sha = bytes => createHash('sha256').update(bytes).digest('hex');

test('the color layers preserve CAD row order and only the approved six crowns disappear', () => {
  assert.deepEqual([m.width, m.row_height, m.height], [512, 275, 825]);
  assert.equal(colors.length, span * 3 * 4);
  assert.equal(groups.length, span);
  const objects = [];
  for (const p of model.parts) objects.push(...Array(p.rows).fill(p.id.slice(0, 3)));
  const observed = Array(7).fill(0);
  let wrong = 0;
  for (let i = 0; i < span; i++) {
    const group = groups[i], padding = i >= m.rows;
    const crown = objects[i] === 'P12';
    for (let season = 0; season < 3; season++) {
      const p = 4 * (season * span + i);
      const expected = padding || (crown && season === 2) ? 0 : 255;
      wrong += Number(colors[p + 3] !== expected);
      if (padding) wrong += Number(colors[p] || colors[p + 1] || colors[p + 2]);
    }
    wrong += Number(crown !== (group >= 1 && group <= 6) || (!crown && group !== 0));
    if (group <= 6) observed[group]++;
  }
  assert.equal(wrong, 0);
  assert.equal(observed.slice(1).reduce((a, b) => a + b), 14640);
  assert.deepEqual(observed.slice(1), m.crown_groups.map(c => c.rows));
  m.phases.forEach((name, i) => {
    const phase = m.phase_stats[name];
    assert.equal(phase.id, i + 1);
    assert.equal(phase.sha256, sha(colors.subarray(4 * span * i, 4 * span * (i + 1))));
  });
});

test('snow covers real receivers with finite positive covariance and staggered reveal', () => {
  const groups = [0, 0, 0], first = [1, 1, 1], last = [0, 0, 0];
  const stride = m.snow_stride * 4;
  let wrong = 0;
  for (let p = 0; p < snow.length; p += stride) {
    const [x, y, z, density, r, g, b, xx, xy, xz, yy, yz, zz, kind, at, group, tail] =
      Array.from({ length: m.snow_stride }, (_, i) => snow.readFloatLE(p + i * 4));
    const det = xx * (yy * zz - yz * yz) - xy * (xy * zz - yz * xz) + xz * (xy * yz - yy * xz);
    if (![x, y, z].every(Number.isFinite) || y < .5 || y > 8.1 || density < 1 || kind !== 2000 || tail !== 0 ||
        ![r, g, b].every(v => v >= 0 && v <= 1) || !(xx > 0 && xx * yy > xy * xy && det > 0) ||
        !(at > 0 && at < 1) || ![1, 2, 3].includes(group)) {
      wrong++;
      continue;
    }
    groups[group - 1]++;
    first[group - 1] = Math.min(first[group - 1], at);
    last[group - 1] = Math.max(last[group - 1], at);
  }
  assert.equal(wrong, 0);
  assert.deepEqual(groups, [2122, 2346, 2024]);
  assert.deepEqual(groups, m.snow_stats.layer_counts);
  assert.equal(m.snow_stats.airborne_rows, 0);
  assert.ok(last[0] < first[1], 'all roof patches must come in before the stairs');
  assert.ok(m.snow_stats.by_object.P08 > 0 && m.snow_stats.by_object.P04 > 0 && m.snow_stats.by_object.P06 > 0);
  assert.equal(m.snow_rows * stride, snow.length);
});

test('a valid packed stream cannot be substituted for the declared color hash', () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 's18-seasons-'));
  try {
    for (const f of ['manifest.json', m.groups_file, m.snow_file])
      fs.copyFileSync(path.join(source, 'seasons', f), path.join(tmp, f));
    const fake = Buffer.from(colors);
    fake[0] ^= 1;
    fs.writeFileSync(path.join(tmp, m.colors_file), gzipSync(fake));
    assert.throws(() => loadSeasons(model, tmp), /colors SHA-256 mismatch/);
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
  assert.throws(() => loadSeasons({ ...model, rows: model.rows - 1 }), /Expected values to be strictly equal/);
});

test('spring fallback recomputes the original geometry lighting without a new plane', () => {
  const original = new Float32Array(model.rows * 16), rgba = Buffer.alloc(span * 4);
  relight(original, surface, nodes, triangles, model.sun, 0);
  for (let i = 0; i < model.rows; i++) {
    const word = original[i * 16 + 7] >>> 0;
    rgba[i * 4] = word & 255;
    rgba[i * 4 + 1] = word >>> 8 & 255;
    rgba[i * 4 + 2] = word >>> 16 & 255;
    rgba[i * 4 + 3] = 255;
  }
  assert.equal(sha(rgba), m.spring_sha256);
  assert.ok(!m.phases.includes('spring'));
  const nativeFile = process.env.S18_BASELINE_NATIVE_FILE;
  if (nativeFile) {
    const baseline = verifySpring(nativeFile, rgba, surface, model.rows);
    assert.equal(baseline.equal_rgb_channels, 421755);
    assert.equal(baseline.stable_row_indices, 140585);
  }
});
