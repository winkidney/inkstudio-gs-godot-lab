'use strict';

const path=require('node:path');
const {readModel,surfaceAssembly}=require('./world-wonders.cjs');
const {animate}=require('./legendary-motion.cjs');

const LOOKS={
  s19:{
    id:'sun-bearing-whale',kind:19,seed:1901,
    sky:['#7e738d','#c08079','#796d80'], bg:[102,89,108],
    far:[138,100,125], near:[129,106,129],
    palette:[
      '252938','313647','393f55','434a63','4a536d','55617d','64708b','77819b','8f99b1','a5abc0',
      '473c4a','5a4652','72525e','875d68','9e6d73','b47a7f','ca907f','d9a088','e6b095','edbaa1',
      '423c40','5b5158','6e6263','837471','97847c','ab9689','bfa997','d3baa1','e4cab0','f3dcc0','fcf0d7',
      '3c3f33','52523d','666143','7d7149','978652','b1a15e','cbb96e',
      '56546a','6a6177','7d7086','938399','a99aa8','b8aab2','cebec0','ddcec8','eaded0',
      '7a5442','9c6948','b78352','cd9a59','daa45f','ecb065','f6bb6b','ffd18b','ffdeaa','fff1d4',
    ],
  },
  s20:{
    id:'kiln-guardian-dragon',kind:20,seed:2001,
    sky:['#855b59','#b57c63','#433745'],bg:[75,58,64],
    far:[122,80,73],near:[78,57,64],
    palette:[
      '221f2d','2e2735','3a313f','463b4a','554654','615464','6e5f6f','7e6c78','8c7b85','a19398',
      '462a39','583745','663f4c','784c55','88565f','9b666d','ad7679','c08682','d3988e',
      '4b342f','654539','795343','8f614c','a77054','bb7c58','cd8b61','dea174','eab386','f7c99c',
      '524648','69574f','806a56','967c65','ab9076','bba084','d2b194','e9c9a4','f8e0bc',
      '402c36','563940','6d4849','855650','a36758','b47b64','c08b74',
      '9c4026','bf5727','d36826','e58029','f09634','ffa942','ffbc57','ffc96b','ffd783','ffe8a6',
    ],
  },
  s21:{
    id:'moon-weaver-spider',kind:21,seed:2101,
    sky:['#607392','#647998','#393e57'],bg:[64,74,96],
    far:[83,99,125],near:[52,61,86],
    palette:[
      '252a41','30374f','3c4661','475370','536180','627096','7181a5','8595b8','99a9c7','b0bfd6','c7d6e9',
      '33334b','434259','525167','5d5d75','6a6a81','7b7c90','8e8da1','a39faf','b8b5c2',
      '4d4b5b','615968','746b77','867b83','9b8c90','af9c9e','c1aea9','d7c7b6','e9d9bd','f3e6ce',
      '54738a','6b8d9f','7ca7b3','92bbc3','a9cfd6','b9dee1','d3e8e6','e7f0e9',
      '736f96','8a81ad','a296bf','b0a9ce','c3bbdc','d7cbed','eadef4','f5e7de',
      '907859','a38962','bb9d70','d1b389','e6c49c','f5d8ac',
    ],
  },
};
const TAU=2*Math.PI, W=1536, H=256;
const cap=x=>Math.max(0,Math.min(1,x));
const smooth=x=>{x=cap(x);return x*x*(3-2*x);};
const fromHex=h=>parseInt(h,16);

