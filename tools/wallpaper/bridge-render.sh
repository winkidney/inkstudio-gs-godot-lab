#!/usr/bin/env bash
# Launched by the supervisor. A private virtual KWin supplies Vulkan WSI without a visible window.
set -euo pipefail
: "${INK_WALLPAPER_FRAME_DIR:?missing frame directory}"
work=$(mktemp -d "$INK_WALLPAPER_FRAME_DIR/session.XXXXXXXX")
export XDG_CONFIG_HOME="$work/config" XDG_DATA_HOME="$work/data" XDG_CACHE_HOME="$work/cache"
socket="ink-wallpaper-virtual-${work##*.}"
renderer=$(realpath -- "$1")
shift
kwin_wayland --virtual --socket "$socket" --width 1280 --height 720 --scale 1 \
  --no-lockscreen --no-kactivities --no-global-shortcuts >"$work/kwin.log" 2>&1 &
kwin=$!
godot=
cleanup() {
  if [[ -n $godot ]]; then kill "$godot" 2>/dev/null || true; fi
  kill "$kwin" 2>/dev/null || true
  wait 2>/dev/null || true
  rm -rf -- "$work"
}
trap cleanup EXIT
trap 'exit 0' TERM INT
for ((i=0; i<80; i++)); do
  [[ -S "${XDG_RUNTIME_DIR:?}/$socket" ]] && break
  kill -0 "$kwin" 2>/dev/null || { cat "$work/kwin.log" >&2; exit 2; }
  sleep 0.1
done
if [[ ! -S "$XDG_RUNTIME_DIR/$socket" ]]; then
  cat "$work/kwin.log" >&2
  exit 2
fi
env WAYLAND_DISPLAY="$socket" "$renderer" --display-driver wayland --fullscreen --resolution 1280x720 "$@" &
godot=$!
wait "$godot"
