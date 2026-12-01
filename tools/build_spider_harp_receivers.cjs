'use strict';
const fs = require('node:fs');
const { gzipSync } = require('node:zlib');
const path = require('node:path');
const root = path.resolve(__dirname, '..');
const {tracer} = require(path.join(root,'scenes','wonders-sun.cjs'));
const {createHash} = require('node:crypto');
const out = process.argv[2] || path.join(root,'godot','legendary');
const dir = path.join(root,'godot','assets','s21');
fs.mkdirSync(out,{recursive:true});
function floats(name) {
  const bytes = fs.readFileSync(path.join(dir, name));
  return new Float32Array(bytes.buffer, bytes.byteOffset, bytes.byteLength / 4);
}
const model = JSON.parse(fs.readFileSync(path.join(root,'scenes','legendary-data','s21','model.json')));
const rowCount = model.rows;
const packed = floats('sun-surfaces.bin');
const nodes = floats('sun-bvh.bin');
const tri = floats('sun-triangles.bin');
if (packed.length !== rowCount*8 || nodes.length !== model.nodes*8 || tri.length !== model.triangles*12) {
  throw new Error('s21 needs the original CAD-aligned Native and solar tables');
}
const native = fs.readFileSync(path.join(dir,'native.bin'));
if (native.length !== rowCount*17*4) throw new Error('s21 Native row count has changed');
const width = 512, height = Math.ceil(rowCount / width);
const data = new Uint8Array(width * height * 4 * 4);
const count = Array(14).fill(0);
const sources = [];
for (let bank = 0; bank < 2; ++bank) {
  const span = [3.92, 4.20][bank];
  const sag = [0.81, 1.03][bank];
  const yy = [2.99, 3.69][bank], zz = [0.69, -0.59][bank];
  for (let i = 0; i < 7; ++i) {
    const u = -0.90 + i * 0.30;
    sources.push([span*u, yy - sag*(1-u*u) - 0.12, zz - 0.11*Math.sin(theta(u)) + 0.03]);
  }
}
function theta(u) { return Math.PI*u; }
for (const part of model.parts) {
  if (!(part.role === 'platform' || part.role === 'rock' || part.role === 'spider_body' ||
      (part.role === 'spider_leg' && part.object !== 'P12'))) continue;
  for (let row=part.row; row<part.row+part.rows; ++row) {
    const k = row*8;
    const x=packed[k], y=packed[k+1], z=packed[k+2];
    const nx=packed[k+4], ny=packed[k+5], nz=packed[k+6];
    for (let j=0;j<sources.length;++j) {
      const [sx,sy,sz]=sources[j];
      const d=Math.hypot(sx-x,sy-y,sz-z);
      if (d >= 4.30 || d <= 0.02) continue;
      const rx=(sx-x)/d, ry=(sy-y)/d, rz=(sz-z)/d;
      const lambert=nx*rx+ny*ry+nz*rz;
      if (lambert <= 0.03) continue;
      const exposed = !tracer(nodes,tri,[rx,ry,rz],d-0.018)(x+0.005*nx,y+0.005*ny,z+0.005*nz);
      if (!exposed) continue;
      const w = Math.pow(1 - d/4.30, 1.22) * (0.24 + 0.76*lambert);
      const a = Math.max(0,Math.min(255,Math.round(w*255)));
      data[(Math.floor(j/4)*width*height + row)*4+j%4] = a;
      if (a>0) count[j]++;
    }
  }
}
fs.writeFileSync(path.join(out,'spider_harp_receivers.rgba.gz'), gzipSync(data,{level:9}));
fs.writeFileSync(path.join(out,'spider_harp_receivers.json'), JSON.stringify({
  schema:1, width,height,rows:rowCount,sources,visible_rows:count,scene_geometry_sha256:model.geometry_sha256,
  native_sha256:createHash('sha256').update(native).digest('hex'),
  sha256:createHash('sha256').update(data).digest('hex')
},null,2)+'\n');
console.log('true CAD receiver atlas',width,height, count);
