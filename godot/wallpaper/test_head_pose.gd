extends SceneTree

const HeadPose := preload("res://wallpaper/head_pose.gd")
const TrackingTuning := preload("res://wallpaper/tracking_tuning.gd")

var _failures := 0


func _initialize() -> void:
	_test_protocol()
	_test_modes()
	_test_response()
	_test_stillness()
	_test_motion_widen()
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
	tuning.set_number("stillness", 0)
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
	msg.seq += 1
	_send(p, msg, 1000)
	p.advance(1, 1000)
	_check(p.view_motion.x < 0.0 and p.view_motion.y < 0.0 and p.view_motion.z == 0.0,
		"right/up look opens the frustum right/up from a virtual left/lower eye")
	_check(is_equal_approx(Vector2(p.pose.x, p.pose.y).length(), 1.0), "full diagonal stays within the motion budget")
	var previous := p.view_motion
	var previous_widen := p.view_widen
	tuning.select_mode(TrackingTuning.TRANSLATE)
	tuning.set_number("motion_widen", 0.23)
	p.advance(1.0 / 60.0, 1000)
	_check(p.view_motion == previous and is_equal_approx(p.view_widen, previous_widen),
		"mode change starts at the last rendered eye position and field of view")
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
	msg.seq += 1
	_send(lateral, msg, 1000)
	lateral.advance(1, 1000)
	var mid := lateral.view_motion.x
	msg.seq += 1
	msg.wide_x = 0.9
	_send(lateral, msg, 1000)
	lateral.advance(1, 1000)
	_check(lateral.view_motion.x > mid + 0.04, "wide X keeps moving beyond the legacy saturation point")
	msg.seq += 1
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
			var sample_every := 2 if hz == 60 else 1
			var frames := 0
			while frames < 12 and absf(step.pose.x) < wanted * 0.9:
				var now := 1000 + roundi(1000.0 * frames / hz)
				if frames % sample_every == 0:
					sample.seq += 1
					_send(step, sample, now)
				step.advance(1.0 / hz, now)
				frames += 1
			var ms: float = 1000.0 * frames / hz
			print("%s 30 Hz input / %d Hz render step t90: %.1f ms" % [id, hz, ms])
			_check(ms <= 120.0, "responsive step after two real samples")
	var jitter := HeadPose.new()
	for i in 10:
		var msg := _packet(0.0)
		msg.seq = i
		msg.pitch = 0.03 if i % 2 == 0 else -0.03
		_send(jitter, msg, 1000 + i * 33)
		jitter.advance(1.0 / 30, 1000 + i * 33)
	_check(jitter.pose == Vector3.ZERO, "small stationary jitter stays in deadzone")


func _test_stillness() -> void:
	for id: String in TrackingTuning.MODES:
		var tuning := TrackingTuning.new()
		tuning.select_mode(id)
		var p := HeadPose.new(tuning, true)
		var sample := _packet(0.0)
		var now := 1000
		for i in 95:
			var noise := 0.028 if i % 2 == 0 else -0.028
			var x := noise + (0.42 if i >= 20 else 0.0)
			sample.yaw = x
			sample.wide_x = x
			sample.pitch = -noise - (0.30 if i >= 20 else 0.0)
			sample.z = 0.7 if i % 2 == 0 else -0.7
			sample.seq += 1
			_send(p, sample, now)
			p.advance(1.0 / 30.0, now)
			if i == 19:
				_check(p.view_motion == Vector3.ZERO, id + " stationary at neutral stays centred")
			now += 33
		var held := p.view_motion
		var widen := p.view_widen
		_check(absf(held.x) > 0.10 and held.y < -0.06 and widen > 0.0, id + " can hold off centre")
		_check(p.diagnostic_snapshot(now, 0.0).filter_state == "hold", id + " HUD reports a settled lock")
		var drift := 0.0
		var widen_drift := 0.0
		for i in 60:
			var noise := 0.028 * sin(float(i) * 1.7)
			sample.yaw = 0.42 + noise
			sample.wide_x = 0.42 + noise
			sample.pitch = -0.30 - noise
			sample.seq += 1
			_send(p, sample, now)
			p.advance(1.0 / 30.0, now)
			drift = maxf(drift, p.view_motion.distance_to(held))
			widen_drift = maxf(widen_drift, absf(p.view_widen - widen))
			now += 33
		_check(drift == 0.0 and widen_drift == 0.0, "%s stationary drift %.6f / widen %.6f" % [id, drift, widen_drift])
		var spike := sample.duplicate()
		spike.seq += 1
		spike.yaw = -0.95
		spike.wide_x = -0.95
		_send(p, spike, now)
		for i in 4:
			p.advance(1.0 / 60.0, now + i * 16)
		_check(p.view_motion == held and p.view_widen == widen, id + " no release from one packet rendered four times")
		now += 66
		sample.seq += 2
		_send(p, sample, now)
		p.advance(1.0 / 30.0, now)
		var loss := sample.duplicate()
		loss.seq += 1
		loss.valid = false
		_send(p, loss, now + 33)
		p.advance(1.0 / 30.0, now + 33)
		p.advance(1.0 / 30.0, now + 99)
		_check(p.view_motion == held and p.view_widen == widen, id + " brief no-face holds position and widening")
		sample.seq += 2
		_send(p, sample, now + 110)
		p.advance(1.0 / 30.0, now + 110)
		_check(p.view_motion == held and p.view_widen == widen, id + " same pose resumes without a jump")
		loss.seq = sample.seq + 1
		_send(p, loss, now + 143)
		p.advance(1.0, now + 231)
		_check(p.view_motion == Vector3.ZERO and p.view_widen == 0.0, id + " persistent no-face restores the centre")
		_check(p.diagnostic_snapshot(now + 231, 0.0).filter_state == "lost", id + " HUD distinguishes a loss from a lock")


