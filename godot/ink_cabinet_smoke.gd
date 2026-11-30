extends RefCounted
## Cabinet's self-shading K.smoke (ke-volume.js) and curl field (k7-particles.js).
## Ink Studio (c) 2026 siliconjungle, MIT. See docs/third-party/ink-studio-LICENSE.txt.

const FrameSplats := preload("res://ink_frame_splats.gd")
const DT := 1.0 / 30.0
const CAPACITY := 150
const CELL := 0.55
const RISE := 2.1
var _emitter: FrameSplats
var _origin: Vector3
var _ramp := PackedVector3Array()
var _last_tick := 0
var _carry := 0.0
var _born := 0
var _puffs: Array[Puff] = []
var _samples := {}
var _needs_rebuild := false

class Puff:
	var p: Vector3
	var v: Vector3
	var age := 0.0
	var life: float
	var size_gain: float
	var size: float
	var density: float


func _init(parent: Node, program: Dictionary, fog: Dictionary) -> void:
	_emitter = FrameSplats.new(parent, CAPACITY)
	var at: Array = program["origin"]
	_origin = Vector3(at[0], at[1], at[2])
	for h in program["palette"]:
		var rgb := int(h)
		_ramp.append(Vector3((rgb >> 16) & 255, (rgb >> 8) & 255, rgb & 255) / 255.0)
	if not fog.is_empty():
		var rgb: Array = fog["color"]
		_emitter.set_parameter("legacy_fog", true)
		_emitter.set_parameter("legacy_color", Vector3(rgb[0], rgb[1], rgb[2]))
		_emitter.set_parameter("legacy_params", Vector4(fog["start"], fog["max"], fog["near"], fog["span"]))


func clear() -> void:
	_emitter.clear()


static func _hash(a: int, b: int, c: int = 0) -> float:
	var v := sin(a * 127.1 + b * 311.7 + c * 74.7) * 43758.5453
	return v - floorf(v)


func _corner(x: int, y: int, z: int) -> float:
	var key := Vector3i(x, y, z)
	if not _samples.has(key):
		_samples[key] = _hash(x, y, z)
	return _samples[key]


func _noise(x: float, y: float, z: float) -> float:
	var ix := floori(x)
	var iy := floori(y)
	var iz := floori(z)
	var u := smoothstep(0.0, 1.0, x - ix)
	var v := smoothstep(0.0, 1.0, y - iy)
	var w := smoothstep(0.0, 1.0, z - iz)
	var a := lerpf(_corner(ix, iy, iz), _corner(ix + 1, iy, iz), u)
	var b := lerpf(_corner(ix, iy + 1, iz), _corner(ix + 1, iy + 1, iz), u)
	var c := lerpf(_corner(ix, iy, iz + 1), _corner(ix + 1, iy, iz + 1), u)
	var d := lerpf(_corner(ix, iy + 1, iz + 1), _corner(ix + 1, iy + 1, iz + 1), u)
	return lerpf(lerpf(a, b, v), lerpf(c, d, v), w)


func _flow(p: Vector3, time: float) -> Vector3:
	var x := float(p.x) * 0.6
	var y := float(p.y) * 0.6
	var z := float(p.z) * 0.6 + time * 0.13
	const E := 0.1
	var dx := _noise(x, y + E, z + 31.0) - _noise(x, y - E, z + 31.0) +		- (_noise(x, y + 17.0, z + E) - _noise(x, y + 17.0, z - E))
	var dy := _noise(x + 5.0, y, z + E) - _noise(x + 5.0, y, z - E) +		- (_noise(x + E, y, z + 31.0) - _noise(x - E, y, z + 31.0))
	var dz := _noise(x + E, y + 17.0, z) - _noise(x - E, y + 17.0, z) +		- (_noise(x + 5.0, y + E, z) - _noise(x + 5.0, y - E, z))
	return Vector3(0.25, 0.0, 0.0) + Vector3(dx, dy, dz) * (0.7 / (2.0 * E))


func _puff(at: Vector3, velocity: Variant = null) -> void:
	if _puffs.size() >= CAPACITY:
		return
	_born += 1
	var puff := Puff.new()
	puff.p = at
	puff.v = Vector3((_hash(_born, 1) - 0.5) * 0.5, RISE * (0.8 + 0.4 * _hash(_born, 2)),
		(_hash(_born, 3) - 0.5) * 0.5) if velocity == null else velocity
	puff.life = 3.4 * (0.7 + 0.6 * _hash(_born, 4))
	puff.size_gain = 0.85 + 0.3 * _hash(_born, 5)
	_puffs.append(puff)


func burst(at: Vector3, count: int) -> void:
	for i in count:
		_born += 1
		var offset := Vector3((_hash(_born, 6) - 0.5) * 0.5, (_hash(_born, 7) - 0.5) * 0.3, (_hash(_born, 8) - 0.5) * 0.5)
		var v := Vector3((_hash(_born, 9) - 0.5) * 2.2, 0.6 + _hash(_born, 10), (_hash(_born, 11) - 0.5) * 2.2)
		_puff(at + offset, v)


func count() -> int:
	return _puffs.size()


func _step(time: float) -> void:
	_carry += 8.0 * DT
	while _carry >= 1.0:
		_carry -= 1.0
		_born += 1
		_puff(_origin + Vector3((_hash(_born, 12) - 0.5) * 0.24, 0.0, (_hash(_born, 13) - 0.5) * 0.24))
	for i in range(_puffs.size() - 1, -1, -1):
		var q := _puffs[i]
		q.age += DT
		if q.age >= q.life:
			_puffs.remove_at(i)
			continue
		q.p += (q.v + _flow(q.p, time)) * DT
		var drag := 1.0 - 0.7 * DT
		q.v = Vector3(q.v.x * drag, lerpf(q.v.y, RISE * 0.45, 0.6 * DT), q.v.z * drag)
		var u := q.age / q.life
		q.size = lerpf(0.13, 0.6, sqrt(u)) * q.size_gain
		q.density = 0.5 * minf(1.0, q.age / 0.25) * (1.0 - u * u)
	if _samples.size() > 256 * 8:
		_samples.clear()


func advance_to(tick: int) -> void:
	if tick < _last_tick:
		_last_tick = 0
		_carry = 0.0
		_born = 0
		_puffs.clear()
		_needs_rebuild = true
	while _last_tick < tick:
		_last_tick += 1
		_step(_last_tick * DT)
		_needs_rebuild = true


func update(scene_time: float, camera: Camera3D) -> void:
	advance_to(maxi(0, floori(scene_time * 30.0 + 1e-7)))
	if not _needs_rebuild:
		_emitter.sort_soft(camera)
		return
	_needs_rebuild = false
	var grid := {}
	for q in _puffs:
		var k := Vector3i((q.p / CELL).floor())
		grid[k] = grid.get(k, 0.0) + q.density * q.size * q.size * 4.0
	var sun := Vector3(-0.55, 0.6, -0.58).normalized() * CELL
	_emitter.begin()
	for q in _puffs:
		if q.age == 0.0:
			continue # As in Ink, a just-spawned puff is visible from the next tick.
		var od := 0.35 * float(grid.get(Vector3i((q.p / CELL).floor()), 0.0))
		for j in range(1, 5):
			od += float(grid.get(Vector3i(((q.p + sun * j) / CELL).floor()), 0.0))
		var dark := 1.0 - exp(-1.3 * od)
		var color := _ramp[mini(_ramp.size() - 1, floori(dark * _ramp.size()))]
		_emitter.point(q.p, q.size, color, q.density, false)
	_emitter.finish()
	_emitter.sort_soft(camera)
