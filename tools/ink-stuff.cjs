'use strict';
// Export authored, undeformed rows, collider geometry and ownership. No state sequence goes into Godot.
const fs = require('node:fs');
const path = require('node:path');
const { nativeRows, nodeMask } = require('./ink-mpm-fixture.cjs');

function exportStuff(kit, scene, dir) {
  const create = kit.KIT.mpm;
  const matter = [], kinds = [];
  let options;
  kit.KIT.mpm = (stage, config) => {
    options = config;
    const solver = create(stage, config), add = solver.add;
    solver.add = (ids, material) => {
      const body = add(ids, material);
      ids.forEach(id => { matter.push(id); kinds.push(body.kind); });
      return body;
    };
    // Run only the author's binding setup to discover ownership. The solver never runs.
    solver.update = () => {};
    return solver;
  };
  let w;
  try { w = scene.build(scene.seed); }
  finally { kit.KIT.mpm = create; }
  const { anim: stage, lab } = w;
  const original = Float32Array.from(stage.base.subarray(0, stage.N * 16));
  const ball = lab.ball.c.slice();
  const ram = Array.from(stage.rig.list[stage.rig.part('ram')]);
  for (let tick = 0; tick <= 46; tick++) stage.update(tick ? 1 / 30 : 0, tick / 30);
  if (!options || new Set(kinds).size !== 4 || ram.length === 0) throw Error('Stuff authored ownership changed');
  const assigned = new Set([...matter, ...ram]);
  const still = Array.from({ length: stage.N }, (_, i) => i).filter(i => !assigned.has(i) && original[i * 16 + 3] > 0);
  let low = Infinity, high = -Infinity;
  for (let i = 0; i < stage.N; i++) {
    const y = original[i * 16 + 1];
    if (y >= -50) { low = Math.min(low, y); high = Math.max(high, y); }
  }
  const reveal = i => {
    const o = i * 16, base = .6;
    const [x, y, z] = Array.from(original.subarray(o, o + 3), a => Math.floor(a / base));
    const h = kit.KIT.hash(x, y, z);
    return Math.fround(kit.KIT.clamp(((y + .5) * base - low) / (high - low || 1) * .8 + h * .2, 0, 1));
  };
  const save = (name, array) => fs.writeFileSync(path.join(dir, name), Buffer.from(array.buffer, array.byteOffset, array.byteLength));
  for (const [name, ids] of [['still', still], ['matter', matter], ['ram', ram]]) {
    const rows = nativeRows(original, ids);
    ids.forEach((id, j) => { rows[j * 20 + 16] = reveal(id); });
    save(`stuff-${name}.f32`, rows);
    save(`stuff-${name}.i32`, Int32Array.from(ids));
  }
  save('stuff-kinds.i32', Int32Array.from(kinds));
  save('stuff-grid.f32', nodeMask(options));
  return { kind: 'stuff', ball, startTick: 46, reveal: 1.2, counts: [still.length, matter.length, ram.length] };
}

module.exports = { exportStuff };
