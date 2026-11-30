'use strict';

const path = require('node:path');
const { readModel, surfaceAssembly } = require('./world-wonders.cjs');
const petals = require('./shrine-petals.cjs');

const palette = [
  0x242939,0x313747,0x404658,0x4b5568,0x596371,0x687181,0x7b828e,0x8e909a,0xa4a1a4,
  0x464457,0x584f5c,0x66606b,0x766a70,0x8b7980,0xa0938b,0xb2a498,0xc6b6a4,0xd8c8b0,0xe4d6c7,0xf4e7d1,
  0x46617a,0x55748e,0x66859e,0x7695af,0x86a6bc,0x97acc0,0xa3b5c7,0xb3c4d8,0xc8d6e8,0xd7e2ee,
  0x384b3d,0x4e5640,0x60633e,0x707145,0x85804d,0x9c9455,0xb2a564,0xcbbe7c,
  0x504047,0x6c4b43,0x805646,0x93614b,0xa67457,0xbe8962,0xd49d73,0xebba8e,
  0x732c31,0x8f3030,0xa73b32,0xc74734,0xdd592f,0xef7045,0xf68e64,
  0x8b5c78,0xa6738d,0xbf859f,0xd59bb1,0xe6a9ba,0xf1bcce,0xf9ccc9,0xffdbd0,0xffeadc,0xfff3ea,
];

// A blue spring horizon with softened lower edges. Two cylindrical layers move
// behind the cut stone base when the camera orbits; neither can cover the model.
function hills(id,radius,heights,color,phase,distance,opacity) {
  const width=768,height=128,pixels=new Uint8Array(width*height*4);
  const sat=x=>Math.max(0,Math.min(1,x));
  const soft=x=>{ x=sat(x); return x*x*(3-2*x); };
  for (let i=0;i<width;i++) {
    const a=i/width*2*Math.PI;
    const ridge=.567+distance*(.021*Math.sin(5*a+phase)+.015*Math.sin(9*a-.4*phase)+
      .009*Math.sin(16*a+.9*phase)+.005*Math.sin(29*a+phase));
    for (let j=0;j<height;j++) {
      const z=1-j/(height-1);
      const mist=1-soft((z-.22)/.31);
      const alpha=soft((ridge-z+.013)*51)*soft((z-.155)/.37)*opacity;
      const rgb=color.map((c,k)=>Math.round(c*(1-mist*.60)+[163,172,188][k]*mist*.60));
      pixels.set([...rgb,Math.round(alpha*255)],(j*width+i)*4);
    }
  }
  return {id,radius,height:heights,image:{width,height,pixels},opacity:1};
}

module.exports = kit => {
  const geometry=readModel('s18',path.join(__dirname,'rock-sakura-shrine-data'));
  const fall=petals.plan(geometry);
  return {
    id:'rock-sakura-shrine',name:geometry.model.name,seed:1801,
    build(seed) {
      const world=surfaceAssembly(kit,seed,palette,geometry,{
        bg:[138,156,180],radius:14,detail:24,dither:.011,
        look:{pixel:true,native:true,splatCoverage:'continuous',horizonBands:{
          camera:{yaw:[-180,180],pitch:[-90,90]},
          bands:[hills('spring-far',145,[-298,192],[133,157,183],.48,.67,.75),
            hills('spring-near',96,[-258,148],[106,132,154],2.39,.68,.66)],
        }},
        skyEnvironment:{defaults:{zenith:'#c9d9ec',horizon:'#b6c8dd',ground:'#a1a6b4',
          sunStrength:0,daylight:.64}},
      },B=>petals.append(B,fall));
      return petals.animate(world,fall);
    },
  };
};
