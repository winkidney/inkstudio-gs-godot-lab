extends SceneTree

const HeadPose := preload("res://wallpaper/head_pose.gd")
const TrackingTuning := preload("res://wallpaper/tracking_tuning.gd")

var _failures := 0


func _initialize() -> void:
	_test_protocol()
	_test_modes()
	_test_response()
	_test_profile()
	print("Wallpaper pose and tuning: ", "PASS" if _failures == 0 else "FAIL")
	quit(0 if _failures == 0 else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures += 1
		print("FAIL: ", what)


static func _packet(x: float) -> Dictionary:
	return {"v": 1, "session": "1234567890abcdef", "seq": 1, "valid": true,
		"x": x, "y": 0, "z": 0, "yaw": 0, "pitch": 0}


static func _send(p: HeadPose, msg: Dictionary, now: int) -> void:
	p.ingest(JSON.stringify(msg).to_utf8_buffer(), now)


func _test_protocol() -> void:
	var tuning := TrackingTuning.new()
	tuning.select_mode(TrackingTuning.TRANSLATE)
	tuning.set_number("deadzone", 0)
	var p := HeadPose.new(tuning, true)
	var now := 1000
	var msg := _packet(0.5)
	msg.yaw = 1
	_send(p, msg, now)
	p.advance(1, now)
	_check(absf(p.pose.x - 0.5) < 0.001, "legacy V1 lateral packet ignores yaw")
	var legacy := p.diagnostic_snapshot(now, 10000.0)
	_check(legacy.state == "tracking" and legacy.age_ms == -1 and not legacy.have_wide_x,
		"legacy packet has no capture clock or wide X")
	msg.x = -1
	_send(p, msg, now)
	p.advance(1, now)
	_check(absf(p.pose.x - 0.5) < 0.001, "duplicate sequence ignored")
	msg.seq = 2
	msg.x = -2
	_send(p, msg, now)
	p.advance(1, now)
	_check(absf(p.pose.x - 0.5) < 0.001, "invalid range ignored")
	msg.seq = 3
	msg.x = -0.5
	msg.debug = {"state": "synthetic", "sample_ms": 10000, "infer_ms": 8.5}
	_send(p, msg, now + 10)
	var diag := p.diagnostic_snapshot(now + 12, 10020.0)
	_check(diag.state == "synthetic" and diag.age_ms == 20 and diag.infer_ms == 8.5
		and diag.hz == 2, "optional debug timestamps and packet rate")
	_check(p.diagnostic_snapshot(now + 12, 9000).age_ms == -1, "reject negative sample age")
	p.advance(1, now + 311)
	var lost := p.diagnostic_snapshot(now + 311, 10311.0)
	_check(p.pose.length() < 0.001 and lost.state == "lost" and lost.hz == 0, "monotonic timeout and smooth return")
	msg.seq = 4
	msg.valid = false
	msg.debug = {"state": "locked"}
	_send(p, msg, now + 320)
	_check(p.diagnostic_snapshot(now + 321, 10321.0).state == "locked", "distinguish locked from no packets")


func _test_modes() -> void:
	var tuning := TrackingTuning.new()
	var p := HeadPose.new(tuning, true)
	_check(tuning.mode == TrackingTuning.TURN, "turn mode is the default")
	var msg := _packet(1.0)
	msg.y = 1.0
	msg.z = 1.0
	msg.wide_x = 0.75
	_send(p, msg, 1000)
	p.advance(1, 1000)
	_check(p.view_motion == Vector3.ZERO, "seated mode ignores position and depth")
	msg.seq = 2
	msg.yaw = 1.0
	msg.pitch = -1.0
	_send(p, msg, 1000)
	p.advance(1, 1000)
	_check(p.view_motion.x < 0.0 and p.view_motion.y < 0.0 and p.view_motion.z == 0.0,
		"right/up look opens the frustum right/up from a virtual left/lower eye")
	_check(is_equal_approx(Vector2(p.pose.x, p.pose.y).length(), 1.0), "full diagonal stays within the motion budget")
	var previous := p.view_motion
	tuning.select_mode(TrackingTuning.TRANSLATE)
	p.advance(1.0 / 60.0, 1000)
	_check(p.view_motion == previous, "mode change starts at the last rendered eye position")
	for frame in 12:
		p.advance(1.0 / 60.0, 1016 + frame * 16)
	_check(p.view_motion.x > 0.0 and p.view_motion.y < 0.0, "lateral mode combines physical X and look-up pitch")
	var lateral := HeadPose.new(tuning, true)
	msg = _packet(0.0)
	msg.y = 1.0
	msg.yaw = 1.0
	_send(lateral, msg, 1000)
	lateral.advance(1, 1000)
	_check(lateral.view_motion == Vector3.ZERO, "lateral mode does not add yaw or vertical position")
	msg.seq = 2
	msg.x = 1.0
	msg.wide_x = 0.6
	_send(lateral, msg, 1000)
	lateral.advance(1, 1000)
	var mid := lateral.view_motion.x
	msg.seq = 3
	msg.wide_x = 0.9
	_send(lateral, msg, 1000)
	lateral.advance(1, 1000)
	_check(lateral.view_motion.x > mid + 0.04, "wide X keeps moving beyond the legacy saturation point")
	msg.seq = 4
	msg.wide_x = "bad"
	_send(lateral, msg, 1000)
	lateral.advance(1, 1000)
	_check(is_equal_approx(lateral.view_motion.x, TrackingTuning.MAX_HORIZONTAL),
		"bad optional wide input falls back to legacy X")


func _test_response() -> void:
	for id: String in TrackingTuning.MODES:
		var tuning := TrackingTuning.new()
		tuning.select_mode(id)
		var deadzone := tuning.number("angle_deadzone" if id == TrackingTuning.TURN else "deadzone")
		var wanted := (0.37 - deadzone) / (1.0 - deadzone)
		for hz in [60, 30]:
			var step := HeadPose.new(tuning)
			var sample := _packet(0.0)
			if id == TrackingTuning.TURN:
				sample.yaw = 0.37
			else:
				sample.wide_x = 0.37
			_send(step, sample, 1000)
			var frames := 0
			while frames < 12 and absf(step.pose.x) < wanted * 0.9:
				step.advance(1.0 / hz, 1000 + roundi(1000.0 * frames / hz))
				frames += 1
			var ms: float = 1000.0 * frames / hz
			print("%s %d Hz step t90: %.1f ms" % [id, hz, ms])
			_check(ms <= (80.0 if hz == 60 else 100.0), "responsive step")
	var jitter := HeadPose.new()
	for i in 10:
		var msg := _packet(0.0)
		msg.seq = i
		msg.pitch = 0.03 if i % 2 == 0 else -0.03
		_send(jitter, msg, 1000 + i * 33)
		jitter.advance(1.0 / 30, 1000 + i * 33)
	_check(jitter.pose == Vector3.ZERO, "small stationary jitter stays in deadzone")


func _test_profile() -> void:
	var path := OS.get_environment("TMPDIR")
	if path.is_empty():
		path = "/tmp"
	path = path.path_join("ink-wallpaper-tuning-%d.cfg" % OS.get_process_id())
	var tuning := TrackingTuning.new()
	tuning.set_number("horizontal", 0.11)
	tuning.select_mode(TrackingTuning.TRANSLATE)
	tuning.set_number("horizontal", 0.15)
	_check(tuning.save(path) == OK, "save profile")
	var restored := TrackingTuning.new()
	_check(restored.load_saved(path) == OK and restored.mode == TrackingTuning.TRANSLATE
		and is_equal_approx(restored.number("horizontal"), 0.15), "load explicitly saved mode")
	restored.reset()
	_check(is_equal_approx(restored.number("horizontal"), 0.20), "reset current mode defaults")
	restored.select_mode(TrackingTuning.TURN)
	_check(is_equal_approx(restored.number("horizontal"), 0.11), "other mode keeps its sliders")
	_check(restored.load_saved(path) == OK and restored.mode == TrackingTuning.TRANSLATE
		and is_equal_approx(restored.number("horizontal"), 0.15), "temporary reset and override do not write profile")
	var legacy := ConfigFile.new()
	legacy.set_value("tracking", "horizontal", 0.24)
	legacy.set_value("tracking", "vertical", 5.0)
	legacy.set_value("tracking", "depth", 0.07)
	legacy.set_value("tracking", "moving_ms", "invalid")
	_check(legacy.save(path) == OK and restored.load_saved(path) == OK and restored.mode == TrackingTuning.TURN
		and is_equal_approx(restored.number("horizontal"), 0.20), "old config starts with clean turn defaults")
	restored.select_mode(TrackingTuning.TRANSLATE)
	_check(is_equal_approx(restored.number("horizontal"), 0.24 * 9.0 / 16.0)
		and is_equal_approx(restored.number("vertical"), 0.16)
		and is_equal_approx(restored.number("depth"), 0.07) and restored.number("moving_ms") == 20.0,
		"legacy travel migrates to the lateral profile and clamps to its safe range")
	DirAccess.remove_absolute(path)
