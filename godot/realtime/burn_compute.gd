extends RefCounted
## GPU voxel state for the pinned Burn scene.

const SOURCE := "res://realtime/burn_compute.glsl"
const HEADER := 8
const CHANGED_HEADER := 6
const BRUSH_LIMIT := 4096

var _device: RenderingDevice
var _shader := RID()
var _pipeline := RID()
var _set := RID()
var _buffers: Array[RID] = []
var _occ: PackedInt32Array
var _dim: Vector3i
var _low: Array
var _count: int
var _cell: float
var _ignition: Array
var _frost: Array
var _fire_acc := 0.0
var _frost_acc := 0.0
var _automatic := false
var _push := PackedInt32Array()
var hot_count := 0
var hot_cell_sum := Vector3i.ZERO


func configure(meta: Dictionary, voxel: PackedInt32Array) -> bool:
	close()
	var dims: Array = meta.dim
	_dim = Vector3i(dims[0], dims[1], dims[2])
	_low = meta.lo
	_count = _dim.x * _dim.y * _dim.z
	if _count <= 0 or voxel.size() < _count * 2:
		return false
	_cell = float(meta.cell)
	_ignition = meta.ignition
	_frost = meta.frostCenter
	_fire_acc = 0.0
	_frost_acc = 0.0
	_automatic = false
	hot_count = 0
	hot_cell_sum = Vector3i.ZERO
	_occ = voxel.slice(0, _count)
	_push = PackedInt32Array([_dim.x, _dim.y, _dim.z, _count, 0, 0, 0, 0])
	_device = RenderingServer.create_local_rendering_device()
	if _device == null:
		push_error("Ink Burn requires a compute-capable RenderingDevice")
		return false
	var shader_source := RDShaderSource.new()
	shader_source.source_compute = FileAccess.get_file_as_string(SOURCE).trim_prefix("#[compute]").strip_edges()
	var spirv := _device.shader_compile_spirv_from_source(shader_source)
	var error := "missing SPIR-V" if spirv == null else spirv.get_stage_compile_error(RenderingDevice.SHADER_STAGE_COMPUTE)
	if not error.is_empty():
		push_error("Ink Burn compute failed: " + error)
		close()
		return false
	_shader = _device.shader_create_from_spirv(spirv, "Ink Burn voxel state")
	if not _shader.is_valid():
		close()
		return false
	var fixed := voxel.slice(0, _count * 2)
	for scale: float in [1.3, 3.2, 0.5]:
		for fuel in 256:
			fixed.append(floori(0.09 * scale * (0.3 + float(fuel) / 255.0) * 2147483647.0))
	var state := PackedInt32Array()
	state.resize(HEADER)
	state[0] = 1
	state[1] = 7
	state.append_array(voxel.slice(_count, _count * 2))
	# Eight dense fields and double-capacity sparse rows for delete/reinsert.
	state.resize(HEADER + 14 * _count)
	var changes := PackedInt32Array()
	changes.resize(CHANGED_HEADER + 3 * _count)
	var brush := PackedInt32Array()
	brush.resize(BRUSH_LIMIT * 3)
	_buffers = [_store(fixed), _store(state), _store(brush), _store(changes)]
	var bindings: Array[RDUniform] = []
	for i in _buffers.size():
		if not _buffers[i].is_valid():
			close()
			return false
		var uniform := RDUniform.new()
		uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
		uniform.binding = i
		uniform.add_id(_buffers[i])
		bindings.append(uniform)
	_set = _device.uniform_set_create(bindings, _shader, 0)
	_pipeline = _device.compute_pipeline_create(_shader)
	return _set.is_valid() and _pipeline.is_valid()


func _store(data: PackedInt32Array) -> RID:
	return _device.storage_buffer_create(data.size() * 4, data.to_byte_array())


