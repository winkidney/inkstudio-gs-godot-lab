extends RefCounted
## Old Idol: the authored splats, persistent brush cuts and collapse of unsupported
## components. The fixed-step body solver and the splat transform run on Vulkan.
## Ink Studio (c) 2026 siliconjungle, MIT. Sources: demos/labscenes.js and k9-matter.js.

const Compute := preload("res://realtime/ink_idol_compute.gd")
const Solids := preload("res://realtime/ink_idol_solids.gd")
const SOLID := preload("res://ink_splat_solid.gdshader")
const SOFT := preload("res://ink_splat_soft.gdshader")
const DT := 1.0 / 30.0
const EXTRA_PARTICLES := 360
const MASK := 0xffffffff
const DUST := [9, 10]
const LAND_DUST := [9, 10, 4]
const CHIPS := [4, 5, 9]
const POWER := 4.5

var tick := -1
var camera_kick := Vector3.ZERO
var last_hit: Variant
var _compute := Compute.new()
var _lattice: Solids
var _view_solid: MultiMeshInstance3D
var _view_rubble: MultiMeshInstance3D
var _view_pool: MultiMeshInstance3D
var _geometry := PackedFloat32Array()
var _fixed := PackedFloat32Array()
var _moving := PackedFloat32Array()
var _moving_ids := PackedInt32Array()
var _pool_view := PackedFloat32Array()
var _reveal := PackedFloat32Array()
var _owners := PackedInt32Array()
var _taken := PackedByteArray()
var _owned_ids: Array[PackedInt32Array] = []
var _bodies := PackedFloat32Array()
var _signed_field := PackedFloat32Array()
var _field_lo: Vector3
var _field_n: Vector3i
var _field_h: float
var _cuts := PackedVector4Array()
var _fresh := PackedInt32Array()
var _anchors := PackedInt32Array()
var _on := true
var _dirty := false
var _fixed_dirty := true
var _moving_dirty := true
var _moving_running := false
var _pool_dirty := true
var _pool_camera := Transform3D.IDENTITY
var _auto: Array
var _auto_at := 0
var _touched := false
var _strikes := 0
var _fallen := 0
var _impacts := 0
var _rng := 0
var _rng_draws := 0
var _next_face := 0
var _next_particle := 0
var _count := 0
var _face_count := 0
var _total := 0
var _removed := 0
var _palette: Array
var _particles: Array[Particle] = []
var _shake := 0.0


class Particle:
	var p := Vector3.ZERO
	var v := Vector3.ZERO
	var life := 0.0
	var span := 0.0
	var size := 0.05
	var cols: Array
	var dust := false


func configure(dir: String, parent: Node) -> bool:
	clear()
	var p = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("idol.json")))
	if not p is Dictionary or p.get("version") != 2 or p.get("source") != "idol":
		push_error("Idol asset is missing or has an unsupported revision")
		return false
	_count = p["count"]
	_face_count = p["faces"]
	_total = p["sourceCount"]
	if _total != _count + _face_count + EXTRA_PARTICLES:
		return false
	_geometry = FileAccess.get_file_as_bytes(dir.path_join("idol-rest.f32")).to_float32_array()
	_anchors = FileAccess.get_file_as_bytes(dir.path_join("idol-anchors.i32")).to_int32_array()
	_reveal = FileAccess.get_file_as_bytes(dir.path_join("idol-reveal.f32")).to_float32_array()
	var field := FileAccess.get_file_as_bytes(dir.path_join("idol-collider.f32"))
	_signed_field = field.to_float32_array()
	_field_lo = _vec(p["collider"]["lo"])
	var dims: Array = p["collider"]["dims"]
	_field_n = Vector3i(dims[0], dims[1], dims[2])
	_field_h = p["collider"]["cell"]
	var support := FileAccess.get_file_as_bytes(dir.path_join("idol-support.f32")).to_float32_array()
	if _geometry.size() != _count * 16 or _anchors.size() != _count or _reveal.size() != _count \
		or _signed_field.size() != _field_n.x * _field_n.y * _field_n.z:
		push_error("Incomplete Idol authored assets")
		return false
	_lattice = Solids.new(p["support"], support)
	_geometry.resize(_total * 16)
	_reveal.resize(_total)
	_owners.resize(_total)
	_owners.fill(-1)
	_taken.resize(_count)
	_taken.fill(0)
	var shape_code := FileAccess.get_file_as_string(dir.path_join("idol-shapes.txt"))
	var shape_lut := FileAccess.get_file_as_bytes(dir.path_join("idol-shape-lut.f32"))
	if shape_code.is_empty() or shape_lut.size() != int(p["collider"]["lut"]) * 4 or \
		not _compute.configure(p, _geometry, shape_code, shape_lut, _reveal, _lattice.detached):
		push_error("Idol requires the native Vulkan Compute path")
		return false
	_auto = p["auto"]
	_palette = p["palette"]
	_rng = (0x9e3779b9 ^ _total) & MASK
	_rng_draws = 0
	_particles.resize(EXTRA_PARTICLES)
	for i in _particles.size():
		_particles[i] = Particle.new()
	_view_solid = _make_mesh(parent, _count, SOLID)
	_view_rubble = _make_mesh(parent, 0, SOLID)
	_view_pool = _make_mesh(parent, _total - _count, SOFT)
	_pool_view.resize((_total - _count) * 20)
	tick = -1
	advance_to_tick(0)
	return true


