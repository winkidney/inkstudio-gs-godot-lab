"""Check an s08 capture from --frames across the authored 192-tick cycle."""
import json
import sys
from pathlib import Path

from PIL import Image, ImageChops


def verify(capture):
    manifest = json.loads((capture / "manifest.json").read_text())
    if manifest["scene"] != "s08" or manifest["hz"] != 30:
        raise ValueError("expected an s08 30 Hz capture")
    files = {item["tick"]: item["file"] for item in manifest["frames"]}
    start = min(files)
    def frame(tick):
        with Image.open(capture / files[tick]) as image:
            return image.convert("RGB")

    first = frame(start)
    if not ImageChops.difference(first, frame(start + 3)).getbbox():
        raise ValueError("the gate did not move at its next authored 10 Hz sample")
    if ImageChops.difference(first, frame(start + 192)).getbbox():
        raise ValueError("the gate did not return to its first phase after 6.4 seconds")
    print(f"s08: motion at {start + 3}, exact return at {start + 192}")


if __name__ == "__main__":
    try:
        verify(Path(sys.argv[1]))
    except (IndexError, KeyError, ValueError) as exc:
        sys.exit(str(exc))