func step_tick(tick: int) -> PackedInt32Array:
	var dt := 0.0 if tick == 0 else 1.0 / 30.0
	_fire_acc += dt
	_frost_acc += dt
	var fire_step := _fire_acc >= 0.09
	var frost_step := _frost_acc >= 0.15
	if fire_step:
		_fire_acc -= 0.09
	if frost_step:
		_frost_acc -= 0.15
	var auto_brush := PackedInt32Array()
	if not _automatic and tick > 36:
		_automatic = true
		auto_brush = _brush(_ignition, 0.8, 1)
		auto_brush.append_array(_brush(_frost, 1.6, 4))
	if not fire_step and not frost_step and auto_brush.is_empty():
		return PackedInt32Array()
	return _dispatch(fire_step, frost_step, PackedInt32Array(), auto_brush)


func ignite(position: Vector3) -> PackedInt32Array:
	var pre := _brush([position.x, position.y, position.z], 0.7, 1)
	if pre.is_empty():
		return PackedInt32Array()
	return _dispatch(false, false, pre, PackedInt32Array())


func _brush(position: Array, radius: float, channel: int) -> PackedInt32Array:
	var lo := Vector3i()
	var hi := Vector3i()
	for axis in 3:
		lo[axis] = maxi(0, floori((float(position[axis]) - radius - _low[axis]) / _cell))
		hi[axis] = mini(_dim[axis] - 1, floori((float(position[axis]) + radius - _low[axis]) / _cell))
	var cells := PackedInt32Array()
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			for z in range(lo.z, hi.z + 1):
				var at := (x * _dim.y + y) * _dim.z + z
				if _occ[at] == 0:
					continue
				var dx: float = _low[0] + (x + 0.5) * _cell - position[0]
				var dy: float = _low[1] + (y + 0.5) * _cell - position[1]
				var dz: float = _low[2] + (z + 0.5) * _cell - position[2]
				var d := sqrt(dx * dx + dy * dy + dz * dz)
				if d <= radius:
					cells.append(at)
					cells.append(roundi(255.0 * (1.0 - 0.5 * d / radius)))
					cells.append(channel)
	return cells


@warning_ignore("integer_division")
func _dispatch(fire: bool, frost: bool, pre: PackedInt32Array, post: PackedInt32Array) -> PackedInt32Array:
	_push[4] = int(fire)
	_push[5] = int(frost)
	_push[6] = pre.size() / 3
	_push[7] = post.size() / 3
	var input := pre.duplicate()
	input.append_array(post)
	if not input.is_empty():
		if input.size() > BRUSH_LIMIT * 3:
			push_error("Burn brush exceeds voxel buffer")
			return PackedInt32Array()
		var bytes := input.to_byte_array()
		_device.buffer_update(_buffers[2], 0, bytes.size(), bytes)
	var commands := _device.compute_list_begin()
	_device.compute_list_bind_compute_pipeline(commands, _pipeline)
	_device.compute_list_bind_uniform_set(commands, _set, 0)
	var push := _push.to_byte_array()
	_device.compute_list_set_push_constant(commands, push, push.size())
	_device.compute_list_dispatch(commands, 1, 1, 1)
	_device.compute_list_end()
	_device.submit()
	_device.sync()
	var result := _device.buffer_get_data(_buffers[3]).to_int32_array()
	hot_count = result[2]
	hot_cell_sum = Vector3i(result[3], result[4], result[5])
	return result


func state_snapshot() -> PackedInt32Array:
	var raw := _device.buffer_get_data(_buffers[1]).to_int32_array()
	var result := raw.slice(HEADER, HEADER + 6 * _count)
	result.append_array(raw.slice(2, 5))
	for i in 3:
		var order := HEADER + (8 + 2 * i) * _count
		result.append_array(raw.slice(order, order + raw[2 + i]))
	return result


func close() -> void:
	if _device == null:
		return
	for rid: RID in [_set, _pipeline, _shader]:
		if rid.is_valid():
			_device.free_rid(rid)
	for rid: RID in _buffers:
		if rid.is_valid():
			_device.free_rid(rid)
	_buffers.clear()
	_set = RID()
	_pipeline = RID()
	_shader = RID()
	_device.free()
	_device = null


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _device != null:
		for rid: RID in [_set, _pipeline, _shader]:
			if rid.is_valid():
				_device.free_rid(rid)
		for rid: RID in _buffers:
			if rid.is_valid():
				_device.free_rid(rid)
		_device.free()
