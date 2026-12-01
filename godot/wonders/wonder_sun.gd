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
var _prev_minutes := -1.0
var _prev_enabled := true
var enabled := true
var _arena_override := false
var _arena_shader := RID()
var _arena_pipeline := RID()
var _arena_binding := RID()
var _arena_weights := RID()


static func direction(program: Dictionary, tick: int) -> Vector3:
	var t := float(posmod(tick, int(program["period"]))) / float(program["period"])
	var shape := 0.5 * (1.0 - cos(TAU * t))
	return _vector(float(program["azimuth"]) + float(program["azimuth_sweep"]) * shape,
		float(program["altitude"]) + float(program["altitude_sweep"]) * shape)


static func _vector(azimuth: float, altitude: float) -> Vector3:
	var a := deg_to_rad(azimuth)
	var h := deg_to_rad(altitude)
	return Vector3(sin(a) * cos(h), sin(h), cos(a) * cos(h))


static func director_sample(path: Dictionary, minutes: float) -> Vector4:
	var angles: Array = path["angles"]
	var at := clampf(minutes / float(path["step_minutes"]), 0.0, float(angles.size() - 1))
	var k := floori(at)
	var first: Array = angles[k]
	var next: Array = angles[mini(k + 1, angles.size() - 1)]
	var h := lerpf(float(first[1]), float(next[1]), at - k)
	var a := lerpf(float(first[0]), float(next[0]), at - k)
	var sun := _vector(a, h)
	return Vector4(sun.x, sun.y, sun.z, smoothstep(0.0, float(path["full_sun_altitude_deg"]), h))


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
	var fill := float(_spec.get("ambient_scale", 1.0))
	if not is_finite(fill) or fill <= 0.0 or fill > 1.0:
		push_error("Invalid world wonders solar ambient scale")
		return false
	if _spec.has("director_path"):
		var path: Dictionary = _spec["director_path"]
		if int(path.get("step_minutes", 0)) <= 0 or float(path.get("full_sun_altitude_deg", 0.0)) <= 0.0 \
				or path.get("angles", []).size() < 2:
			push_error("Invalid world wonders director solar path")
			return false
	_period = int(_spec["period"])
	_fixed = float(_spec["azimuth_sweep"]) == 0.0 and float(_spec["altitude_sweep"]) == 0.0
	RenderingServer.call_on_render_thread(_setup.bind(spirv, [points, nodes, faces]))
	return true


func tick(value: int, freeze := false, director_minutes := -1.0) -> void:
	if _arena_override:
		return
	var has_path := _spec.has("director_path")
	var phase := 0 if _fixed else posmod(value, _period)
	var minutes := director_minutes if has_path and not freeze else -1.0
	if has_path and freeze:
		phase = int(_spec["hero_tick"])
	elif minutes >= 0.0:
		phase = 0  # The director's scene clock supersedes the browser cycle.
	if _closed or (phase == _prev_tick and minutes == _prev_minutes and enabled == _prev_enabled):
		return
	_prev_tick = phase
	_prev_minutes = minutes
	_prev_enabled = enabled
	var sun := direction(_spec, phase)
	var strength := 1.0
	if minutes >= 0.0:
		var sample := director_sample(_spec["director_path"], minutes)
		sun = Vector3(sample.x, sample.y, sample.z)
		strength = sample.w
	var bytes := PackedFloat32Array([sun.x, sun.y, sun.z, _count if enabled else -_count,
		float(_spec.get("ambient_scale", 1.0)), strength, 0.0, 0.0]).to_byte_array()
	RenderingServer.call_on_render_thread(_dispatch.bind(bytes))


func attach_arena(spirv: RDShaderSPIRV, weights: PackedByteArray) -> bool:
	if _closed or _arena_override or weights.size() != _count * 4:
		return false
	var problem := spirv.get_stage_compile_error(RenderingDevice.SHADER_STAGE_COMPUTE)
	if not problem.is_empty():
		push_error(problem)
		return false
	_arena_override = true
	RenderingServer.call_on_render_thread(_setup_arena.bind(spirv, weights))
	return true


func arena_light(bearing: float, elevation: float, fill: float, lamps: Vector4) -> void:
	if _closed or not _arena_override:
		return
	var sun := _vector(bearing, elevation)
	var energy := smoothstep(0.0, 4.0, elevation)
	var bytes := PackedFloat32Array([sun.x, sun.y, sun.z, _count if enabled else -_count,
		fill, energy, 0.0, 0.0, lamps.x, lamps.y, lamps.z, lamps.w]).to_byte_array()
	RenderingServer.call_on_render_thread(_dispatch_arena.bind(bytes))


func detach_arena() -> void:
	if _arena_override:
		_arena_override = false
		_prev_tick = -1 # The ordinary sun must restore its output even at the same phase.
		RenderingServer.call_on_render_thread(_release_arena)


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


func _setup_arena(spirv: RDShaderSPIRV, weights: PackedByteArray) -> void:
	if _closed or not _binding.is_valid():
		return
	_arena_shader = _device.shader_create_from_spirv(spirv, "Arena day and night")
	_arena_pipeline = _device.compute_pipeline_create(_arena_shader)
	_arena_weights = _device.storage_buffer_create(weights.size(), weights)
	var rids := _buffers + [_image, _arena_weights]
	var uniforms: Array[RDUniform] = []
	for i in rids.size():
		var u := RDUniform.new()
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE if i == 3 else RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
		u.binding = i
		u.add_id(rids[i])
		uniforms.append(u)
	_arena_binding = _device.uniform_set_create(uniforms, _arena_shader, 0)


func _dispatch_arena(bytes: PackedByteArray) -> void:
	if _closed or not _arena_binding.is_valid():
		return
	var list := _device.compute_list_begin()
	_device.compute_list_bind_compute_pipeline(list, _arena_pipeline)
	_device.compute_list_bind_uniform_set(list, _arena_binding, 0)
	_device.compute_list_set_push_constant(list, bytes, bytes.size())
	_device.compute_list_dispatch(list, ceili(float(_count) / GROUP), 1, 1)
	_device.compute_list_end()


func _release_arena() -> void:
	if _device == null:
		return
	for rid in [_arena_binding, _arena_weights, _arena_pipeline, _arena_shader]:
		if rid.is_valid():
			_device.free_rid(rid)
	_arena_binding = RID()
	_arena_weights = RID()
	_arena_pipeline = RID()
	_arena_shader = RID()


func _release() -> void:
	if _device == null:
		return
	_release_arena()
	texture.texture_rd_rid = RID()
	for rid in [_binding, _image, _pipeline, _shader] + _buffers:
		if rid.is_valid():
			_device.free_rid(rid)
	_buffers.clear()
