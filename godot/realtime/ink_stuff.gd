extends RefCounted
## Ink Stuff. Authored reveal/ram schedule on the scene clock, four materials in the same Compute MPM solver.

const Compute := preload("res://realtime/mpm_compute.gd")
const Splats := preload("res://ink_frame_splats.gd")
const FPS := 30.0
const STRIDE := 20
const DIPS := [1.2, .95, .75]
const STATION := [&"still", &"matter", &"ram"]
var _solver: Compute
var _particles: Splats
var _rays := RandomNumberGenerator.new()
var _rows: Array[PackedFloat32Array] = []
var _ids: Array[PackedInt32Array] = []
var _groups: Array[Dictionary] = []
var _mats: Array[ShaderMaterial] = []
var _puffs: Array[Dictionary] = []
var _kinds: PackedInt32Array
var _rail_y: float
var _zero: Vector3
var _start: int
var _reveal_seconds: float
var _start_armed := false
var _dirty := true
var _landed := false
var tick := -1

func configure(dir: String, parent: Node3D, info: Dictionary) -> bool:
	if info.get("kind") != "stuff":
		return false
	var at: Array = info["ball"]
	_zero = Vector3(at[0], at[1], at[2])
	_rail_y = _zero.y
	_start = int(info["startTick"])
	_reveal_seconds = float(info["reveal"])
	_rays.seed = 6
	for i in STATION.size():
		var name: StringName = STATION[i]
		var rows := FileAccess.get_file_as_bytes(dir.path_join("stuff-%s.f32" % name)).to_float32_array()
		var ids := FileAccess.get_file_as_bytes(dir.path_join("stuff-%s.i32" % name)).to_int32_array()
		if rows.size() != STRIDE * ids.size() or ids.size() != int(info["counts"][i]):
			push_error("Stuff geometry ownership does not match the asset metadata")
			return false
		_rows.append(rows)
		_ids.append(ids)
		_make_group(parent, i, false)
		_make_group(parent, i, true)
	_kinds = FileAccess.get_file_as_bytes(dir.path_join("stuff-kinds.i32")).to_int32_array()
	var grid := FileAccess.get_file_as_bytes(dir.path_join("stuff-grid.f32")).to_float32_array()
	_solver = Compute.new()
	_solver.configure(_rows[1], _kinds, grid)
	if not _solver.is_ready():
		return false
	_particles = Splats.new(parent, 260)
	return true

func _make_group(parent: Node3D, group: int, soft: bool) -> void:
	var rows := _rows[group]
	var ids := PackedInt32Array()
	for i in _ids[group].size():
		if (rows[i * STRIDE + 15] < .25) == soft:
			ids.append(i)
	if ids.is_empty():
		return
	var mm := MultiMesh.new()
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	mm.mesh = quad
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.instance_count = ids.size()
	var item := MultiMeshInstance3D.new()
	item.multimesh = mm
	item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	item.custom_aabb = AABB(Vector3(-20, -10, -20), Vector3(40, 25, 40))
	var mat := ShaderMaterial.new()
	mat.shader = load("res://ink_splat_soft.gdshader" if soft else "res://ink_splat_solid.gdshader")
	mat.set_shader_parameter("ink_reveal_on", true)
	mat.set_shader_parameter("ink_reveal_u", 0.0)
	item.material_override = mat
	parent.add_child(item)
	_mats.append(mat)
	_groups.append({"mm": mm, "ids": ids, "group": group, "soft": soft, "complete": ids.size() == _ids[group].size(), "uploaded": false})

func advance_to_tick(next: int) -> void:
	if next <= tick:
		return
	while tick < next:
		tick += 1
		var t := tick / FPS
		var phase := t - 4.5
		var dip := floori(phase / 4.5)
		var rel := phase - dip * 4.5
		var y := _zero.y
		if dip >= 0 and dip < DIPS.size():
			var down: float = DIPS[dip]
			if rel < .7:
				y = lerpf(_zero.y, down, _inout(rel / .7))
			elif rel < 1.5:
				y = down
			elif rel < 2.6:
				y = lerpf(down, _zero.y, _inout((rel - 1.5) / 1.1))
			if rel >= .7 and rel < .75 and not _landed:
				_landed = true
				_emit(Vector3(_zero.x, .9, 0), 14, Vector3(.88, .63, .45), 2.2, .7)
			if rel > 1.0:
				_landed = false
		if tick >= _start:
			_solver.step_tick(Vector3(_zero.x, y, _zero.z), Vector3.UP * ((y - _rail_y) * FPS))
			_start_armed = true
		_move_ram(y - _rail_y)
		_rail_y = y
		for i in range(_puffs.size() - 1, -1, -1):
			var p := _puffs[i]
			p["age"] += 1.0 / FPS
			if p["age"] >= p["life"]:
				_puffs.remove_at(i)
				continue
			p["v"] += Vector3.DOWN * (.13 if p["glow"] else .08)
			p["where"] += p["v"] / FPS
	if _start_armed:
		_rows[1] = _solver.read_rows()
	_dirty = true
	var show_u := clampf(tick / (FPS * _reveal_seconds), 0.0, 1.0)
	for mat in _mats:
		mat.set_shader_parameter("ink_reveal_u", show_u)