func set_visible(on: bool) -> void:
	_on = on
	if is_instance_valid(_view_solid):
		_view_solid.visible = on
	if is_instance_valid(_view_rubble):
		_view_rubble.visible = on
	if is_instance_valid(_view_pool):
		_view_pool.visible = on


func clear() -> void:
	for n in [_view_solid, _view_rubble, _view_pool]:
		if is_instance_valid(n):
			n.queue_free()
	_view_solid = null
	_view_rubble = null
	_view_pool = null
	_compute.clear()
	_bodies.clear()
	_fixed.clear()
	_moving.clear()
	_moving_ids.clear()
	_owned_ids.clear()
	_fresh.clear()
	_cuts.clear()
	_auto_at = 0
	_touched = false
	_next_face = 0
	_next_particle = 0
	_strikes = 0
	_removed = 0
	_fallen = 0
	_impacts = 0
	_shake = 0.0
	_dirty = false
	_fixed_dirty = true
	_moving_dirty = true
	_moving_running = false
	_pool_dirty = true
	last_hit = null
	camera_kick = Vector3.ZERO
	tick = -1


func ready() -> bool:
	return _compute.ready()


func _make_mesh(parent: Node, amount: int, shader: Shader) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	mm.mesh = quad
	mm.instance_count = amount
	mm.visible_instance_count = 0
	var mat := ShaderMaterial.new()
	mat.shader = shader
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = mat
	node.visible = _on
	node.custom_aabb = AABB(Vector3(-21, -4, -20), Vector3(42, 20, 40))
	parent.add_child(node)
	return node


func advance_to_tick(target: int) -> void:
	if not ready() or target <= tick:
		return
	while tick < target:
		tick += 1
		_update_tick(tick / 30.0, 0.0 if tick == 0 else DT)
		_fixed_dirty = _fixed_dirty or tick <= 45
	_draw()


func _draw() -> void:
	_compute.write_visible(tick / 30.0, _fixed_dirty, _moving_dirty)
	if _fixed_dirty:
		_fixed = _compute.read_fixed()
		_view_solid.multimesh.buffer = _fixed
		_view_solid.multimesh.visible_instance_count = _count
		_fixed_dirty = false
	if _moving_dirty:
		_moving = _compute.read_moving()
		var mesh := _view_rubble.multimesh
		var n := _moving_ids.size()
		if mesh.instance_count != n:
			mesh.instance_count = n
		if n > 0:
			mesh.buffer = _moving.slice(0, n * 20)
		mesh.visible_instance_count = n
		_moving_dirty = false
		_pool_dirty = true


