extends RefCounted
## Timeline time is independent of wall time. Godot's fixed 60 Hz clock also
## advances the existing AnimationPlayers and GPU particles during a take.

const FPS := 60
const OUTPUT := Vector2i(1920, 1080)
const SFX := "res://addons/pixelfx_particles/sfx/"
const PROJECT_SFX := "res://audio/showreel/"
const PREROLL := 4
const StagePrograms := preload("res://showreel/stage_programs.gd")
const PERFORMANCES := {
	"kiln_breath": ["s20", "kilnPerformance"], "shrine_seasons": ["s18", "shrineSeasons"],
	"moon_fireworks": ["s15", "linkedFx"], "arena_lightning": ["s16", "linkedFx"], "summit_cast": ["s17", "linkedFx"],
}

var grid: Vector2i
var out_dir: String
var source_sha: String
var shots: Array[Dictionary] = []


func load_timeline(path: String, destination: String, scenes: Array[String]) -> String:
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		return "Invalid showreel JSON at line %d" % json.get_error_line()
	var data: Variant = json.data
	if not data is Dictionary or data.get("version") != 1 or data.get("fps") != FPS:
		return "Expected a version 1, 60 FPS showreel timeline"
	var art: Variant = data.get("grid")
	if not art is Array or art.size() != 2 or not _integer(art[0], 1) or not _integer(art[1], 1) or art[0] > OUTPUT.x or art[1] > OUTPUT.y:
		return "grid must contain two positive integers"
	grid = Vector2i(art[0], art[1])
	if OUTPUT.x % grid.x != 0 or OUTPUT.y % grid.y != 0 or OUTPUT.x * grid.y != OUTPUT.y * grid.x:
		return "grid must scale by an integer to 1920x1080 without changing aspect ratio"
	out_dir = ProjectSettings.globalize_path(destination).simplify_path()
	if not out_dir.is_absolute_path():
		return "Use an absolute showreel output directory"
	var dir := DirAccess.open(out_dir)
	if dir and (not dir.get_files().is_empty() or not dir.get_directories().is_empty()):
		return "The showreel output directory must be empty"
	source_sha = FileAccess.get_sha256(path)
	if not data.get("shots") is Array or data.shots.is_empty():
		return "A showreel requires at least one shot"
	var used: Dictionary = {}
	for shot: Variant in data.shots:
		if not shot is Dictionary or not shot.get("id") is String or shot.id.is_empty() or used.has(shot.id):
			return "Shot IDs must be nonempty and unique"
		if not scenes.has(shot.get("scene")) or not _integer(shot.get("frames"), 1):
			return "%s: expected an imported scene and a positive frame count" % shot.id
		var style: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/%s/style.json" % shot.scene))
		if not style is Dictionary or not _integer(shot.get("seed"), 0) or shot.seed != style.get("seed"):
			return "%s: seed does not match the imported scene" % shot.id
		var performance: Variant = shot.get("performance", "")
		if not performance is String:
			return "%s: this performance is not available in the imported scene" % shot.id
		var separate_clock := false
		if StagePrograms.PROFILES.has(performance):
			if not StagePrograms.matches(performance, shot.scene, style):
				return "%s: this stage does not match the imported scene" % shot.id
			separate_clock = true
		elif performance != "":
			var program: Array = PERFORMANCES.get(performance, [])
			if program.is_empty() or shot.scene != program[0] or not style.get(program[1], false):
				return "%s: this performance is not available in the imported scene" % shot.id
			separate_clock = program[1] == "linkedFx"
			if separate_clock and style[program[1]] != performance:
				return "%s: this linked program does not match the scene" % shot.id
		var clock: Variant = shot.get("clock", {})
		if not clock is Dictionary or not _number(clock.get("start", 0)) or not _number(clock.get("rate", 1)):
			return "%s: expected a finite scene clock" % shot.id
		var start := float(clock.get("start", 0))
		var rate := float(clock.get("rate", 1))
		if start < 0.0 or rate < 0.0 or not is_finite(start + rate * float(shot.frames) / FPS):
			return "%s: scene time must be finite and nondecreasing" % shot.id
		var fx_clock: Variant = shot.get("fx_clock", {})
		if (shot.has("fx_clock") and not separate_clock) or not fx_clock is Dictionary or not _number(fx_clock.get("start", 0)) or not _number(fx_clock.get("rate", 1)):
			return "%s: invalid performance clock" % shot.id
		var fx_start := float(fx_clock.get("start", 0))
		var fx_rate := float(fx_clock.get("rate", 1))
		if fx_start < 0.0 or fx_rate < 0.0 or not is_finite(fx_start + fx_rate * float(shot.frames) / FPS):
			return "%s: performance time must be finite and nondecreasing" % shot.id
		var keys := _camera_keys(shot)
		if keys.is_empty():
			return "%s: invalid camera keys or eight-direction orbit" % shot.id
		var events: Variant = shot.get("events", [])
		if not _valid_events(events, shot):
			return "%s: invalid or out-of-order event" % shot.id
		used[shot.id] = true
		shots.append({"id": shot.id, "scene": shot.scene, "seed": int(shot.seed), "frames": int(shot.frames),
			"scene_index": scenes.find(shot.scene), "start": start, "rate": rate, "keys": keys, "events": events,
			"performance": performance, "fx_start": fx_start, "fx_rate": fx_rate})
	return ""


