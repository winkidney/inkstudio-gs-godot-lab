import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from PIL import Image


class ViewCompareTest(unittest.TestCase):
    def test_one_under_threshold_view_fails_even_when_authored_view_matches(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            tools = root / "tools"
            assets = root / "godot/assets/s05"
            got = root / "got"
            ref = root / "records/ink-ref"
            for folder in (tools, assets, got, ref):
                folder.mkdir(parents=True)
            script = tools / "compare.py"
            shutil.copyfile(Path(__file__).resolve().parents[1] / "tools/compare.py", script)
            (assets / "style.json").write_text(json.dumps({"name": "fixture", "count": 1}))
            for filename in (ref / "s05.ppm", got / "s05.png", got / "s05-raw.png"):
                Image.new("RGB", (2, 2)).save(filename)
            viewed = []
            for direction in ("side", "back", "top"):
                stem = f"s05-{direction}"
                viewed.append({"stem": stem, "scene": "s05"})
                Image.new("RGB", (2, 2)).save(ref / f"{stem}.ppm")
                Image.new("RGB", (2, 2), "white" if direction == "top" else "black").save(got / f"{stem}.png")
            (got / "views.json").write_text(json.dumps(dict(version=1, renderer="native", width=2, height=2, views=viewed)))
            out = root / "out"
            result = subprocess.run([sys.executable, "-I", str(script), str(got), str(out),
                                     "--threshold", "0.95", "--view-refs", str(ref), "--view-threshold", "0.95"],
                                    capture_output=True, text=True, check=False)
            self.assertEqual(result.returncode, 1, result.stderr)
            self.assertIn("s05-top", result.stdout)
            scores = json.loads((out / "views/scores.json").read_text())
            self.assertEqual(scores, {"s05-side": 1.0, "s05-back": 1.0, "s05-top": 0.0})


if __name__ == "__main__":
    unittest.main()
