'use strict';

// Rebuild the GPU receiver atlases from frozen C01 surfaces and aperture rays.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { createHash } = require('node:crypto');
const { gunzipSync, gzipSync } = require('node:zlib');
const root = path.resolve(__dirname, '..');
const from = name => path.join(root, name);
const out = path.resolve(process.argv[3] ?? from('godot/moon'));
const { geometry } = require(from('tools/build_moon_fireworks_light.cjs'));
const { tracer } = require(from('scenes/wonders-sun.cjs'));
const { cad, wet, spec } = require(from('scenes/moon-court-state.cjs'));
const bytes = fs.readFileSync(from('docs/design/moon-court/c01/data/c01-mesh-data.json'));
const data = JSON.parse(bytes), model = require(from('scenes/moon-court-data/model.json'));
const native = fs.readFileSync(process.argv[2] ?? from('godot/assets/s15/native.bin'));
const sha = b => createHash('sha256').update(b).digest('hex');
const V = ([x,y,z]) => [x*.001, z*.001, -y*.001];
const add = (a,b,k=1) => a.map((v,i)=>v+b[i]*k);
const dot = (a,b) => a[0]*b[0]+a[1]*b[1]+a[2]*b[2];
const unit = p => { const l=Math.hypot(...p);return p.map(x=>x/l); };
const D = Math.PI/180;
const scalar = (x,lo=0,hi=1) => Math.max(lo,Math.min(x,hi));
const pose = (u,n,y) => [u*S[0]+n*N[0],y,u*S[2]+n*N[2]];
const a = -cad.hall.angle_deg * D, S = [Math.cos(a),0,Math.sin(a)], N = [-Math.sin(a),0,Math.cos(a)];
const bounds = (mesh,axis) => {
  const v=mesh.v.map(p=>dot(V(p),axis));
  return [Math.min(...v),Math.max(...v)];
};
const find = name => data.meshes.find(m=>m.name===name);
const hit = (G,d,p,max) => tracer(G.nodes,G.triangles,d,max)(...p);
const geo = geometry(data.meshes.filter(m=>m.name!=='amber_diffuser'));
const blocks = data.meshes.filter(m=>/^front_panel|^lattice_/.test(m.name));
const lenses=[];
assert.equal(sha(bytes),model.cad_sha256);
for (let i=0;i<4;i++) {
  const panel = find('front_panel_'+i);
  const y = bounds(panel,[0,1,0]), u=bounds(panel,S), d=bounds(panel,N), plane=d[1]+.014;
  const np = geometry([panel]);
  const rods = blocks.filter(m=>m.name.startsWith('lattice_vertical_'+i+'_')).map(m=>bounds(m,S)).sort((a,b)=>a[0]-b[0]);
  const shelves = blocks.filter(m=>m.name.startsWith('lattice_horizontal_'+i+'_')).map(m=>bounds(m,[0,1,0])).sort((a,b)=>a[0]-b[0]);
  function gaps(limits, bars, inset) {
    const a=[limits[0]+inset,...bars.flat(),limits[1]-inset], v=[];
    for(let k=0;k+1<a.length;k+=2) if(a[k+1]-a[k]>.04) v.push([a[k],a[k+1]]);
    return v;
  }
  const clear_u=gaps(u,rods,.018), clear_y=gaps(y,shelves,.032);
  const apertures=clear_u.flatMap(k=>clear_y.map(l=>[...k,...l]));
  let hits=0, gapHits=0, gapSamples=0;
  const cuts=tracer(np.nodes,np.triangles,N,1.22);
  for(let j=0;j<29;j++) for(let k=0;k<43;k++) {
    const tx=u[0]+(u[1]-u[0])*(j+.5)/29, ty=y[0]+(y[1]-y[0])*(k+.5)/43;
    const found=cuts(...pose(tx,d[0]-.56,ty));
    if (found) hits++;
    if (apertures.some(([a,b,c,e])=>tx>a&&tx<b&&ty>c&&ty<e)) {
      gapSamples++;
      if(found) gapHits++;
    }
  }
  assert.equal(hits,29*43);
  assert.equal(gapHits,gapSamples);
  lenses.push({name:panel.name, material:panel.color, y, u, depth:d, plane, size_m:[u[1]-u[0],y[1]-y[0],d[1]-d[0]],
    axis:S, normal:N, center:pose((u[0]+u[1])*.5,plane,(y[0]+y[1])*.5), source:pose((u[0]+u[1])*.5,plane-.72,2.795),
    rectangles:apertures, normal_rays:1247, backing_hits:hits, gap_samples:gapSamples, backing_hits_through_bar_gaps:gapHits,
    faces:panel.f.length, vertices:panel.v.length});
}
const MOON_START = [-7.8101896589982465,1.3,-9.025430760978827];
const MOON_END = [-8.429264769192438,2.9499999999999997,-8.638589698088587];
const VECTOR_ORIGIN = [0,.75,-1];
const moonSeeds = [MOON_START,add(MOON_START,add(MOON_END,MOON_START,-1),.5),MOON_END];
const directKeys = moonSeeds.map(p=>unit(add(p,VECTOR_ORIGIN,-1)));
const outDir = out;
fs.mkdirSync(outDir,{recursive:true});
assert.equal(model.splat_rows,230174);
assert.equal(native.length,223064*17*4);
const sample = gunzipSync(fs.readFileSync(from('scenes/moon-court-data/static-surfaces.f32.gz')));
assert.equal(sha(sample),model.surface_sha256);
const moonRays=directKeys.map(d=>tracer(geo.nodes,geo.triangles,d,32));
const banks=lenses.map(L=>{
  const mid = (L.u[0]+L.u[1])*.5;
  return [-1,1].map(side=>{
    const valid=L.rectangles.filter(([a,b,c,d])=>Math.sign((a+b)*.5-mid)===side && c>1.43&&d<2.91);
    // Three calibrated source heights and both columns of this half of the old pane.
    const take=valid.filter((v,i)=>i%2===0).slice(0,6);
    return {u:mid+.102*side,points:take.map(([a,b,c,d])=>pose((a+b)*.5,L.plane+.058,(c+d)*.5))};
  });
});
for(const L of banks)for(const V of L)assert.ok(V.points.length>=4);
function directIrradiance(L,V,p,n) {
  let terms=0;
  for (const e of V.points) {
    const delta=add(e,p,-1), distance=Math.hypot(...delta);
    if(distance<.067||distance>7.6)continue;
    const dl=delta.map(v=>v/distance);
    const faced=dot(n,dl), normal=-dot(N,dl);
    if(faced<.020||normal<.015)continue;
    if(hit(geo,dl,p,distance-.045))continue;
    const s = (0.45+0.55*Math.sqrt(faced)) * (.23+.77*Math.sqrt(normal));
    terms+=s/(1+(distance/4.4)**2)*scalar((7.65-distance)/1.47);
  }
  return terms/V.points.length;
}
function gobo(L,V,p,n) {
  let flux=0;
  const h=dot(p,N)-L.plane;
  if(h<.045||h>3.25)return flux;
  for (const sourceY of [1.54,2.12,2.81]) {
    // The low virtual source reaches the old underside; the higher one
    // casts through the same physical gap coordinates onto sill/water.
    const k=h/(h+.70), a=dot(p,S)*(1-k)+V.u*k, y=p[1]*(1-k)+sourceY*k;
    if(!L.rectangles.some(([x,z,lo,hi])=>a>x&&a<z&&y>lo&&y<hi))continue;
    const E=pose(a,L.plane+.032,y), dl=add(E,p,-1), d=Math.hypot(...dl), ray=unit(dl);
    const f=dot(ray,n);
    if(f<.018||hit(geo,ray,p,d-.036))continue;
    flux+=(.48+.52*Math.sqrt(f))/(1+(d/2.15)**2);
  }
  return Math.min(1,flux*.47);
}
const raw=Buffer.alloc(223064*11);
const counts=Array.from({length:11},()=>({}));
const paperRows=Array.from({length:4},()=>[]);
let nativeRows=0;
for(let k=0;k<model.splat_rows;k++){
  const off=k*model.stride*4, part = model.parts[sample.readFloatLE(off + 13*4)];
  if(part.group==='P11')continue;
  const p = [0,1,2].map(i=>sample.readFloatLE(off+i*4)), n = [3,4,5].map(i=>sample.readFloatLE(off+i*4));
  assert.equal(p.every((v,i)=>v===native.readFloatLE((nativeRows*17+i)*4)),true);
  const k0=nativeRows++*11;
  const base=add(p,n,.020);
  if(/^front_panel_[0-3]$/.test(part.source) && dot(n,N)>.52){
    const leaf=Number(part.source.at(-1));
    paperRows[leaf].push(nativeRows-1);
  }
  const protectColor=part.group==='P12'||(/^front_panel|lattice_/.test(part.source));
  if(protectColor)continue;
  for(let key=0;key<3;key++){
    const face=dot(n,directKeys[key]);
    if(face<.03||moonRays[key](...base))continue;
    const value=Math.round(scalar(.32*Math.sqrt(face)+.65*face)*255);
    raw[k0+key]=value;
    counts[key][part.group]=(counts[key][part.group]??0)+1;
  }
  // The scene should read from the window and genuine underside response,
  // not from turning the adjoining west-corridor roof tiles into emitters.
  if(part.group==='P09' && (!/^(hall_)/.test(part.source)||n[1]>.08))continue;
  for(let j=0;j<4;j++) {
    const L=lenses[j], front=dot(base,N)-L.plane;
    if(front<.034||front>7.6||Math.abs(dot(add(base,L.center,-1),S))>5.2)continue;
    for(let side=0;side<2;side++){
      const V=banks[j][side];
      const d=directIrradiance(L,V,base,n), key=gobo(L,V,base,n);
      if(!d&&!key)continue;
      const design=part.group==='P10' ? .66 : part.group==='P03' ? .80 : part.group==='P01' ? .91 : 1.0;
      const exposure=scalar((Math.pow(d,.57)*.85+key*.62)*design);
      const at=3+side*4+j;
      raw[k0+at]=Math.round(exposure*255);
      counts[at][part.group]=(counts[at][part.group]??0)+1;
    }
  }
}
assert.equal(nativeRows,223064-690);
assert.ok(paperRows.every(row=>row.length>100),paperRows.map(row=>row.length));
const cells=160, water = [Buffer.alloc(cells*cells*4),Buffer.alloc(cells*cells*4)];
const wetGobo=[Array(4).fill(0),Array(4).fill(0)], wetArea=[Array(4).fill(0),Array(4).fill(0)];
for(let z=0;z<cells;z++)for(let x=0;x<cells;x++){
  const p=[(x+.5)*13/cells-6.5,.657,(z+.5)*13/cells-6.5], n=[0,1,0];
  if(!wet(spec,p[0],p[2]))continue;
  lenses.forEach((L,j)=>{
    const h=dot(p,N)-L.plane;
    if(h<.07||h>6.15)return;
    for(let side=0;side<2;side++){
      const V=banks[j][side];
      const d=directIrradiance(L,V,p,n), g=gobo(L,V,p,n);
      const w=scalar(.74*Math.pow(d,.64)+.81*g);
      if(d>0)wetArea[side][j]++;
      if(g>0)wetGobo[side][j]++;
      water[side][(z*cells+x)*4+j]=Math.round(w*255);
    }
  });
}
const width = 512, rowHeight = Math.ceil(223064 / width), layerStride = width*rowHeight*4;
const atlas = Buffer.alloc(3*layerStride);
for (let i = 0; i < 223064; i++) {
  const r=i*11, t=i*4, a=t+layerStride, b=a+layerStride;
  raw.copy(atlas,t,r,r+3);
  raw.copy(atlas,a,r+3,r+7);
  raw.copy(atlas,b,r+7,r+11);
  if (atlas.readUInt32LE(a) || atlas.readUInt32LE(b)) atlas[t+3]=1;
}
paperRows.forEach((rows,i)=>rows.forEach(r=>{ atlas[r*4+3]=i+2; }));
const wetAtlas=Buffer.concat(water);
const packed = [
  { file:'hall-surfaces.rgba.gz', bytes:atlas, width, height:rowHeight*3 },
  { file:'hall-wet.rgba.gz', bytes:wetAtlas, width:cells, height:cells*2 },
];
const textures = packed.map(({file,bytes,width,height})=>{
  const zipped=gzipSync(bytes,{level:9});
  fs.writeFileSync(path.join(outDir,file),zipped);
  return {file,width,height,bytes:bytes.length,sha256:sha(bytes),gzip_sha256:sha(zipped)};
});
const {plane}=lenses[0];
const manifest = {
  schema:1, design:model.design, native_rows:223064, width, row_height:rowHeight, textures,
  cad_sha256:sha(bytes), native_sha256:sha(native), surface_sha256:sha(sample),
  atlas_layout:['RGB cold moon phases; A 0 unlit, 1 receiver, 2..5 original facing paper',
    'RGBA four warm lanes left lobe','RGBA four warm lanes right lobe'],
  wet_layout:'4 separate windows, 160x160 per lobe, left over right, world xz -6.5..+6.5 in metres',
  wall_axis:S, wall_normal:N, plane, panel_centers:lenses.map(L=>dot(L.center,S)),
  moon_path:[MOON_START,MOON_END], moon_shade_rays:directKeys,
  front_paper_native_rows:paperRows.map(rows=>rows.length),
  warm_samples_each_lobe:banks.map(k=>k.map(l=>l.points.length)),
  receiver_row_counts:counts, wet_area_cells:wetArea, wet_gobo_cells:wetGobo,
};
fs.writeFileSync(path.join(outDir,'hall-light.json'),JSON.stringify(manifest,null,2)+'\n');
console.log('Moon hall: 223064 verified native rows; warm/paper/wet atlases built from '+manifest.cad_sha256);
