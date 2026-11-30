'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { readModel } = require('../scenes/world-wonders.cjs');
const { tracer, sunVector, relight, EPS } = require('../scenes/wonders-sun.cjs');
const base = path.join(__dirname, '../records/world-wonders');
const ink = ([x,y,z]) => [x,z,-y];
const maxDiff = (a,b) => a.reduce((n,v,i)=>Math.max(n,Math.abs(v-b[i])),0);
const log = {};

for (const id of ['s16','s17']) {
  const { model, surface, nodes, triangles } = readModel(id);
  const verify = JSON.parse(fs.readFileSync(path.join(base,'cad',model.design,'verification.json')));
  const blend = JSON.parse(fs.readFileSync(path.join(base,'model',model.design,'model-check.json')));
  const proof = JSON.parse(fs.readFileSync(path.join(base,'model',model.design,'sun-proof.json')));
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
}
const out=process.argv[2];
if (out) fs.writeFileSync(out,JSON.stringify(log,null,2)+'\n');
console.log(JSON.stringify(log));
