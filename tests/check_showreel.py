"""Audit the director's two takes, integer pixel masters, old capture path and cue."""
import argparse
from hashlib import sha256
import json
import math
from pathlib import Path
import subprocess
import sys
import wave
from zipfile import ZipFile

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from showreel import FPS, RATE, SIZE, compare, ffmpeg, take, write_json


def frame(path, index):
    return path / f"frames/f{index:06d}.png"


def read(path):
    return json.loads(path.read_text())


def pixels(path):
    with Image.open(path) as im:
        return np.asarray(im.convert("RGB"))


def probe(path, length):
    streams = json.loads(subprocess.check_output(
        ["ffprobe", "-v", "error", "-show_streams", "-of", "json", str(path)]
    ))["streams"]
    video = next(s for s in streams if s["codec_type"] == "video")
    audio = next(s for s in streams if s["codec_type"] == "audio")
    assert [video["width"], video["height"]] == SIZE, path
    assert video["sample_aspect_ratio"] == "1:1" and video["avg_frame_rate"] == "60/1", path
    assert int(video["nb_frames"]) == length and float(video["start_time"]) == 0, path
    assert int(audio["sample_rate"]) == RATE and audio["channels"] == 2, path
    return {k: video[k] for k in ("width", "height", "avg_frame_rate", "pix_fmt", "nb_frames", "duration")}


def rgb_master(path, metadata):
    master = path / "master-rgb.mp4"
    length = len(metadata["frames"])
    result = probe(master, length)
    raw_hash = sha256()
    with subprocess.Popen(
        ["ffmpeg", "-nostdin", "-v", "error", "-i", str(master), "-map", "0:v:0",
         "-f", "rawvideo", "-pix_fmt", "rgb24", "-threads", "1", "pipe:1"], stdout=subprocess.PIPE
    ) as decoder:
        try:
            for i in range(length):
                raw = decoder.stdout.read(SIZE[0] * SIZE[1] * 3)
                with Image.open(frame(path, i)) as im:
                    expected = im.convert("RGB").resize(SIZE, Image.Resampling.NEAREST).tobytes()
                assert raw == expected, (master, i, "RGB differs from integer pixel enlargement")
                raw_hash.update(raw)
            assert decoder.stdout.read(1) == b"", (master, "extra frames")
        finally:
            decoder.stdout.close()
        assert decoder.wait() == 0, master
    result["integer_expanded_frames"] = length
    result["rgb_stream_sha256"] = raw_hash.hexdigest()
    return result


def camera_yaw(camera):
    delta = np.subtract(camera["eye"], camera["target"])
    return math.degrees(math.atan2(delta[0], delta[2]))


def check_orbit(timeline, metadata):
    shot = next(s for s in metadata["shots"] if s["id"] == "kiln-orbit")
    spec = next(s for s in timeline["shots"] if s["id"] == shot["id"])["orbit"]
    stride = spec["hold_frames"] + spec["move_frames"]
    first = shot["first_frame"]
    base = camera_yaw(metadata["frames"][first]["camera"])
    starts = []
    for j in range(8):
        at = first + stride*j
        starts.append(at)
        camera = metadata["frames"][at]["camera"]
        actual = (camera_yaw(camera) - base - 45*j + 180) % 360 - 180
        assert abs(actual) < .003, (at, "world camera yaw", actual)
        for f in range(at, at+spec["hold_frames"]):
            assert metadata["frames"][f]["camera"] == camera, (f, "camera moved during hold")
        assert metadata["frames"][at+spec["hold_frames"]]["camera"] != camera, (at, "no orbit transition")
    return starts


def kiln_margin(metadata, first):
    archive = ROOT / "docs/design/legendary-creatures/production/L05-A01/L05-A01-cad.zip"
    with ZipFile(archive) as z:
        mesh = json.loads(z.read("L05-A01/mesh.json"))
    vertices = np.asarray([v for p in mesh["parts"] for v in p["v"]])[:, [0, 2, 1]] * [1, 1, -1]
    neck = np.concatenate([np.repeat(p["role"] == "dragon_breath", len(p["v"])) for p in mesh["parts"]])
    grid = np.asarray(metadata["grid"])
    margin = []
    for f in metadata["frames"][first:]:
        cam = f["camera"]
        assert cam["ortho"], "test requires an orthographic orbit"
        target = np.asarray(cam["target"])
        back = np.asarray(cam["eye"]) - target
        up = np.asarray(cam["up"])
        right = np.cross(up, back / np.linalg.norm(back))
        points = vertices.copy()
        tick = math.floor(f["scene_time"]*30 + 0.5) % 240
        breath = 0.5 - 0.5*math.cos(math.tau*tick/240)
        t = np.clip((vertices[neck, 1]-1.06) / (5.39-1.06), 0, 1)
        points[neck, 1] += .102 * breath * t*t*(3-2*t)
        points[neck, 2] += (vertices[neck, 2]+.14)*.042*breath
        uv = (points - target) @ np.stack([right, up]).T
        ext = np.array([grid[0]/grid[1], 1]) * cam["size"] * .5
        margin.append(float(((1 - np.abs(uv).max(0)/ext)*grid/2).min()))
    assert min(margin) > 0, "an orbit frame crops the actual model"
    return min(margin)


