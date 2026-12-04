#!/usr/bin/env python3
"""Local pose producer and release launcher. Camera frames are never persisted."""
import argparse
import collections
import fcntl
import json
import math
import os
from pathlib import Path
import secrets
import signal
import socket
import statistics
import subprocess
import sys
import time

STOP = False


def stop(_signal, _frame):
    global STOP
    STOP = True


class Sender:
    def __init__(self, udp, port, debug=False):
        self.udp = udp
        self.port = port
        self.debug = debug
        self.session = secrets.token_hex(8)
        self.seq = 0

    def send(self, pose=None, *, wide_x=None, state=None, captured_ms=None, infer_ms=None):
        self.seq += 1
        payload = dict(v=1, session=self.session, seq=self.seq, valid=pose is not None)
        if pose is not None:
            payload.update(zip(("x", "y", "z", "yaw", "pitch"), pose))
            if wide_x is not None:
                payload["wide_x"] = wide_x
        if self.debug:
            diagnostic = {"state": state or ("tracking" if pose is not None else "no_face")}
            if captured_ms is not None:
                diagnostic["sample_ms"] = captured_ms
            if infer_ms is not None:
                diagnostic["infer_ms"] = round(infer_ms, 1)
            payload["debug"] = diagnostic
        packet = json.dumps(payload, allow_nan=False, separators=(",", ":")).encode()
        self.udp.sendto(packet, ("127.0.0.1", self.port))


def features(result, aspect):
    if not result.face_landmarks or not result.facial_transformation_matrixes:
        return None
    lm = result.face_landmarks[0]
    a, b = lm[33], lm[263]
    span = math.hypot(a.x - b.x, (a.y - b.y) / aspect)
    if span < 0.025:
        return None
    m = result.facial_transformation_matrixes[0]
    yaw = -math.atan2(m[0, 2], m[2, 2])
    pitch = -math.atan2(m[1, 2], math.hypot(m[0, 2], m[2, 2]))
    values = ((a.x + b.x) / 2, (a.y + b.y) / (2 * aspect), span, yaw, pitch)
    return values if all(map(math.isfinite, values)) else None


def normalize(features_now, neutral):
    x, y, span, yaw, pitch = features_now
    nx, ny, ns, nyaw, npitch = neutral
    # An unmirrored webcam sees the viewer's right on the image's left.
    return tuple(max(-1.0, min(1.0, v)) for v in (
        (nx - x) / (ns * 1.35), (ny - y) / (ns * 1.05),
        (span / ns - 1) / 0.35, (yaw - nyaw) / 0.5, (pitch - npitch) / 0.4,
    ))


def wide_horizontal(features_now, neutral):
    # Widen the calibrated range before clamping, leaving the V1 x field alone.
    return max(-1.0, min(1.0, (neutral[0] - features_now[0]) / (neutral[2] * 2.7)))


def synthetic_pose(t):
    """Exercise the two angular axes, wide translation, and loss separately."""
    phase = t % 12
    if phase < 3:
        return (0.0, 0.0, 0.0, math.sin(math.tau * phase / 3) * 0.9, 0.0), 0.0
    if phase < 6:
        return (0.0, 0.0, 0.0, 0.0, -math.sin(math.tau * (phase - 3) / 3) * 0.9), 0.0
    if phase < 10:
        wide_x = math.sin(math.tau * (phase - 6) / 4) * 0.95
        return (max(-1.0, min(1.0, 2.0 * wide_x)), 0.0, 0.0, 0.0, 0.0), wide_x
    return None, None


def system_env():
    # A frozen process prepends its private libs, which must not shadow KDE/Godot libs.
    env = os.environ.copy()
    if getattr(sys, "frozen", False):
        original = env.pop("LD_LIBRARY_PATH_ORIG", None)
        if original is None:
            env.pop("LD_LIBRARY_PATH", None)
        else:
            env["LD_LIBRARY_PATH"] = original
    return env


def kde_screen_active():
    try:
        result = subprocess.run(
            ["gdbus", "call", "--session", "--dest", "org.freedesktop.ScreenSaver",
             "--object-path", "/ScreenSaver", "--method", "org.freedesktop.ScreenSaver.GetActive"],
            capture_output=True, text=True, timeout=0.7, env=system_env())
    except (OSError, subprocess.TimeoutExpired):
        return None
    if result.returncode == 0:
        return {"(true,)": True, "(false,)": False}.get(result.stdout.strip())
    return None


