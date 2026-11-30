#!/usr/bin/env bash
# Drive real XTest events only inside a fresh Xvfb display.
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(realpath -m "${1:?usage: bash tests/check_cabinet_mouse.sh <output dir>}")
mkdir -p "$out"
vfy=$(mktemp -d /tmp/ink-cabinet-mouse.XXXXXX)
export XDG_DATA_HOME="$vfy/data" XDG_CONFIG_HOME="$vfy/config" XDG_CACHE_HOME="$vfy/cache"

xvfb-run -a -s '-screen 0 1280x900x24' bash -s -- "$out" <<'SH'
set -euo pipefail
godot --display-driver x11 --audio-driver Dummy --path godot -- --only s10 --still --trace-pokes >"$1/mouse.log" 2>&1 &
app=$!
trap 'kill "$app" 2>/dev/null || true; wait "$app" 2>/dev/null || true' EXIT
python3 -I -B tests/xtest_cabinet_taps.py
SH

python3 -I -B - "$out/mouse.log" <<'PY'
import json
import sys
from pathlib import Path

rows = [json.loads(line[5:]) for line in Path(sys.argv[1]).read_text().splitlines() if line.startswith("poke ")]
got = [r["hit"]["role"] if r["hit"] else "miss" for r in rows]
if got != ["miss", "beast", "scene"]:
    raise SystemExit(f"unexpected XTest click roles (drag must not poke): {got}")
print("Cabinet XTest: miss, beast tap, scene tap; drag adds no poke")
PY
