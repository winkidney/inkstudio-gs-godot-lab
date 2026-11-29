#!/usr/bin/env bash
# Export the ten lab scenes: Ink Studio world → godot/assets/sNN/{scene.ply,style.json}
# plus records/ink-ref/sNN.ppm (Ink's own CPU render of the same frame).
set -euo pipefail
cd "$(dirname "$0")/.."
EX=vendor/ink-studio/examples
# id  source                          t     extra flags
SCENES=(
  "s01 $EX/flooded-shrine.js 0"
  "s02 $EX/water-garden.js 0"
  "s03 $EX/wet-spillway.js 1"
  "s04 $EX/rooms-and-caves.js 0"
  "s05 $EX/lighthouse-mist.js 1"
  "s06 $EX/lantern-squall.js 2"
  "s07 $EX/rain-cistern.js 2"
  "s08 $EX/fourth-gate.js 3 --dyn-frames 90"
  "s09 $EX/gear-lantern.js 0 --dyn-frames 90"
  "s10 cabinet 2 --dyn-frames 90"
)
pids=()
for row in "${SCENES[@]}"; do
  read -r id src t extra <<<"$row"
  node tools/export-ply.cjs "$src" "godot/assets/$id" --t "$t" ${extra:-} &
  pids+=("$!")
done
# A bare `wait` always succeeds; wait on each export so a failure stops the script.
status=0
for pid in "${pids[@]}"; do wait "$pid" || status=1; done
exit "$status"
