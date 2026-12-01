#!/usr/bin/env python3
"""Check actual s18 season takes, pixel compatibility and authored palettes."""
import argparse
from pathlib import Path
from hashlib import sha256

import numpy as np

from check_showreel import ROOT, frame, pixels, probe, read, rgb_master, take, write_json
from showreel import compare

TIMES = {"summer": 122, "autumn": 271, "winter": 446}


def same(a, b):
    return np.array_equal(pixels(a), pixels(b))


def changed(a, b):
    delta = np.abs(a.astype(np.int16) - b.astype(np.int16)).max(axis=-1)
    return {f"pct_ge_{k}": round(100 * float((delta >= k).mean()), 5) for k in (1, 12, 16, 33)}


def colours(rgb):
    x = rgb.astype(np.uint32)
    return (x[..., 0] << 16) + (x[..., 1] << 8) + x[..., 2]


def check(run, with_video):
    a = run / "take-a"
    first = take(a)
    compare(a, run / "take-b", run / "replay.json")
    replay = read(run / "replay.json")
    assert first["grid"] == [480, 270] and first["scale"] == 4
    assert len(first["frames"]) == 576 and first["fps"] == 60 and not first["no_fx"]
    assert len({tuple(item["camera"]["eye"]) for item in first["frames"]}) == 1
    hashes = [item["sha256"] for item in first["frames"]]
    assert hashes[0] == hashes[-1]
    assert hashes[0] == read(run / "original-spring/manifest.json")["frames"][0]["sha256"]
    disabled = take(run / "take-off")
    assert disabled["no_fx"] and len(disabled["frames"]) == 576
    assert len({item["sha256"] for item in disabled["frames"]}) == 1
    before, after = run / "b74b261-no-fx", run / "capture-off"
    no_fx_pictures = sorted(p.name for p in before.glob("*.png"))
    assert len(no_fx_pictures) == 5
    for name in no_fx_pictures:
        assert same(before / name, after / name), name
    source = ROOT / "scenes/rock-sakura-shrine-data/seasons"
    recipes = read(source / "manifest.json")
    data = ROOT / "godot/assets/s18"
    for name in ("native.bin", "scene.ply", "sun-surfaces.bin", "sun-bvh.bin", "sun-triangles.bin"):
        assert sha256((data / name).read_bytes()).digest() == sha256((run / "baseline-assets" / name).read_bytes()).digest()
    style = read(data / "style.json")
    b = style["bg"]
    palette = {int(x[1:], 16) for x in style["pal"]} | {(b[0] << 16) + (b[1] << 8) + b[2]}
    greens = {int(x[1:], 16) for x in recipes["summer_palette"]}
    green_presence = []
    for f in first["frames"]:
        i = f["frame"]
        values = set(np.unique(colours(pixels(frame(a, i))).ravel()))
        allowed = palette | greens if 0.88 < f["scene_time"] < 4.52 else palette
        assert values <= allowed, (i, values - allowed)
        if values & (greens - palette):
            green_presence.append(i)
    assert green_presence and TIMES["summer"] in green_presence
    summary = {"450x310": {}, "480x270": {}}
    spring = pixels(frame(a, 0))
    spring450 = pixels(run / "stills-450/spring.png")
    assert same(run / "stills-450/spring.png", run / "stills-450/spring-return.png")
    for key, f in TIMES.items():
        summary["480x270"][key] = changed(pixels(frame(a, f)), spring)
        summary["450x310"][key] = changed(pixels(run / "stills-450" / f"{key}.png"), spring450)
    old = run / "legacy-active"
    established = ROOT / "records/rock-sakura-shrine/petals/cycle/native"
    legacy = read(old / "manifest.json")["frames"]
    assert len(legacy) == 361
    for item in legacy:
        assert same(old / item["file"], established / f"f{item['tick']:04d}.png"), item["tick"]
    result = {
        "frames": len(hashes), "replay": replay, "phase_changes": summary,
        "spring_start_end_and_baseline_equal": True, "frozen_showreel_frames": 576,
        "b74b261_equal_no_fx": no_fx_pictures, "legacy_petals_frames_equal": len(legacy),
        "palette_outside_count": 0, "summer_palette_only_frame_range": [green_presence[0], green_presence[-1]],
        "snow_data": {"rows": recipes["snow_rows"], **recipes["snow_stats"]["by_role"]},
        "fps_900x620": {mode: read(run / f"bench-{mode}.json")["s18"]["fps"] for mode in ("on", "off")},
    }
    if with_video:
        result["video"] = {"preview": probe(a / "preview.mp4", len(hashes)), "rgb_master": rgb_master(a, first)}
    write_json(run / "qa.json", result)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("run", type=Path)
    p.add_argument("--with-video", action="store_true")
    args = p.parse_args()
    check(args.run.resolve(), args.with_video)
