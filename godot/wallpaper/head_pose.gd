extends RefCounted
## Versioned loopback input. Receipt time, not a sender clock, drives loss recovery.

const TrackingTuning := preload("res://wallpaper/tracking_tuning.gd")
const SIGNAL_TIMEOUT_MS := 300
const NO_FACE_GRACE_MS := 120
const SETTLE_MS := 150
const MODE_SWITCH_SECONDS := 0.12
const DEBUG_STATES := ["tracking", "calibrating", "no_face", "locked", "waiting_camera", "synthetic"]

var socket := PacketPeerUDP.new()
var pose := Vector3.ZERO
## The virtual eye in fractions of the reference width, height and distance.
var view_motion := Vector3.ZERO
var view_widen := 0.0
var _tuning: TrackingTuning
var _diagnostics: bool
var _raw_position := Vector3.ZERO
var _raw_rotation := Vector2.ZERO
var _wide_x := 0.0
var _have_wide_x := false
var _valid := false
var _session := ""
var _sequence := -1.0
var _received := -1000
var _last_valid := -1000
var _state := ""
var _captured_ms := -1.0
var _infer_ms := -1.0
var _samples: Array[int] = []
var _mode := TrackingTuning.TURN
var _switch_from := Vector3.ZERO
var _switch_from_widen := 0.0
var _switch_elapsed := MODE_SWITCH_SECONDS
var _target := Vector3.ZERO
var _anchor := Vector3.ZERO
var _holding := true
var _crossing := Vector3.ZERO
var _settle_samples: Array[Vector3] = []
var _settle_since := 0
var _settle_min := Vector3.ZERO
var _settle_max := Vector3.ZERO


func _init(tuning: TrackingTuning = null, diagnostics := false) -> void:
	_tuning = tuning if tuning != null else TrackingTuning.new()
	_mode = _tuning.mode
	_diagnostics = diagnostics


func listen(port: int) -> Error:
	return socket.bind(port, "127.0.0.1", 16384)


func ingest(bytes: PackedByteArray, now: int) -> void:
	if bytes.size() > 512:
		return
	var msg: Variant = JSON.parse_string(bytes.get_string_from_utf8())
	if not msg is Dictionary or msg.get("v") != 1 or not msg.get("valid") is bool:
		return
	var seq: Variant = msg.get("seq")
	var session: Variant = msg.get("session")
	if not (seq is float or seq is int) or not is_finite(seq) or seq < 0 or floor(seq) != seq:
		return
	if not session is String or session.length() != 16:
		return
	if session == _session and seq <= _sequence:
		return
	if msg.valid:
		for key in ["x", "y", "z", "yaw", "pitch"]:
			var n: Variant = msg.get(key)
			if not (n is float or n is int) or not is_finite(n) or absf(n) > 1.0:
				return
	_sync_mode(now)
	if session != _session or now - _received >= SIGNAL_TIMEOUT_MS:
		_last_valid = -1000
		_reset_gate()
	elif not _valid and now - _last_valid >= NO_FACE_GRACE_MS:
		_reset_gate()
	elif now - _received >= NO_FACE_GRACE_MS:
		_clear_confirmation()
	if msg.valid:
		_raw_position = Vector3(msg.x, msg.y, msg.z)
		_raw_rotation = Vector2(msg.yaw, msg.pitch)
		var wide: Variant = msg.get("wide_x")
		_have_wide_x = (wide is float or wide is int) and is_finite(wide) and absf(wide) <= 1.0
		_wide_x = float(wide) if _have_wide_x else _raw_position.x
		_last_valid = now
		_accept_drive(_mapped_pose(), now)
	else:
		_raw_position = Vector3.ZERO
		_raw_rotation = Vector2.ZERO
		_wide_x = 0.0
		_have_wide_x = false
		_clear_confirmation()
	_valid = msg.valid
	_session = session
	_sequence = seq
	_received = now
	if _diagnostics:
		_read_diagnostics(msg.get("debug"), now)