func _test_motion_widen() -> void:
	var tuning := TrackingTuning.new()
	var p := HeadPose.new(tuning)
	tuning.set_number("motion_widen", 0.30)
	p.advance(1.0, 1000)
	_check(p.view_widen == 0.0, "motion widening leaves the neutral frame alone")
	var msg := _packet(0.0)
	msg.pitch = -1.0
	_send(p, msg, 1000)
	msg.seq += 1
	_send(p, msg, 1033)
	p.advance(1.0, 1033)
	_check(is_equal_approx(p.view_motion.y, -0.32) and is_equal_approx(p.view_widen, 0.30),
		"full pitch uses 32 percent travel and the selected widening")
	tuning.set_number("motion_widen", 0.0)
	p.advance(1.0, 1033)
	_check(is_equal_approx(p.view_motion.y, -0.32) and p.view_widen == 0.0,
		"adjusting widening does not change the pitch reveal")
	tuning.set_number("motion_widen", 0.16)
	p.advance(1.0, 1033)
	_check(is_equal_approx(p.view_widen, 0.16), "live widening can be restored")
	p.advance(1.0, 1334)
	_check(p.view_widen == 0.0 and p.view_motion == Vector3.ZERO, "loss restores the original field of view")


func _test_profile() -> void:
	var path := OS.get_environment("TMPDIR")
	if path.is_empty():
		path = "/tmp"
	path = path.path_join("ink-wallpaper-tuning-%d.cfg" % OS.get_process_id())
	var tuning := TrackingTuning.new()
	tuning.set_number("horizontal", 0.11)
	tuning.set_number("stillness", 0.08)
	_check(tuning.framing == TrackingTuning.FRAMING_FIXED, "fixed whale size is the default")
	tuning.select_framing(TrackingTuning.FRAMING_SCALE)
	tuning.select_mode(TrackingTuning.TRANSLATE)
	tuning.set_number("horizontal", 0.15)
	_check(tuning.save(path) == OK, "save profile")
	var restored := TrackingTuning.new()
	_check(restored.load_saved(path) == OK and restored.mode == TrackingTuning.TRANSLATE
		and is_equal_approx(restored.number("horizontal"), 0.15)
		and restored.framing == TrackingTuning.FRAMING_SCALE
		and is_equal_approx(restored.number("stillness"), 0.05), "load tracking mode and global whale size")
	restored.reset()
	_check(is_equal_approx(restored.number("horizontal"), 0.40), "reset current mode defaults")
	restored.select_mode(TrackingTuning.TURN)
	_check(is_equal_approx(restored.number("horizontal"), 0.11)
		and is_equal_approx(restored.number("stillness"), 0.08), "other mode keeps its sliders")
	_check(restored.load_saved(path) == OK and restored.mode == TrackingTuning.TRANSLATE
		and is_equal_approx(restored.number("horizontal"), 0.15), "temporary reset and override do not write profile")
	var legacy := ConfigFile.new()
	legacy.set_value("tracking", "horizontal", 0.24)
	legacy.set_value("tracking", "vertical", 5.0)
	legacy.set_value("tracking", "depth", 0.07)
	legacy.set_value("tracking", "moving_ms", "invalid")
	_check(legacy.save(path) == OK and restored.load_saved(path) == OK and restored.mode == TrackingTuning.TURN
		and is_equal_approx(restored.number("horizontal"), 0.40)
		and is_equal_approx(restored.number("stillness"), 0.05)
		and restored.framing == TrackingTuning.FRAMING_FIXED, "old config starts with clean turn and size defaults")
	restored.select_mode(TrackingTuning.TRANSLATE)
	_check(is_equal_approx(restored.number("horizontal"), 0.24 * 9.0 / 16.0)
		and is_equal_approx(restored.number("vertical"), 0.32)
		and is_equal_approx(restored.number("depth"), 0.07) and restored.number("moving_ms") == 20.0,
		"legacy travel migrates to the lateral profile and clamps to its safe range")
	var old_ranges := ConfigFile.new()
	old_ranges.set_value("tracking", "mode", "turn")
	old_ranges.set_value("tracking.turn", "horizontal", 0.20)
	old_ranges.set_value("tracking.turn", "vertical", 0.13)
	old_ranges.set_value("tracking.translate", "vertical", 0.16)
	_check(old_ranges.save(path) == OK and restored.load_saved(path) == OK
		and is_equal_approx(restored.number("horizontal"), 0.40)
		and is_equal_approx(restored.number("vertical"), 0.13), "old full range expands, smaller custom value is kept")
	restored.select_mode(TrackingTuning.TRANSLATE)
	_check(is_equal_approx(restored.number("vertical"), 0.32), "other profile's old full range expands independently")
	restored.set_number("horizontal", 0.20)
	restored.set_number("motion_widen", 0.19)
	_check(restored.save(path) == OK and restored.load_saved(path) == OK
		and is_equal_approx(restored.number("motion_widen"), 0.19)
		and is_equal_approx(restored.number("horizontal"), 0.20),
		"explicit new profile choices survive reload")
	DirAccess.remove_absolute(path)
