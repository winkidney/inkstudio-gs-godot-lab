extends RefCounted
## The endpoints are CAD-swept world tracks, not screen-space graphics. The
## hard native splats share the opaque stage depth and normal final palette.

const FrameSplats := preload("res://ink_frame_splats.gd")
const ARENA := "arena_lightning"
const SUMMIT := "summit_cast"
const FPS := 60
const RING_WALK: Array[Vector2] = [
	Vector2(32, 0.0), Vector2(52, 0.12), Vector2(85, 0.36), Vector2(112, 0.58),
	Vector2(122, 0.85), Vector2(124, 1.0), Vector2(131, 0.98), Vector2(152, 0.65),
	Vector2(175, 0.45), Vector2(177, 0.70), Vector2(186, 0.28), Vector2(212, 0.09), Vector2(241, 0.0)]
const COLUMN_WALK: Array[Vector2] = [
	Vector2(122, 0.0), Vector2(124, 1.0), Vector2(131, 0.98), Vector2(142, 0.80),
	Vector2(161, 0.47), Vector2(175, 0.15), Vector2(177, 0.36), Vector2(191, 0.05), Vector2(203, 0.0)]
const STAIR_WALK: Array[Vector2] = [
	Vector2(86, 0.0), Vector2(117, 0.18), Vector2(125, 0.87), Vector2(132, 0.95),
	Vector2(150, 0.54), Vector2(176, 0.19), Vector2(178, 0.33), Vector2(213, 0.0)]
const CHARRING: Array[Vector2] = [
	Vector2(80, 0.0), Vector2(82, 0.86), Vector2(86, 1.0), Vector2(131, 0.90),
	Vector2(179, 0.80), Vector2(216, 0.72), Vector2(245, 0.68)]

var _root := Node3D.new()
var _emit: FrameSplats
var _track: Array[Dictionary] = []
var _last := -1
var _first := 1000000
var _over := -1


func _init(stage: SubViewport, program: String, light_meta: Dictionary) -> void:
	if program != ARENA and program != SUMMIT:
		push_error("Unsupported world-wonder response " + program)
		_root.free()
		return
	var recipe: Dictionary = light_meta.get("debris", {})
	if light_meta.get("program", "") != program or int(recipe.get("sample_hz", 0)) != FPS:
		push_error("World-wonder debris trajectory recipe is missing or mismatched: " + program)
		_root.free()
		return
	for row: Array in recipe["tracks"]:
		var xyz := PackedFloat32Array(row[4])
		var at := int(row[0])
		var length := int(xyz.size() / 3.0)
		if length < 2 or length * 3 != xyz.size():
			push_error("Invalid world-wonder trajectory sample count: " + program)
			_root.free()
			return
		var rest := int(row[1])
		var rgb := int(row[3])
		_track.append({"at":at, "length":length, "rest":rest, "xyz":xyz, "radius":float(row[2]),
			"color":Vector3((rgb >> 16) & 255, (rgb >> 8) & 255, rgb & 255) / 255.0})
		_first = mini(_first, at)
		_over = maxi(_over, at + length + rest)
	if _track.is_empty():
		push_error("World-wonder debris trajectory is empty: " + program)
		_root.free()
		return
	_root.name = "ArenaImpactSparks" if program == ARENA else "SummitFallingRunes"
	stage.add_child(_root)
	_emit = FrameSplats.new(_root, _track.size())


func set_enabled(value: bool) -> void:
	if _emit and _root.visible != value:
		_root.visible = value
		_last = -1
		if not value:
			_emit.begin()
			_emit.finish()


func clear() -> void:
	if _emit:
		_root.hide()
		_root.queue_free()
		_emit = null


static func _pt(a: PackedFloat32Array, i: int) -> Vector3:
	var k := i * 3
	return Vector3(a[k], a[k + 1], a[k + 2])


func tick(frame: int) -> void:
	if not _emit or not _root.visible or frame == _last:
		return
	var was := _last
	_last = frame
	if (frame < _first and was < _first) or (frame >= _over and was >= _over):
		return
	_emit.begin()
	for d in _track:
		var age := frame - int(d["at"])
		var flights := int(d["length"])
		var ttl := flights + int(d["rest"])
		if age < 0 or age >= ttl:
			continue
		var key := mini(age, flights - 1)
		var xyz: PackedFloat32Array = d["xyz"]
		var p := _pt(xyz, key)
		var q := p
		if age < flights and key > 0:
			q = p.lerp(_pt(xyz, key - 1), 0.82)
		var live := minf(1.0, float(ttl - age) * 0.30)
		var width := float(d["radius"]) * lerpf(.64, 1.0, live)
		# No additive fog, even on the last few frames. Tiny hard embers
		# narrow to a point and then leave the shared art raster.
		_emit.streak(p, q, width, d["color"], lerpf(1.10, 2.62, live), true)
	_emit.finish()


static func _curve(frame: int, keys: Array[Vector2]) -> float:
	if frame < int(keys[0].x):
		return 0.0
	for i in range(1, keys.size()):
		var p := keys[i - 1]
		var q := keys[i]
		if frame <= int(q.x):
			return lerpf(p.y, q.y, smoothstep(p.x, q.x, float(frame)))
	return keys[-1].y


static func _hit(frame: int, peak: int, decay: float) -> float:
	var d := float(frame - peak)
	if d < -1.0 or d > decay:
		return 0.0
	if d < 0.0:
		return .22
	return 1.0 - smoothstep(0.0, decay, d)


static func response(program: String, frame: int) -> Vector4:
	if program == ARENA and frame >= 36 and frame < 246:
		var lead := .17 * smoothstep(36.0, 79.0, float(frame)) * (1.0 - smoothstep(79.0, 81.0, float(frame)))
		var a := _hit(frame, 81, 10.0)
		var b := .55 * _hit(frame, 98, 7.0)
		var c := .34 * _hit(frame, 111, 6.0)
		var impulse := maxf(a, maxf(b, c))
		return Vector4(maxf(lead, impulse), .92 * impulse, .70 * impulse, _curve(frame, CHARRING))
	if program == SUMMIT and frame >= 32 and frame < 266:
		return Vector4(_curve(frame, RING_WALK), _curve(frame, COLUMN_WALK), _curve(frame, STAIR_WALK), 0.0)
	return Vector4.ZERO
