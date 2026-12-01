'use strict';

const {tracer}=require('./wonders-sun.cjs');
const clamp=(x,a,b)=>Math.max(a,Math.min(b,x));
const smooth=(a,b,x)=>{const q=clamp((x-a)/(b-a),0,1);return q*q*(3-2*q);};
const tau=2*Math.PI;
const HZ=30, PERIOD=240;

function beatAt(tick,period=PERIOD) {
  const a=tau*((tick%period+period)%period)/period;
  return [Math.sin(a),.5-.5*Math.cos(a),Math.sin(a*2)];
}

function pose(kind,tag,x,y,z,[drift,breath,flutter]) {
  if (kind===19 && tag>=1 && tag<=3) {
    const tail=tag===2||tag===1?.22*smooth(.70,4.8,x)+(tag===2?.10*smooth(.44,2.82,Math.abs(z+.22)):0):0;
    const fin=tag===3?.089*smooth(1.3,4.1,Math.abs(z)):0;
    return [x+.79*drift,y+.18*breath+tail*flutter-fin*drift,z+.12*breath];
  }
  if (kind===20 && tag===4) {
    return [x,y+.102*breath*smooth(1.06,5.39,y),z+(z+.14)*.042*breath];
  }
  if (kind===21) {
    if(tag===6) return [x,y+.185*breath,z+.119*breath];
    if(tag===7) {
      const grip=1-smooth(.93,3.83,Math.abs(x));
      return [x,y+.185*grip*breath,z+.119*grip*breath];
    }
    if(tag===8) {
      const bind=clamp(1-(x/3.90)**2,0,1);
      return [x,y+bind*(.225*breath+.044*flutter),z-.15*bind*breath];
    }
  }
  return null;
}

function hearth(tag,heat,r,g,b,breath) {
  if (tag===5) {
    const n=.47+.32*breath;
    return [Math.round(r*(1-n)+255*n),Math.round(g*(1-n)+(136+45*breath)*n),Math.round(b*(1-n)+51*n)];
  }
  const gain=heat*(.24+.76*breath);
  return [Math.min(255,Math.round(r+89*gain)),Math.min(255,Math.round(g+38*gain)),Math.min(255,Math.round(b+11*gain))];
}

function heatVisibility(geometry,tags) {
  // The chamber, arch and body are part of this BVH. The selected point
  // source is just behind the aperture; rays cannot illuminate through bricks.
  const {model,surface,nodes,triangles}=geometry, out=new Float32Array(model.rows);
  const sources=[
    {p:[2.12,1.29,1.645],r:5.75,k:1.0},
    // The secondary point represents light scattered out of the open sill.
    {p:[1.76,.86,2.27],r:6.08,k:.49},
  ];
  for(let i=0;i<model.rows;i++) {
    if(tags[i]===5) continue;
    const o=i*14;
    const nx=surface[o+3], ny=surface[o+4], nz=surface[o+5];
    let gain=0;
    for(const lamp of sources) {
      const dx=lamp.p[0]-surface[o], dy=lamp.p[1]-surface[o+1], dz=lamp.p[2]-surface[o+2];
      const len=Math.hypot(dx,dy,dz);
      if(len<.001||len>=lamp.r) continue;
      const x=dx/len, y=dy/len, z=dz/len, facing=x*nx+y*ny+z*nz;
      if(facing<=.04) continue;
      if(tracer(nodes,triangles,[x,y,z],len-.005)(surface[o]+.004*nx,surface[o+1]+.004*ny,surface[o+2]+.004*nz)) continue;
      gain+=lamp.k*((1-len/lamp.r)**1.5)*(.32+.68*facing);
    }
    out[i]=Math.min(1,gain);
  }
  if(!out.some(n=>n>.15)) throw new Error('the kiln does not light any receiving surface');
  return out;
}

function animate(world, kind) {
  const {model}=world.wonderSun;
  const data=world.data, rest=Float32Array.from(data.subarray(0,world.count*16));
  const tags=new Uint8Array(model.rows);
  for(const p of model.parts) tags.fill(p.motion_tag??0,p.row,p.row+p.rows);
  const heat=kind===20?heatVisibility(world.wonderSun,tags):null;
  let previous=-1;
  world.legendaryMotion={schema:1,kind,hz:HZ,period:PERIOD,tags,rest,heat};
  const sun=world.anim.update;
  world.anim.update=(dt,t)=>{
    sun(dt,t);
    const tick=(Math.round(t*HZ)%PERIOD+PERIOD)%PERIOD;
    if (tick===previous) return;
    previous=tick;
    const beat=beatAt(tick);
    for (let i=0,o=0;i<model.rows;i++,o+=16) {
      const tag=tags[i], x=rest[o], y=rest[o+1], z=rest[o+2];
      const p=pose(kind,tag,x,y,z,beat);
      if (p) data.set(p,o);
      if (kind===20) {
        const c=rest[o+7]>>>0;
        const [r,g,b]=hearth(tag,heat[i],c&255,c>>>8&255,c>>>16&255,beat[1]);
        data[o+7]=r+256*g+65536*b;
      }
    }
  };
  world.anim.update(0,0);
  return world;
}

module.exports={animate,beatAt,hearth,pose};
