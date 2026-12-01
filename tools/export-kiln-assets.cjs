'use strict';
const fs = require('node:fs');
const path = require('node:path');
const { gunzipSync } = require('node:zlib');
const { createHash } = require('node:crypto');

const TABLES = {
  bind: 'bind.rgba32f', tri: 'tri.rgba32f', pose: 'pose.rgba32f', heat: 'heat.rgba8', spark: 'sparks.f32',
};

function exportKilnAssets(root, outDir, rows, sunModel) {
  const dataDir = path.join(root, 'scenes', 'legendary-data', 's20', 'performance');
  const manifestPath = path.join(dataDir, 'manifest.json');
  // The reference PLY can still be independently built from the original CAD.
  if (!fs.existsSync(manifestPath)) return false;
  const raw = fs.readFileSync(manifestPath);
  const cfg = JSON.parse(raw);
  if (cfg.schema !== 1 || cfg.width !== 512 || cfg.rows !== rows ||
      cfg.cad_sha256 !== sunModel?.geometry_sha256 || cfg.surface_sha256 !== sunModel.surface_sha256) {
    throw new Error('S20 performance does not belong to the exported CAD and native splat IDs');
  }
  const files = [];
  for (const [kind, name] of Object.entries(TABLES)) {
    const table = cfg.files[kind];
    if (name !== table.file) throw new Error('Unexpected S20 table name');
    const data = gunzipSync(fs.readFileSync(path.join(dataDir, name + '.gz')));
    if (data.length !== table.bytes || createHash('sha256').update(data).digest('hex') !== table.sha256) {
      throw new Error('Corrupted S20 performance table: ' + name);
    }
    files.push([name, data]);
  }
  const destination = path.join(outDir, 'kiln');
  fs.mkdirSync(destination, { recursive: true });
  for (const [name, buffer] of files) fs.writeFileSync(path.join(destination, name), buffer);
  fs.writeFileSync(path.join(destination, 'manifest.json'), raw);
  return true;
}

module.exports = { exportKilnAssets };
