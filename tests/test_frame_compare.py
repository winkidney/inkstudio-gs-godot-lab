import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from PIL import Image


COMPARE = Path(__file__).resolve().parents[1] / "tools/sidebyside.py"


class FrameCompareTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.ref = self.root / "ink"
        self.got = self.root / "godot"
        self.out = self.root / "compare"
        self.script = self.root / "tools" / COMPARE.name
        self.script.parent.mkdir()
        shutil.copyfile(COMPARE, self.script)
        header = dict(version=1, scene="s08", source="fourth-gate", seed=35,
                      hz=30, width=4, height=4, events=[])
        camera = dict(eye=[0, 2, 4], target=[0, 0, 0], fov=38, ortho=False, size=0)
        self.reference = dict(header, frames=[])
        self.actual = dict(header, renderer="native", frames=[])
        self.ref.mkdir()
        self.got.mkdir()
        for tick in (192, 193):
            name = f"{tick:04}"
            self.reference["frames"].append(dict(tick=tick, camera=camera, file=f"{name}.ppm"))
            self.actual["frames"].append(dict(tick=tick, camera=camera, file=f"{name}.png"))
            Image.new("RGB", (2, 2), (50, 50, 50)).save(self.ref / f"{name}.ppm")
            Image.new("RGB", (4, 4), (50, 50, 50)).save(self.got / f"{name}.png")

    def compare(self):
        for folder, manifest in ((self.ref, self.reference), (self.got, self.actual)):
            (folder / "manifest.json").write_text(json.dumps(manifest))
        return subprocess.run([sys.executable, "-I", str(self.script), str(self.ref), str(self.got), str(self.out)],
                              capture_output=True, text=True, check=False)

    def test_reports_worst_frame_and_fails_when_one_frame_is_under_threshold(self):
        im = Image.open(self.got / "0193.png")
        im.paste((100, 50, 50), (0, 0, 2, 2))
        im.save(self.got / "0193.png")
        result = self.compare()
        self.assertEqual(result.returncode, 1, result.stderr)
        scores = json.loads((self.out / "scores.json").read_text())
        self.assertEqual(scores["mean_match32"], 0.875)
        self.assertEqual(scores["worst"], {"tick": 193, "match32": 0.75})
        self.assertTrue((self.out / "worst.png").is_file())

    def test_matches_on_reference_art_grid(self):
        result = self.compare()
        self.assertEqual(result.returncode, 0, result.stderr)
        scores = json.loads((self.out / "scores.json").read_text())
        self.assertEqual(scores["mean_match32"], 1.0)
        self.assertEqual(len(scores["frames"]), 2)

    def test_rejects_missing_ticks(self):
        self.actual["frames"].pop()
        result = self.compare()
        self.assertEqual(result.returncode, 2, result.stderr)
        self.assertIn("193", result.stderr)

    def test_rejects_mismatched_camera(self):
        self.actual["frames"][1]["camera"] = dict(self.actual["frames"][1]["camera"], fov=40)
        result = self.compare()
        self.assertEqual(result.returncode, 2, result.stderr)
        self.assertIn("camera", result.stderr)

    def test_allows_event_ray_json_roundoff_but_rejects_a_different_ray(self):
        self.reference["events"] = [dict(tick=192, origin=[2.7002104175775865, 4, 12], direction=[0, 0, -1])]
        self.actual["events"] = [dict(tick=192, origin=[2.70021041757759, 4, 12], direction=[0, 0, -1])]
        result = self.compare()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.actual["events"][0]["origin"][0] += 0.005
        result = self.compare()
        self.assertEqual(result.returncode, 2, result.stderr)
        self.assertIn("events", result.stderr)


if __name__ == "__main__":
    unittest.main()
