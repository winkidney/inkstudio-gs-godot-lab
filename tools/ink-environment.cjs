'use strict';
const fs = require('node:fs');
const path = require('node:path');
const Sky = require('../vendor/ink-studio/src/sky-environment.js');
const RainImpacts = require('../vendor/ink-studio/cli/rain-impacts.js');

// Ink's compiled sky object exposes sampling but not its authored keys. Observe the
// compile call through a scene-local toolkit copy; leave the pinned toolkit alone.
function captureEnvironment(kit) {
  const definitions = new WeakMap(), occluders = new WeakMap(), modelBoxes = new WeakMap();
  const KIT = {
    ...kit.KIT,
    sculpt(...args) {
      const s = kit.KIT.sculpt(...args), box = s.box, model = s.modelSource;
      const boxes = [];
      s.box = (center, half, material, options) => {
        const solid = box(center, half, material, options);
        options ??= {};
        if (!options.ghost && !options.neg && !options.hold && !options.ax && !solid.bump && !solid.k)
          boxes.push({ center: center.slice(), half: half.slice(), corner: options.rd ?? 0 });
        return solid;
      };
      s.modelSource = (...args) => {
        const result = model(...args);
        if (result?.field?.sdf) modelBoxes.set(result.field.sdf, boxes.slice());
        return result;
      };
      return s;
    },
    skyEnvironment: { ...kit.KIT.skyEnvironment, compile(definition) {
      const program = kit.KIT.skyEnvironment.compile(definition);
      if (program !== definition) definitions.set(program, definition);
      return program;
    } },
    atmosphere: { ...kit.KIT.atmosphere, occluder(field, options = {}) {
      const query = kit.KIT.atmosphere.occluder(field, options);
      occluders.set(query, { bias: .025, step: .035, steps: 24, safety: .75, ...options });
      return query;
    } },
  };
  return { kit: { ...kit, KIT }, definitions, occluders, modelBoxes };
}

const channels = ['rain', 'snowfall', 'windX', 'windZ', 'overcast'];
const select = values => Object.fromEntries(channels.filter(k => Number.isFinite(values?.[k])).map(k => [k, values[k]]));
const rgb = value => [1, 3, 5].map(i => parseInt(value.slice(i, i + 2), 16) / 255);

function environmentFor(world, capture, motion, stride) {
  const sky = world.skyEnvironment;
  const authored = capture.definitions.get(sky) ?? (sky?.sample ? null : sky) ?? {};
  // These authored extensions need different shader passes. Keep their previous
  // backdrop until they are ported, rather than silently rendering a flat sky.
  if (sky?.sample && !capture.definitions.has(sky) || authored.transitions?.length ||
      world.weatherTracks || world.cloudField || world.celestialTracks || world.lightning ||
      world.look?.horizonBands || authored.sky?.paletteRamp || authored.sky?.field || authored.sky?.splats?.length)
    return null;
  const defaults = authored.defaults ?? {};
  const directional = sky && Sky.compile({ defaults: { ...defaults, overcast: 0 }, sky: authored.sky }).frame(0).sky;
  const tracks = (authored.tracks ?? []).map(track => {
    const seq = authored.sequences[track.sequence];
    const keys = seq.keys.map(row => ({
      time: row.at, ease: row.ease ?? 'smooth', values: select(authored.profiles[row.profile]),
    }));
    if (seq.loop !== false) keys.push({ ...keys[0], time: seq.duration });
    return { duration: seq.duration, loop: seq.loop !== false, offset: track.offset ?? 0, speed: track.speed ?? 1, keys };
  });
  const weather = world.weatherBinding;
  let duration = 0;
  for (let i = 0; i < motion.length; i += stride)
    if (motion[i + 7] >= 20 && motion[i + 4] > 0) duration = Math.max(duration, motion[i + 5] / motion[i + 4]);
  const lookback = RainImpacts.settings(world.rainImpacts)?.lookback ?? 0;
  return {
    sky: directional || null, defaults: select(defaults), tracks, weather: Boolean(weather),
    overcastColor: rgb(defaults.overcastColor ?? '#788897'),
    rates: [weather?.rainFull ?? 1, weather?.snowFull ?? 1],
    flightDuration: duration, historyDuration: duration ? duration + lookback : 0,
  };
}

function writeSdf(outDir, file, query, options, lo, hi, spacing) {
  const dims = hi.map((v, axis) => Math.min(224, Math.max(2, Math.ceil((v - lo[axis]) / spacing))));
  const [nx, ny, nz] = dims;
  const field = new Float32Array(nx * ny * nz);
  const step = dims.map((n, i) => (hi[i] - lo[i]) / n);
  let i = 0;
  for (let z = 0; z < nz; z++)
    for (let y = 0; y < ny; y++)
      for (let x = 0; x < nx; x++)
        field[i++] = query.field(lo[0] + (x + .5) * step[0], lo[1] + (y + .5) * step[1], lo[2] + (z + .5) * step[2]);
  fs.writeFileSync(path.join(outDir, file), Buffer.from(field.buffer));
  return { file, dims, lo, hi, ...options };
}

function precipitationSdf(outDir, world, authoring, program, motion, stride) {
  const query = world.precipitation?.occluder;
  const options = authoring.occluders.get(query);
  if (!options || !program?.flightDuration || world.precipitation?.occlusion === false) return null;
  const frame = [program.defaults, ...program.tracks.flatMap(tr => tr.keys.map(key => key.values))];
  const lo = [Infinity, Infinity, Infinity], hi = [-Infinity, -Infinity, -Infinity];
  for (let i = 0; i < motion.length; i += stride) {
    if (motion[i + 7] < 20) continue;
    for (let c = 0; c < 3; c++) {
      lo[c] = Math.min(lo[c], motion[i + c] - (c === 1 ? motion[i + 5] : 0));
      hi[c] = Math.max(hi[c], motion[i + c]);
    }
  }
  for (const lamp of world.lights ?? []) for (let c = 0; c < 3; c++) {
    lo[c] = Math.min(lo[c], lamp.p[c]);
    hi[c] = Math.max(hi[c], lamp.p[c]);
  }
  const pad = [
    .32 + Math.max(...frame.map(f => Math.abs(f.windX ?? 0))) * program.flightDuration,
    .22,
    .32 + Math.max(...frame.map(f => Math.abs(f.windZ ?? 0))) * program.flightDuration,
  ];
  for (let c = 0; c < 3; c++) {
    lo[c] -= pad[c];
    hi[c] += pad[c];
  }
  // Keep the sampled field for natural geometry. Also export the exact
  // rounded boxes shaping authored roofs, since grazing drops can pass inside
  // the awning by less than a voxel and must not reach the paving below.
  const roofs = world.rainImpacts?.receivers?.filter(receiver => receiver.kind === 'roof') ?? [];
  const roofBoxes = (authoring.modelBoxes.get(query.field) ?? []).filter(({ center:c, half:h }) =>
    roofs.some(roof => Math.abs(c[1] - roof.y) <= h[1] + .25 &&
      c[0] + h[0] >= roof.min[0] && c[0] - h[0] <= roof.max[0] &&
      c[2] + h[2] >= roof.min[1] && c[2] - h[2] <= roof.max[1]));
  return { ...writeSdf(outDir, 'flight-sdf.bin', query, options, lo, hi, .085), roofBoxes,
    segments: world.precipitation.flightSegments ?? 8 };
}

module.exports = { captureEnvironment, environmentFor, precipitationSdf, writeSdf };
