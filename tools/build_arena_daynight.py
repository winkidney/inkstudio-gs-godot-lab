#!/usr/bin/env python3
"""Rebuild the W01 torch receiver field and ignition tracks from the approved CAD."""

import argparse
import gzip
from hashlib import sha256
import json
import math
from pathlib import Path
import random

import numpy as np
from PIL import Image

from build_linked_wonder_responses import ROOT, Wonder


FPS = 60
TEXEL = .034
GRAVITY = 7.8
KEYS = [[0, -55.0, 22.0, 1.0], [64, -43.0, 16.0, 1.0],
        [102, -37.0, 10.0, .88], [142, -32.0, 1.6, .59], [150, -31.0, -.6, .54]]
# Y-up CAD supports, left sand edge through to the right stair.
POSITIONS = [(198, 148, 'P02-001'), (236, 170, 'P02-001'),
             (287, 192, 'P07-038'), (328, 214, 'P08-005')]
PROP = 'godot/addons/pixelfx_particles/fx/fire/torch/prop.png'
SOURCE = 'godot/addons/pixelfx_particles/fx/fire/torch.tscn'


def digest(data):
    return sha256(data).hexdigest()


def ignition(wonder, emitter, index, take):
    """Sweep each seed's short arc through solid CAD. Keep only free samples."""
    rng = random.Random(take)
    tracks = []
    for j in range(11):
        delay = j % 4
        ttl = 13 + rng.randrange(8)
        angle = j * 2.399963 + 1.6 * index + rng.uniform(-.18, .18)
        speed = rng.uniform(1.05, 2.7)
        velocity = np.array([math.cos(angle) * speed, rng.uniform(3.4, 5.3), math.sin(angle) * speed])
        # Start just inside the fire, not on either side of the standing prop.
        p = emitter + np.array([.045 * math.cos(angle), .065, .045 * math.sin(angle)])
        xyz = []
        for frame in range(ttl):
            age = (frame + 1) / FPS
            q = emitter + velocity * age + np.array([.045 * math.cos(angle), .065 - .5 * GRAVITY * age**2,
                                                     .045 * math.sin(angle)])
            if wonder.trace(p, q) is not None:
                break
            xyz.extend(np.round(q, 6).tolist())
            p = q
        if len(xyz) >= 6:
            width = round(rng.uniform(.048, .084) * (1.18 if j < 2 else 1.0), 6)
            color = [0xFFF0B8, 0xFFD674, 0xFFAD4F, 0xF29949][j % 4]
            tracks.append([delay, width, color, xyz])
    if len(tracks) < 8:
        raise ValueError('Ignition sparks blocked by CAD at torch %d' % (index + 1))
    return tracks


def build(cad, dest):
    wonder = Wonder('arena_lightning', cad)
    catalog = json.loads((ROOT / 'docs/third-party/pixelfx-godot-catalog.json').read_text())
    for name in (PROP, SOURCE):
        if digest((ROOT / name).read_bytes()) != catalog['sha256'][name]:
            raise ValueError('PixelFX torch source does not match the pinned pack')
    with Image.open(ROOT / PROP) as prop:
        bounds = prop.convert('RGBA').getchannel('A').getbbox()
    # The preserved PixelFX pivot is texture pixel [36,94]. Use the first
    # transparent row below the real bottom as the CAD contact in the board.
    foot_pixel = bounds[3] - 1
    eligible = np.isin(wonder.by_obj, ('P02', 'P03', 'P04', 'P07', 'P08')) & (wonder.p[:, 1] < 3.15)
    records, weights = [], []
    for index, (bearing, cue, part) in enumerate(POSITIONS):
        angle = math.radians(bearing)
        x, z = 3.4 * math.cos(angle) * 1.2, 3.4 * math.sin(angle)
        below = wonder.trace(np.array([x, 3.05, z]), np.array([x, .05, z]))
        if below is None or below['part'] != part:
            raise ValueError('Unexpected CAD support beneath torch %d' % (index + 1))
        foot = below['point']
        pivot = foot + np.array([0., .022 + (foot_pixel - 94) * TEXEL, 0.])
        emitter = pivot + np.array([0., 17. * TEXEL, 0.])
        if wonder.trace(emitter, emitter + [0., .15, 0.]) is not None:
            raise ValueError('CAD intersects the torch flame at %s' % part)
        fill = wonder.light(emitter, eligible, inner=.68, outer=2.93, gamma=.55)
        weights.append(fill)
        take = 1601 + index * 19
        records.append({'cue': cue, 'take': take, 'part': part, 'support': foot.round(6).tolist(),
                        'pivot': pivot.round(6).tolist(), 'emitter': emitter.round(6).tolist(),
                        'reaching_rows': int((fill > 0).sum()), 'sparks': ignition(wonder, emitter, index, take)})
    field = np.rint(np.clip(np.column_stack(weights), 0, 1) * 255).astype(np.uint8).tobytes()
    info = {'schema': 1, 'fps': FPS, 'frames': 348, 'rows': wonder.rows, 'cad_sha256': wonder.cad_sha,
            'native_sha256': wonder.native_sha, 'receiver_sha256': digest(field),
            'pixelfx_commit': catalog['git_commit'], 'torch_scene_sha256': catalog['sha256'][SOURCE],
            'world_texel': TEXEL, 'linear_sun_keys': KEYS, 'torches': records}
    dest.mkdir(parents=True, exist_ok=True)
    (dest / 'arena_daynight_masks.rgba.gz').write_bytes(gzip.compress(field, compresslevel=9, mtime=0))
    # Keep each XYZ track on one line so hand-review can see one spark at a time.
    encoded = json.dumps(info, indent=2)
    import re
    encoded = re.sub(r'\[\n\s*(-?[\d.]+(?:,\n\s*-?[\d.]+)*)\n\s*\]',
                     lambda m: '[' + ', '.join(part.strip() for part in m[1].split(',')) + ']', encoded)
    (dest / 'arena_daynight_setup.json').write_text(encoded + '\n')
    print('%d rows · %d bytes · %s' % (wonder.rows, len(field), info['receiver_sha256']))
    for torch in records:
        print(torch['cue'], torch['part'], torch['emitter'], torch['reaching_rows'], len(torch['sparks']))


if __name__ == '__main__':
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('--cad', type=Path, help='W01-A01 mesh.json or the CAD archive')
    cli.add_argument('--out', type=Path, default=ROOT / 'godot/wonders')
    args = cli.parse_args()
    build(args.cad, args.out)
