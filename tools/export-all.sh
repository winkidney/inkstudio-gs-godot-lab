#!/usr/bin/env bash
# Export Ink scenes and their authored runtime inputs to godot/assets/sNN.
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
  "s08 $EX/fourth-gate.js 3"
  "s09 $EX/gear-lantern.js 0"
  "s10 cabinet 2"
  "s11 burn 0"
  "s12 idol 1.6"
  "s13 stuff 2"
  "s14 scenes/fx-courtyard.js 0"
  "s15 scenes/moon-court.js 0"
  "s16 scenes/rome-colosseum.js 0"
  "s17 scenes/kukulcan.js 0"
  "s18 scenes/rock-sakura-shrine.js 0"
  "s19 scenes/sun-bearing-whale.js 0"
  "s20 scenes/kiln-guardian-dragon.js 0"
  "s21 scenes/moon-weaver-spider.js 0"
)
pids=()
for row in "${SCENES[@]}"; do
  read -r id src t extra <<<"$row"
  if [[ "$src" == burn ]]; then
    node tools/export-burn.cjs "godot/assets/$id" &
  elif [[ "$src" == idol ]]; then
    (node tools/export-ply.cjs "$src" "godot/assets/$id" --t "$t" && node tools/export-idol.cjs "godot/assets/$id") &
  else
    node tools/export-ply.cjs "$src" "godot/assets/$id" --t "$t" ${extra:-} &
  fi
  pids+=("$!")
done
# A bare `wait` always succeeds; wait on each export so a failure stops the script.
status=0
for pid in "${pids[@]}"; do wait "$pid" || status=1; done
exit "$status"
