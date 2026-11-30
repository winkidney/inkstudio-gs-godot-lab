extends RefCounted
## Stuff's native GPU candidate. The private device deliberately includes
## synchronization and the readback needed by the shared MultiMesh renderer.

const SOURCE := "res://realtime/mpm_compute.glsl"
const STRIDE := 20
const GRID := 69 * 27 * 33
const NODE_GROUPS := ceili(float(GRID) / 128.0)
const HEADER_BYTES := 16
const TICK := 1.0 / 30.0

var _device: RenderingDevice
var _shader := RID()
var _pipeline := RID()
var _uniform_set := RID()
var _buffers: Array[RID] = []
var _push := PackedByteArray()
var _rows := PackedFloat32Array()
var _materials := PackedInt32Array()
var _scooped := PackedFloat32Array()
var _count := 0
var _groups := 0
var _step := 0.0
var _acc := 0.0
var _awake := true
var _affected := 0


func is_ready() -> bool:
	return _device != null and _pipeline.is_valid() and _uniform_set.is_valid()


func configure(rows: PackedFloat32Array, kinds: PackedInt32Array, solid: PackedFloat32Array) -> void:
	close()
	_count = kinds.size()
	if _count == 0 or rows.size() != _count * STRIDE or solid.size() != GRID * 4:
		push_error("Ink Compute MPM input does not match the Stuff fixture")
		return
	var cmax := 1.0
	var stiffness := [280.0, 540.0, 460.0, 260.0]
	for kind: int in kinds:
		if kind < 0 or kind > 3:
			push_error("Unknown Ink Compute MPM material %d" % kind)
			return
		cmax = maxf(cmax, sqrt(stiffness[kind]))
	_step = minf(1.0 / 120.0, 0.08 / cmax)
	_acc = 0.0
	_groups = ceili(float(_count) / 128.0)
	_rows = rows
	_materials = kinds
	_scooped.resize(_count)
	_scooped.fill(0.0)
	_push.resize(48)
	_push.encode_u32(40, _count)
	_awake = true
	_affected = 0
	_device = RenderingServer.create_local_rendering_device()
	if _device == null:
		push_error("Ink Compute MPM requires a Vulkan RenderingDevice")
		return

	var source := RDShaderSource.new()
	source.source_compute = FileAccess.get_file_as_string(SOURCE).trim_prefix("#[compute]").strip_edges()
	var spirv := _device.shader_compile_spirv_from_source(source)
	if spirv == null or not spirv.get_stage_compile_error(RenderingDevice.SHADER_STAGE_COMPUTE).is_empty():
		var error := "no SPIR-V returned" if spirv == null else spirv.get_stage_compile_error(RenderingDevice.SHADER_STAGE_COMPUTE)
		push_error("Ink Compute MPM shader compilation failed: " + error)
		close()
		return
	_shader = _device.shader_create_from_spirv(spirv, "Ink Stuff MPM")
	if not _shader.is_valid():
		push_error("Could not create the Ink Compute MPM shader")
		close()
		return

	var output_data := PackedByteArray()
	output_data.resize(HEADER_BYTES)
	output_data.append_array(rows.to_byte_array())
	output_data.resize(output_data.size() + _count * 4)
	_buffers = [
		_device.storage_buffer_create(_count * 176), # 2 vec4 + 3 padded mat3 per point
		_device.storage_buffer_create(GRID * 5 * 4),
		_storage(solid.to_byte_array()),
		_storage(rows.to_byte_array()),
		_storage(kinds.to_byte_array()),
		_storage(output_data),
	]
	var uniforms: Array[RDUniform] = []
	for i in _buffers.size():
		if not _buffers[i].is_valid():
			push_error("Could not allocate Ink Compute MPM buffer %d" % i)
			close()
			return
		var uniform := RDUniform.new()
		uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
		uniform.binding = i
		uniform.add_id(_buffers[i])
		uniforms.append(uniform)
	_uniform_set = _device.uniform_set_create(uniforms, _shader, 0)
	_pipeline = _device.compute_pipeline_create(_shader)
	if not is_ready():
		push_error("Could not create the Ink Compute MPM pipeline")
		close()
		return
	var commands := _begin()
	_dispatch(commands, 0, _groups)
	_finish(commands)


