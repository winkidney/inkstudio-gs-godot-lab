extends RefCounted
## Deterministic folded petals and leaves sharing the shrine camera/depth.

const DATA := preload("res://shrine/season_wind.tres")
const SHADER := preload("res://shrine/season_wind.gdshader")
const HZ := 60.0
const HEADER := 14
const STRIDE := 16
const START := 45
const END := 337
const SUMMER_FIRST := 122

var _node := MultiMeshInstance3D.new()
var _mesh := MultiMesh.new()
var _table := PackedFloat32Array()
var _buffer := PackedFloat32Array()
var _particles := 0
var _xyz_start := 0
var _last := -1


func _init(stage: SubViewport) -> void:
	_node.name = "ShrineSeasonWind"
	_table = DATA.unpack()
	if _table.size() < 2 or _table[1] != float(HEADER):
		push_error("S18 season wind trajectory asset is missing or has an unsupported schema")
	else:
		_particles = int(_table[0])
		_xyz_start = 2 + _particles * HEADER
		if _particles <= 0 or _xyz_start >= _table.size():
			push_error("S18 season wind trajectory asset has invalid track offsets")
			_particles = 0
	_mesh.transform_format = MultiMesh.TRANSFORM_3D
	_mesh.use_colors = true
	_mesh.mesh = _fold()
	_mesh.instance_count = _particles
	_mesh.visible_instance_count = 0
	_buffer.resize(_particles * STRIDE)
	var material := ShaderMaterial.new()
	material.shader = SHADER
	_node.material_override = material
	_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_node.multimesh = _mesh
	_node.custom_aabb = AABB(Vector3(-5.0, 0.0, -4.0), Vector3(17.0, 12.0, 10.0))
	stage.add_child(_node)


static func _fold() -> ArrayMesh:
	var corners := PackedVector3Array([
		Vector3(0.0, 1.0, 0.05), Vector3(1.0, 0.09, -0.15),
		Vector3(0.0, -1.0, 0.05), Vector3(-0.96, -0.17, -0.10), Vector3(0.0, 0.08, 0.65)])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = corners
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 4, 1, 2, 4, 2, 3, 4, 3, 0, 4])
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return result


func set_enabled(value: bool) -> void:
	if value == _node.visible:
		return
	_node.visible = value
	_last = -1
	if not value:
		_mesh.visible_instance_count = 0


func clear() -> void:
	_mesh.visible_instance_count = 0
	_node.hide()
	_node.queue_free()


func _xyz(at: int) -> Vector3:
	return Vector3(_table[at], _table[at + 1], _table[at + 2])


func tick(time: float, _camera: Camera3D) -> void:
	if not _node.visible or _particles == 0:
		return
	var tick_index := roundi(time * HZ)
	if tick_index == _last:
		return
	_last = tick_index
	if tick_index < START or tick_index >= END:
		_mesh.visible_instance_count = 0
		return
	var used := 0
	for i in _particles:
		var d := 2 + i * HEADER
		var age := tick_index - int(_table[d])
		if age < 0 or tick_index >= int(_table[d + 1]):
			continue
		var count := int(_table[d + 3])
		var is_leaf := _table[d + 12] > 0.0
		if not is_leaf and tick_index >= SUMMER_FIRST and _table[d + 4] > 0.0 and age >= count - 1:
			continue
		var offset := _xyz_start + 3 * (int(_table[d + 2]) + mini(age, count - 1))
		var p := _xyz(offset)
		var theta := _table[d + 5] + minf(float(age), float(count - 1)) * _table[d + 6] / HZ
		var u := Vector3(cos(theta), 0.63 * sin(theta * 0.73), sin(theta)).normalized()
		var normal := u.cross(Vector3.UP).normalized().rotated(u, theta)
		if _table[d + 4] > 0.0:
			# Align to the actual contact face over the final few flight ticks.
			var contact_normal := _xyz(d + 9)
			var plane_u := u - contact_normal * u.dot(contact_normal)
			if plane_u.length_squared() < 0.0001:
				plane_u = contact_normal.cross(Vector3.FORWARD)
			var landing := smoothstep(0.0, 1.0, clampf(float(age - count + 6) / 5.0, 0.0, 1.0))
			u = u.lerp(plane_u.normalized(), landing).normalized()
			normal = normal.lerp(contact_normal, landing)
			normal = (normal - u * u.dot(normal)).normalized()
		var r := u.cross(normal).normalized() * _table[d + 7]
		var forward := u * _table[d + 8]
		normal *= 0.016 if is_leaf else 0.013
		var k := used * STRIDE
		_buffer[k] = r.x
		_buffer[k + 1] = forward.x
		_buffer[k + 2] = normal.x
		_buffer[k + 3] = p.x
		_buffer[k + 4] = r.y
		_buffer[k + 5] = forward.y
		_buffer[k + 6] = normal.y
		_buffer[k + 7] = p.y
		_buffer[k + 8] = r.z
		_buffer[k + 9] = forward.z
		_buffer[k + 10] = normal.z
		_buffer[k + 11] = p.z
		var rgb := int(_table[d + 13])
		_buffer[k + 12] = float((rgb >> 16) & 255) / 255.0
		_buffer[k + 13] = float((rgb >> 8) & 255) / 255.0
		_buffer[k + 14] = float(rgb & 255) / 255.0
		_buffer[k + 15] = 1.0
		used += 1
	if used > 0:
		_mesh.buffer = _buffer
	_mesh.visible_instance_count = used
