'use strict';
// Independent pinned Ink oracle. Neither these poses nor its state are runtime inputs.
const fs = require('node:fs');
const path = require('node:path');
const studio = require('../vendor/ink-studio');
const lens = require('../vendor/ink-studio/src/camera-lens.js');

const out = process.argv[2];
const idle = process.argv.includes('--idle');
const probe = process.argv.includes('--probes');
if (!out) throw new Error('usage: node tests/make_idol_reference.cjs <output dir> [--idle] [--probes]');
fs.mkdirSync(out, { recursive: true });
const kit = studio.load();
const scene = kit.SCENES.find(s => s.id === 'idol');
const world = scene.build(scene.seed);
const { anim, lab: { brk, rub, deb } } = world;
const probes = [];
if (probe) {
  const spawn = rub.spawn;
  rub.spawn = (ids, params) => {
    const body = spawn(ids, params);
    if (body) probes.push({ ids: Array.from(ids), points: body.pts.flat() });
    return body;
  };
}
const camera = lens.frame(world, { w: 900, h: 620, t: 0 }, 900, 620);
const rayAt = lens.rays(camera.view, camera.pose.eye, 900, 620, 310 / camera.tangent, false);
const taps = idle ? [] : [[43, 40, 40, null], [49, 450, 263, 37581], [67, 442, 267, 35435], [85, 458, 267, 77751]];
const events = taps.map(([tick, x, y]) => {
  const ray = rayAt(x, 620 - y);
  return { tick, origin: ray.origin.slice(), direction: ray.direction.slice() };
});
fs.writeFileSync(path.join(out, 'events.json'), JSON.stringify(events, null, 2) + '\n');

const states = [];
let cursor = 0;
let draws = 0;
const rnd = kit.KIT.rnd;
kit.KIT.rnd = () => (++draws, rnd());
for (let tick = 0; tick <= (idle ? 180 : 300); tick++) {
  anim.update(tick ? 1 / 30 : 0, tick / 30);
  let hit = null;
  if (cursor < events.length && events[cursor].tick === tick) {
    const { origin, direction } = events[cursor];
    const picked = anim.poke(origin, direction);
    if ((picked?.i ?? null) !== taps[cursor][3]) throw new Error('fixture changed at tick ' + tick);
    hit = picked ? { row: picked.i, position: Array.from(picked.p) } : null;
    cursor++;
  }
  const largest = rub.bodies.reduce((a, b) => !a || b.ids.length > a.ids.length ? b : a, null);
  states.push({ tick, hit, strikes: brk.strikes, kick: anim.kick.slice(), rng_draws: draws,
    unsupported_components: brk.fell ?? 0, rubble: rub.bodies.length, debris: deb.chunks.length,
    settled: rub.bodies.filter(b => b.asleep).length,
    largest_piece_rows: largest?.ids.length ?? 0, largest_piece_center: largest?.c.slice() ?? null });
}
if (!idle && (!states[85].unsupported_components || states[85].largest_piece_rows < 3000 || !states[300].settled))
  throw new Error('fixture did not detach and settle the head');
fs.writeFileSync(path.join(out, 'state.json'), JSON.stringify(states));
if (probe) fs.writeFileSync(path.join(out, 'probes.json'), JSON.stringify(probes));
