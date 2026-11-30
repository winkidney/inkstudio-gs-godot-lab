'use strict';
// Observe the pinned renderer's real contacts; no reference data enters the live scene.
const studio = require('../vendor/ink-studio');
const Rain = require('../vendor/ink-studio/cli/rain-impacts.js');

const kit = studio.load();
const scene = require('../vendor/ink-studio/examples/rain-cistern.js')(kit);
const world = scene.build(scene.seed);
const samples = [];
const frame = Rain.frame;
Rain.frame = (config, contacts, time) => {
  const receivers = Object.fromEntries(config.receivers.map(receiver => {
    const life = receiver.kind === 'water' ? config.ringLife :
      receiver.kind === 'paving' ? config.paving.lifetime : config.lookback;
    const selected = (contacts ?? []).filter(event => event.receiver.id === receiver.id && time - event.time <= life)
      .sort((a, b) => b.time - a.time).slice(0, config.maxSources);
    return [receiver.id, selected.map(event => [event.at[0], event.at[2], time - event.time, event.strength])];
  }));
  samples.push({ time, receivers });
  return frame(config, contacts, time);
};
try {
  for (const time of [0, 2, 2.66, 3.17, 3.64, 4.21, 5.10, 6.3, 8.1, 12]) studio.render(world, { w: 180, h: 124, t: time });
} finally {
  Rain.frame = frame;
}
if (!samples.length || !(samples[1].receivers.awning.length && samples[1].receivers.court.length))
  throw new Error('Pinned renderer did not collect the expected roof and paving contacts');
process.stdout.write(JSON.stringify(samples));
