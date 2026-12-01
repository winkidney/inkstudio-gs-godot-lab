'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { readModel } = require('../scenes/world-wonders.cjs');
const { directorSample, tracer, sunVector, relight, EPS } = require('../scenes/wonders-sun.cjs');
const base = path.join(__dirname, '../records/world-wonders');
const ink = ([x,y,z]) => [x,z,-y];
const maxDiff = (a,b) => a.reduce((n,v,i)=>Math.max(n,Math.abs(v-b[i])),0);
const log = {};
const only = process.argv[3];
if (only && !['s16','s17'].includes(only)) throw new Error('unknown wonder scene: ' + only);

for (const id of only ? [only] : ['s16','s17']) {
  const { model, surface, nodes, triangles } = readModel(id);
  const root = id === 's17' ? path.join(base,'final-s17') : base;
  const verify = JSON.parse(fs.readFileSync(path.join(root,'cad',model.design,'verification.json')));
  const blend = JSON.parse(fs.readFileSync(path.join(root,'model',model.design,'model-check.json')));
  const proof = JSON.parse(fs.readFileSync(path.join(root,'model',model.design,'sun-proof.json')));
  assert.equal(model.geometry_sha256,verify.geometry_sha256);
  assert.equal(model.geometry_sha256,blend.geometry_sha256);
  assert.equal(verify.parts,model.parts.length);
  assert.equal(verify.parts,blend.verified_ids);
  assert.equal(verify.parts,verify.closed_solids);
  assert.equal(verify.dxf_errors,0);
  assert.ok(Math.max(verify.max_roundtrip_mm,blend.max_coordinate_difference_mm)<=.01);
  assert.ok(proof.model_crossings >= (id==='s16' ? 3 : 5));
  assert.deepEqual(sunVector(model.sun,240),sunVector(model.sun,0));
  assert.notDeepEqual(sunVector(model.sun,120),sunVector(model.sun,0));
  const results=[];
  for (const [tick,key] of [[0,'model_hero_visibility'],[120,'model_mid_visibility']]) {
    const trace=tracer(nodes,triangles,sunVector(model.sun,tick)), norm=ink(proof.normal);
    const replay=proof.line_m.map((p)=>{
      const q=ink(p).map((v,j)=>v+EPS*norm[j]);
      return Number(!trace(...q));
    });
    const mismatch=replay.filter((v,i)=>v!==proof[key][i]).length;
    assert.ok(mismatch <= 2, id + ': packed triangles diverge from the Blender BVH');
    results.push({tick,probes:replay.length,mismatch,lit:replay.filter(Boolean).length});
  }
  const p=new Float32Array(model.rows*16);
  relight(p,surface,nodes,triangles,model.sun,0);
  const start=Float32Array.from(p);
  relight(p,surface,nodes,triangles,model.sun,120);
  const moved=p.reduce((total,c,i)=>total+Number(c!==start[i]),0);
  assert.ok(moved>500,'no light changes over the cycle');
  relight(p,surface,nodes,triangles,model.sun,0,false);
  const unlit=p.reduce((total,c,i)=>total+Number(c!==start[i]),0);
  assert.ok(unlit>500,'sun switch has no visible surface contribution');
  relight(p,surface,nodes,triangles,model.sun,240);
  assert.equal(maxDiff(start,p),0);
  log[id]={display:model.name,design:model.design,solid_parts:model.parts.length,rows:model.rows,
    cad_crossings:proof.crossings,model_crossings:proof.model_crossings,swept_surface_rows:moved,
    sun_off_surface_rows:unlit,geometry_probes:results,cycle_bit_exact:true};
  if (id === 's17') {
    const sun = model.sun, sky = sun.director_path;
    assert.equal(model.design, 'W02-A02');
    assert.equal(sun.ambient_scale, .72);
    assert.equal(sky.local_start, '2026-03-20T16:00:00-06:00');
    assert.equal(sky.hero_minute, 58);
    assert.deepEqual(sky, proof.director_path);
    const hero = directorSample(sky, sky.hero_minute);
    assert.equal(hero.strength, 1);
    assert.ok(maxDiff(hero.direction, sunVector(sun, sun.hero_tick)) < 1e-10);
    relight(p,surface,nodes,triangles,sun,0,true,sky.hero_minute);
    assert.equal(maxDiff(start,p),0, '16:58 director and static hero use the same light');
    assert.ok(sky.angles.every(([a,h],i,samples) =>
      Number.isFinite(a) && Number.isFinite(h) && (i===0 || h < samples[i-1][1])));
    const lowSun = directorSample(sky, sky.hero_minute + 57);
    const night = sky.hero_minute + 65;
    assert.ok(lowSun.strength < 1 && lowSun.strength > 0);
    assert.equal(directorSample(sky,night).strength,0);
    relight(p,surface,nodes,triangles,sun,0,false);
    const shadow = Float32Array.from(p);
    relight(p,surface,nodes,triangles,sun,0,true,night);
    assert.equal(maxDiff(shadow,p),0, 'only approved fill remains below the true horizon');
    log[id].director={local_start:sky.local_start,hero_minute:sky.hero_minute,samples:sky.angles.length,
      hero_direction:hero.direction,stopped_hero_matches:true,subhorizon_has_no_direct_sun:true};
  }
}
const out=process.argv[2];
if (out) fs.writeFileSync(out,JSON.stringify(log,null,2)+'\n');
console.log(JSON.stringify(log));
