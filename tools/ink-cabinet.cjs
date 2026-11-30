'use strict';
// Export the authored control points and rig topology, not the evaluated bone matrices.
function cabinetDefinition(world, rest) {
  const { pup, brain, face, owns } = world.lab.beast;
  const parts = pup.order.map(name => {
    const { parent, pivot, axis, base, height, first, skin } = pup.parts[name];
    return { name, parent, pivot, axis, base, height, first, cells: skin.cells };
  });
  if (world.anim.boned.length !== pup.splats || pup.count > 64)
    throw new Error('Unsupported Cabinet bone layout');
  const tail = pup.parts.tail.maps[0].rest;
  const head = pup.parts.head.pivot;
  // Ink K.pick sweeps the complete original solid row order in stage.D. GPU-carried rows retain
  // their authored centres in stage.D. Transparent glass, fog and the smoke pool are excluded.
  const pick = [];
  for (let i = 0; i < world.count; i++) {
    const off = i * 16;
    if (rest[off + 3] < 1 || rest[off + 1] < -50) continue;
    pick.push(i, rest[off], rest[off + 1], rest[off + 2], Number(owns(i)));
  }
  return {
    program: { parts, boneCount: pup.count, layers: brain.definition.layers, face: face.def, tail,
      faceAnchor: [head[0] - .25, 2.02, head[2] + .2], pickCount: pick.length / 5 },
    pick: Float32Array.from(pick),
  };
}

module.exports = { cabinetDefinition };
