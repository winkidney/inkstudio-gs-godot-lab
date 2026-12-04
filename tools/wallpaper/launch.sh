#!/usr/bin/env bash
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
exec "$root/tracker/ink-head-tracker" --launch --godot "$root/ink-wallpaper" \
  --model "$root/models/face_landmarker.task" "$@"
