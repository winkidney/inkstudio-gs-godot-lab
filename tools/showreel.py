#!/usr/bin/env python3
"""Package a director take or compare two independent captures."""
import argparse
from array import array
from hashlib import sha256
import json
import math
from pathlib import Path
import re
import struct
import subprocess
import sys
import wave

ROOT = Path(__file__).resolve().parents[1]
SFX = ROOT / "godot/addons/pixelfx_particles/sfx"
PROJECT_SFX = ROOT / "godot/audio/showreel"
FPS, RATE, SIZE = 60, 48000, [1920, 1080]
SAMPLES_PER_FRAME = RATE // FPS


def digest(path):
    with path.open("rb") as stream:
        return sha256_stream(stream)


def sha256_stream(stream):
    out = sha256()
    for chunk in iter(lambda: stream.read(1024 * 1024), b""):
        out.update(chunk)
    return out.hexdigest()


def write_json(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")


def take(path):
    manifest = json.loads((path / "manifest.json").read_text())
    x, y = manifest["grid"]
    s = manifest["scale"]
    frames = manifest["frames"]
    if (manifest["version"] != 1 or manifest["fps"] != FPS or manifest["output"] != SIZE
            or not isinstance(s, int) or s < 1 or [x*s, y*s] != SIZE or not frames):
        raise ValueError("Not a complete 60 FPS, integer-scale 1080p take")
    for i, info in enumerate(frames):
        name = f"frames/f{i:06d}.png"
        if info["frame"] != i or info["file"] != name:
            raise ValueError(f"Discontinuous frame at {i}")
        raw = (path / name).read_bytes()
        if raw[:16] != b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR" or struct.unpack(">II", raw[16:24]) != (x, y):
            raise ValueError(f"Invalid art grid in {name}")
        if sha256(raw).hexdigest() != info["sha256"]:
            raise ValueError(f"Frame hash does not match: {name}")
    if len(list((path / "frames").glob("*.png"))) != len(frames):
        raise ValueError("Unexpected frames outside the take")
    return manifest


def ffmpeg(*args, output=False):
    return subprocess.run(
        ["ffmpeg", "-nostdin", "-hide_banner", "-loglevel", "error", *map(str, args)],
        check=True, stdout=subprocess.PIPE if output else None,
    ).stdout


def project_sound(clip):
    if not isinstance(clip, str) or not re.fullmatch(r"[a-zA-Z_-][a-zA-Z0-9_-]*", clip):
        raise ValueError(f"Invalid project sound ID: {clip}")
    bank = json.loads((PROJECT_SFX / "manifest.json").read_text())
    if bank["version"] != 1:
        raise ValueError("Unsupported project sound manifest")
    pin = bank["clips"].get(clip)
    source = PROJECT_SFX / (clip + ".wav")
    if not pin or not source.is_file() or digest(source) != pin:
        raise ValueError(f"Missing or changed project sound: {clip}")
    return source


def mix_audio(path, manifest):
    bank = json.loads((SFX / "index.json").read_text())
    frames = len(manifest["frames"])
    bus = array("f", [0]) * (2 * SAMPLES_PER_FRAME * frames)
    ledger = []
    for cue in manifest["events"]:
        if cue["kind"] not in ("sound", "sound_clip") or not cue["applied"]:
            continue
        frame, gain_db = cue["frame"], cue.get("gain_db", 0)
        if (not isinstance(frame, int) or not 0 <= frame < frames or not math.isfinite(gain_db)
                or not -100 <= gain_db <= 12):
            raise ValueError(f"Invalid sound cue timing or gain: {cue}")
        pan = 0.0
        if cue["kind"] == "sound_clip":
            source = project_sound(cue["clip"])
            pan = cue.get("pan", 0.0)
            if not math.isfinite(pan) or not -1.0 <= pan <= 1.0:
                raise ValueError(f"Invalid sound clip pan: {cue}")
        else:
            effect, phase = cue["effect"], cue["phase"]
            item = bank.get(effect, {})
            if (not re.fullmatch(r"[a-z0-9_-]+/[a-z0-9_-]+", effect) or not item.get("sound")
                    or not (phase == "full" or phase in item["phases"])
                    or not re.fullmatch(r"[a-z0-9_-]+", phase)):
                raise ValueError(f"Invalid pinned PixelFX sound cue: {cue}")
            source = SFX / effect / (phase + ".ogg")
        pcm = array("h")
        pcm.frombytes(ffmpeg("-i", source, "-ar", RATE, "-ac", 2, "-f", "s16le", "pipe:1", output=True))
        if sys.byteorder != "little":
            pcm.byteswap()
        offset = 2 * SAMPLES_PER_FRAME * frame
        length = min(len(bus) - offset, len(pcm))
        gain = 10 ** (gain_db / 20)
        gains = (gain * (1.0 - max(0.0, pan)), gain * (1.0 + min(0.0, pan)))
        for i in range(length):
            bus[offset+i] += pcm[i] * gains[i % 2]
        info = {"frame": frame, "start_sample": offset // 2, "samples": length // 2,
                "clip": source.relative_to(ROOT).as_posix(), "sha256": digest(source), "gain_db": gain_db}
        if cue["kind"] == "sound_clip":
            info["pan"] = pan
        ledger.append(info)
    samples = array("h", (min(32767, max(-32768, round(v))) for v in bus))
    if sys.byteorder != "little":
        samples.byteswap()
    with wave.open(str(path / "audio.wav"), "wb") as audio:
        audio.setparams((2, 2, RATE, 0, "NONE", "not compressed"))
        audio.writeframes(samples.tobytes())
    return {"sample_rate": RATE, "channels": 2, "samples": len(samples) // 2, "cues": ledger}


def bundle(path, rgb_master):
    manifest = take(path)
    audio = mix_audio(path, manifest)
    inputs = ["-y", "-framerate", FPS, "-i", path / "frames/f%06d.png", "-i", path / "audio.wav",
              "-map", "0:v:0", "-map", "1:a:0", "-filter_threads", 1,
              "-vf", "format=rgb24,scale=1920:1080:flags=neighbor,setsar=1"]
    common = ["-preset", "veryfast", "-threads", 2, "-movflags", "+faststart"]
    ffmpeg(*inputs, "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", 16, *common,
           "-c:a", "aac", "-b:a", "192k", path / "preview.mp4")
    movies = ["preview.mp4"]
    if rgb_master:
        ffmpeg(*inputs, "-c:v", "libx264rgb", "-pix_fmt", "rgb24", "-crf", 0, *common,
               "-c:a", "alac", path / "master-rgb.mp4")
        movies.append("master-rgb.mp4")
    write_json(path / "bundle.json", {"source_manifest_sha256": digest(path / "manifest.json"),
               "fps": FPS, "output": SIZE, "grid": manifest["grid"], "scale": manifest["scale"],
               "frames": len(manifest["frames"]), "audio": audio, "movies": movies})
    print(f"{path}: {len(manifest['frames'])} frames, 1920x1080 at {FPS} FPS, {len(audio['cues'])} audio cues")


def compare(first, second, output):
    a, b = take(first), take(second)
    fields = ("engine", "gpu", "renderer", "timeline_sha256", "grid", "fps", "scale", "no_fx", "shots", "events")
    if any(a[k] != b[k] for k in fields) or len(a["frames"]) != len(b["frames"]):
        raise ValueError("The two takes are not comparable")
    changed = [x["frame"] for x, y in zip(a["frames"], b["frames"]) if x != y]
    report = {"first": str(first.resolve()), "second": str(second.resolve()),
              "frames": len(a["frames"]), "identical": len(a["frames"]) - len(changed),
              "different_frames": changed, "fps": a["fps"], "grid": a["grid"], "output": a["output"],
              "engine": a["engine"], "gpu": a["gpu"], "timeline_sha256": a["timeline_sha256"]}
    write_json(output, report)
    print(f"{report['identical']}/{report['frames']} frame hashes and camera records identical")
    if changed:
        raise ValueError(f"First differing frame: {changed[0]}")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    commands = cli.add_subparsers(dest="command", required=True)
    pack = commands.add_parser("bundle")
    pack.add_argument("take", type=Path)
    pack.add_argument("--rgb-master", action="store_true")
    check = commands.add_parser("compare")
    check.add_argument("first", type=Path)
    check.add_argument("second", type=Path)
    check.add_argument("report", type=Path)
    args = cli.parse_args()
    try:
        if args.command == "bundle":
            bundle(args.take, args.rgb_master)
        else:
            compare(args.first, args.second, args.report)
    except (ValueError, OSError, KeyError, subprocess.CalledProcessError) as exc:
        cli.exit(2, f"showreel: {exc}\n")
