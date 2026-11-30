'use strict';

// The pinned Ink scene consumes these analytic inputs and outputs. Godot must
// reproduce them with its own contact and skeletal solver.
const fs = require('node:fs');
const assert = require('node:assert/strict');
const m = require('../scenes/moon-court-state.cjs');
const s = m.spec, hit = m.contacts(s), b = s.bridge;
assert.deepEqual(hit.map(x => [x.kind,x.tick]), [['water',97],['island',183]]);
const probes = [
  [(b.ends[0]+b.ends[1])/2,b.z,'bridge'], [-.563,-.402,'island'],
  [2.1,-.24,'water'], [s.radius-.04,0,'water'], [s.radius,0,'bank'],
  [s.radius+.1,0,'bank'], [s.ringOuter+.3,0,'bank'],
].map(([x,z,expected])=>{
  const receiver = m.receiver(s,x,z);
  assert.equal(receiver[0],expected);
  return {x,z,receiver,wet:m.wet(s,x,z)};
});
// Raise artificial petals above four receivers to test obstruction independently
// of the timings and visual positions of the two authored petals.
const extraDrops=probes.filter((_,i)=>[0,1,2,5].includes(i)).map(p=>({
  from:[p.x,3.9,p.z], drift:[0,0], tick:9,
}));
const extraHits=m.contacts({...s,drops:extraDrops});
assert.deepEqual(extraHits.map(h=>h.kind),['bridge','island','water','bank']);
const frames=Array.from({length:s.cycle+1},(_,tick)=>{
  const t=tick/s.hz;
  return {tick,...m.visible(s,hit,t),pose:m.pose(s,t)};
});
assert.deepEqual({...frames[s.cycle],tick:0},frames[0]);
assert.equal(frames.filter(f=>f.rings.length).length,s.ring.life);
assert(frames[183].rings.length===0);
fs.writeFileSync(process.argv[2],JSON.stringify({hit,probes,extraDrops,extraHits,frames}));