func update_view(camera: Camera3D) -> void:
	if not ready() or _moving.is_empty():
		return
	var p := camera.global_transform
	if not _pool_dirty and p == _pool_camera:
		return
	_pool_dirty = false
	_pool_camera = p
	var sorted: Array[Vector2] = []
	for i in range(_moving_ids.size(), _moving.size() / 20):
		var q := i * 20
		if _moving[q + 15] > 0.0:
			sorted.append(Vector2((_visible_position(_moving, q) - p.origin).dot(p.basis.z), i))
	sorted.sort()
	for j in sorted.size():
		var o := int(sorted[j].y) * 20
		for k in 20:
			_pool_view[j * 20 + k] = _moving[o + k]
	if not sorted.is_empty():
		_view_pool.multimesh.buffer = _pool_view
	_view_pool.multimesh.visible_instance_count = sorted.size()


func poke_ray(origin: Vector3, ray: Vector3) -> Variant:
	if not ready() or _fixed.is_empty():
		return null
	var best := 1e9
	var row := -1
	for pass_i in 2:
		var mesh := _fixed if pass_i == 0 else _moving
		for i in mesh.size() / 20:
			var o := i * 20
			if mesh[o + 15] < .25 or mesh[o + 7] < -50.0:
				continue
			var d := _visible_position(mesh, o) - origin
			var t := d.dot(ray)
			if t > 0.0 and t < best and (d - ray * t).length_squared() < .16 * .16:
				best = t
				row = i if pass_i == 0 else (_moving_ids[i] if i < _moving_ids.size() else _count + i - _moving_ids.size())
	if row < 0:
		last_hit = null
		return null
	var at := origin + ray * best
	_touched = true
	var rows := _strike(at + ray * 0.25, 0.6, ray)
	_flush()
	_draw()
	_shake = maxf(.07, _shake)
	last_hit = {"row": row, "position": [at.x, at.y, at.z], "removed": rows}
	return last_hit


func status() -> Dictionary:
	var settled := 0
	var active := 0
	var debris := 0
	var biggest := 0
	var center: Variant
	for i in range(0, _bodies.size(), Compute.BODY_FLOATS):
		if _bodies[i + 3] == 1.0:
			active += 1
			var rows := int(_bodies[i + 26])
			if rows > biggest:
				biggest = rows
				var p := _body_center(i)
				center = [p.x, p.y, p.z]
			if _bodies[i + 23] > 0.5:
				settled += 1
		elif _bodies[i + 3] == 2.0:
			debris += 1
	return {"tick": tick, "backend": "gpu_compute", "strikes": _strikes, "removed": _removed,
		"unsupported_components": _fallen, "rubble": active, "debris": debris, "largest_piece_rows": biggest,
		"largest_piece_center": center, "settled": settled, "roll_contacts": _impacts, "cut_faces": _fresh.size(),
		"rng_draws": _rng_draws, "kick": [camera_kick.x, camera_kick.y, camera_kick.z]}


func _update_tick(t: float, dt: float) -> void:
	while not _touched and _auto_at < _auto.size() and t > float(_auto[_auto_at][0]):
		var a: Array = _auto[_auto_at]
		_auto_at += 1
		_strike(_vec(a[1]), float(a[2]), Vector3(0, 0.1, -0.6))
		_shake = maxf(0.06, _shake)
	_flush()
	if dt > 0.0 and _moving_running:
		_compute.step(t, dt)
		_bodies = _compute.read_bodies()
		_contacts()
		_moving_dirty = true
	_flush()
	if _update_particles(dt):
		_compute.update_particles(_total - EXTRA_PARTICLES, _geometry.slice((_total - EXTRA_PARTICLES) * 16).to_byte_array())
		_moving_dirty = true
	_shake *= maxf(0.0, 1.0 - 7.0 * dt)
	camera_kick = Vector3(_shake * sin(t * 61.0), _shake * sin(t * 47.0 + 1.0), 0.0)
	if _shake < 0.002:
		_shake = 0.0


func _flush() -> void:
	if _dirty:
		if _moving_ids.size() != _removed:
			_moving_ids.resize(_removed)
			var at := 0
			for i in _count:
				if _taken[i]:
					_moving_ids[at] = i
					at += 1
			_fixed_dirty = true
		_compute.upload_cut(_geometry, _owners, _bodies, _lattice.detached, _cuts, _moving_ids)
		_moving_running = true
		_moving_dirty = true
		_dirty = false


