'use strict';
// Record the SDF operations the pinned sculpt actually uses. Baked rest poses are
// not a suitable Collider: their interpolation blends contacts across stone edges.
// Ink Studio (c) 2026 siliconjungle, MIT. src/sculpt.js, builder.js, k3-shapes.js.
const gl = x => {
  if (!Number.isFinite(x)) throw new Error('Non-finite authored Idol collider parameter');
  return x.toExponential(14);
};
const v3 = a => 'vec3(' + a.map(gl).join(',') + ')';

function capture(kit, build) {
  const original = kit.sculpt;
  let authored;
  kit.sculpt = source => {
    const s = original(source);
    const nodes = [], ids = new WeakMap(), roots = [];
    const options = { ground: 1, box: 3, ball: 3, tube: 4, lathe: 4, fold: 2, join: 3 };
    for (const [kind, at] of Object.entries(options)) {
      const fn = s[kind];
      s[kind] = (...args) => {
        const p = fn(...args);
        const config = args[at] || {};
        if (config.neg || config.ghost || p.k || p.lowerBound) throw new Error('Unsupported Idol collider operation: ' + kind);
        ids.set(p, nodes.length);
        nodes.push({ kind, args, config, p });
        if (!config.hold) roots.push(nodes.length - 1);
        return p;
      };
    }
    const bake = s.bake;
    s.bake = (...a) => {
      if (s.solidCount() !== roots.length || authored) throw new Error('Not all authored Idol collider shapes are captured');
      authored = { nodes, roots, ids };
      return bake(...a);
    };
    return s;
  };
  try {
    const world = build();
    if (!authored) throw new Error('No authored Idol collider found');
    return { world, authored };
  } finally {
    kit.sculpt = original;
  }
}

