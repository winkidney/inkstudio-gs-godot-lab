'use strict';

// Under-canopy emitters use true CAD surface dabs, then a short segment sweep
// finds the first contact with the same assembled triangles used for sunlight.
const { tracer } = require('./wonders-sun.cjs');
const HZ = 30, CYCLE = 360, LINGER = .47;
const COLORS = [[241,176,198],[245,194,208],[222,148,176],[252,212,209]];
const REGIONS = [[3.24,5.88,-.35],[4.67,6.52,-1.24],[5.62,5.79,-1.13],
                 [4.43,5.04,.53],[6.12,4.88,.20],[5.35,5.87,-.63]];
const N = 24;
const clamp01 = x => Math.max(0, Math.min(1,x));
const r5 = x => Math.round(x*1e5)/1e5;
const noise = i => ((Math.imul(i+15791,2654435761)>>>8)>>>0)/16777216;
const sub = (a,b) => a.map((x,k)=>x-b[k]);

function fall(plan, age) {
  const s = age-.16*(1-Math.exp(-age/.16));
  const p = plan.phase, a = plan.at, v = plan.velocity;
  return [a[0]+v[0]*s + plan.swirl*(Math.sin(p+2.3*s)-Math.sin(p)),
          a[1]+v[1]*s,
          a[2]+v[2]*s + .74*plan.swirl*(Math.cos(p+1.86*s)-Math.cos(p))];
}

function contact(drop, nodes, triangles) {
  let before = drop.at;
  for (let k=1;k<=9*HZ;k++) {
    const after = fall(drop,k/HZ), d = sub(after,before), len = Math.hypot(...d);
    const ray = d.map(x=>x/len);
    if (tracer(nodes,triangles,ray,len)(...before)) {
      let lo=0,hi=len;
      for (let n=0;n<6;n++) {
        const mid=(lo+hi)*.5;
        if (tracer(nodes,triangles,ray,mid)(...before)) hi=mid;
        else lo=mid;
      }
      // The centre stops a fraction before the exact swept contact.
      return {flight:r5((k-1+Math.max(0,(lo-.008)/len))/HZ), landed:true};
    }
    if (after[1] < .34) return {flight:r5(k/HZ),landed:false};
    before = after;
  }
  return {flight:9,landed:false};
}

function plan(geometry) {
  const {model,surface,nodes,triangles} = geometry, down = tracer(nodes,triangles,[0,-1,0],.32);
  const roots=[];
  for (const p of model.parts.filter(p=>p.role==='flowers')) {
    for (let i=p.row;i<p.row+p.rows;i+=2) {
      const k=i*14;
      if (surface[k+4] > -.31) continue;
      const a=Array.from(surface.subarray(k,k+3));
      for (let j=0;j<3;j++) a[j]=r5(a[j]+surface[k+3+j]*.041);
      if (!down(...a)) roots.push({at:a,part:p.id});
    }
  }
  const drops=[];
  for (let i=0;i<N;i++) {
    const rand=k=>noise(i*149+k*241);
    const phase=r5(2*Math.PI*rand(4));
    const target=REGIONS[(i*5)%REGIONS.length].map((n,j)=>n+.49*(rand(j+8)-.5));
    const near=roots.map(root=>[root,sub(root.at,target).reduce((a,x)=>a+x*x,0)])
      .sort((a,b)=>a[1]-b[1]);
    const base={
      tick: Math.floor(i*CYCLE/N)+Math.floor(8*rand(3)),
      velocity:[-.045-.36*rand(2),-.64-.42*rand(6),.17+.31*rand(7)].map(r5),
      phase, swirl:r5(.12+.15*rand(5)), spin:r5(2.55+2.71*rand(9)),
      size:r5(.84+.29*rand(1)), color:COLORS[(i+Math.floor(i/3))%COLORS.length],
    };
    // Skip launch sites that would immediately re-enter the blossom or a twig.
    for (const [root] of near.slice(0,160)) {
      const drop={...base,...root}, hit=contact(drop,nodes,triangles);
      if (hit.flight>=1.8) {
        drops.push({...drop,...hit});
        break;
      }
    }
  }
  if (drops.length!==N) throw new Error('the CAD blossom clusters have too few clear release points');
  return {schema:1,hz:HZ,cycle:CYCLE,linger:LINGER,firstFX:model.rows,drops};
}

function sample(spec, drop, tick) {
  const age=(((tick-drop.tick)%spec.cycle+spec.cycle)%spec.cycle)/spec.hz;
  const linger=drop.landed ? spec.linger : 0;
  if (age>=drop.flight+linger) return null;
  const travel=Math.min(age,drop.flight);
  const angle=drop.phase+travel*drop.spin;
  const tilt=.82*Math.sin(angle*.73), w=(.023+.014*Math.abs(Math.cos(angle)))*drop.size;
  const l=.047*drop.size;
  const axis=[Math.cos(angle)*Math.cos(tilt), Math.sin(tilt), Math.sin(angle)*Math.cos(tilt)];
  const tail=drop.landed?clamp01((drop.flight+linger-age)/linger):clamp01((drop.flight-age)/.38);
  return {at:fall(drop,travel), axis, w, l, opacity:1.56*clamp01(age/.24)*tail};
}

function append(B, spec) {
  for (const d of spec.drops) B.iso(0,-40,0,.032,d.color,1.56,{em:true});
}

function animate(world,spec) {
  const update=world.anim.update;
  const data=world.data;
  world.anim.update=(dt,t)=>{
    update(dt,t);
    const tick=Math.round(t*spec.hz);
    for (let i=0;i<spec.drops.length;i++) {
      const p=sample(spec,spec.drops[i],tick), o=(spec.firstFX+i)*16;
      if (!p || p.opacity<=0) {
        data[o+3]=0;
        continue;
      }
      data.set(p.at,o);
      data[o+3]=p.opacity;
      const [x,y,z]=p.axis, a=p.w*p.w, k=p.l*p.l-a;
      data[o+4]=a+k*x*x;
      data[o+5]=k*x*y;
      data[o+6]=k*x*z;
      data[o+8]=a+k*y*y;
      data[o+9]=k*y*z;
      data[o+10]=a+k*z*z;
    }
  };
  world.shrinePetals=spec;
  world.anim.update(0,0);
  return world;
}

module.exports = { plan, append, animate, sample, fall, contact };
