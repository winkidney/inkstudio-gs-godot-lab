extends RefCounted
## Light snowfall on the existing CAD roof, path and rock receivers. All flake
## centers fall in the sky-clear columns verified for the deposited snow.

const SHADER := preload("res://shrine/season_wind.gdshader")
const HZ := 60.0
const FIRST_FRAME := 377 # 6.283 s, at the end of the deciduous retreat.
const LAST_FRAME := 511 # 8.517 s, before the spring return begins in earnest.
const TRACKS := 86
const DEPOSIT_STRIDE := 17
const INSTANCE_STRIDE := 16
const COLORS := [0xb3c4d8, 0xc8d6e8, 0xd7e2ee]

var _node := MultiMeshInstance3D.new()
var _mesh := MultiMesh.new()
var _buffer := PackedFloat32Array()
var _receivers := PackedVector3Array()
var _schedule: Array[Vector2i] = []
var _lift := PackedFloat32Array()
var _radius := PackedFloat32Array()
var _spin := PackedFloat32Array()
var _last := -1


func _init(stage: SubViewport, deposits: PackedFloat32Array) -> void:
	_node.name = "ShrineSeasonSnowfall"
	var classes: Array[PackedVector3Array] = [
		PackedVector3Array(), PackedVector3Array(), PackedVector3Array(),
	]
	for o in range(0, deposits.size(), DEPOSIT_STRIDE):
		var category := int(deposits[o + 15]) - 1
		var at := Vector3(deposits[o], deposits[o + 1], deposits[o + 2])
		if category >= 0 and category < classes.size() and at.y < 6.7:
			classes[category].append(at)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1801701
	for i in TRACKS:
		var candidates := classes[i % classes.size()]
		if candidates.is_empty():
			continue
		var at := candidates[rng.randi_range(0, candidates.size() - 1)]
		var start := FIRST_FRAME + floori(float(i) * 81.0 / float(TRACKS))
		var duration := mini(rng.randi_range(51, 87), LAST_FRAME - start)
		_receivers.append(at)
		_schedule.append(Vector2i(start, duration))
		# Flakes need visible world area (about 1–3 art cells), but few overlap
		# at any time. Distinct scales read depth without using alpha haze.
		_lift.append(minf(rng.randf_range(1.35, 2.64), 7.72 - at.y))
		_radius.append(rng.randf_range(0.046, 0.082))
		_spin.append(rng.randf_range(0.0, TAU))

	_mesh.transform_format = MultiMesh.TRANSFORM_3D
	_mesh.use_colors = true
	_mesh.mesh = _flake()
	_mesh.instance_count = _receivers.size()
	_mesh.visible_instance_count = 0
	_buffer.resize(_receivers.size() * INSTANCE_STRIDE)
	var material := ShaderMaterial.new()
	material.shader = SHADER
	_node.material_override = material
	_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_node.multimesh = _mesh
	_node.custom_aabb = AABB(Vector3(-6.2, 0.0, -4.3), Vector3(13.8, 8.1, 8.8))
	stage.add_child(_node)


static func _flake() -> ArrayMesh:
	# Two small crossed diamond facets, neither camera-facing nor screened.
	var corners := PackedVector3Array([
		Vector3(0.0, 0.90, 0.0), Vector3(0.94, 0.0, 0.0),
		Vector3(0.0, -1.10, 0.0), Vector3(-0.85, 0.0, 0.0),
		Vector3(0.0, 0.0, 0.73), Vector3(0.0, 0.0, -0.73),
	])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = corners
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 3, 1, 2, 3, 0, 4, 5, 4, 2, 5])
	var shape := ArrayMesh.new()
	shape.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return shape


func set_enabled(value: bool) -> void:
	_node.visible = value
	_last = -1
	if not value:
		_mesh.visible_instance_count = 0


func clear() -> void:
	set_enabled(false)
	_node.queue_free()


func tick(time: float) -> void:
	if not _node.visible:
		return
	var frame := roundi(time * HZ)
	if frame == _last:
		return
	_last = frame
	if frame < FIRST_FRAME or frame >= LAST_FRAME:
		_mesh.visible_instance_count = 0
		return
	var used := 0
	for i in _receivers.size():
		var age := frame - _schedule[i].x
		if age < 0 or age >= _schedule[i].y:
			continue
		var t := float(age) / float(_schedule[i].y)
		var fall := 0.83 * t + 0.17 * t * t
		var p := _receivers[i] + Vector3.UP * (0.048 + _lift[i] * (1.0 - fall))
		var spin := _spin[i] + 4.7 * t
		var basis := Basis(Vector3.UP, spin) * Basis(Vector3.RIGHT, 0.33 * cos(spin))
		var r := _radius[i]
		var x := basis.x * r
		var y := basis.y * r
		var z := basis.z * r
		var o := INSTANCE_STRIDE * used
		_buffer[o] = x.x
		_buffer[o + 1] = y.x
		_buffer[o + 2] = z.x
		_buffer[o + 3] = p.x
		_buffer[o + 4] = x.y
		_buffer[o + 5] = y.y
		_buffer[o + 6] = z.y
		_buffer[o + 7] = p.y
		_buffer[o + 8] = x.z
		_buffer[o + 9] = y.z
		_buffer[o + 10] = z.z
		_buffer[o + 11] = p.z
		var rgb: int = COLORS[i % COLORS.size()]
		_buffer[o + 12] = float((rgb >> 16) & 255) / 255.0
		_buffer[o + 13] = float((rgb >> 8) & 255) / 255.0
		_buffer[o + 14] = float(rgb & 255) / 255.0
		_buffer[o + 15] = 1.0
		used += 1
	if used > 0:
		_mesh.buffer = _buffer
	_mesh.visible_instance_count = used
