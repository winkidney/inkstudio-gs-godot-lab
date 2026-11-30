extends RefCounted
## The resident body solver and compact parallel splat bake.
## Ink Studio (c) 2026 siliconjungle, MIT.

const SHADER_PATH := "res://realtime/idol_compute.glsl"
const BODY_FLOATS := 33 * 4
const CONTACTS_OFFSET := 40
const H := 1.0 / 120.0
var device: RenderingDevice
var shader := RID()
var pipeline := RID()
var bindings := RID()
var buffers: Array[RID] = []
var capacities := PackedInt64Array()
var args := PackedByteArray()
var count := 0
var rest_count := 0
var moving_count := 0
var parts := 0
var holes := 0
var _carry := 0.0


func ready() -> bool:
	return device != null and bindings.is_valid() and pipeline.is_valid()


func configure(program: Dictionary, geometry: PackedFloat32Array, shapes: String, lut: PackedByteArray,
		reveal: PackedFloat32Array, detached: PackedInt32Array) -> bool:
	clear()
	count = geometry.size() / 16
	rest_count = program["count"]
	if count != reveal.size():
		return false
	device = RenderingServer.create_local_rendering_device()
	if device == null:
		return false
	var src := RDShaderSource.new()
	src.source_compute = FileAccess.get_file_as_string(SHADER_PATH).trim_prefix("#[compute]").strip_edges() \
		.replace("// @authored-idol-shapes", "#define INK_IDOL_SHADER\n" + shapes)
	var spv := device.shader_compile_spirv_from_source(src)
	if spv == null or not spv.get_stage_compile_error(RenderingDevice.SHADER_STAGE_COMPUTE).is_empty():
		push_error("Idol Compute shader: " + ("no SPIR-V" if spv == null else spv.get_stage_compile_error(RenderingDevice.SHADER_STAGE_COMPUTE)))
		clear()
		return false
	shader = device.shader_create_from_spirv(spv, "Ink Idol")
	pipeline = device.compute_pipeline_create(shader)
	var owner := PackedInt32Array()
	owner.resize(count)
	owner.fill(-1)
	var initial := [geometry.to_byte_array(), owner.to_byte_array(), PackedByteArray(), reveal.to_byte_array(),
		lut, detached.to_byte_array(), PackedByteArray(), PackedByteArray(), PackedByteArray()]
	capacities = PackedInt64Array([count * 64, count * 4, BODY_FLOATS * 4 * 256, count * 4,
		lut.size(), detached.size() * 4, 16 * 64, (count + rest_count) * 80, rest_count * 4])
	for i in capacities.size():
		buffers.append(device.storage_buffer_create(capacities[i], initial[i]))
		if not buffers[-1].is_valid():
			push_error("Unable to allocate an Idol Compute buffer")
			clear()
			return false
	_bind()
	args.resize(112)
	args.encode_s32(0, count)
	args.encode_s32(96, rest_count)
	var a: Dictionary = program["collider"]
	var b: Dictionary = program["support"]
	for i in 3:
		args.encode_float(16 + i * 4, a["lo"][i])
		args.encode_s32(32 + i * 4, a["dims"][i])
		args.encode_float(48 + i * 4, b["lo"][i])
		args.encode_s32(64 + i * 4, b["dims"][i])
	args.encode_float(28, a["cell"])
	args.encode_float(60, b["cell"])
	args.encode_float(88, H)
	_carry = 0.0
	return ready()


func _bind() -> void:
	if bindings.is_valid():
		device.free_rid(bindings)
	var uniforms: Array[RDUniform] = []
	for i in buffers.size():
		var u := RDUniform.new()
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
		u.binding = i
		u.add_id(buffers[i])
		uniforms.append(u)
	bindings = device.uniform_set_create(uniforms, shader, 0)


func _replace(binding: int, bytes: PackedByteArray) -> void:
	if bytes.is_empty():
		return
	if bytes.size() > capacities[binding]:
		if bindings.is_valid():
			device.free_rid(bindings)
			bindings = RID()
		device.free_rid(buffers[binding])
		capacities[binding] = maxi(bytes.size(), capacities[binding] * 2)
		buffers[binding] = device.storage_buffer_create(capacities[binding])
		_bind()
	device.buffer_update(buffers[binding], 0, bytes.size(), bytes)


func upload_cut(geometry: PackedFloat32Array, owners: PackedInt32Array, body: PackedFloat32Array,
		detached: PackedInt32Array, cuts: PackedVector4Array, moving: PackedInt32Array) -> void:
	parts = body.size() / BODY_FLOATS
	holes = cuts.size()
	moving_count = moving.size()
	_replace(0, geometry.to_byte_array())
	_replace(1, owners.to_byte_array())
	_replace(2, body.to_byte_array())
	_replace(5, detached.to_byte_array())
	_replace(6, cuts.to_byte_array())
	_replace(8, moving.to_byte_array())


func update_particles(start: int, bytes: PackedByteArray) -> void:
	device.buffer_update(buffers[0], start * 64, bytes.size(), bytes)


func step(t: float, dt: float) -> void:
	if parts == 0 or dt == 0.0:
		return
	_carry = minf(.05, _carry + dt)
	var steps := 0
	while _carry >= H:
		steps += 1
		_carry -= H
	var commands := _begin(t, dt, steps)
	_dispatch(commands, 0, 1)
	_finish()


func read_bodies() -> PackedFloat32Array:
	if parts == 0:
		return PackedFloat32Array()
	return device.buffer_get_data(buffers[2], 0, parts * BODY_FLOATS * 4).to_float32_array()


func write_visible(t: float, refresh_fixed: bool, refresh_moving: bool) -> void:
	if not refresh_fixed and not refresh_moving:
		return
	var commands := _begin(t, 0.0, 0)
	if refresh_fixed:
		_dispatch(commands, 1, rest_count)
	if refresh_moving:
		_dispatch(commands, 2, moving_count + count - rest_count)
	_finish()


func read_fixed() -> PackedFloat32Array:
	return device.buffer_get_data(buffers[7], 0, rest_count * 80).to_float32_array()


func read_moving() -> PackedFloat32Array:
	return device.buffer_get_data(buffers[7], rest_count * 80, (moving_count + count - rest_count) * 80).to_float32_array()


func _begin(t: float, dt: float, steps: int) -> int:
	args.encode_s32(4, parts)
	args.encode_s32(8, holes)
	args.encode_float(80, t)
	args.encode_float(84, dt)
	args.encode_float(92, steps)
	args.encode_s32(100, moving_count)
	var commands := device.compute_list_begin()
	device.compute_list_bind_compute_pipeline(commands, pipeline)
	device.compute_list_bind_uniform_set(commands, bindings, 0)
	return commands


func _dispatch(commands: int, phase: int, rows: int) -> void:
	args.encode_s32(12, phase)
	device.compute_list_set_push_constant(commands, args, args.size())
	device.compute_list_dispatch(commands, ceili(rows / 128.0), 1, 1)


func _finish() -> void:
	device.compute_list_end()
	device.submit()
	device.sync()


func clear() -> void:
	if device == null:
		return
	for r in [bindings, pipeline, shader] + buffers:
		if r.is_valid():
			device.free_rid(r)
	buffers.clear()
	bindings = RID()
	pipeline = RID()
	shader = RID()
	device.free()
	device = null
	parts = 0
	holes = 0
	moving_count = 0
