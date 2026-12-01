'use strict';
const fs = require('node:fs');
const path = require('node:path');
const { gunzipSync } = require('node:zlib');
const { createHash } = require('node:crypto');

const PROGRAM = { 'moon-court': 'moon_fireworks', 'rome-colosseum': 'arena_lightning', kukulcan: 'summit_cast' };
const sha = buffer => createHash('sha256').update(buffer).digest('hex');

function exportLinkedFx(root, outDir, scene, rows) {
  const program = PROGRAM[scene];
  if (!program) return '';
  const input = path.join(root, 'scenes', 'linked-fx-data', program + '-light');
  if (!fs.existsSync(input + '.json')) return '';
  const meta = JSON.parse(fs.readFileSync(input + '.json', 'utf8'));
  const height = Math.ceil(rows / 512);
  const expected = 512 * height * 4;
  const native = fs.readFileSync(path.join(outDir, 'native.bin'));
  if (meta.width !== 512 || meta.height !== height || meta.rows !== rows ||
      native.length !== rows * 17 * 4 || sha(native) !== meta.native_sha256) {
    throw new Error(program + ': light response does not belong to the exported geometry');
  }
  const atlas = gunzipSync(fs.readFileSync(input + '.rgba.gz'), { maxOutputLength: expected });
  if (atlas.length !== expected || sha(atlas) !== meta.sha256) {
    throw new Error(program + ': light response atlas is corrupt');
  }
  const dir = path.join(outDir, 'linked-fx');
  fs.mkdirSync(dir, { recursive: true });
  fs.writeFileSync(path.join(dir, 'receivers.rgba'), atlas);
  fs.writeFileSync(path.join(dir, 'receivers.json'), JSON.stringify(meta) + '\n');
  return program;
}

module.exports = { exportLinkedFx };
