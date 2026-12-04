extends RefCounted
## Versioned loopback input. Receipt time, not a sender clock, drives loss recovery.

const TrackingTuning := preload("res://wallpaper/tracking_tuning.gd")
const SIGNAL_TIMEOUT_MS := 300
const MODE_SWITCH_SECONDS := 0.12
const DEBUG_STATES := ["tracking", "calibrating", "no_face", "locked", "waiting_camera", "synthetic"]

var socket := PacketPeerUDP.new()
var pose := Vector3.ZERO
## The virtual eye in fractions of the reference width, height and distance.
var view_motion := Vector3.ZERO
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
var _state := ""
var _captured_ms := -1.0
var _infer_ms := -1.0
var _samples: Array[int] = []
var _mode := TrackingTuning.TURN
var _switch_from := Vector3.ZERO
var _switch_elapsed := MODE_SWITCH_SECONDS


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
		_raw_position = Vector3(msg.x, msg.y, msg.z)
		_raw_rotation = Vector2(msg.yaw, msg.pitch)
		var wide: Variant = msg.get("wide_x")
		_have_wide_x = (wide is float or wide is int) and is_finite(wide) and absf(wide) <= 1.0
		_wide_x = float(wide) if _have_wide_x else _raw_position.x
	else:
		_raw_position = Vector3.ZERO
		_raw_rotation = Vector2.ZERO
		_wide_x = 0.0
		_have_wide_x = false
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


func update(delta: float) -> void:
	var now := Time.get_ticks_msec()
	for i in mini(socket.get_available_packet_count(), 128):
		ingest(socket.get_packet(), now)
	advance(delta, now)


func advance(delta: float, now: int) -> void:
	if _mode != _tuning.mode:
		_mode = _tuning.mode
		_switch_from = view_motion
		_switch_elapsed = 0.0
	var target := Vector3.ZERO
	var tau := 0.100
	var tracking := _valid and now - _received < SIGNAL_TIMEOUT_MS
	if tracking:
		var angular_deadzone := _tuning.number("angle_deadzone")
		# With the subject plane locked, the virtual eye moves opposite to the
		# look direction. V1 pitch is positive down, yaw is positive right.
		var vertical := _remove_deadzone(_raw_rotation.y, angular_deadzone)
		var horizontal: float
		if _mode == TrackingTuning.TURN:
			horizontal = -_remove_deadzone(_raw_rotation.x, angular_deadzone)
		else:
			var position_deadzone := _tuning.number("deadzone")
			horizontal = _remove_deadzone(_wide_x, position_deadzone)
			target.z = _remove_deadzone(_raw_position.z, position_deadzone)
		var planar := Vector2(horizontal, vertical).limit_length(1.0)
		target.x = planar.x
		target.y = planar.y
		# Follow noticeable moves quickly without applying their gain to stationary jitter.
		var moving := _tuning.number("moving_ms") / 1000.0
		tau = lerpf(maxf(0.065, moving), moving, smoothstep(0.015, 0.055, pose.distance_to(target)))
	pose = pose.lerp(target, 1.0 - exp(-delta / tau))
	if target == Vector3.ZERO and pose.length_squared() < 1.0e-8:
		pose = Vector3.ZERO
	var scaled := pose * Vector3(_tuning.number("horizontal"), _tuning.number("vertical"),
		_tuning.number("depth") if _mode == TrackingTuning.TRANSLATE else 0.0)
	# Apply the switch blend after the profile scales so a different travel
	# limit or direction cannot jump the rendered camera on the first frame.
	view_motion = _switch_from.lerp(scaled, smoothstep(0.0, MODE_SWITCH_SECONDS, _switch_elapsed))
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
	return {
		"state": state, "valid": valid, "raw": _raw_position, "turn": _raw_rotation,
		"mode": _mode, "wide_x": _wide_x, "have_wide_x": _have_wide_x,
		"motion": view_motion, "hz": _samples.size() if valid else 0,
		"age_ms": age, "infer_ms": _infer_ms if recent else -1.0,
	}