func _read_diagnostics(data: Variant, now: int) -> void:
	_state = "tracking" if _valid else "no_face"
	_captured_ms = -1.0
	_infer_ms = -1.0
	if data is Dictionary:
		var state: Variant = data.get("state")
		if state is String and state in DEBUG_STATES:
			_state = state
		_captured_ms = _optional_ms(data.get("sample_ms"), 1.0e15)
		_infer_ms = _optional_ms(data.get("infer_ms"), 10000.0)
	if _valid:
		while not _samples.is_empty() and (_samples[0] <= now - 1000 or _samples.size() >= 128):
			_samples.pop_front()
		_samples.append(now)


static func _optional_ms(value: Variant, limit: float) -> float:
	if (value is float or value is int) and is_finite(value) and value >= 0.0 and value <= limit:
		return float(value)
	return -1.0


static func _remove_deadzone(value: float, threshold: float) -> float:
	return signf(value) * maxf(0.0, absf(value) - threshold) / (1.0 - threshold)


func _mapped_pose() -> Vector3:
	var angular_deadzone := _tuning.number("angle_deadzone")
	# With the subject plane locked, the virtual eye moves opposite to the
	# look direction. V1 pitch is positive down, yaw is positive right.
	var vertical := _remove_deadzone(_raw_rotation.y, angular_deadzone)
	var horizontal: float
	var depth := 0.0
	if _mode == TrackingTuning.TURN:
		horizontal = -_remove_deadzone(_raw_rotation.x, angular_deadzone)
	else:
		var position_deadzone := _tuning.number("deadzone")
		horizontal = _remove_deadzone(_wide_x, position_deadzone)
		if _tuning.number("depth") > 0.0:
			depth = _remove_deadzone(_raw_position.z, position_deadzone)
	var planar := Vector2(horizontal, vertical).limit_length(1.0)
	return Vector3(planar.x, planar.y, depth)


func _clear_confirmation() -> void:
	_crossing = Vector3.ZERO
	_settle_samples.clear()


func _reset_gate() -> void:
	_holding = true
	_anchor = Vector3.ZERO
	_target = Vector3.ZERO
	_clear_confirmation()


func _accept_drive(drive: Vector3, now: int) -> void:
	var threshold := _tuning.number("stillness")
	if threshold == 0.0:
		_holding = false
		_clear_confirmation()
		_target = drive
		return
	if _holding:
		var diff := drive - _anchor
		var crossing := Vector3.ZERO
		for axis in 3:
			if absf(diff[axis]) > threshold:
				crossing[axis] = signf(diff[axis])
		var same_side := _crossing * crossing
		_crossing = crossing
		if same_side.x <= 0.0 and same_side.y <= 0.0 and same_side.z <= 0.0:
			return
		_holding = false
		_clear_confirmation()
	_target = drive
	_settle_min = _settle_min.min(drive)
	_settle_max = _settle_max.max(drive)
	if _settle_samples.is_empty() or _settle_samples.size() >= 32 \
		or _largest_axis(_settle_max - _settle_min) > 2.0 * threshold:
		_settle_samples.clear()
		_settle_min = drive
		_settle_max = drive
		_settle_since = now
	_settle_samples.append(drive)
	var n := _settle_samples.size()
	if n >= 3 and now - _settle_since >= SETTLE_MS:
		# Compare the two half-windows so a coherent slow move doesn't look
		# like jitter just because it still fits in a narrow band.
		var middle := n >> 1
		if _largest_axis(_mean_pose(0, middle) - _mean_pose(middle, n)) <= threshold * 0.5:
			_anchor = _median_pose(0, n)
			_target = _anchor
			_holding = true
		_settle_samples.clear()


static func _largest_axis(value: Vector3) -> float:
	var magnitude := value.abs()
	return maxf(magnitude.x, maxf(magnitude.y, magnitude.z))


func _mean_pose(begin: int, end: int) -> Vector3:
	var sum := Vector3.ZERO
	for i in range(begin, end):
		sum += _settle_samples[i]
	return sum / float(end - begin)


