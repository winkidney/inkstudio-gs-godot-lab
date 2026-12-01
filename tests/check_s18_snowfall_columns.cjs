'use strict';

// Read the real runtime-scene probe; then reverse-check each occupied world
// column against the deposited snow data and the crown-free CAD ray geometry.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const { geometryForWinter, loadSeasons } = require('../tools/s18_seasons.cjs');
const { tracer } = require('../scenes/wonders-sun.cjs');
const model = require('../scenes/rock-sakura-shrine-data/model.json');
const report = process.argv[2];
assert.ok(report, 'usage: unzip -p <R01-A01-cad.zip> R01-A01/mesh.json | node tests/check_s18_snowfall_columns.cjs <winter-clock.json>');
const cols = JSON.parse(fs.readFileSync(report));
const cad = fs.readFileSync(0);
assert.equal(require('node:crypto').createHash('sha256').update(cad).digest('hex'), model.geometry_sha256);
const { nodes, triangles } = geometryForWinter(JSON.parse(cad).parts);
const { snow, manifest } = loadSeasons(model);
const support = new Set();
for (let i = 0; i < manifest.snow_rows; i++) {
  const o = i * manifest.snow_stride * 4;
  support.add([0, 4, 8].map(k => snow.readFloatLE(o + k)).join(','));
}
const invalid = [];
assert.equal(cols.columns.length, 86);
assert.ok(cols.exact_reseek && cols.off_mode_hidden);
for (const [i, f] of cols.columns.entries()) {
  const [x, y, z] = f.at.map(Math.fround);
  const onSnow = support.has([x, y, z].join(','));
  const occlusion = tracer(nodes, triangles, [0, 1, 0], f.lift + .052)(x, y + .045, z);
  if (!onSnow || occlusion) invalid.push({ track: i, onSnow, occlusion, at: f.at });
}
assert.deepEqual(invalid, []);
console.log(JSON.stringify({ columns: cols.columns.length, blocked_or_off_support: invalid, geometry_sha256: model.geometry_sha256 }, null, 2));
