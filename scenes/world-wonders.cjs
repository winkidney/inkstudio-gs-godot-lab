'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { gunzipSync } = require('node:zlib');
const { createHash } = require('node:crypto');
const { relight } = require('./wonders-sun.cjs');

const PALETTE = [
  0x211e32,0x28273a,0x312c40,0x393446,0x403750,0x4a4054,0x514760,0x615168,0x70596f,0x886478,
  0x252c37,0x2e3747,0x354351,0x40525c,0x485a63,0x52636b,0x5e7176,0x738284,0x879195,
  0x4e413e,0x5d4a45,0x6a5148,0x79594e,0x89614f,0x9c7058,0xa97c60,0xb98764,0xca936a,0xd39a71,
  0xe0a576,0xe8af7e,0xf3be88,0xf5cc9c,0xf8d5a8,0xffe2b5,
  0x5b5053,0x695c57,0x76665a,0x847361,0x907f69,0x9d8a72,0xab977d,0xb9a588,0xcdb394,0xdabc97,
  0x534d38,0x645940,0x706643,0x7c7048,0x8b7949,0x9a874e,0xae9857,0xbda463,
  0x9b6b72,0xb37e7e,0xc88878,0xde9379,0xe9a281,0xeeb28b,
];

function readModel(id, dir = path.join(__dirname,'world-wonders-data',id)) {
  const model = JSON.parse(fs.readFileSync(path.join(dir,'model.json'), 'utf8'));
  if (model.schema !== 1 || model.stride !== 14 || model.scene !== id || model.depth >= 31 ||
      model.sun.period !== 240 || model.sun.hz !== 30 ||
      model.parts.reduce((a,p) => {
        if (p.row !== a || p.rows < 1) throw new Error('invalid CAD-to-splat row range');
        return a + p.rows;
      }, 0) !== model.rows) throw new Error('invalid wonder model: ' + id);
  function table(name, size, sha) {
    const bytes = gunzipSync(fs.readFileSync(path.join(dir,name + '.f32.gz')));
    if (bytes.length !== size * 4 || createHash('sha256').update(bytes).digest('hex') !== sha)
      throw new Error(id + ': invalid ' + name + ' hash or size');
    return new Float32Array(bytes.buffer, bytes.byteOffset, size);
  }
  return {
    model, surface:table('surface',model.rows*14,model.surface_sha256),
    nodes:table('bvh',model.nodes*8,model.bvh_sha256),
    triangles:table('triangles',model.triangles*12,model.triangle_sha256),
  };
}

function ridge(name, radius, height, color, phase, amplitude) {
  const w = 768, h = 128, pixels = new Uint8Array(w * h * 4);
  for (let x = 0; x < w; x++) {
    const q = x / w * 2 * Math.PI;
    let crown = .592 + amplitude * (Math.sin(q * 5 + phase) * .48 +
      Math.sin(q * 9 - phase) * .30 + Math.cos(q * 13 + .2) * .17);
    for (let j = 0; j < h; j++) {
      const z = 1 - j / (h - 1);
      const opacity = Math.max(0, Math.min(1, (crown - z) * 135 + .55));
      const fog = Math.round(6 * Math.exp(-((z - crown + .09) ** 2) / .017));
      pixels.set([color[0] + fog,color[1] + fog,color[2] + fog, Math.round(opacity * 241)], (j*w+x)*4);
    }
  }
  return { id:name,radius,height,image:{width:w,height:h,pixels},opacity:1 };
}

function surfaceAssembly(kit, seed, palette, geometry, presentation, appendRows) {
  const { model, surface, nodes, triangles } = geometry;
  const B = kit.makeBuilder(seed,palette,{ initialCapacity:model.rows });
  for (const part of model.parts) {
    const first = B.count();
    for (let j=part.row;j<part.row+part.rows;j++) {
      const k=j*14, rgb=surface[k+12]>>>0;
      B.dab(surface[k],surface[k+1],surface[k+2],surface.subarray(k+3,k+6),surface.subarray(k+6,k+9),
        surface[k+9],surface[k+10],surface[k+11],[rgb&255,rgb>>>8&255,rgb>>>16&255],2.70);
    }
    B.describeSplats(first,B.count(),{object:part.id,material:part.material});
  }
  if (B.count() !== model.rows) throw new Error('CAD surface rows must be one-to-one');
  appendRows?.(B);
  const cam = model.camera, rad = Math.PI/180;
  const world = B.finish({
    cam:{target:[0,cam.target_y,0],dist:cam.distance,yaw:cam.yaw_deg*rad,pitch:cam.pitch_deg*rad,
        ortho:true,fov:2*Math.atan(cam.size/(2*cam.distance)),sway:0},
    ...presentation,
  });
  const fixed = model.sun.azimuth_sweep === 0 && model.sun.altitude_sweep === 0;
  let prev = -1;
  const draw = (tick, enabled=true, minutes=-1) =>
    relight(world.data,surface,nodes,triangles,model.sun,tick,enabled,minutes);
  world.wonderSun = {model,surface,nodes,triangles,draw};
  world.anim = {update(_dt,t) {
    const tick = fixed ? 0 : Math.round(t * model.sun.hz) % model.sun.period;
    if (prev !== tick) { draw(tick); prev=tick; }
  }};
  world.anim.update(0,0);
  return world;
}

function exactScene(id, kit) {
  const geometry = readModel(id);
  const { model } = geometry;
  const rome = id === 's16';
  return {
    id:rome ? 'rome-colosseum' : 'kukulcan', name:model.name, seed:rome ? 1601 : 1701,
    build(seed) {
      const bg = rome ? [73,57,82] : [49,63,77];
      return surfaceAssembly(kit,seed,PALETTE,geometry,{
        bg, radius:11.4, detail:24, dither:0.012,
        look:{pixel:true,native:true,splatCoverage:'continuous',horizonBands:{
          camera:{yaw:[-180,180],pitch:[-90,90]},
          bands:rome ? [ridge('rome-far',123,[-280,194],[102,77,110],.95,.028),
                        ridge('rome-near',94,[-235,157],[60,48,75],.15,.024)]
             : [ridge('yucatan-far',123,[-280,189],[76,93,105],1.71,.025),
                ridge('yucatan-near',94,[-235,153],[39,57,66],.75,.022)],
        }},
        skyEnvironment:{defaults:{zenith:rome?'#7c688b':'#827687',horizon:rome?'#ba807a':'#cd9a80',
          ground:rome?'#352c42':'#283949',sunStrength:0,daylight:.22}},
      });
    },
  };
}

module.exports = { exactScene, readModel, surfaceAssembly };