func _median_pose(begin: int, end: int) -> Vector3:
	var result := Vector3.ZERO
	for axis in 3:
		var values := PackedFloat32Array()
		for i in range(begin, end):
			values.append(_settle_samples[i][axis])
		values.sort()
		var mid := values.size() >> 1
		result[axis] = values[mid] if values.size() % 2 == 1 else (values[mid - 1] + values[mid]) * 0.5
	return result


func _tracking(now: int) -> bool:
	return _valid and now - _received < SIGNAL_TIMEOUT_MS


func _brief_dropout(now: int) -> bool:
	return not _valid and now - _last_valid < NO_FACE_GRACE_MS


func _sync_mode(now: int) -> void:
	if _mode == _tuning.mode:
		return
	_mode = _tuning.mode
	_switch_from = view_motion
	_switch_from_widen = view_widen
	_switch_elapsed = 0.0
	_reset_gate()
	if _tracking(now):
		_anchor = _mapped_pose()
		_target = _anchor


func update(delta: float) -> void:
	var now := Time.get_ticks_msec()
	for i in mini(socket.get_available_packet_count(), 128):
		ingest(socket.get_packet(), now)
	advance(delta, now)


func advance(delta: float, now: int) -> void:
	_sync_mode(now)
	if _brief_dropout(now):
		return
	var tau := 0.100
	if _tracking(now):
		var moving := _tuning.number("moving_ms") / 1000.0
		tau = lerpf(maxf(0.065, moving), moving, smoothstep(0.015, 0.055, pose.distance_to(_target)))
	else:
		_reset_gate()
	pose = pose.lerp(_target, 1.0 - exp(-delta / tau))
	if _holding and pose.distance_squared_to(_target) < 1.0e-6:
		pose = _target
	var scaled := pose * Vector3(_tuning.number("horizontal"), _tuning.number("vertical"),
		_tuning.number("depth") if _mode == TrackingTuning.TRANSLATE else 0.0)
	var planar_motion := Vector2(pose.x, pose.y).length()
	var widen := _tuning.number("motion_widen") * smoothstep(0.04, 1.0, planar_motion)
	# Apply the switch blend after the profile scales so a different travel
	# limit or direction cannot jump the rendered camera on the first frame.
	var blend := smoothstep(0.0, MODE_SWITCH_SECONDS, _switch_elapsed)
	view_motion = _switch_from.lerp(scaled, blend)
	view_widen = lerpf(_switch_from_widen, widen, blend)
	_switch_elapsed = minf(MODE_SWITCH_SECONDS, _switch_elapsed + delta)


func diagnostic_snapshot(now: int, unix_ms: float) -> Dictionary:
	var recent := not _session.is_empty() and now - _received < SIGNAL_TIMEOUT_MS
	var valid := recent and _valid
	var state := _state if recent else ("waiting" if _session.is_empty() else "lost")
	var age := unix_ms - _captured_ms
	# The wall clock is shared across processes only for diagnostics. Clock jumps
	# and older senders must not affect the monotonic timeout or camera filter.
	if not recent or _captured_ms < 0.0 or age < 0.0 or age > 10000.0:
		age = -1.0
	while not _samples.is_empty() and _samples[0] <= now - 1000:
		_samples.pop_front()
	var filter_state := "lost"
	if _brief_dropout(now) or (valid and _holding and pose == _target and _switch_elapsed >= MODE_SWITCH_SECONDS):
		filter_state = "hold"
	elif valid:
		filter_state = "follow"
	return {
		"state": state, "filter_state": filter_state, "valid": valid, "raw": _raw_position, "turn": _raw_rotation,
		"mode": _mode, "wide_x": _wide_x, "have_wide_x": _have_wide_x,
		"motion": view_motion, "widen": view_widen, "hz": _samples.size() if valid else 0,
		"age_ms": age, "infer_ms": _infer_ms if recent else -1.0,
	}