func _inout(u: float) -> float:
	return 4.0 * u * u * u if u < .5 else 1.0 - pow(-2.0 * u + 2.0, 3.0) * .5

func _move_ram(delta: float) -> void:
	if absf(delta) < 1e-8:
		return
	var rows := _rows[2]
	for i in range(7, rows.size(), STRIDE):
		rows[i] += delta
	_rows[2] = rows

func _emit(at: Vector3, count: int, c: Vector3, speed: float, life: float, glow := false) -> void:
	for _i in mini(count, 260 - _puffs.size()):
		var d := Vector3(_rays.randf_range(-1, 1), _rays.randf_range(.05, .85), _rays.randf_range(-1, 1))
		_puffs.append({"where": at, "v": d * speed, "color": c, "age": 0.0, "life": life * _rays.randf_range(.67, 1.1), "glow": glow})

func update_view(camera: Camera3D) -> void:
	for layer in _groups:
		if layer["group"] == 0 and layer["uploaded"] and not layer["soft"]:
			continue
		if not _dirty and not layer["soft"]:
			continue
		var rows := _rows[layer["group"]]
		if layer["complete"] and not layer["soft"]:
			layer["mm"].buffer = rows
			layer["uploaded"] = true
			continue
		var ids: PackedInt32Array = layer["ids"]
		if layer["soft"]:
			var axis := camera.global_basis.z
			var order := Array(ids)
			order.sort_custom(func(a: int, b: int) -> bool: return axis.dot(_position(rows, a)) < axis.dot(_position(rows, b)))
			ids = PackedInt32Array(order)
		var out := PackedFloat32Array()
		out.resize(ids.size() * STRIDE)
		for i in ids.size():
			var o := ids[i] * STRIDE
			for f in STRIDE:
				out[i * STRIDE + f] = rows[o + f]
		layer["mm"].buffer = out
		layer["uploaded"] = true
	if _dirty:
		_particles.begin()
		for puff in _puffs:
			var age: float = puff["age"] / puff["life"]
			_particles.point(puff["where"], lerpf(.033, .079, age), puff["color"], .82 * (1.0 - age), puff["glow"])
		_particles.finish()
	_particles.sort_soft(camera)
	_dirty = false

func _position(rows: PackedFloat32Array, i: int) -> Vector3:
	var o := i * STRIDE
	return Vector3(rows[o + 3], rows[o + 7], rows[o + 11])

func poke_ray(origin: Vector3, direction: Vector3) -> Variant:
	var best := INF
	var row := -1
	var show_u := tick / (FPS * _reveal_seconds)
	for j in STATION.size():
		var rows := _rows[j]
		var ids := _ids[j]
		for i in ids.size():
			var o := i * STRIDE
			if rows[o + 15] < .25 or rows[o + 16] > show_u:
				continue
			var relative := _position(rows, i) - origin
			var t := relative.dot(direction)
			if t > 0.0 and (t < best or (t == best and ids[i] < row)) and (relative - t * direction).length_squared() < .16 * .16:
				best = t
				row = ids[i]
	if row < 0:
		return null
	var hit := origin + best * direction
	var changed := _solver.poke(hit, direction) if _start_armed else 0
	if _start_armed:
		_rows[1] = _solver.read_rows()
	_emit(hit, 8, Vector3(1.0, .91, .62), 3.0, .34, true)
	if changed > 0:
		_emit(hit, 9, Vector3(.91, .66, .47), 2.3, .48)
	_dirty = true
	return {"row": row, "position": [hit.x, hit.y, hit.z], "affected": changed}

func clear() -> void:
	if _solver:
		_solver.close()
