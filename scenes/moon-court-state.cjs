'use strict';

// Shared authored dimensions and event inputs. Ink and Godot each evaluate
// their own collisions and bone poses; the model data contains no time series.
const cad = require('../docs/design/moon-court/c01/data/c01-datum.json');
const phase = t => ((Math.round(t * 30) % 240) + 240) % 240;
const spec = {
  design: cad.revision,
  hz: 30, cycle: 240, radius: cad.walk[0]/1000, waterY: cad.levels.water/1000,
  island: cad.island_outline.map(([x,y]) => [x/1000,-y/1000]),
  islandY: 1.058, deckY: cad.levels.walk/1000, ringOuter: cad.walk[1]/1000,
  bridge: {ends:[cad.bridge.A[0]/1000,cad.bridge.B[0]/1000],
    z:-cad.bridge.A[1]/1000,width:cad.bridge.width/1000,rise:cad.bridge.rise/1000},
  gravity: 1.62,
  drops: [
    {tick:38, from:[1.36,3.69,-.46], drift:[.31,.11]},
    {tick:132, from:[-.75,3.35,-.47], drift:[.11,.04]},
  ],
  ring: {capacity:48, life:51, speed:.017, start:.055, lift:.026, gain:.76, color:[116,139,179]},
  petal: {color:[240,231,199], sigma:.047, thickness:.012, density:1.89},
  pivots: [[0,0,0], [1.18,1.14,.795], [1.32,1.28,.795], [1.35,1.35,.795]],
};

function inside(poly,x,z) {
  let hit=false;
  for(let i=0,j=poly.length-1;i<poly.length;j=i++) {
    const [ax,az]=poly[i], [bx,bz]=poly[j];
    if(((az>z)!==(bz>z)) && x<(bx-ax)*(z-az)/(bz-az)+ax) hit=!hit;
  }
  return hit;
}
function wet(s,x,z) {
  return x*x+z*z<s.radius*s.radius && !inside(s.island,x,z);
}
function receiver(s,x,z) {
  const b=s.bridge, [a,c]=b.ends;
  if(x>=a && x<=c && Math.abs(z-b.z)<=b.width*.5) {
    const m=(a+c)/2, half=(c-a)/2, R=(half*half+b.rise*b.rise)/(2*b.rise);
    return ['bridge',s.deckY+b.rise-R+Math.sqrt(Math.max(0,R*R-(x-m)**2))];
  }
  if(inside(s.island,x,z)) return ['island',s.islandY];
  if(wet(s,x,z)) return ['water',s.waterY];
  return ['bank',x*x+z*z<=s.ringOuter*s.ringOuter?s.deckY:.46];
}
function position(s,drop,tick) {
  const dt=(tick-drop.tick)/s.hz;
  return [
    drop.from[0]+drop.drift[0]*dt,
    drop.from[1]-.5*s.gravity*dt*dt,
    drop.from[2]+drop.drift[1]*dt,
  ];
}
function contacts(s) {
  return s.drops.map(drop=>{
    for(let tick=drop.tick+1;tick<s.cycle;tick++) {
      const p=position(s,drop,tick), [kind,level]=receiver(s,p[0],p[2]);
      if(p[1]<=level) return {tick,kind,at:[p[0],level,p[2]]};
    }
    return null;
  });
}
function pose(s,t) {
  const p=phase(t), w=p*Math.PI*2/s.cycle;
  const b=.013*(1-Math.cos(3*w));
  // Y is vertical in both renderers. Ears first tilt around their own
  // attachment, then follow the head as it turns towards the pool.
  const [x,,z]=s.pivots[2], [ex,ey]=s.pivots[3];
  const yaw=.189*Math.sin(w), tilt=.138*Math.sin(2*w);
  const c=Math.cos(yaw), a=Math.sin(yaw), d=Math.cos(tilt), e=Math.sin(tilt);
  const dx=x-c*x-a*z, dz=z+a*x-c*z;
  const tx=ex-d*ex+e*ey, ty=ey-e*ex-d*ey;
  return [
    1,0,0,0, 0,1,0,0, 0,0,1,0,
    1,0,0,0, 0,1,0,b, 0,0,1,0,
    c,0,a,dx, 0,1,0,b, -a,0,c,dz,
    c*d,-c*e,a,dx+c*tx, e,d,0,b+ty, -a*d,a*e,c,dz-a*tx,
  ];
}
function visible(s,hits,t) {
  const tick=phase(t);
  const petals=s.drops.map((drop,i)=>{
    if(tick<drop.tick || (hits[i] && tick>=hits[i].tick)) return null;
    return position(s,drop,tick);
  });
  const rings=[];
  for(const h of hits) {
    if(!h||h.kind!=='water'||tick<h.tick||tick>=h.tick+s.ring.life) continue;
    const age=tick-h.tick;
    rings.push({at:h.at, radius:s.ring.start+age*s.ring.speed, alpha:s.ring.gain*(1-age/s.ring.life)**2});
  }
  return {petals,rings};
}
module.exports={cad,spec,phase,wet,receiver,position,contacts,pose,visible};
