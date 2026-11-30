'use strict';

// Three independently lit stages with solid foreground pieces to test effect occlusion.
const palette = [0x151e2b, 0x253342, 0x3c5060, 0x667a84, 0xa8b9b8,
  0x263a39, 0x3a5949, 0x64835d, 0xaabe72,
  0x492f30, 0x863f33, 0xcb5b37, 0xef8c42, 0xf6bc62, 0xffe8a3,
  0x244464, 0x366b8b, 0x54a2b2, 0x81cfcc, 0xdaeee7];

module.exports = ({ makeBuilder, makeSculpt, KIT: K }) => ({
  id: 'fx-courtyard', name: 'Effects courtyard', seed: 44,
  build(seed) {
    const B = makeBuilder(seed, palette), S = K.sculpt(makeSculpt(B));
    S.sun = K.V.norm([-.45, .82, .55]);
    S.amb = .48;
    S.sunK = .53;
    S.sky = .12;
    const stone = { r: [1, 2, 3, 4] }, dirt = { r: [0, 1, 2] }, hedge = { r: [5, 6, 7] };
    const warm = { r: [9, 10, 11, 12] }, frost = { r: [15, 16, 17, 18] };
    S.box([0, -.25, 0], [4.5, .24, 2.7], dirt, { rd: .21, res: .148 });
    for (let i = -7; i <= 7; i++) for (let j = -4; j <= 4; j++) {
      const varied = K.hash(i + 7, j + 4, seed);
      const tile = varied < .2 ? { r: [2, 3, 4] } : stone;
      S.box([i * .57, .015 + .024 * varied, j * .55], [.267, .055, .257], tile, { rd: .036, res: .108 });
    }
    for (const z of [-2.52, 2.52]) for (let i = -5; i <= 5; i++) {
      if (z > 0 && Math.abs(i) <= 2) continue;
      S.box([i * .79, .18, z], [.38, .17, .15], stone, { rd: .06, res: .10 });
    }

    const fire = [-2.6, .61, .5], flies = [.05, .97, -.9], nova = [2.6, .59, .55];
    for (const [kind, p, material] of [['campfire', fire, warm], ['fireflies', flies, hedge], ['frost-nova', nova, frost]]) {
      S.tube([p.map((v, i) => i === 1 ? .12 : v), p.map((v, i) => i === 1 ? .44 : v)], .76, .59, material, { res: .09 });
      // The two low uprights bracket the projected effect. The nearer one must hide some particles.
      for (const [dx, dz] of [[-.42, .66], [.42, -.66]]) {
        S.box([p[0] + dx, .43, p[2] + dz], [.13, .4, .13], stone, { rd: .045, res: .082 });
        S.box([p[0] + dx, .87, p[2] + dz], [.185, .06, .185], material, { rd: .030, res: .082 });
      }
      if (kind === 'fireflies') {
        for (let i = 0; i < 7; i++) {
          const a = i * 6.2831853 / 7;
          S.ball([p[0] + .53 * Math.cos(a), .52, p[2] + .53 * Math.sin(a)], [.24, .27, .24], hedge, { res: .095 });
        }
      }
    }
    for (const x of [-4.05, 4.05]) for (const z of [-2.14, 2.14]) {
      S.box([x, .58, z], [.19, .58, .19], stone, { rd: .052, res: .11 });
      S.box([x, 1.18, z], [.24, .09, .24], stone, { rd: .04, res: .088 });
    }
    S.bake();
    const world = B.finish({
      bg: [21, 30, 43], radius: 8, detail: 23, dither: .15,
      cam: { target: [0, .62, 0], dist: 15.7, yaw: .22, pitch: .48, ortho: true },
    });
    world.externalFx = [
      { id: 'fire/campfire', at: fire, width: 1.65 },
      { id: 'weather/fireflies', at: flies, width: 2.75 },
      { id: 'ice/frost-nova', at: nova, width: 2.35, trigger: true },
    ];
    return world;
  },
});
