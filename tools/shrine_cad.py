#!/usr/bin/env python3
"""Publish audited millimetre-space CAD for Rock & Sakura r01 before model authoring."""
import argparse
from pathlib import Path

from shrine_geometry import PALETTE, shrine
from shrine_spec import APPROVED_SHA, SCENE
from wonders_cad import build_design

ROOT = Path(__file__).resolve().parents[1]
WORK = ROOT/'records/rock-sakura-shrine'
CONCEPTS = ROOT/'docs/design/rock-sakura-shrine/concepts/r01'

if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', type=Path, default=WORK/'cad')
    args = parser.parse_args()
    build_design(SCENE, shrine(), args.out, CONCEPTS, APPROVED_SHA, PALETTE)