function spot(camera,radius,u,v) {
  const a=camera.yaw_deg*Math.PI/180,b=camera.pitch_deg*Math.PI/180;
  const back=[Math.sin(a)*Math.cos(b),Math.sin(b),Math.cos(a)*Math.cos(b)];
  const right=[Math.cos(a),0,-Math.sin(a)];
  const up=[-Math.sin(a)*Math.sin(b),Math.cos(b),-Math.cos(a)*Math.sin(b)];
  const eye=back.map((x,i)=>x*camera.distance+(i===1?camera.target_y:0));
  const tan=Math.tan(19*Math.PI/180), x=(2*u-1)*900/620*tan, y=(1-2*v)*tan;
  const dir=back.map((b,i)=>right[i]*x+up[i]*y-b);
  const k=dir[0]**2+dir[2]**2, uv=eye[0]*dir[0]+eye[2]*dir[2];
  const t=(Math.sqrt(uv*uv+k*(radius*radius-eye[0]**2-eye[2]**2))-uv)/k;
  const p=eye.map((e,i)=>e+t*dir[i]);
  return [Math.atan2(p[0],p[2]),p[1]];
}

function disc(camera,radius,span) {
  const [heading,height]=spot(camera,radius,.491,.244);
  const pixels=new Uint8Array(W*H*4);
  for(let x=0;x<W;x++) {
    const a=TAU*(x+.5)/W;
    const dx=radius*Math.atan2(Math.sin(a-heading),Math.cos(a-heading));
    if(Math.abs(dx)>23) continue;
    for(let j=0;j<H;j++) {
      const y=span[1]-(j+.5)/H*(span[1]-span[0]);
      const d=Math.hypot(dx,(y-height)*.95);
      const level=1-smooth((d-16.65)/1.9), rim=1-smooth((d-19.1)/3.3);
      const opacity=.94*level+.12*rim*(1-level);
      if(opacity<=0) continue;
      const k=(j*W+x)*4;
      pixels.set([247,Math.round(159+37*level),Math.round(102+11*level),Math.round(opacity*255)],k);
    }
  }
  return {id:'sun-behind-whale',radius,height:span,image:{width:W,height:H,pixels},opacity:1};
}

function terrain(id,radius,height,color,phase,kind,near) {
  const pixels=new Uint8Array(W*H*4);
  for(let x=0;x<W;x++) {
    const a=TAU*x/W;
    const pale=near?4:8;
    const crest=(near?.562:.608)+(kind===21?.045:.028)*
      (.51*Math.cos(a*5+phase)+.32*Math.sin(a*9+phase*.55)+.17*Math.cos(a*17-.8*phase));
    for(let j=0;j<H;j++) {
      const q=1-(j+.5)/H;
      const filled=smooth((crest-q+.004)*84)*smooth((q-.14)/.37);
      const fog=pale*Math.exp(-((q-crest+.072)**2)/.023);
      const k=(j*W+x)*4;
      pixels[k]=Math.round(color[0]+fog);
      pixels[k+1]=Math.round(color[1]+fog);
      pixels[k+2]=Math.round(color[2]+fog);
      pixels[k+3]=Math.round(255*filled*(near?.66:.61));
    }
  }
  return {id,radius,height,image:{width:W,height:H,pixels},opacity:1};
}

function scene(id,kit) {
  const look=LOOKS[id];
  const geometry=readModel(id,path.join(__dirname,'legendary-data',id));
  const {model}=geometry;
  return {
    id:look.id,name:model.name,seed:look.seed,
    build(seed) {
      const bands=[
        id==='s19'?disc(model.camera,174,[-171,81]):
          terrain('far-drift',139,[-260,166],look.far,1.27,look.kind,false),
        terrain('low-range',103,[-243,152],look.near,2.18,look.kind,true),
      ];
      const world=surfaceAssembly(kit,seed,look.palette.map(fromHex),geometry,{
        bg:look.bg,radius:14,detail:24,dither:.010,
        look:{pixel:true,pixelSize:2,native:true,splatCoverage:'continuous',
          horizonBands:{camera:{yaw:[-180,180],pitch:[-90,90]},bands}},
        skyEnvironment:{defaults:{zenith:look.sky[0],horizon:look.sky[1],ground:look.sky[2],sunStrength:0,daylight:.42}},
      });
      return animate(world,look.kind);
    },
  };
}

module.exports={scene};