static func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


static func _integer(value: Variant, lower: int) -> bool:
	return _number(value) and value >= lower and floorf(float(value)) == value


static func _pose(value: Dictionary) -> Dictionary:
	var yaw: Variant = value.get("yaw", 0.0)
	var pitch: Variant = value.get("pitch", 0.0)
	var zoom: Variant = value.get("zoom", 1.0)
	var pan: Variant = value.get("pan", [0, 0, 0])
	if not _number(yaw) or not _number(pitch) or not _number(zoom) or zoom <= 0.0:
		return {}
	if not pan is Array or pan.size() != 3 or not _number(pan[0]) or not _number(pan[1]) or not _number(pan[2]):
		return {}
	var offset := Vector3(pan[0], pan[1], pan[2])
	if not offset.is_finite():
		return {}
	return {"yaw": float(yaw), "pitch": float(pitch), "zoom": float(zoom), "pan": offset}


static func _camera_keys(shot: Dictionary) -> Array[Dictionary]:
	var keys: Array[Dictionary] = []
	if shot.has("orbit"):
		var spin: Variant = shot.orbit
		if shot.has("camera") or not spin is Dictionary:
			return []
		var pose := _pose(spin)
		var hold: Variant = spin.get("hold_frames")
		var move: Variant = spin.get("move_frames")
		if pose.is_empty() or not _integer(hold, 1) or not _integer(move, 1) or 8 * (hold + move) != shot.frames:
			return []
		for heading in 9:
			var key := pose.duplicate()
			key["frame"] = heading * int(hold + move)
			key["hold"] = int(hold)
			key["yaw"] = pose.yaw + heading * 45.0
			keys.append(key)
		return keys
	var input: Variant = shot.get("camera", [{"frame": 0}])
	if not input is Array or input.is_empty():
		return []
	var edge := -1
	for item: Variant in input:
		if not item is Dictionary or not _integer(item.get("frame"), 0) or not _integer(item.get("hold", 1), 1):
			return []
		var frame := int(item.frame)
		var hold := int(item.get("hold", 1))
		var key := _pose(item)
		if (keys.is_empty() and frame != 0) or frame <= edge or frame > shot.frames or key.is_empty():
			return []
		key["frame"] = frame
		key["hold"] = hold
		keys.append(key)
		edge = frame + hold - 1
	return keys


static func _valid_events(events: Variant, shot: Dictionary) -> bool:
	if not events is Array:
		return false
	var last := -1
	for cue: Variant in events:
		if not cue is Dictionary or not _integer(cue.get("frame"), 0) or cue.frame < last or cue.frame >= shot.frames:
			return false
		last = int(cue.frame)
		match cue.get("kind"):
			"frost_nova":
				if shot.scene != "s14" or not _integer(cue.get("take", 0), 0):
					return false
			"sound_clip":
				if not _valid_project_sound(cue):
					return false
			"sound":
				if not cue.get("effect") is String or not cue.get("phase") is String or not _number(cue.get("gain_db", 0.0)):
					return false
				if not (-100.0 <= float(cue.get("gain_db", 0.0)) and float(cue.get("gain_db", 0.0)) <= 12.0):
					return false
				var info := PfxEffect.sound_info(cue.effect)
				if not info.get("sound", false) or (cue.phase != "full" and not (cue.phase in info.get("phases", []))):
					return false
				if not FileAccess.file_exists(SFX + cue.effect + "/" + cue.phase + ".ogg"):
					return false
			_:
				return false
	return true


static func _valid_project_sound(cue: Dictionary) -> bool:
	var clip: Variant = cue.get("clip")
	var pan: Variant = cue.get("pan", 0.0)
	var gain: Variant = cue.get("gain_db", 0.0)
	if not clip is String or not clip.replace("-", "_").is_valid_ascii_identifier():
		return false
	if not _number(pan) or absf(float(pan)) > 1.0 or not _number(gain) or float(gain) < -100.0 or float(gain) > 12.0:
		return false
	var bank: Variant = JSON.parse_string(FileAccess.get_file_as_string(PROJECT_SFX + "manifest.json"))
	if not bank is Dictionary or bank.get("version") != 1 or not bank.get("clips") is Dictionary:
		return false
	var pin: Variant = bank.clips.get(clip)
	return pin is String and pin.length() == 64 and FileAccess.get_sha256(PROJECT_SFX + clip + ".wav") == pin