func _vec(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


func _rest_position(id: int) -> Vector3:
	var q := id * 16
	return Vector3(_geometry[q], _geometry[q + 1], _geometry[q + 2])


func _visible_position(mesh: PackedFloat32Array, q: int) -> Vector3:
	return Vector3(mesh[q + 3], mesh[q + 7], mesh[q + 11])


func _hash(a: float, b: float) -> float:
	var s := sin(a * 127.1 + b * 311.7) * 43758.5453
	return s - floorf(s)


func _rnd() -> float:
	_rng_draws += 1
	_rng = (_rng ^ (_rng << 13)) & MASK
	_rng ^= _rng >> 17
	_rng = (_rng ^ (_rng << 5)) & MASK
	return _rng / 4294967296.0


func _rr(a: float, b: float) -> float:
	return lerpf(a, b, _rnd())


func _center(rows: PackedInt32Array) -> Vector3:
	var at := _centroid(rows)
	return Vector3(at[0], at[1], at[2])


func _centroid(rows: PackedInt32Array) -> PackedFloat64Array:
	var x := 0.0
	var y := 0.0
	var z := 0.0
	for i in rows:
		var o := i * 16
		x += _geometry[o]
		y += _geometry[o + 1]
		z += _geometry[o + 2]
	return PackedFloat64Array([x / rows.size(), y / rows.size(), z / rows.size()])


func _lumps(rows: PackedInt32Array, size: float) -> Array:
	var lumps := {}
	for i in rows:
		var q := Vector3i((_rest_position(i) / size).floor())
		if not lumps.has(q):
			lumps[q] = PackedInt32Array()
		lumps[q].append(i)
	return lumps.values()


func _strike(p: Vector3, r: float, dir: Vector3) -> int:
	var hit := PackedInt32Array()
	for i in _count:
		var o := i * 16
		if _taken[i] == 0 and _reveal[i] <= tick / 30.0 and _geometry[o + 1] > .06 and _geometry[o + 3] > 0 \
			and _rest_position(i).distance_squared_to(p) < r * r:
			hit.append(i)
			_taken[i] = 1
	_removed += hit.size()
	for j in range(_fresh.size() - 1, -1, -1):
		var id := _fresh[j]
		if _rest_position(id).distance_squared_to(p) < r * r:
			_owners[id] = -2
			_fresh.remove_at(j)
			_dirty = true
	if hit.is_empty():
		return 0
	_strikes += 1
	for lump: PackedInt32Array in _lumps(hit, maxf(.22, r * .62)):
		var out := (_center(lump) - p + Vector3.UP * .3).normalized()
		var v := dir * POWER + out * (POWER * .6) + Vector3(_rr(-1, 1), _rr(2, 4), _rr(-1, 1))
		var w := Vector3(_rr(-6, 6), _rr(-6, 6), _rr(-6, 6))
		if lump.size() >= 20:
			_spawn(lump, v * .7, w * .5, -1.0, 1)
		else:
			_spawn(lump, v, w, _rr(1.4, 2.6), 0)
	_cut_faces(p, r)
	_cuts.append(Vector4(p.x, p.y, p.z, r))
	for k in ceili(minf(24.0, 6.0 + hit.size() / 30.0)):
		_emit(p, dir, POWER * .7, CHIPS, false)
	for k in 8:
		_emit(p, Vector3.ZERO, 1.2, DUST, true)
	_lattice.carve(p, r)
	_fall(dir)
	for i in range(0, _bodies.size(), Compute.BODY_FLOATS):
		if _bodies[i + 3] == 1.0 and _bodies[i + 23] > 0.0 and _body_center(i).distance_to(p) < r + 2.5 + _bodies[i + 7]:
			_bodies[i + 22] = 0.0
			_bodies[i + 23] = 0.0
	_dirty = true
	return hit.size()


func _sample_field(p: Vector3) -> float:
	var uv := (p - _field_lo) / _field_h
	var c := Vector3i(uv.floor())
	if c.x < 0 or c.y < 0 or c.z < 0 or c.x + 1 >= _field_n.x or c.y + 1 >= _field_n.y or c.z + 1 >= _field_n.z:
		return p.y
	var a := uv - Vector3(c)
	var sx := _field_n.y * _field_n.z
	var sy := _field_n.z
	var i := c.x * sx + c.y * sy + c.z
	var u := lerpf(lerpf(_signed_field[i], _signed_field[i + sx], a.x),
		lerpf(_signed_field[i + sy], _signed_field[i + sy + sx], a.x), a.y)
	i += 1
	var v := lerpf(lerpf(_signed_field[i], _signed_field[i + sx], a.x),
		lerpf(_signed_field[i + sy], _signed_field[i + sy + sx], a.x), a.y)
	return lerpf(u, v, a.z)


func _cut_faces(p: Vector3, r: float) -> void:
	var n := ceili(12.6 * r * r / .01)
	var sun := Vector3(-.45, .75, .5).normalized()
	for k in n:
		var y := 1.0 - 2.0 * (k + .5) / n
		var a := k * 2.399963
		var xz := sqrt(maxf(0.0, 1.0 - y * y))
		var d := Vector3(xz * cos(a), y, xz * sin(a))
		var at := p + d * r
		if _sample_field(at) > -.03:
			continue
		var old := false
		for b in _cuts:
			if Vector3(b.x, b.y, b.z).distance_to(at) < b.w:
				old = true
				break
		if old:
			continue
		var color := 2 + clampi(floori((.25 + .5 * maxf(0.0, sun.dot(-d)) + .2 * _hash(k, _strikes)) * 5.0), 0, 4)
		var row := _count + _next_face
		_next_face = (_next_face + 1) % _face_count
		var prior := _fresh.find(row)
		if prior != -1:
			_fresh.remove_at(prior)
		_put(row, at, .05, color, d, .03)
		_owners[row] = -1
		_fresh.append(row)


func _put(row: int, p: Vector3, size: float, color: int, axis := Vector3.ZERO, len := 0.0) -> void:
	var q := row * 16
	var w := size * size
	var d := len * len - w
	_geometry[q] = p.x
	_geometry[q + 1] = p.y
	_geometry[q + 2] = p.z
	_geometry[q + 3] = 3.0
	_geometry[q + 4] = w + d * axis.x * axis.x
	_geometry[q + 5] = d * axis.x * axis.y
	_geometry[q + 6] = d * axis.x * axis.z
	var rgb := int(_palette[color])
	_geometry[q + 7] = ((rgb >> 16) & 255) | (rgb & 0xff00) | ((rgb & 255) << 16)
	_geometry[q + 8] = w + d * axis.y * axis.y
	_geometry[q + 9] = d * axis.y * axis.z
	_geometry[q + 10] = w + d * axis.z * axis.z


func _fall(direction: Vector3) -> void:
	_lattice.flood()
	var assigned := PackedInt32Array()
	assigned.resize(_lattice.occupied.size())
	assigned.fill(-1)
	var cells: Array[PackedInt32Array] = []
	var groups: Array[PackedInt32Array] = []
	for i in _count:
		var anchor := _anchors[i]
		if _taken[i] or anchor < 0 or _reveal[i] > tick / 30.0:
			continue
		var at := _lattice.hanging(anchor)
		if at < 0:
			continue
		if assigned[at] < 0:
			cells.append(_lattice.collect(at, assigned, groups.size()))
			groups.append(PackedInt32Array())
		groups[assigned[at]].append(i)
	for j in groups.size():
		_lattice.drop(cells[j])
		var ids := groups[j]
		for i in ids:
			_taken[i] = 1
		_removed += ids.size()
		for k in range(_fresh.size() - 1, -1, -1):
			var i := _fresh[k]
			var at := _lattice.at(_rest_position(i))
			if at < 0:
				continue
			var on := assigned[at] == j
			if not on:
				for m in _lattice.neighbours(at):
					if assigned[m] == j:
						on = true
						break
			if on:
				ids.append(i)
				_fresh.remove_at(k)
		if ids.size() < 25:
			_spawn(ids, Vector3.ZERO, Vector3.ZERO, 1.2, 0)
		else:
			var spin := Vector3(direction.z * .5 + _rr(-.2, .2), 0.0, -direction.x * .5 + _rr(-.2, .2))
			_spawn(ids, Vector3(direction.x * .6, 0.0, direction.z * .6), spin, -1.0, 0)
	_fallen += groups.size()


func _spawn(ids: PackedInt32Array, v: Vector3, w: Vector3, life: float, generation: int) -> void:
	if ids.is_empty():
		return
	var center := _centroid(ids)
	var local := PackedVector3Array()
	var r := 0.0
	var group := _owned_ids.size()
	_owned_ids.append(ids)
	for i in ids:
		_owners[i] = group
		var o := i * 16
		var x := _geometry[o] - center[0]
		var y := _geometry[o + 1] - center[1]
		var z := _geometry[o + 2] - center[2]
		local.append(Vector3(x, y, z))
		r = maxf(r, sqrt(x * x + y * y + z * z))
	var rubble := life < 0.0
	var count := mini(18, ids.size()) if rubble else 0
	var mass := maxf(1.0, ids.size() * .02)
	var rad := maxf(r, .15)
	_bodies.append_array(PackedFloat32Array([
		center[0], center[1], center[2], 1.0 if rubble else 2.0,
		center[0], center[1], center[2], maxf(r, .1) if rubble else r,
		v.x, v.y, v.z, 1.0 / mass,
		w.x, w.y, w.z, 1.0 / (.4 * mass * rad * rad),
		0, 0, 0, 1.0, 0, life, 0, 0, clampf(r * .28, .07, .3), count, ids.size(), generation,
		0, 0, 0, -1.0, 0, 0, 0, 1.0,
		0, 0, 0, 0]))
	_bodies.resize(_bodies.size() + 20)
	var nearest := PackedFloat32Array()
	nearest.resize(ids.size())
	nearest.fill(1e9)
	var best := 0
	for j in 18:
		var p := local[best] if j < count else Vector3.ZERO
		_bodies.append_array(PackedFloat32Array([p.x, p.y, p.z, 0]))
		if j + 1 >= count:
			continue
		var far := -1.0
		for i in local.size():
			# Source offsets are Float32 but the distance before storage is double.
			# Calculating distance with Vector3 can reorder nearly tied probes.
			var q := local[i]
			var x := p.x - q.x
			var y := p.y - q.y
			var z := p.z - q.z
			nearest[i] = minf(nearest[i], sqrt(x * x + y * y + z * z))
			if nearest[i] > far:
				far = nearest[i]
				best = i


func _body_center(i: int) -> Vector3:
	return Vector3(_bodies[i], _bodies[i + 1], _bodies[i + 2])


func _contacts() -> void:
	# Ink invokes callbacks in reverse body order on each rubble substep, then for debris.
	# Keep every contact since the shared Ink RNG also seeds the next cut's rigid bodies.
	var amount := _owned_ids.size()
	for substep in 5:
		for i in range(amount - 1, -1, -1):
			var o := i * Compute.BODY_FLOATS + Compute.CONTACTS_OFFSET + substep * 4
			var hard := _bodies[o + 3]
			if hard <= 0.0:
				continue
			_impacts += 1
			if substep == 4:
				_shake = maxf(_shake, minf(.2, hard * .012))
				for k in ceili(minf(14, 3 + hard)):
					_emit(_body_center(o), Vector3.ZERO, 1.5, LAND_DUST, true)
			elif hard > 2.5:
				_shake = maxf(_shake, minf(.22, hard * .014))
				for k in ceili(minf(12, 2 + hard)):
					_emit(_body_center(o), Vector3.ZERO, 1.4, LAND_DUST, true)
	_moving_running = false
	for i in range(amount - 1, -1, -1):
		var o := i * Compute.BODY_FLOATS
		if _bodies[o + 38] > 0.0:
			_split(i, o)
		var mode := _bodies[o + 3]
		_moving_running = _moving_running or mode == 2.0 or (mode == 1.0 and _bodies[o + 23] < 0.5)


func _split(piece: int, o: int) -> void:
	var rows := _owned_ids[piece]
	var at := _body_center(o)
	var start := Vector3(_bodies[o + 4], _bodies[o + 5], _bodies[o + 6])
	var v := Vector3(_bodies[o + 8], _bodies[o + 9], _bodies[o + 10])
	var rot := Basis(Quaternion(_bodies[o + 16], _bodies[o + 17], _bodies[o + 18], _bodies[o + 19]))
	var rad := _bodies[o + 7]
	var generation := int(_bodies[o + 27]) + 1
	_bodies[o + 3] = 0.0
	for i in rows:
		var p := at + rot * (_rest_position(i) - start)
		var k := i * 16
		var s := rot * Basis(Vector3(_geometry[k + 4], _geometry[k + 5], _geometry[k + 6]),
			Vector3(_geometry[k + 5], _geometry[k + 8], _geometry[k + 9]),
			Vector3(_geometry[k + 6], _geometry[k + 9], _geometry[k + 10])) * rot.transposed()
		_geometry[k] = p.x
		_geometry[k + 1] = p.y
		_geometry[k + 2] = p.z
		_geometry[k + 4] = s.x.x
		_geometry[k + 5] = s.x.y
		_geometry[k + 6] = s.x.z
		_geometry[k + 8] = s.y.y
		_geometry[k + 9] = s.y.z
		_geometry[k + 10] = s.z.z
	for part: PackedInt32Array in _lumps(rows, maxf(.35, rad * .55)):
		var kick := Vector3(v.x * .5 + _rr(-1.25, 1.25), absf(v.y) * .25 + _rr(0.0, 1.5), v.z * .5 + _rr(-1.25, 1.25))
		if part.size() < 30:
			_spawn(part, kick, Vector3(_rr(-4.5, 4.5), _rr(-4.5, 4.5), _rr(-4.5, 4.5)), _rr(1.5, 2.5), 0)
		else:
			_spawn(part, kick, Vector3(_rr(-2.5, 2.5), _rr(-2.5, 2.5), _rr(-2.5, 2.5)), -1.0, generation)
	_dirty = true


func _emit(at: Vector3, dir: Vector3, strength: float, cols: Array, dust: bool) -> void:
	var q := _particles[_next_particle]
	_next_particle = (_next_particle + 1) % _particles.size()
	var a := _rr(0.0, 6.283)
	q.dust = dust
	q.cols = cols
	if dust:
		var s := _rr(.4, 1.6) * strength
		q.p = at + Vector3(cos(a) * .2, .05, sin(a) * .2)
		q.v = Vector3(cos(a) * s, _rr(.2, .9), sin(a) * s)
		q.life = _rr(.35, .8)
		q.size = _rr(.06, .13)
	else:
		var y := _rr(-1, 1)
		var xz := sqrt(1.0 - y * y)
		var d := Vector3(cos(a) * xz, y, sin(a) * xz)
		var s := strength * _rr(.3, 1.0)
		q.p = at + d * .15
		q.v = Vector3((d.x + dir.x) * s, absf(y) * s + 1.5, (d.z + dir.z) * s)
		q.life = _rr(.7, 1.4)
		q.size = _rr(.05, .10)
	q.span = q.life


func _update_particles(dt: float) -> bool:
	var changed := false
	for i in _particles.size():
		var q := _particles[i]
		if q.life <= 0.0:
			continue
		var at := _total - EXTRA_PARTICLES + i
		changed = true
		q.life -= dt
		if q.life <= 0.0:
			_geometry[at * 16 + 3] = 0.0
			continue
		if q.dust:
			q.v *= maxf(0.0, 1.0 - 2.5 * dt)
		else:
			q.v.y -= 16.0 * dt
		q.p += q.v * dt
		if q.p.y < q.size:
			if q.dust:
				q.life = 0.0
				_geometry[at * 16 + 3] = 0.0
				continue
			q.p.y = q.size
			q.v = Vector3(q.v.x * .6, -q.v.y * .35, q.v.z * .6)
		var u := 1.0 - q.life / q.span
		var fade := .60 if q.dust else .25
		var size := q.size * (1.0 + (1.2 if q.dust else 0.0) * u) * minf(1.0, (1.0 - u) / fade)
		_put(at, q.p, size, q.cols[mini(q.cols.size() - 1, floori(u * q.cols.size()))])
	return changed
