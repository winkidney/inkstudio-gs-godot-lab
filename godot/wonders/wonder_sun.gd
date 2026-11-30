extends RefCounted
## Real directional visibility through the authored opaque triangles. Nothing is
## baked per phase except the optional hero PLY used by the GDGS comparison.

signal texture_ready(colors: Texture2DRD)

const KERNEL := preload("res://wonders/wonder_sun.glsl")
const WIDTH := 512
const GROUP := 128
var texture := Texture2DRD.new()
var _device: RenderingDevice
var _shader := RID()
var _pipeline := RID()
var _binding := RID()
var _image := RID()
var _buffers: Array[RID] = []
var _count := 0
var _period := 240
var _spec: Dictionary
var _fixed := false
var _closed := false
var _prev_tick := -1
var _prev_enabled := true
var enabled := true


static func direction(program: Dictionary, tick: int) -> Vector3:
	var t := float(posmod(tick, int(program["period"]))) / float(program["period"])
	var shape := 0.5 * (1.0 - cos(TAU * t))
	var a := deg_to_rad(float(program["azimuth"]) + float(program["azimuth_sweep"]) * shape)
	var h := deg_to_rad(float(program["altitude"]) + float(program["altitude_sweep"]) * shape)
	return Vector3(sin(a) * cos(h), sin(h), cos(a) * cos(h))


func configure(dir: String, info: Dictionary, static_rows: int) -> bool:
	if RenderingServer.get_rendering_device() == null:
		push_error("World wonders realtime sun requires Forward+")
		return false
	if int(info.get("schema", 0)) != 1 or int(info.get("rows", 0)) != static_rows \
			or int(info.get("depth", 32)) >= 31 or int(info["sun"]["hz"]) != 30:
		push_error("World wonders solar index does not match native splats")
		return false
	var points := FileAccess.get_file_as_bytes(dir.path_join("sun-surfaces.bin"))
	var nodes := FileAccess.get_file_as_bytes(dir.path_join("sun-bvh.bin"))
	var faces := FileAccess.get_file_as_bytes(dir.path_join("sun-triangles.bin"))
	if points.size() != static_rows * 32 or nodes.size() != int(info["nodes"]) * 32 \
			or faces.size() != int(info["triangles"]) * 48:
		push_error("World wonders solar geometry is incomplete")
		return false
	var spirv := KERNEL.get_spirv()
	if not spirv.get_stage_compile_error(RenderingDevice.SHADER_STAGE_COMPUTE).is_empty():
		push_error(spirv.get_stage_compile_error(RenderingDevice.SHADER_STAGE_COMPUTE))
		return false
	_count = static_rows
	_spec = info["sun"]
	_period = int(_spec["period"])
	_fixed = float(_spec["azimuth_sweep"]) == 0.0 and float(_spec["altitude_sweep"]) == 0.0
	RenderingServer.call_on_render_thread(_setup.bind(spirv, [points, nodes, faces]))
	return true


func tick(value: int) -> void:
	var phase := 0 if _fixed else posmod(value, _period)
	if _closed or (phase == _prev_tick and enabled == _prev_enabled):
		return
	_prev_tick = phase
	_prev_enabled = enabled
	var sun := direction(_spec, phase)
	var bytes := PackedFloat32Array([sun.x, sun.y, sun.z, _count if enabled else -_count]).to_byte_array()
	RenderingServer.call_on_render_thread(_dispatch.bind(bytes))


func close() -> void:
	if not _closed:
		_closed = true
		RenderingServer.call_on_render_thread(_release)


func _setup(spirv: RDShaderSPIRV, data: Array) -> void:
	if _closed:
		return
	_device = RenderingServer.get_rendering_device()
	_shader = _device.shader_create_from_spirv(spirv, "World wonders sun")
	_pipeline = _device.compute_pipeline_create(_shader)
	for bytes: PackedByteArray in data:
		_buffers.append(_device.storage_buffer_create(bytes.size(), bytes))
	var fmt := RDTextureFormat.new()
	fmt.width = WIDTH
	fmt.height = ceili(float(_count) / WIDTH)
	fmt.format = RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
	fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	_image = _device.texture_create(fmt, RDTextureView.new())
	var all := _buffers + [_image]
	var uniforms: Array[RDUniform] = []
	for i in all.size():
		var u := RDUniform.new()
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE if i == 3 else RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
		u.binding = i
		u.add_id(all[i])
		uniforms.append(u)
	_binding = _device.uniform_set_create(uniforms, _shader, 0)
	texture.texture_rd_rid = _image
	_publish.call_deferred()


func _publish() -> void:
	if not _closed:
		texture_ready.emit(texture)


func _dispatch(bytes: PackedByteArray) -> void:
	if _closed or not _binding.is_valid():
		return
	var list := _device.compute_list_begin()
	_device.compute_list_bind_compute_pipeline(list, _pipeline)
	_device.compute_list_bind_uniform_set(list, _binding, 0)
	_device.compute_list_set_push_constant(list, bytes, bytes.size())
	_device.compute_list_dispatch(list, ceili(float(_count) / GROUP), 1, 1)
	_device.compute_list_end()


func _release() -> void:
	if _device == null:
		return
	texture.texture_rd_rid = RID()
	for rid in [_binding, _image, _pipeline, _shader] + _buffers:
		if rid.is_valid():
			_device.free_rid(rid)
	_buffers.clear()
