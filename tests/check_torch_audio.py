"""Verify the four approved s16 cues and optionally the audio in recorded masters."""
import argparse
from array import array
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import wave

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from showreel import ffmpeg, mix_audio, project_sound


HITS = (
    (148, 118_400, "torch-ignite-a", -0.324),
    (170, 136_000, "torch-ignite-b", -0.160),
    (192, 153_600, "torch-ignite-c", 0.149),
    (214, 171_200, "torch-ignite-d", 0.327),
)
FRAMES = 348
SAMPLES = 278_400
RATE = 48_000
GAIN_DB = -10


def json_file(path):
    return json.loads(path.read_text())


def wave_pcm(path, rate, samples):
    with wave.open(str(path), "rb") as source:
        assert source.getparams()[:4] == (2, 2, rate, samples), path
        return source.readframes(samples)


def s16le(path, resample=False):
    options = ["-ar", str(RATE)] if resample else []
    return ffmpeg("-i", path, "-map", "0:a:0", *options, "-f", "s16le", "pipe:1", output=True)


def cue_rows(cues):
    return [(c["frame"], c["kind"], c["clip"], c["gain_db"], c["pan"]) for c in cues]


def expected_pcm():
    # Use the approved absolute sample starts, independent of the mix ledger.
    bus = array("f", [0.0]) * (2 * SAMPLES)
    volume = 10 ** (GAIN_DB / 20)
    for _, offset, clip, pan in HITS:
        source = project_sound(clip)
        wave_pcm(source, 44_100, 33_075)
        stereo = array("h", s16le(source, resample=True))
        if sys.byteorder != "little":
            stereo.byteswap()
        assert len(stereo) == 72_000, clip
        left_gain = volume * (1.0 - max(pan, 0.0))
        right_gain = volume * (1.0 + min(pan, 0.0))
        for i in range(0, len(stereo), 2):
            assert stereo[i] == stereo[i + 1], clip
            dest = offset * 2 + i
            bus[dest] += stereo[i] * left_gain
            bus[dest + 1] += stereo[i + 1] * right_gain
    pcm = array("h", map(round, bus))
    if sys.byteorder != "little":
        pcm.byteswap()
    return pcm.tobytes()


def check(takes):
    timeline = json_file(ROOT / "tools/showreel-arena-daynight.json")
    shot, = timeline["shots"]
    assert (timeline["fps"], shot["scene"], shot["frames"]) == (60, "s16", FRAMES)
    assert shot["fx_clock"] == {"start": 0, "rate": 1}
    torches = json_file(ROOT / "godot/wonders/arena_daynight_setup.json")["torches"]
    assert [torch["cue"] for torch in torches] == [frame for frame, _, _, _ in HITS]
    expected_rows = [(frame, "sound_clip", clip, GAIN_DB, pan) for frame, _, clip, pan in HITS]
    assert cue_rows(shot["events"]) == expected_rows

    expected = expected_pcm()
    with TemporaryDirectory(prefix="ink-torch-audio-") as temp:
        out = Path(temp)
        for enabled in (True, True, False):
            cues = [dict(cue, applied=enabled) for cue in shot["events"]]
            ledger = mix_audio(out, {"frames": range(FRAMES), "events": cues})
            actual = wave_pcm(out / "audio.wav", RATE, SAMPLES)
            if enabled:
                assert [cue["start_sample"] for cue in ledger["cues"]] == [row[1] for row in HITS]
                assert [cue["samples"] for cue in ledger["cues"]] == [36_000] * 4
                assert actual == expected
            else:
                assert not ledger["cues"] and not any(actual)

    for take in takes:
        receipt = json_file(take / "manifest.json")
        assert not receipt["no_fx"] and len(receipt["frames"]) == FRAMES, take
        assert cue_rows(receipt["events"]) == expected_rows and all(c["applied"] for c in receipt["events"]), take
        assert wave_pcm(take / "audio.wav", RATE, SAMPLES) == expected, take
        assert s16le(take / "master-rgb.mp4") == expected, take
    print(f"s16: four sample-exact cues, two equal mixes, silent --no-fx, {len(takes)} checked master(s).")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--take", type=Path, action="append", default=[], help="an s16 take bundled with --rgb-master")
    check(parser.parse_args().take)
