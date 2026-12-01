'use strict';

// Pure scene time and geometry. The GPU implementation uses the same packed inputs,
// but does its own traversal and never consumes the reference renderer's outputs.
const TAU = 2 * Math.PI, D2R = Math.PI / 180;
const EPS = .002, LIMIT = 40;

function sunVector(spec, tick) {
  const part = ((tick % spec.period) + spec.period) % spec.period;
  const t = .5 * (1 - Math.cos(TAU * part / spec.period));
  return vector(spec.azimuth + spec.azimuth_sweep * t, spec.altitude + spec.altitude_sweep * t);
}

function vector(azimuth, altitude) {
  const a = azimuth * D2R, h = altitude * D2R;
  return [Math.sin(a) * Math.cos(h), Math.sin(h), Math.cos(a) * Math.cos(h)];
}

function directorSample(path, minutes) {
  const at = Math.max(0, Math.min(path.angles.length - 1, minutes / path.step_minutes));
  const k = Math.floor(at), f = at - k;
  const [a,h] = path.angles[k], [b,j] = path.angles[Math.min(k + 1, path.angles.length - 1)];
  const height = h + (j - h) * f;
  const light = Math.max(0, Math.min(1, height / path.full_sun_altitude_deg));
  return {direction: vector(a + (b - a) * f, height), strength: light * light * (3 - 2 * light)};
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

function relight(data, rows, nodes, triangles, spec, tick, sunOn = true, directorMinutes = -1) {
  const sample = spec.director_path && directorMinutes >= 0
    ? directorSample(spec.director_path, directorMinutes)
    : {direction: sunVector(spec, tick), strength: 1};
  const {direction: s, strength} = sample;
  const fill = spec.ambient_scale ?? 1;
  const hits = sunOn && strength > 0 ? tracer(nodes, triangles, s) : null;
  for (let i = 0, o = 0; i < rows.length; i += 14, o += 16) {
    const x = rows[i], y = rows[i + 1], z = rows[i + 2];
    const nx = rows[i + 3], ny = rows[i + 4], nz = rows[i + 5];
    const sky = Math.max(0, ny);
    let lambert = Math.max(0, nx * s[0] + ny * s[1] + nz * s[2]);
    if (!hits || (lambert && hits(x + nx * EPS, y + ny * EPS, z + nz * EPS))) lambert = 0;
    lambert *= strength;
    const b = rows[i + 12] >>> 0;
    const r = Math.min(255, Math.round((b & 255) * ((.49 + .13 * sky) * fill + .91 * lambert)));
    const g = Math.min(255, Math.round((b >>> 8 & 255) * ((.47 + .13 * sky) * fill + .72 * lambert)));
    const k = Math.min(255, Math.round((b >>> 16 & 255) * ((.56 + .13 * sky) * fill + .50 * lambert)));
    data[o + 7] = r + 256 * g + 65536 * k;
  }
}

module.exports = { sunVector, directorSample, tracer, relight, EPS };
