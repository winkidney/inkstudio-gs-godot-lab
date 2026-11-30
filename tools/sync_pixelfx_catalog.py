#!/usr/bin/env python3
"""Vendor the exact PixelFX Particle runtime at the lab's pinned source revision."""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path, PurePosixPath
import re
import subprocess
import tarfile

ROOT = Path(__file__).resolve().parents[1]
PIN = "88eeaaf3033987843265eb81f6061510c0dd664d"
SOURCE = PurePosixPath("godot-particle/addons/pixelfx_particles")
TARGET = PurePosixPath("godot/addons/pixelfx_particles")
RECORD = ROOT / "docs/third-party/pixelfx-godot-catalog.json"
RUNTIME = {"actor", "core", "fx", "nodes", "sfx", "shaders", "textures"}
PATCHED = TARGET / "shaders/pixel.gdshaderinc"
WATER_PATCHED = TARGET / "fx/water/_water.gdshaderinc"
PATCHES = {
    PATCHED: {
        "upstream_sha256": "777306a44f3814450b4da5557f112fee5c6a9d761189959ded7ca5610883fde5",
        "change": "Namespace shared color-helper locals and arguments for Godot 4.7.2. No arithmetic change.",
    },
    WATER_PATCHED: {
        "upstream_sha256": "44333d175a7846002bb90de43cd3d52d4e235fd13753643823218003df903535",
        "change": "Namespace shared water noise-helper locals and arguments for Godot 4.7.2. No arithmetic change.",
    },
}
NOTICES = {
    PurePosixPath("LICENSE"): PurePosixPath("docs/third-party/pixelfx-godot-LICENSE.txt"),
    PurePosixPath("NOTICE.md"): PurePosixPath("docs/third-party/pixelfx-godot-NOTICE.md"),
}


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def destination(source: PurePosixPath) -> PurePosixPath | None:
    if source in NOTICES:
        return NOTICES[source]
    if not source.is_relative_to(SOURCE):
        return None
    path = source.relative_to(SOURCE)
    if path.parts[0] not in RUNTIME or path.as_posix() in {"core/build.gd", "core/build.gd.uid"}:
        return None
    return TARGET / path


def rename_locals(block: str, names: dict[str, str]) -> str:
    # Leave comments and vector swizzles such as c.a alone.
    pattern = r"(?<![.\w])(?:" + "|".join(names) + r")\b"
    return "".join(
        part if part.startswith("//") else re.sub(pattern, lambda m: names[m[0]], part)
        for part in re.split(r"(//[^\n]*)", block)
    )


def compatibility(dest: PurePosixPath, data: bytes) -> bytes:
    """Avoid Godot 4.7.2 rewriting included locals as same-name uniforms."""
    if digest(data) != PATCHES[dest]["upstream_sha256"]:
        raise ValueError(f"Unexpected original shader include for {dest}")
    source = data.decode("utf-8")
    if dest == WATER_PATCHED:
        header, body = source.split("float w_hash(", 1)
        names = "i s x f u p px i1 a b c d h n ix iy y py fx fy ux uy x0 x1 y0 y1".split()
        return (
            header + "// Godot 4.7.2 can confuse noise locals with same-name effect uniforms.\n"
            "float w_hash(" + rename_locals(body, {name: "pfx_water_" + name for name in names})
        ).encode("utf-8")
    header, body = source.split("float pfx_threshold(", 1)
    threshold, tail = body.split("vec3 pfx_snap(", 1)
    snap, pixel = tail.split("bool pfx_pixel(", 1)

    return (
        header + "// Godot 4.7.2 can confuse locals in includes with same-name effect uniforms.\n"
        "float pfx_threshold(" + rename_locals(threshold, {"p": "pfx_bayer_cell", "fragcoord": "pfx_fragment_coord"})
        + "vec3 pfx_snap(" + rename_locals(snap, {
            "c": "pfx_source_rgb", "best": "pfx_best_error", "pick": "pfx_selected_rgb",
            "i": "pfx_palette_index", "q": "pfx_palette_rgb", "d": "pfx_color_delta", "e": "pfx_color_error",
        })
        + "bool pfx_pixel(" + rename_locals(pixel, {
            "c": "pfx_source_rgba", "a": "pfx_sample_alpha", "fragcoord": "pfx_fragment_coord",
        })
    ).encode("utf-8")

def effect_ids(rel_paths: list[str]) -> list[str]:
    prefix = f"{TARGET}/fx/"
    return sorted(path[len(prefix):-5] for path in rel_paths if path.startswith(prefix) and path.endswith(".tscn"))


def install(checkout: Path) -> None:
    command = ["git", "-C", str(checkout), "archive", PIN, str(SOURCE), *map(str, NOTICES)]
    files = {}
    with subprocess.Popen(command, stdout=subprocess.PIPE) as proc:
        assert proc.stdout is not None
        with tarfile.open(fileobj=proc.stdout, mode="r|") as archive:
            for item in archive:
                if not item.isfile():
                    continue
                dest = destination(PurePosixPath(item.name))
                if dest is None:
                    continue
                member = archive.extractfile(item)
                assert member is not None
                upstream = member.read()
                data = compatibility(dest, upstream) if dest in PATCHES else upstream
                path = ROOT / dest
                if not path.exists() or path.read_bytes() != data:
                    path.parent.mkdir(parents=True, exist_ok=True)
                    path.write_bytes(data)
                files[str(dest)] = digest(data)
        if proc.wait():
            raise SystemExit(f"Could not read the pinned revision {PIN} from {checkout}")
    effects = effect_ids(list(files))
    if len(effects) != 244:
        raise SystemExit(f"Wrong upstream catalog size: {len(effects)}")
    manifest = {
        "upstream": "https://github.com/winkidney/pixelfx-godot",
        "git_commit": PIN,
        "upstream_addon": str(SOURCE),
        "installed_addon": str(TARGET),
        "scope": "Runtime effects, shared resources, authored acts and audio. No build tool or editor plugin.",
        "compatibility": {str(path): patch for path, patch in PATCHES.items()},
        "effects": effects,
        "sha256": files,
    }
    RECORD.write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    # Keep the original three-plate inventory verifiable as well.
    legacy = RECORD.with_name("pixelfx-godot-s14.json")
    data = json.loads(legacy.read_text(encoding="utf-8"))
    for entry in data["files"]:
        if entry["local"] == str(PATCHED):
            entry["sha256"] = files[str(PATCHED)]
            entry["local_changes"] = manifest["compatibility"][str(PATCHED)]["change"]
    legacy.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")



def check() -> None:
    data = json.loads(RECORD.read_text(encoding="utf-8"))
    if data["git_commit"] != PIN or len(data["effects"]) != 244:
        raise SystemExit("Wrong PixelFX pin or inventory size")
    found = sorted(str(path.relative_to(ROOT)) for path in (ROOT / TARGET / "fx").rglob("*.tscn"))
    ids = effect_ids(found)
    if ids != data["effects"] or ids != effect_ids(list(data["sha256"])):
        raise SystemExit("Installed effect inventory does not match the fixed source manifest")
    for path, want in data["sha256"].items():
        candidate = ROOT / path
        if not candidate.is_file() or digest(candidate.read_bytes()) != want:
            raise SystemExit(f"Missing or modified pinned runtime file: {path}")
    print(f"Verified {len(ids)} effects and {len(data['sha256'])} pinned runtime and license files at {PIN[:12]}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path, nargs="?", help="local read-only PixelFX Git checkout")
    args = parser.parse_args()
    if args.checkout is not None:
        install(args.checkout)
    check()


if __name__ == "__main__":
    main()
