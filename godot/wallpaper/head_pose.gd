extends RefCounted
## Versioned loopback input. Receipt time, not a sender clock, drives loss recovery.

var socket := PacketPeerUDP.new()
var pose := Vector3.ZERO
var _target := Vector3.ZERO
var _session := ""
var _sequence := -1.0
var _received := -1000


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
	var next := Vector3.ZERO
	if msg.valid:
		for key in ["x", "y", "z", "yaw", "pitch"]:
			var n: Variant = msg.get(key)
			if not (n is float or n is int) or not is_finite(n) or absf(n) > 1.0:
				return
		next = Vector3(clampf(msg.x + msg.yaw * 0.2, -1.0, 1.0),
			clampf(msg.y + msg.pitch * 0.2, -1.0, 1.0), msg.z)
	_session = session
	_sequence = seq
	_received = now
	_target = next


func update(delta: float) -> void:
	var now := Time.get_ticks_msec()
	for i in mini(socket.get_available_packet_count(), 128):
		ingest(socket.get_packet(), now)
	if now - _received >= 300:
		_target = Vector3.ZERO
	pose = pose.lerp(_target, 1.0 - exp(-delta / 0.075))