def camera_loop(args, sender):
    import cv2
    import mediapipe as mp

    options = mp.tasks.vision.FaceLandmarkerOptions(
        base_options=mp.tasks.BaseOptions(model_asset_path=str(args.model.resolve())),
        running_mode=mp.tasks.vision.RunningMode.VIDEO,
        num_faces=1, output_facial_transformation_matrixes=True)
    cap = None
    neutral = None
    samples = collections.deque(maxlen=24)
    check_at = retry_at = 0.0
    locked = True
    last_ms = -1
    printed_state = False
    with mp.tasks.vision.FaceLandmarker.create_from_options(options) as detector:
        try:
            while not STOP and (not args.owner_pid or os.getppid() == args.owner_pid):
                now = time.monotonic()
                if now >= check_at:
                    active = kde_screen_active()
                    # On KDE do not open the camera when lock state is unavailable.
                    locked = active is not False
                    if locked and cap is not None:
                        cap.release()
                        cap = None
                        print("Camera released while screen is locked or lock state unavailable", file=sys.stderr, flush=True)
                    if active is None and printed_state is not None:
                        print("KDE screen lock service unavailable", file=sys.stderr, flush=True)
                    printed_state = active
                    check_at = now + 0.5
                if locked:
                    sender.send(state="locked")
                    time.sleep(0.1)
                    continue
                if cap is None:
                    if now < retry_at:
                        if sender.debug:
                            sender.send(state="waiting_camera")
                        time.sleep(0.1)
                        continue
                    device = int(args.camera) if args.camera.isdecimal() else args.camera
                    cap = cv2.VideoCapture(device, cv2.CAP_V4L2)
                    if not cap.isOpened():
                        cap.release()
                        cap = None
                        retry_at = now + 2
                        print(f"Waiting for camera {args.camera}", file=sys.stderr, flush=True)
                        sender.send(state="waiting_camera")
                        continue
                    cap.set(cv2.CAP_PROP_FRAME_WIDTH, 640)
                    cap.set(cv2.CAP_PROP_FRAME_HEIGHT, 480)
                    cap.set(cv2.CAP_PROP_FPS, 30)
                    cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)
                    samples.clear()
                    print("Camera open. Look straight at the screen to calibrate.", file=sys.stderr, flush=True)
                ok, frame = cap.read()
                if not ok:
                    cap.release()
                    cap = None
                    retry_at = now + 1
                    sender.send(state="waiting_camera")
                    continue
                # This timestamps dequeue completion, not the webcam exposure.
                captured_ms = time.time_ns() // 1_000_000 if sender.debug else None
                if frame.shape[1] > 640:
                    frame = cv2.resize(frame, (640, round(frame.shape[0] * 640 / frame.shape[1])))
                rgb = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
                last_ms = max(last_ms + 1, time.monotonic_ns() // 1_000_000)
                image = mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb)
                started_ns = time.monotonic_ns() if sender.debug else None
                result = detector.detect_for_video(image, last_ms)
                infer_ms = (time.monotonic_ns() - started_ns) / 1_000_000 if started_ns is not None else None
                measured = features(result, rgb.shape[1] / rgb.shape[0])
                if measured is None:
                    samples.clear()
                    sender.send(state="no_face", captured_ms=captured_ms, infer_ms=infer_ms)
                elif neutral is None:
                    samples.append(measured)
                    if len(samples) == samples.maxlen:
                        neutral = tuple(map(statistics.median, zip(*samples)))
                        print("Tracking calibrated", file=sys.stderr, flush=True)
                    sender.send(state="calibrating", captured_ms=captured_ms, infer_ms=infer_ms)
                else:
                    sender.send(normalize(measured, neutral), wide_x=wide_horizontal(measured, neutral),
                                captured_ms=captured_ms, infer_ms=infer_ms)
        finally:
            if cap is not None:
                cap.release()


def terminate(child):
    if child and child.poll() is None:
        child.terminate()
        try:
            child.wait(timeout=2)
        except subprocess.TimeoutExpired:
            child.kill()
            child.wait()


