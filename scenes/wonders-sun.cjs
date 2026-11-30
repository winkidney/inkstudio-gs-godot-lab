'use strict';

// Pure scene time and geometry. The GPU implementation uses the same packed inputs,
// but does its own traversal and never consumes the reference renderer's outputs.
const TAU = 2 * Math.PI, D2R = Math.PI / 180;
const EPS = .002, LIMIT = 40;

function sunVector(spec, tick) {
  const part = ((tick % spec.period) + spec.period) % spec.period;
  const t = .5 * (1 - Math.cos(TAU * part / spec.period));
  const a = (spec.azimuth + spec.azimuth_sweep * t) * D2R;
  const h = (spec.altitude + spec.altitude_sweep * t) * D2R;
  return [Math.sin(a) * Math.cos(h), Math.sin(h), Math.cos(a) * Math.cos(h)];
}

function tracer(nodes, triangles, dir, limit = LIMIT) {
  const [lx, ly, lz] = dir;
  const inv = (n) => 1 / (Math.abs(n) < 1e-7 ? (n < 0 ? -1e-7 : 1e-7) : n);
  const ix = inv(lx), iy = inv(ly), iz = inv(lz), stack = new Int32Array(32);
  return function hits(x, y, z) {
    let sp = 1;
    stack[0] = 0;
    while (sp) {
      const q = stack[--sp] * 8;
      const ax = (nodes[q] - x) * ix, bx = (nodes[q + 4] - x) * ix;
      const ay = (nodes[q + 1] - y) * iy, by = (nodes[q + 5] - y) * iy;
      const az = (nodes[q + 2] - z) * iz, bz = (nodes[q + 6] - z) * iz;
      if (Math.min(Math.max(ax,bx),Math.max(ay,by),Math.max(az,bz),limit)
        < Math.max(Math.min(ax,bx),Math.min(ay,by),Math.min(az,bz),.0001)) continue;
      const first = nodes[q + 3], count = nodes[q + 7];
      if (first < 0) {
        stack[sp++] = count;
        stack[sp++] = -first - 1;
        continue;
      }
      for (let t = first * 12; t < (first + count) * 12; t += 12) {
        const a = triangles[t + 4], b = triangles[t + 5], c = triangles[t + 6];
        const d = triangles[t + 8], e = triangles[t + 9], f = triangles[t + 10];
        const px = ly * f - lz * e, py = lz * d - lx * f, pz = lx * e - ly * d;
        const det = a * px + b * py + c * pz;
        if (Math.abs(det) < 1e-8) continue;
        const sx = x - triangles[t], sy = y - triangles[t + 1], sz = z - triangles[t + 2];
        const u = (sx * px + sy * py + sz * pz) / det;
        if (u < 0 || u > 1) continue;
        const qx = sy * c - sz * b, qy = sz * a - sx * c, qz = sx * b - sy * a;
        const v = (lx * qx + ly * qy + lz * qz) / det;
        if (v < 0 || u + v > 1) continue;
        const distance = (d * qx + e * qy + f * qz) / det;
        if (distance > .0001 && distance <= limit) return true;
      }
    }
    return false;
  };
}

function relight(data, rows, nodes, triangles, spec, tick, sunOn = true) {
  const s = sunVector(spec, tick);
  const hits = tracer(nodes, triangles, s);
  for (let i = 0, o = 0; i < rows.length; i += 14, o += 16) {
    const x = rows[i], y = rows[i + 1], z = rows[i + 2];
    const nx = rows[i + 3], ny = rows[i + 4], nz = rows[i + 5];
    const sky = Math.max(0, ny);
    let lambert = Math.max(0, nx * s[0] + ny * s[1] + nz * s[2]);
    if (!sunOn || (lambert && hits(x + nx * EPS, y + ny * EPS, z + nz * EPS))) lambert = 0;
    const b = rows[i + 12] >>> 0;
    const r = Math.min(255, Math.round((b & 255) * (.49 + .13 * sky + .91 * lambert)));
    const g = Math.min(255, Math.round((b >>> 8 & 255) * (.47 + .13 * sky + .72 * lambert)));
    const k = Math.min(255, Math.round((b >>> 16 & 255) * (.56 + .13 * sky + .50 * lambert)));
    data[o + 7] = r + 256 * g + 65536 * k;
  }
}

module.exports = { sunVector, tracer, relight, EPS };