func step_tick(ball_center: Vector3, ball_velocity: Vector3) -> void:
	if not is_ready() or (not _awake and ball_velocity == Vector3.ZERO):
		return
	_acc += TICK
	var substeps := 0
	while _acc >= _step and substeps < 40:
		_acc -= _step
		substeps += 1
	if substeps == 40:
		_acc = 0.0
	_params(ball_center, 0.6, ball_velocity, 0)
	var commands := _begin()
	for i in substeps:
		_dispatch(commands, 1, NODE_GROUPS)
		_dispatch(commands, 2, _groups)
		_dispatch(commands, 3, NODE_GROUPS)
		_dispatch(commands, 4, _groups)
		_dispatch(commands, 5, 1)
		_dispatch(commands, 6, _groups)
	_dispatch(commands, 7, _groups)
	_finish(commands)
	_readback(false)


func read_rows() -> PackedFloat32Array:
	return _rows


func poke(hit: Vector3, direction: Vector3) -> int:
	if not is_ready():
		return 0
	var nearest := 0.7
	var kind := -1
	for i in _count:
		if _scooped[i] != 0.0:
			continue
		var r := i * STRIDE
		var center := Vector3(_rows[r + 3], _rows[r + 7], _rows[r + 11])
		var d := center.distance_to(hit)
		if d < nearest:
			nearest = d
			kind = _materials[i]
	if kind < 0:
		return 0
	var radius := 0.5 if kind == 1 else (0.42 if kind == 2 else 1.1)
	_params(hit, radius, direction * 5.0 + Vector3(0.0, 1.5, 0.0), kind)
	var commands := _begin()
	_dispatch(commands, 8, 1)
	_dispatch(commands, 9, _groups)
	_dispatch(commands, 10, 1)
	_finish(commands)
	_readback(kind == 1 or kind == 2)
	return _affected


func close() -> void:
	if _device == null:
		return
	for resource: RID in [_uniform_set, _pipeline, _shader]:
		if resource.is_valid():
			_device.free_rid(resource)
	for buffer: RID in _buffers:
		if buffer.is_valid():
			_device.free_rid(buffer)
	_buffers.clear()
	_uniform_set = RID()
	_pipeline = RID()
	_shader = RID()
	_device.free()
	_device = null


func _notification(what: int) -> void:
	# RefCounted is already dying here and cannot be called as a method target.
	if what == NOTIFICATION_PREDELETE and _device != null:
		for resource: RID in [_uniform_set, _pipeline, _shader]:
			if resource.is_valid():
				_device.free_rid(resource)
		for buffer: RID in _buffers:
			if buffer.is_valid():
				_device.free_rid(buffer)
		_device.free()


func _storage(bytes: PackedByteArray) -> RID:
	return _device.storage_buffer_create(bytes.size(), bytes)


func _params(point: Vector3, radius: float, velocity: Vector3, kind: int) -> void:
	for axis in 3:
		_push.encode_float(axis * 4, point[axis])
		_push.encode_float(16 + axis * 4, velocity[axis])
	_push.encode_float(12, radius)
	_push.encode_float(32, _step)
	_push.encode_s32(44, kind)


func _begin() -> int:
	var commands := _device.compute_list_begin()
	_device.compute_list_bind_compute_pipeline(commands, _pipeline)
	_device.compute_list_bind_uniform_set(commands, _uniform_set, 0)
	return commands


func _dispatch(commands: int, stage: int, groups: int) -> void:
	_push.encode_u32(36, stage)
	_device.compute_list_set_push_constant(commands, _push, 48)
	_device.compute_list_dispatch(commands, groups, 1, 1)
	_device.compute_list_add_barrier(commands)


func _finish(_commands: int) -> void:
	_device.compute_list_end()
	_device.submit()
	_device.sync()


func _readback(include_removed: bool) -> void:
	var size := HEADER_BYTES + _count * STRIDE * 4
	var bytes := _device.buffer_get_data(_buffers[5], 0, size + (_count * 4 if include_removed else 0))
	_awake = bytes.decode_u32(0) != 0
	_affected = bytes.decode_u32(12)
	_rows = bytes.slice(HEADER_BYTES, size).to_float32_array()
	if include_removed:
		_scooped = bytes.slice(size).to_float32_array()
