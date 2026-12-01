'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { createHash } = require('node:crypto');
const { geometry } = require('../tools/build_moon_fireworks_light.cjs');
const { tracer } = require('../scenes/wonders-sun.cjs');
const { spec, wet, receiver } = require('../scenes/moon-court-state.cjs');
const cadPath = require.resolve('../docs/design/moon-court/c01/data/c01-mesh-data.json');
const model = require('../scenes/moon-court-data/model.json');
const plan = require('../tools/showreel-moonrise.json');
const data = JSON.parse(fs.readFileSync(process.argv[2]));
const bytes = fs.readFileSync(cadPath);
assert.equal(createHash('sha256').update(bytes).digest('hex'), model.cad_sha256);
const cad = JSON.parse(bytes);
const geo = geometry(cad.meshes);
const photo = geometry(cad.meshes.filter(m => m.name !== 'amber_diffuser'));
const sub = (a, b) => a.map((v, i) => v - b[i]);
const add = (p, dir, n) => p.map((x, i) => x + n * dir[i]);
const dot = (a, b) => a.reduce((s, x, i) => s + x * b[i], 0);
const length = p => Math.hypot(...p);
const unit = v => v.map(x => x / length(v));
const cross = (a, b) => [a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]];

assert.equal(data.duration, plan.shots[0].frames);
assert.equal(data.duration, 480);
assert.equal(data.flash_frame, 328);
assert.deepEqual(receiver(spec, data.mortar[0], data.mortar[2]), ['island', 1.058]);
assert.ok(cad.meshes.find(p => p.name === 'branch_3').v.some(([x, y, z]) =>
  length(sub([x*.001,z*.001,-y*.001], data.west_branch)) < .001));

function pointSegment(p, a, b) {
  const r = sub(b, a);
  const t = Math.max(0, Math.min(1, dot(sub(p,a),r) / Math.max(1e-14, dot(r,r))));
  return length(sub(p,add(a,r,t)));
}

function distanceToFace(p, a, b, c) {
  const u = sub(b,a), w = sub(c,a), n = cross(u,w), area = dot(n,n);
  if (area > 1e-14) {
    const v = dot(sub(p,a),n) / area, q = add(p,n,-v);
    const q0 = sub(q,a);
    const xx = dot(u,u), xy = dot(u,w), yy = dot(w,w);
    const kx = dot(q0,u), ky = dot(q0,w);
    const s = (kx*yy-ky*xy)/area, t = (ky*xx-kx*xy)/area;
    if (s >= 0 && t >= 0 && s+t <= 1) return Math.abs(v) * Math.sqrt(area);
  }
  return Math.min(pointSegment(p,a,b),pointSegment(p,b,c),pointSegment(p,c,a));
}

const faces = cad.meshes.filter(p => p.part !== '02').flatMap(part => {
  const v = part.v.map(([x,y,z]) => [x*.001,z*.001,-y*.001]);
  return part.f.map(f => {
    const abc = f.map(k => v[k]);
    return { abc, owner:part.name,
      lo:abc[0].map((u,k) => Math.min(u,abc[1][k],abc[2][k])),
      hi:abc[0].map((u,k) => Math.max(u,abc[1][k],abc[2][k])) };
  });
});

function clearDistance(p, max) {
  let distance = max, owner = null;
  for (const face of faces) {
    if (p.some((x,i) => x < face.lo[i]-distance || x > face.hi[i]+distance))
      continue;
    const t = distanceToFace(p, ...face.abc);
    if (t < distance) {distance = t; owner = face.owner;}
  }
  return {distance, owner};
}

const rise = data.rise.map(p => clearDistance(p, data.moon_radius + .5));
const minMoon = rise.reduce((a,b) => a.distance < b.distance ? a:b);
assert.ok(minMoon.distance > data.moon_radius, JSON.stringify(minMoon));
let minFlight = 1;
for (let i = 0; i < data.flight.length - 1; i++) {
  const u = i / (data.flight.length - 1);
  const t = Math.max(0, Math.min(1, u/.125));
  // Worst tangent radius plus conservative transverse sweep.
  const plume = t*t*(3-2*t);
  const r = (.17 * 1.85 * (.32 + .68 * plume) + .092 * plume) * data.widths[i];
  const p = data.flight[i], d = clearDistance(p, r+.50);
  minFlight = Math.min(minFlight, d.distance-r);
  assert.ok(d.distance > r, 'flight intersects old ' + JSON.stringify({i,p,r,...d}));
  const delta = sub(data.flight[i+1],p);
  assert.ok(!tracer(geo.nodes,geo.triangles,unit(delta),length(delta))(...p));
}

const init = plan.shots[0].camera[0];
const pitch = (29.5 + init.pitch) * Math.PI / 180, yaw = (-20.0 + init.yaw) * Math.PI / 180;
const eye = [Math.sin(yaw)*Math.cos(pitch), Math.sin(pitch), Math.cos(yaw)*Math.cos(pitch)];
const bounce = [-eye[0], eye[1], -eye[2]];
function lightPath(p) {
  const d = (p[1] - spec.waterY) / eye[1], at = add(p,eye,d);
  at[1] = spec.waterY;
  const matched = wet(spec, at[0], at[2]);
  const eyeBlocked = tracer(photo.nodes,photo.triangles,eye,32)(...add(at,eye,.025));
  const sourceBlocked = tracer(photo.nodes,photo.triangles,bounce,d-.057)(...add(at,bounce,.025));
  return { source:p, target_at:at, wet:matched, eye_blocked:eyeBlocked, source_blocked:sourceBlocked,
    has_center_path:matched && !eyeBlocked && !sourceBlocked };
}

const moon = lightPath(data.rise.at(-1));
assert.ok(moon.has_center_path);
// The tighter lower lens intentionally does not force both old lantern centres
// into the pool. The live mirror shows whichever actual sources are visible.
const petals = data.petals.map(({start_frame,hit_frame,positions})=>{
  const i=positions.findIndex(p=>p[1]<=receiver(spec,p[0],p[2])[1]+1e-6);
  assert.equal(start_frame+i,hit_frame);
  const at=positions[i];
  assert.equal(receiver(spec,at[0],at[2])[0],'water');
  return {start_frame,hit_frame,at};
});
assert.deepEqual(petals.map(p=>p.hit_frame),[108,116]);

const evidence = {
  cad:model.cad_sha256, frames:data.duration, outside_shell_samples:rise.length,
  minimum_moon_mesh_distance_m:minMoon.distance, moon_solid_radius_m:data.moon_radius,
  minimum_moon_object:minMoon.owner, flight_segment_checks:data.flight.length-1,
  lowest_flight_safety_margin_m:minFlight, petals, reflected_routes:{
    moon, east:lightPath(data.east), west:lightPath(data.west) }
};
console.log(JSON.stringify(evidence,null,2));