def sound(path, rows, total):
    assert len(rows) == 1, "the sample has one original SFX cue"
    cue = rows[0]
    offset = cue["frame"] * (RATE // FPS)
    assert offset == cue["start_sample"]
    clip = ROOT / cue["clip"]
    assert sha256(clip.read_bytes()).hexdigest() == cue["sha256"]
    with wave.open(str(path / "audio.wav"), "rb") as wav:
        assert wav.getparams()[:4] == (2, 2, RATE, total * (RATE // FPS))
        samples = np.frombuffer(wav.readframes(wav.getnframes()), "<i2").reshape(-1, 2)
    pcm = np.frombuffer(ffmpeg("-i", clip, "-ar", RATE, "-ac", 2, "-f", "s16le", "pipe:1", output=True),
                        "<i2").reshape(-1, 2)
    expected = np.rint(pcm[:cue["samples"]] * (10 ** (cue["gain_db"] / 20))).astype(np.int16)
    mixed = samples[offset:offset+len(expected)]
    assert not samples[:offset].any() and mixed.any() and not samples[offset+len(mixed):].any()
    assert np.max(np.abs(mixed.astype(int)-expected.astype(int))) <= 1, "original cue is not at its frame/sample"
    return cue


def legacy(root):
    before = root / "baseline-b74b261"
    after = root / "current-legacy"
    names = sorted(f.name for f in before.glob("*.png"))
    assert len(names) == 42 and names == sorted(f.name for f in after.glob("*.png"))
    for name in names:
        assert np.array_equal(pixels(before/name), pixels(after/name)), ("legacy capture changed", name)
    refs = ROOT / "records/legendary-creatures/final/cycles/s20/native"
    lane = root / "current-legacy-s20"
    for item in read(lane / "manifest.json")["frames"]:
        assert np.array_equal(pixels(lane/item["file"]), pixels(refs/f"f{item['tick']:04d}.png")), item
    lines = (root / "selftest.log").read_text().splitlines()
    assert [line.split()[1] for line in lines if line.startswith("selftest s")] == [f"s{i:02d}" for i in range(1, 22)]
    assert "s14 FX passed" in (root / "s14-fx-test.log").read_text()
    assert "s14 controls passed" in (root / "s14-catalog-test.log").read_text()
    return {"capture_frames_identical": len(names), "dynamic_checkpoints_identical": 4, "scene_switch_smoke": 21}


def check(root):
    path = root / "take-a"
    alt = root / "take-640"
    meta = take(path)
    half = take(alt)
    compare(path, root / "take-b", root / "replay.json")
    assert meta["grid"] == [480, 270] and meta["scale"] == 4
    assert half["grid"] == [640, 360] and half["scale"] == 3
    timeline = read(ROOT / "tools/showreel-sample.json")
    starts = check_orbit(timeline, meta)
    check_orbit(read(root / "grid640.json"), half)
    margin = kiln_margin(meta, starts[0])
    movie = probe(path / "preview.mp4", len(meta["frames"]))
    masters = {"480": rgb_master(path, meta), "640": rgb_master(alt, half)}
    curtain = take(root / "take-control")
    off = take(root / "take-no-fx")
    assert off["no_fx"] and all(not c["applied"] for c in off["events"])
    # After the camera push stops, this static courtyard has no animated
    # pixels with FX disabled, including across the recorded trigger.
    assert len({f["sha256"] for f in off["frames"][30:]}) == 1
    trigger = next(c for c in meta["events"] if c["kind"] == "frost_nova" and c["applied"])
    counts = [int(np.any(pixels(frame(path, i)) != pixels(frame(root/"take-control", i)), axis=2).sum())
              for i in range(len(curtain["frames"]))]
    peak = max(range(len(counts)), key=counts.__getitem__)
    assert not any(counts[:trigger["frame"]]) and counts[peak] > 50, "cue was not visible in the live art grid"
    bundle = read(path / "bundle.json")
    original = sound(path, bundle["audio"]["cues"], len(meta["frames"]))
    assert original["frame"] == trigger["frame"]
    evidence = root / "stills"
    evidence.mkdir(exist_ok=True)
    stills = dict(front=starts[0], side=starts[2], back=starts[4], climax=peak)
    for name, index in stills.items():
        with Image.open(frame(path, index)) as im:
            im.resize(SIZE, Image.Resampling.NEAREST).save(evidence / (name + ".png"))
    reg = legacy(root)
    result = {"replay": read(root/"replay.json"), "preview": movie, "masters": masters, "angle_starts": starts,
              "s20_minimum_cad_margin_art_pixels": margin, "stills": stills, "legacy": reg,
              "frost_cue": {"trigger_frame": trigger["frame"], "first_visible_frame": next(i for i,x in enumerate(counts) if x),
                            "peak_frame": peak, "changed_art_cells_at_peak": counts[peak]}, "audio_cue": original}
    write_json(root / "acceptance.json", result)
    print(f"{len(meta['frames'])} repeated frames, both integer-scale masters and eight camera holds passed.")
    print(f"Frost peak at frame {peak}: {counts[peak]} art cells, sound cue at sample {original['start_sample']}.")
    print(f"Legacy: {reg}.")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("run", type=Path)
    check(p.parse_args().run.resolve())
