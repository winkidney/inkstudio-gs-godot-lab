"""Emit real mouse packets in a private Xvfb display, optionally from a lab ray fixture."""
import argparse
import ctypes as c
import json
import math
import time
from pathlib import Path


def api(lib, name, result, *args):
    f = getattr(lib, name)
    f.restype = result
    f.argtypes = args
    return f


parser = argparse.ArgumentParser(description=__doc__)
target = parser.add_mutually_exclusive_group()
target.add_argument("--fixture", type=Path, help="MPM fixture whose authored ray to project into the window")
target.add_argument("--tap", nargs=2, type=int, action="append", metavar=("X", "Y"), help="window pixel to tap, repeatable")
parser.add_argument("--delay", default=0.8, type=float)
parser.add_argument("--ready-log", type=Path, help="wait for an Idol --trace-pokes runtime tick before the delay")
parser.add_argument("--ready-tick", default=30, type=int)
parser.add_argument("--interval", default=0.3, type=float, help="extra delay between window pixel taps")
parser.add_argument("--settle", default=0.4, type=float, help="wait after the last tap before the screenshot")
parser.add_argument("--shots", type=Path, help="capture before and after in this directory")
options = parser.parse_args()
if options.tap and not all(0 <= x < 900 and 0 <= y < 620 for x, y in options.tap):
    parser.error("tap coordinates must be inside the 900×620 test window")

x11 = c.CDLL("libX11.so.6")
xtst = c.CDLL("libXtst.so.6")
D = c.c_void_p
W = c.c_ulong
I = c.c_int
P = c.POINTER
display = api(x11, "XOpenDisplay", D, c.c_char_p)(None)
if not display:
    raise SystemExit("private Xvfb display not found")

free = api(x11, "XFree", I, D)
close = api(x11, "XCloseDisplay", I, D)
name_of = api(x11, "XFetchName", I, D, W, P(c.c_char_p))
tree = api(x11, "XQueryTree", I, D, W, P(W), P(W), P(P(W)), P(c.c_uint))
root = api(x11, "XDefaultRootWindow", W, D)(display)
sync = api(x11, "XSync", I, D, I)


def find_window(window):
    name = c.c_char_p()
    if name_of(display, window, c.byref(name)) and name.value is not None:
        found = b"Ink Studio GS Lab" in name.value
        free(c.cast(name, D))
        if found:
            return window
    ancestor, parent, children, count = W(), W(), P(W)(), c.c_uint()
    if tree(display, window, c.byref(ancestor), c.byref(parent), c.byref(children), c.byref(count)):
        try:
            for i in range(count.value):
                found = find_window(children[i])
                if found:
                    return found
        finally:
            if children:
                free(children)
    return None


def wait_for_idol_tick(log, tick):
    deadline = time.monotonic() + 20
    while time.monotonic() < deadline:
        if log.is_file():
            for line in log.read_text().splitlines():
                if line.startswith("idol "):
                    try:
                        if json.loads(line[5:])["tick"] >= tick:
                            return
                    except json.JSONDecodeError:  # Writer may still be appending this line.
                        pass
        time.sleep(0.02)
    raise SystemExit(f"Idol did not reach tick {tick}")


try:
    deadline = time.monotonic() + 15
    window = None
    while not window and time.monotonic() < deadline:
        window = find_window(root)
        if not window:
            time.sleep(0.05)
    if not window:
        raise SystemExit("Godot Ink lab test window did not open")
    if options.ready_log:
        wait_for_idol_tick(options.ready_log, options.ready_tick)
    # Allow scene import and shader initialization to settle.
    time.sleep(options.delay)
    api(x11, "XSetInputFocus", I, D, W, I, c.c_ulong)(display, window, 1, 0)
    translate = api(x11, "XTranslateCoordinates", I, D, W, W, I, I, P(I), P(I), P(W))
    x0, y0, child = I(), I(), W()
    if not translate(display, window, root, 0, 0, c.byref(x0), c.byref(y0), c.byref(child)):
        raise SystemExit("could not locate Ink lab window")
    motion = api(xtst, "XTestFakeMotionEvent", I, D, I, I, I, c.c_ulong)
    button = api(xtst, "XTestFakeButtonEvent", I, D, c.c_uint, I, c.c_ulong)

    def move(x, y):
        if not motion(display, -1, x0.value + x, y0.value + y, 0):
            raise SystemExit("XTest motion failed")
        sync(display, 0)
        time.sleep(0.10)

    def left(pressed):
        if not button(display, 1, pressed, 0):
            raise SystemExit("XTest button failed")
        sync(display, 0)
        time.sleep(0.10)

    taps = options.tap
    if options.fixture:
        data = json.loads(options.fixture.read_text())
        camera, event = data["camera"], data["event"]
        forward = [a - b for a, b in zip(camera["target"], camera["eye"])]
        length = math.hypot(*forward)
        forward = [n / length for n in forward]
        up = camera["up"]
        right = [up[(i + 2) % 3] * forward[(i + 1) % 3] - up[(i + 1) % 3] * forward[(i + 2) % 3] for i in range(3)]
        aim = event["direction"]
        dot = lambda a: sum(n * m for n, m in zip(a, aim))
        focal = 310 / math.tan(math.radians(camera["fov"]) / 2)
        x = round(450 + focal * dot(right) / dot(forward))
        y = round(310 - focal * dot(up) / dot(forward))
        taps = [(x, y)]
    if taps:
        if options.shots:
            from PIL import ImageGrab

            options.shots.mkdir(parents=True, exist_ok=True)
            box = (x0.value, y0.value, x0.value + 900, y0.value + 620)
            ImageGrab.grab(bbox=box).save(options.shots / "before.png")
        for i, (x, y) in enumerate(taps):
            if i > 0:
                time.sleep(options.interval)
            move(x, y)
            left(1)
            left(0)
            print(f"X11 left click at {x},{y}", flush=True)
        time.sleep(options.settle)
        if options.shots:
            ImageGrab.grab(bbox=box).save(options.shots / "after.png")
    else:
        # Empty background, the animal, a solid in the scene and finally a drag.
        for x, y in ((40, 40), (400, 295), (750, 384)):
            move(x, y)
            left(1)
            left(0)
        move(430, 310)
        left(1)
        move(480, 340)
        left(0)
        time.sleep(0.4)
finally:
    close(display)
