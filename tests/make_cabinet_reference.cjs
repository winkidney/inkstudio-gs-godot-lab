'use strict';
// Independent Ink oracle for authored clicks, skeleton matrices and cue state. These files are not runtime inputs.
const fs = require('node:fs');
const path = require('node:path');
const studio = require('../vendor/ink-studio');
const lens = require('../vendor/ink-studio/src/camera-lens.js');

const out = process.argv[2];
if (!out) throw new Error('usage: node tests/make_cabinet_reference.cjs <output dir>');
fs.mkdirSync(out, { recursive: true });
const kit = studio.load();
const scene = kit.SCENES.find(s => s.id === 'cabinet');
const world = scene.build(scene.seed);
const { anim, lab: { beast } } = world;
const camera = lens.frame(world, { w: 900, h: 620, t: 0 }, 900, 620);
const rayAt = lens.rays(camera.view, camera.pose.eye, 900, 620, 310 / camera.tangent, false);
const taps = [[600, 40, 40, 'miss'], [606, 400, 295, 'beast'], [666, 750, 384, 'scene']];
const events = taps.map(([tick, x, y]) => {
  const ray = rayAt(x, 620 - y); // Ink raster rays take lower-left coordinates.
  return { tick, origin: ray.origin.slice(), direction: ray.direction.slice() };
});
fs.writeFileSync(path.join(out, 'events.json'), JSON.stringify(events, null, 2) + '\n');

const cases = [];
const role = hit => !hit ? 'miss' : beast.owns(hit.i) ? 'beast' : 'scene';
for (let tick = 0, i = 0; tick <= 720; tick++) {
  anim.update(tick ? 1 / 30 : 0, tick / 30);
  const record = { tick, body: beast.brain.state('body'), mood: beast.brain.state('mood'),
    bones: Array.from(anim.bones), kick: anim.kick ?? [0, 0, 0], puffs: world.lab.smoke.puffs.length };
  if (i < events.length && events[i].tick === tick) {
    const { origin, direction } = events[i];
    const hit = anim.poke(origin, direction);
    if (role(hit) !== taps[i][3]) throw new Error('fixture did not hit its named target at tick ' + tick);
    record.poke = { origin, direction, hit: hit ? { row: hit.i, position: hit.p, role: role(hit) } : null };
    record.after_poke_puffs = world.lab.smoke.puffs.length;
    i++;
  }
  cases.push(record);
}
fs.writeFileSync(path.join(out, 'state.json'), JSON.stringify(cases));
