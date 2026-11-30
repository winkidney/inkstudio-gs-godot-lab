#!/usr/bin/env python3
"""Render 241 independently evaluated Ink frames, including the loop endpoint."""
from concurrent.futures import ThreadPoolExecutor
import argparse
import json
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parent.parent
TICKS = 241
HZ = 30


def manifest(path):
    return json.loads(path.read_text())


def render_chunk(folder, start, stop):
    folder.mkdir(parents=True, exist_ok=True)
    with (folder / "render.log").open("w") as log:
        subprocess.run(
            ["node", "tools/ink-frames.cjs", "scenes/moon-court.js", str(folder),
             "--scene", "s15", "--t", str(start / HZ), "--frames", str(stop - start),
             "--fps", str(HZ), "--posed"],
            cwd=ROOT, stdout=log, stderr=subprocess.STDOUT, check=True,
        )
    result = manifest(folder / "manifest.json")
    if [f["tick"] for f in result["frames"]] != list(range(start, stop)):
        raise ValueError("Ink chunk does not contain its exact ticks")
    return folder, result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    parser.add_argument("--jobs", type=int, default=1)
    args = parser.parse_args()
    if not 1 <= args.jobs <= 24:
        parser.error("--jobs must be between 1 and 24")
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    chunks = out / "_chunks"
    (out / "manifest.json").unlink(missing_ok=True)
    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        jobs = [pool.submit(render_chunk, chunks / f"{i:02}",
                            TICKS * i // args.jobs, TICKS * (i + 1) // args.jobs)
                for i in range(args.jobs)]
        reports = [job.result() for job in jobs]
    header = {k: v for k, v in reports[0][1].items() if k != "frames"}
    frames = []
    for folder, result in reports:
        if {k: v for k, v in result.items() if k != "frames"} != header:
            raise ValueError("Inconsistent Ink scene, camera grid or requested channels")
        for source in result["frames"]:
            n = source["tick"]
            if n != len(frames):
                raise ValueError("Missing or duplicated tick in merged schedule")
            target = f"f{n:04}.ppm"
            shutil.copy2(folder / source["file"], out / target)
            frames.append({**source, "file": target})
    if len(frames) != TICKS:
        raise ValueError("Incomplete cycle")
    (out / "manifest.json").write_text(json.dumps({**header, "frames": frames}, indent=2) + "\n")
    shutil.rmtree(chunks)
    print(f"Native Ink CPU: {len(frames)} independent reference images → {out}")


if __name__ == "__main__":
    main()