static func camera_at(keys: Array, frame: int) -> Dictionary:
	for i in range(1, keys.size()):
		var right: Dictionary = keys[i]
		if frame >= int(right.frame):
			continue
		var left: Dictionary = keys[i - 1]
		var end := int(left.frame) + int(left.hold) - 1
		if frame <= end:
			return left
		var u := float(frame - end) / float(int(right.frame) - end)
		u *= u * (3.0 - 2.0 * u)
		return {"yaw": lerpf(left.yaw, right.yaw, u), "pitch": lerpf(left.pitch, right.pitch, u),
			"zoom": lerpf(left.zoom, right.zoom, u), "pan": (left.pan as Vector3).lerp(right.pan, u)}
	return keys.back()


func record(browser: Node) -> void:
	# Core command-line options are consumed before OS.get_cmdline_args().
	# Check the delta seen by real particle and animation callbacks instead.
	await browser.get_tree().process_frame
	if not _fixed_clock(browser):
		_fail(browser, "Run --showreel with engine --fixed-fps 60 before the -- separator")
		return
	if DirAccess.make_dir_recursive_absolute(out_dir.path_join("frames")) != OK:
		_fail(browser, "Cannot create showreel output directory")
		return
	var manifest := {"version": 1, "timeline_sha256": source_sha, "fps": FPS, "grid": [grid.x, grid.y],
		"output": [OUTPUT.x, OUTPUT.y], "scale": roundi(float(OUTPUT.x) / grid.x), "no_fx": browser.suppress_fx,
		"engine": Engine.get_version_info()["string"], "gpu": RenderingServer.get_video_adapter_name(),
		"renderer": browser.renderer, "shots": [], "events": [], "frames": []}
	var frame := 0
	for shot in shots:
		browser.reel_performance = shot.performance
		browser._show(shot.scene_index)
		browser._showreel_step(shot.start, camera_at(shot.keys, 0), shot.fx_start)
		for i in PREROLL:
			await RenderingServer.frame_post_draw
			if not _fixed_clock(browser):
				_fail(browser, "Engine step was not 1/60 s at showreel frame %d" % frame)
				return
		manifest.shots.append({"id": shot.id, "scene": shot.scene, "seed": shot.seed,
			"first_frame": frame, "frames": shot.frames})
		if not shot.performance.is_empty():
			manifest.shots.back()["performance"] = shot.performance
		var next := 0
		for local in int(shot.frames):
			var pose := camera_at(shot.keys, local)
			browser._showreel_step(shot.start + shot.rate * local / FPS, pose, shot.fx_start + shot.fx_rate * local / FPS)
			while next < shot.events.size() and shot.events[next].frame == local:
				var cue: Dictionary = shot.events[next].duplicate()
				cue["local_frame"] = local
				cue["frame"] = frame
				cue["shot"] = shot.id
				cue["applied"] = not browser.suppress_fx
				if cue.applied and cue.kind == "frost_nova" and not browser._showreel_frost(int(cue.get("take", 0))):
					_fail(browser, "Frost nova was not available at frame %d" % frame)
					return
				manifest.events.append(cue)
				next += 1
			await RenderingServer.frame_post_draw
			var file := "frames/f%06d.png" % frame
			var dest := out_dir.path_join(file)
			var image: Image = browser.reel_view.get_texture().get_image()
			if image == null or image.get_size() != grid or browser.view.size != Vector2(grid) or browser.sub.size != grid:
				_fail(browser, "Wrong grid at frame %d: composite %s, rect %s, splats %s (expected %s)" % [
					frame, image.get_size() if image else Vector2i.ZERO, browser.view.size, browser.sub.size, grid])
				return
			image.convert(Image.FORMAT_RGB8)
			if image.save_png(dest) != OK:
				_fail(browser, "Cannot write %s" % dest)
				return
			manifest.frames.append({"frame": frame, "local_frame": local, "shot": shot.id,
				"scene_time": browser._scene_time(), "file": file, "sha256": FileAccess.get_sha256(dest),
				"yaw": pose.yaw, "camera": browser._camera_record()})
			frame += 1
		print("showreel ", shot.id, ": ", shot.frames, " frames")
	var result := FileAccess.open(out_dir.path_join("manifest.json"), FileAccess.WRITE)
	if result == null:
		_fail(browser, "Cannot write showreel manifest")
		return
	result.store_string(JSON.stringify(manifest, "  ", true, true) + "\n")
	result.close()
	print("showreel: ", frame, " frames at ", FPS, " FPS, grid ", grid, " → ", out_dir)
	browser.get_tree().quit()


static func _fixed_clock(browser: Node) -> bool:
	return absf(browser.get_process_delta_time() - 1.0 / FPS) < 1.0e-7


static func _fail(browser: Node, message: String) -> void:
	push_error(message)
	browser.get_tree().quit(2)
