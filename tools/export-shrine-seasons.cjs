'use strict';
const fs = require('node:fs');
const path = require('node:path');
const { loadSeasons } = require('./s18_seasons.cjs');

function exportShrineSeasons(root, outDir, rows, solar) {
  const source = path.join(root, 'scenes', 'rock-sakura-shrine-data', 'seasons');
  if (!fs.existsSync(path.join(source, 'manifest.json'))) return false;
  const { manifest: meta, ...buffers } = loadSeasons(solar, source);
  if (meta.rows !== rows || !Array.isArray(meta.summer_palette) || meta.summer_palette.length !== 7 ||
      meta.summer_palette.some(c => !/^#[0-9a-f]{6}$/i.test(c))) {
    throw new Error('S18 season recipe does not match the exported row count or palette');
  }
  const dir = path.join(outDir, 'seasons');
  fs.mkdirSync(dir, { recursive: true });
  for (const [key, raw] of Object.entries(buffers)) {
    const field = key + '_file';
    meta[field] = meta[field].slice(0, -3);
    fs.writeFileSync(path.join(dir, meta[field]), raw);
  }
  fs.writeFileSync(path.join(dir, 'manifest.json'), JSON.stringify(meta) + '\n');
  return true;
}

module.exports = { exportShrineSeasons };
