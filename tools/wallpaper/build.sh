#!/usr/bin/env bash
set -euo pipefail
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
here="$repo/tools/wallpaper"
if [[ $# != 3 ]]; then
  echo "Usage: $0 OUTPUT_DIR FACE_LANDMARKER_TASK PYINSTALLER_PYTHON" >&2
  exit 2
fi
out=$(realpath -m -- "$1")
model=$(realpath -- "$2")
python=$(realpath -s -- "$3")
godot=${GODOT:-godot}
sha=64184e229b263107bc2b804c6625db1341ff2bb731874b0bcc2fe6544e0bc9ff
[[ $(sha256sum -- "$model" | cut -d' ' -f1) == "$sha" ]] || {
  echo "Face Landmarker v1 model checksum mismatch" >&2
  exit 2
}
[[ $(uname -m) == x86_64 && $(uname -s) == Linux ]] || exit 2
[[ -d "$repo/godot/assets/s19" ]] || { echo "Import the s19 scene assets first" >&2; exit 2; }
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
name=ink-wallpaper-linux-x86_64
stage="$work/$name"
mkdir -p "$out" "$stage/models" "$stage/licenses" "$work/project/assets"
rsync -a --exclude='/.godot/' --exclude='/assets/' --exclude='/export_presets.cfg' "$repo/godot/" "$work/project/"
cp -a "$repo/godot/assets/s19" "$work/project/assets/"
cp "$here/export_presets.cfg" "$work/project/"
export XDG_CACHE_HOME="$work/cache"
export XDG_CONFIG_HOME="$work/config"
# Preserve XDG_DATA_HOME for the caller's Godot export templates.
"$godot" --headless --log-file "$work/import.log" --path "$work/project" --import
"$godot" --headless --log-file "$work/export.log" --path "$work/project" \
  --export-release 'Ink Wallpaper Linux' "$stage/ink-wallpaper"
"$python" -m PyInstaller --noconfirm --onedir --name ink-head-tracker \
  --collect-binaries mediapipe --collect-data mediapipe --copy-metadata mediapipe \
  --distpath "$work/dist" --workpath "$work/build" --specpath "$work" "$here/tracker.py"
mv "$work/dist/ink-head-tracker" "$stage/tracker"
cp "$model" "$stage/models/face_landmarker.task"
install -m 755 "$here/launch.sh" "$stage/launch.sh"
install -m 755 "$here/bridge-render.sh" "$stage/bridge-render.sh"
cp -a "$here/plasma-frame" "$stage/"
cp "$repo/docs/wallpaper.md" "$stage/README.md"
cp "$repo/LICENSE" "$repo/LICENSE-ART.md" "$stage/licenses/"
cp "$repo/godot/addons/gdgs/LICENSE" "$stage/licenses/GDGS-LICENSE.txt"
cp -a "$repo/docs/third-party" "$stage/licenses/project-third-party"
"$python" - "$stage/licenses" <<'PY'
import importlib.metadata as m
from pathlib import Path
import shutil
import sys

out = Path(sys.argv[1])
for dist in m.distributions():
    name = dist.metadata["Name"]
    for file in dist.files or ():
        if ".dist-info" in str(file) and file.name.lower().startswith(("license", "copying", "notice")):
            dest = out / name / file.name
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(dist.locate_file(file), dest)
PY
cat > "$work/godot-notices.gd" <<'GDSCRIPT'
extends SceneTree
func _initialize() -> void:
	var dir := OS.get_cmdline_user_args()[0]
	var license := FileAccess.open(dir.path_join("Godot-LICENSE.txt"), FileAccess.WRITE)
	var notices := FileAccess.open(dir.path_join("Godot-third-party.json"), FileAccess.WRITE)
	if license == null or notices == null:
		quit(2)
		return
	license.store_string(Engine.get_license_text())
	notices.store_string(JSON.stringify({"copyright": Engine.get_copyright_info(),
		"licenses": Engine.get_license_info()}, "\t"))
	quit()
GDSCRIPT
"$godot" --headless --log-file "$work/notices.log" --path "$work/project" \
  --script "$work/godot-notices.gd" -- "$stage/licenses"
"$python" - "$here/requirements.txt" > "$stage/BUILD-DEPENDENCIES.txt" <<'PYMETA'
import importlib.metadata as metadata
from pathlib import Path
import sys

print(sys.version.split()[0], "Python")
names = {line.split("==")[0] for line in Path(sys.argv[1]).read_text().splitlines() if "==" in line}
names.update(("opencv-python-headless", "opencv-contrib-python-headless", "opencv-python"))
for name in sorted(names):
    try:
        print(f"{name}=={metadata.version(name)}")
    except metadata.PackageNotFoundError:
        pass
PYMETA
cat > "$stage/licenses/face-landmarker-source.txt" <<MODEL
MediaPipe Face Landmarker float16 v1, Google
https://storage.googleapis.com/mediapipe-models/face_landmarker/face_landmarker/float16/1/face_landmarker.task
SHA256 $sha
https://developers.google.com/edge/mediapipe/solutions/vision/face_landmarker#models
MODEL
tar -C "$work" -czf "$out/$name.tar.gz" "$name"
(cd "$out" && sha256sum "$name.tar.gz" > "$name.tar.gz.sha256")