function makeLut(seed) {
  let state = seed ^ 0x9e3779b9;
  const rand = () => {
    state = (state + 0x6d2b79f5) | 0;
    let t = Math.imul(state ^ (state >>> 15), 1 | state);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
  const permutation = Array.from({ length: 256 }, (_, i) => i);
  const values = Array.from({ length: 256 }, () => Math.fround(rand()));
  for (let i = 255; i > 0; i--) {
    const j = (rand() * (i + 1)) | 0;
    [permutation[i], permutation[j]] = [permutation[j], permutation[i]];
  }
  return [...permutation, ...permutation, ...values];
}

function emit({ nodes, roots, ids }, seed) {
  const table = makeLut(seed);
  const fnOf = p => {
    if (!ids.has(p)) throw new Error('Missing Idol SDF operand');
    return 'idol_s' + ids.get(p);
  };
  const operand = p => (Array.isArray(p) ? p : [p]).map(n => fnOf(n) + '(a)').reduce((u, v) => `min(${u},${v})`);
  const lines = [];
  for (let i = 0; i < nodes.length; i++) {
    const { kind, args: x, config: o, p } = nodes[i];
    const local = o.ax ? `vec3 v=a-${v3(p.bc)}; vec3 q=vec3(${o.ax.map(ax => `dot(v,${v3(ax)})`).join(',')});`
      : `vec3 q=a-${v3(p.bc)};`;
    let code;
    if (kind === 'ground') {
      if (o.h) throw new Error('Unsupported Idol ground height function');
      code = `float d=a.y-${gl(o.y || 0)};`;
    } else if (kind === 'box') {
      code = `${local} vec3 b=abs(q)-${v3(x[1])}+vec3(${gl(o.rd || 0)});
        float d=length(max(b,vec3(0)))+min(max(max(b.x,b.y),b.z),0.0)-${gl(o.rd || 0)};`;
    } else if (kind === 'ball') {
      const rad = Array.isArray(x[1]) ? x[1] : [x[1], x[1], x[1]];
      code = rad.every(r => r === rad[0]) ? `${local} float d=length(q)-${gl(rad[0])};`
        : `${local} vec3 rad=${v3(rad)}; float m=length(q/rad), n=length(q/(rad*rad));
          float d=n>1e-9?m*(m-1.0)/n:-${gl(Math.min(...rad))};`;
    } else if (kind === 'lathe') {
      let r;
      if (typeof x[2] === 'function') {
        const base = table.length;
        for (let k = 0; k <= 1024; k++) table.push(x[2](k / 1024));
        r = `idol_radius(${base},u)`;
      } else {
        r = Array.isArray(x[2]) ? `mix(${gl(x[2][0])},${gl(x[2][1])},u)` : gl(x[2]);
      }
      code = `${local} float u=clamp(q.y/${gl(x[1])}+0.5,0.0,1.0);
        vec2 v2=vec2(0.8*(length(q.xz)-${r}),abs(q.y)-${gl(x[1] / 2)});
        float d=min(max(v2.x,v2.y),0.0)+length(max(v2,vec2(0)));`;
    } else if (kind === 'tube') {
      let length = 0;
      const deltas = x[0].slice(1).map((n, i) => n.map((v, j) => v - x[0][i][j]));
      const lengths = deltas.map(n => Math.hypot(...n));
      const total = lengths.reduce((a, b) => a + b);
      if (typeof x[1] !== 'number' || !total) throw new Error('Unexpected Idol tube radius profile');
      const radius = n => x[1] + (x[2] - x[1]) * n / total;
      const parts = deltas.map((d, j) => {
        const r0 = radius(length), r1 = radius(length += lengths[j]);
        return `d=min(d,idol_tube(a-${v3(x[0][j])},${v3(d)},${gl(r0)},${gl(r1)}));`;
      });
      code = `float d=1e9; ${parts.join(' ')}`;
    } else if (kind === 'fold') {
      const f = x[1], c = f.c || [0, 0, 0];
      if (!f.polar || (f.axis && f.axis !== 'y')) throw new Error('Unexpected Idol fold');
      const sector = 2 * Math.PI / f.polar, phase = Math.atan2(x[0].bc[2] - c[2], x[0].bc[0] - c[0]);
      code = `vec3 q=a-${v3(c)}; float r=length(q.xz);
        float angle=mod(atan(q.z,q.x)-${gl(phase)}+${gl(sector / 2)},${gl(sector)})-${gl(sector / 2)}+${gl(phase)};
        float d=${fnOf(x[0])}(vec3(cos(angle)*r,q.y,sin(angle)*r)+${v3(c)});`;
    } else if (kind === 'join') {
      const r = gl(o.r ?? .2);
      const operations = {
        cut: 'max(l,-h)',
        chamfer: `min(min(l,h),(l-${r}+h)*0.7071067811865475)`,
        round: `max(${r},min(l,h))-length(max(vec2(${r})-vec2(l,h),vec2(0)))`,
      };
      if (!Object.hasOwn(operations, x[0])) throw new Error('Unknown Idol SDF join: ' + x[0]);
      code = `float l=${operand(x[1])}, h=${operand(x[2])}; float d=${operations[x[0]]};`;
    }
    if (p.bump) {
      const [magnitude, freq] = p.bump;
      const phase = (p.bumpPhase ?? p.g) * 3.7;
      code += ` if(d>${gl(magnitude + .25)}) return d-${gl(magnitude)};
        d-=${gl(magnitude)}*(idol_noise(a*${gl(freq)}+vec3(${gl(phase)},0,0))*1.5-0.75);`;
    }
    lines.push(`float idol_s${i}(vec3 a) { ${code} return d; }`);
  }
  lines.push('float idol_authored_sdf(vec3 a) { float d=1e9;');
  for (const i of roots.sort((a, b) => nodes[a].p.g - nodes[b].p.g)) {
    const p = nodes[i].p;
    lines.push(p.br > 1e8 ? `d=min(d,idol_s${i}(a));`
      : `{ vec3 q=a-${v3(p.bc)}; float r=d+${gl(p.br)}; if(r>0.0 && dot(q,q)<=r*r) d=min(d,idol_s${i}(a)); }`);
  }
  lines.push('return min(d,1.0); }');
  return { code: lines.join('\n') + '\n', table: Float32Array.from(table), shapes: roots.length };
}

module.exports = { capture, emit };
