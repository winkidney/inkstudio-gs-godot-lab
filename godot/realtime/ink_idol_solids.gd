extends RefCounted
## Cold-path connectivity in the authored K.solids lattice. Changes only at a strike.
## Ink Studio (c) 2026 siliconjungle, MIT.

var lo: Vector3
var dims: Vector3i
var cell: float
var occupied := PackedByteArray()
var reached := PackedByteArray()
var detached := PackedInt32Array()
var _count := 0
var _sx := 0
var _sy := 0


func _init(spec: Dictionary, s: PackedFloat32Array) -> void:
	var v: Array = spec["lo"]
	lo = Vector3(v[0], v[1], v[2])
	v = spec["dims"]
	dims = Vector3i(v[0], v[1], v[2])
	cell = spec["cell"]
	_sy = dims.z
	_sx = dims.y * _sy
	_count = dims.x * _sx
	occupied.resize(_count)
	reached.resize(_count)
	detached.resize(ceili(_count / 32.0))
	for i in _count:
		if s[i] < 0.45 * cell:
			occupied[i] = 1


func at(p: Vector3) -> int:
	var q := Vector3i(((p - lo) / cell).floor())
	return index(q)


func index(q: Vector3i) -> int:
	if q.x < 0 or q.y < 0 or q.z < 0 or q.x >= dims.x or q.y >= dims.y or q.z >= dims.z:
		return -1
	return q.x * _sx + q.y * _sy + q.z


func neighbours(i: int) -> PackedInt32Array:
	var z := i % _sy
	@warning_ignore("integer_division")
	var y := (i / _sy) % dims.y
	@warning_ignore("integer_division")
	var x := i / _sx
	var out := PackedInt32Array()
	if x > 0: out.append(i - _sx)
	if x + 1 < dims.x: out.append(i + _sx)
	if y > 0: out.append(i - _sy)
	if y + 1 < dims.y: out.append(i + _sy)
	if z > 0: out.append(i - 1)
	if z + 1 < dims.z: out.append(i + 1)
	return out


func carve(p: Vector3, radius: float) -> void:
	# K.solids tests SDF < .45 of a cell, including the newly subtracted sphere.
	var r := radius - 0.45 * cell
	var lo_i := Vector3i(((p - lo - Vector3.ONE * r) / cell).floor()).max(Vector3i.ZERO)
	var hi_i := Vector3i(((p - lo + Vector3.ONE * r) / cell).floor()).min(dims - Vector3i.ONE)
	for x in range(lo_i.x, hi_i.x + 1):
		for y in range(lo_i.y, hi_i.y + 1):
			for z in range(lo_i.z, hi_i.z + 1):
				var center := lo + (Vector3(x, y, z) + Vector3.ONE * 0.5) * cell
				if center.distance_squared_to(p) <= r * r:
					occupied[x * _sx + y * _sy + z] = 0


func flood() -> void:
	reached.fill(0)
	var pending := PackedInt32Array()
	for x in dims.x:
		for z in dims.z:
			for y in mini(2, dims.y):
				var i := x * _sx + y * _sy + z
				if occupied[i] != 0:
					pending.append(i)
					reached[i] = 1
	var head := 0
	while head < pending.size():
		for i in neighbours(pending[head]):
			if occupied[i] and not reached[i]:
				pending.append(i)
				reached[i] = 1
		head += 1


func hanging(cell_index: int) -> int:
	if occupied[cell_index]:
		return -1 if reached[cell_index] else cell_index
	var alt := -1
	for n in neighbours(cell_index):
		if occupied[n]:
			if reached[n]:
				return -1
			alt = n
	return alt


func collect(seed: int, assigned: PackedInt32Array, label: int) -> PackedInt32Array:
	var pending := PackedInt32Array([seed])
	assigned[seed] = label
	var head := 0
	while head < pending.size():
		for i in neighbours(pending[head]):
			if occupied[i] and not reached[i] and assigned[i] < 0:
				pending.append(i)
				assigned[i] = label
		head += 1
	return pending


func drop(cells: PackedInt32Array) -> void:
	for i in cells:
		occupied[i] = 0
		detached[i >> 5] = detached[i >> 5] | (1 << (i & 31))
