'use strict';
const kit = require('../vendor/ink-studio').load();
const expected = {};
for (const [id, name] of [['s06', 'lantern-squall'], ['s07', 'rain-cistern']]) {
  const scene = require('../vendor/ink-studio/examples/' + name + '.js')(kit);
  const program = scene.build(scene.seed).skyEnvironment;
  expected[id] = Array.from({ length: 451 }, (_, i) => {
    const t = i / 30;
    const s = program.sample(t);
    return [t, s.rain ?? 0, s.snowfall ?? 0, s.windX ?? 0, s.windZ ?? 0];
  });
}
process.stdout.write(JSON.stringify(expected) + '\n');