def launch(args):
    if not args.godot:
        raise SystemExit("--launch requires --godot")
    tracker = None
    godot = None
    frame_dir = None
    frame_lock = None
    owns_frames = False
    try:
        mode = ["--display-driver", "wayland", "--resolution", args.resolution]
        if args.project is not None:
            mode += ["--path", str(args.project.resolve()), "--rendering-method", "forward_plus"]
        if args.hosted:
            mode += ["--fullscreen", "--borderless"]
        env = system_env()
        # Resolve before entering the frame bridge's isolated XDG directories.
        config_home = Path(env.get("XDG_CONFIG_HOME") or Path.home() / ".config")
        profile = env.get("INK_WALLPAPER_CONFIG") or config_home / "inkstudio-gs-wallpaper/tracking.cfg"
        env["INK_WALLPAPER_CONFIG"] = str(Path(profile).expanduser().resolve())
        game = ["--", "--wallpaper", "--pose-port", str(args.port)]
        if args.wallpaper_mode is not None:
            game.extend(("--wallpaper-mode", args.wallpaper_mode))
        if args.wallpaper_debug:
            game.append("--wallpaper-debug-hud" if args.bridge or args.hosted else "--wallpaper-debug")
        if args.bridge:
            uid = os.getuid()
            frame_dir = Path(os.environ["XDG_RUNTIME_DIR"]) / "ink-wallpaper-frames"
            frame_dir.mkdir(mode=0o700, exist_ok=True)
            if frame_dir.is_symlink() or frame_dir.stat().st_uid != uid or frame_dir.stat().st_mode & 0o077:
                raise SystemExit(f"Unsafe frame directory: {frame_dir}")
            frame_lock = (frame_dir / "writer.lock").open("a")
            try:
                fcntl.flock(frame_lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                raise SystemExit("An Ink frame bridge is already running") from None
            owns_frames = True
            env["INK_WALLPAPER_FRAME_DIR"] = str(frame_dir)
            bridge = args.godot.resolve().with_name("bridge-render.sh")
            render = ["dbus-run-session", "--", str(bridge), str(args.godot.resolve()), *game]
            print(f"Plasma Frame Bridge path: {frame_dir / 'frame.jpg'}", flush=True)
        else:
            render = [str(args.godot.resolve()), *mode, *game]
        godot = subprocess.Popen(render, env=env, start_new_session=args.bridge)
        if not args.no_camera:
            cmd = [sys.executable]
            if not getattr(sys, "frozen", False):
                cmd.append(str(Path(__file__).resolve()))
            cmd += ["--port", str(args.port), "--model", str(args.model), "--camera", args.camera,
                    "--owner-pid", str(os.getpid())]
            if args.synthetic:
                cmd.append("--synthetic")
            if args.wallpaper_debug:
                cmd.append("--wallpaper-debug")
            # Keep a missing or failed tracker independent of scene playback.
            tracker = subprocess.Popen(cmd)
        while not STOP and godot.poll() is None:
            time.sleep(0.1)
        return godot.returncode or 0
    finally:
        terminate(tracker)
        if args.bridge and godot and godot.poll() is None:
            try:
                os.killpg(godot.pid, signal.SIGTERM)
                godot.wait(timeout=3)
            except ProcessLookupError:
                pass
            except subprocess.TimeoutExpired:
                os.killpg(godot.pid, signal.SIGKILL)
                godot.wait()
        else:
            terminate(godot)
        if owns_frames:
            for name in ("frame.jpg", "frame.jpg.next"):
                (frame_dir / name).unlink(missing_ok=True)
        if frame_lock:
            frame_lock.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=49385)
    parser.add_argument("--camera", default=os.environ.get("INK_WALLPAPER_CAMERA", "/dev/video0"))
    parser.add_argument("--model", type=Path, default=Path("face_landmarker.task"))
    parser.add_argument("--synthetic", action="store_true", help="Send a deterministic loop without a camera.")
    parser.add_argument("--wallpaper-debug", action="store_true", help="Show wallpaper tuning or read-only diagnostics when hosted.")
    parser.add_argument("--wallpaper-mode", choices=("turn", "translate"), help="Override the saved tracking mode for this launch.")
    parser.add_argument("--launch", action="store_true")
    parser.add_argument("--godot", type=Path)
    parser.add_argument("--project", type=Path, help="Preview a Godot source project with --launch.")
    parser.add_argument("--hosted", action="store_true")
    parser.add_argument("--bridge", action="store_true", help="Render into the Plasma frame bridge.")
    parser.add_argument("--resolution", default=os.environ.get("INK_WALLPAPER_RESOLUTION", "1920x1080"))
    parser.add_argument("--owner-pid", type=int, default=0, help=argparse.SUPPRESS)
    parser.add_argument("--no-camera", action="store_true", help="Launch a centered wallpaper without a tracking process.")
    args = parser.parse_args()
    if not 1024 <= args.port <= 65535:
        parser.error("--port must be 1024–65535")
    if args.project is not None and (not args.launch or args.bridge):
        parser.error("--project requires --launch without --bridge")
    if args.wallpaper_mode is not None and not args.launch:
        parser.error("--wallpaper-mode requires --launch")
    signal.signal(signal.SIGINT, stop)
    signal.signal(signal.SIGTERM, stop)
    if args.launch:
        return launch(args)
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp:
        sender = Sender(udp, args.port, args.wallpaper_debug)
        if args.synthetic:
            start = time.monotonic()
            while not STOP and (not args.owner_pid or os.getppid() == args.owner_pid):
                pose, wide_x = synthetic_pose(time.monotonic() - start)
                sender.send(pose, wide_x=wide_x, state="synthetic" if pose is not None else "no_face")
                time.sleep(1 / 30)
        else:
            camera_loop(args, sender)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
