extends RefCounted
## Sparse petals occupy the same world/depth buffer as the CAD assembly.
## The recipe saves release points and contact times, never animation frames.

const FrameSplats := preload("res://ink_frame_splats.gd")
var _root := Node3D.new()
var _emit: FrameSplats
var _drops: Array[Dictionary] = []
var _hz: float
var _cycle: int
var _linger: float
var _last := -1


func _init(stage: SubViewport, recipe: Dictionary) -> void:
	assert(int(recipe["schema"]) == 1)
	_hz = float(recipe["hz"])
	_cycle = int(recipe["cycle"])
	_linger = float(recipe["linger"])
	for drop: Dictionary in recipe["drops"]:
		var d := drop.duplicate()
		d["at"] = _vector(drop["at"])
		d["velocity"] = _vector(drop["velocity"])
		d["rgb"] = _vector(drop["color"]) / 255.0
		_drops.append(d)
	_root.name = "RockSakuraPetalFall"
	stage.add_child(_root)
	_emit = FrameSplats.new(_root, _drops.size())


func set_enabled(value: bool) -> void:
	_root.visible = value


func clear() -> void:
	_root.hide()
	_root.queue_free()


static func _vector(v: Array) -> Vector3:
	return Vector3(float(v[0]), float(v[1]), float(v[2]))


func tick(time: float, camera: Camera3D) -> void:
	if not _root.visible:
		return
	var phase_tick := posmod(roundi(time * _hz), _cycle)
	if phase_tick == _last:
		_emit.sort_soft(camera)
		return
	_last = phase_tick
	_emit.begin()
	for d in _drops:
		var age := float(posmod(phase_tick - int(d["tick"]), _cycle)) / _hz
		var flight := float(d["flight"])
		var landed := bool(d["landed"])
		var duration := flight + (_linger if landed else 0.0)
		if age >= duration or age <= 0.0:
			continue
		var travel := minf(age, flight)
		var s := travel - .16 * (1.0 - exp(-travel / .16))
		var p := float(d["phase"])
		var swirl := float(d["swirl"])
		var origin: Vector3 = d["at"]
		var velocity: Vector3 = d["velocity"]
		var point := origin + velocity * s + Vector3(
			swirl * (sin(p + 2.3 * s) - sin(p)), 0.0,
			.74 * swirl * (cos(p + 1.86 * s) - cos(p)))
		var spin := p + travel * float(d["spin"])
		var tilt := .82 * sin(spin * .73)
		var size := float(d["size"])
		var axis := Vector3(cos(spin) * cos(tilt), sin(tilt), sin(spin) * cos(tilt)) * .047 * size
		var width := (.023 + .014 * absf(cos(spin))) * size
		var tail := clampf((duration - age) / (_linger if landed else .38), 0.0, 1.0)
		var alpha := 1.56 * minf(1.0, age / .24) * tail
		_emit.streak(point - axis, point + axis, width, d["rgb"], alpha)
	_emit.finish()
	_emit.sort_soft(camera)
