extends RefCounted
## View-local Ink glass thickness. The renderer owns GL/Vulkan resources on its render thread.

signal texture_ready(mask: Texture2DRD)

const SHADER := "res://ink_glass_resolve.glsl"
const GROUP := 128
const SORT_BLOCK := 1024
const BONE_BYTES := 192 * 16
const STRIDE := 17 * 4

var texture := Texture2DRD.new()
var _device: RenderingDevice
var _shader := RID()
var _pipeline := RID()
var _set := RID()
var _image := RID()
var _tiles := RID()
var _buffers: Array[RID] = []
var _tile_bytes := 0
var _size := Vector2i.ZERO
var _count := 0
var _static_count := 0
var _padded := 1
var _closed := false
var _last_camera := Transform3D()
var _last_fov := 0.0
var _last_size := Vector2i.ZERO
var _last_skin_time := -1.0
var _last_bones := PackedVector4Array()


func configure(directory: String, static_count: int, skin_count: int) -> bool:
	if RenderingServer.get_rendering_device() == null:
		return false
	var file := load(SHADER) as RDShaderFile
	var spirv := file.get_spirv() if file else null
	if spirv == null or not spirv.get_stage_compile_error(RenderingDevice.SHADER_STAGE_COMPUTE).is_empty():
		push_error("Ink glass resolve needs its compiled compute shader")
		return false
	var rows := FileAccess.get_file_as_bytes(directory.path_join("native.bin"))
	var skin := FileAccess.get_file_as_bytes(directory.path_join("skin.bin"))
	if rows.size() != static_count * STRIDE or skin.size() != skin_count * STRIDE:
		push_error("Ink glass resolve splat data is incomplete")
		return false
	_static_count = static_count
	_count = static_count + skin_count
	while _padded < _count:
		_padded <<= 1
	rows.append_array(skin)
	RenderingServer.call_on_render_thread(_setup.bind(spirv, rows))
	return true


func update(camera: Camera3D, size: Vector2i, bones: PackedVector4Array, time: float) -> void:
	if _closed or size.x < 1 or size.y < 1:
		return
	var transform := camera.global_transform
	var skin_time := time if not bones.is_empty() else -1.0
	if _last_camera == transform and _last_size == size and _last_fov == camera.fov \
			and _last_skin_time == skin_time and _last_bones == bones:
		return
	_last_camera = transform
	_last_size = size
	_last_fov = camera.fov
	_last_skin_time = skin_time
	_last_bones = bones
	var basis := transform.basis
	var eye := transform.origin
	var focal := size.y * 0.5 / tan(deg_to_rad(camera.fov) * 0.5)
	var rows := PackedFloat32Array()
	for axis: Vector3 in [basis.x, -basis.y, -basis.z]:
		rows.append_array(PackedFloat32Array([axis.x, axis.y, axis.z, -axis.dot(eye)]))
	rows.append_array(PackedFloat32Array([size.x, size.y, focal, skin_time]))
	RenderingServer.call_on_render_thread(_render.bind(size, rows.to_byte_array(), bones.to_byte_array()))


func close() -> void:
	if not _closed:
		_closed = true
		RenderingServer.call_on_render_thread(_release)


func _setup(spirv: RDShaderSPIRV, rows: PackedByteArray) -> void:
	if _closed:
		return
	_device = RenderingServer.get_rendering_device()
	_shader = _device.shader_create_from_spirv(spirv, "Ink glass resolve")
	_pipeline = _device.compute_pipeline_create(_shader)
	_buffers = [
		_device.storage_buffer_create(rows.size(), rows),
		_device.storage_buffer_create(_count * 48),
		_device.storage_buffer_create(8 + _padded * 8),
		_device.storage_buffer_create(BONE_BYTES),
	]


func _scratch(size: Vector2i, tile_count: int) -> void:
	_size = size
	_free_scratch()
	_tile_bytes = tile_count * (1 + ceili(_count / 32.0)) * 4
	_tiles = _device.storage_buffer_create(_tile_bytes)
	var format := RDTextureFormat.new()
	format.width = size.x
	format.height = size.y
	format.format = RenderingDevice.DATA_FORMAT_R32_SFLOAT
	format.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT \
		| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	_image = _device.texture_create(format, RDTextureView.new())
	var rids: Array[RID] = [_buffers[0], _buffers[1], _buffers[2], _tiles, _buffers[3], _image]
	var bindings: Array[RDUniform] = []
	for slot in rids.size():
		var uniform := RDUniform.new()
		uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE if slot == 5 else RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
		uniform.binding = slot
		uniform.add_id(rids[slot])
		bindings.append(uniform)
	_set = _device.uniform_set_create(bindings, _shader, 0)
	texture.texture_rd_rid = _image
	_publish_texture.call_deferred()


func _publish_texture() -> void:
	if not _closed:
		texture_ready.emit(texture)


func _render(size: Vector2i, push: PackedByteArray, bones: PackedByteArray) -> void:
	if _closed or not _pipeline.is_valid():
		return
	# Keep tile storage tied to the world footprint, even when the user changes the art grid.
	var tile_size := maxi(8, ceili(size.y / 13.0))
	var tiles := Vector2i(ceili(float(size.x) / tile_size), ceili(float(size.y) / tile_size))
	var tile_count := tiles.x * tiles.y
	if size != _size:
		_scratch(size, tile_count)
	if not bones.is_empty():
		_device.buffer_update(_buffers[3], 0, mini(bones.size(), BONE_BYTES), bones)
	_device.buffer_clear(_buffers[2], 0, 4)
	_device.buffer_clear(_tiles, 0, _tile_bytes)
	push.resize(96)
	push.encode_u32(76, tile_size)
	push.encode_u32(80, _count)
	push.encode_u32(84, _static_count)
	push.encode_u32(88, tiles.x)
	push.encode_u32(92, tiles.y)
	var list := _device.compute_list_begin()
	_device.compute_list_bind_compute_pipeline(list, _pipeline)
	_device.compute_list_bind_uniform_set(list, _set, 0)
	var row_groups := ceili(float(_count) / GROUP)
	var sort_blocks := ceili(float(_padded) / SORT_BLOCK)
	_dispatch(list, push, 0, row_groups)
	_dispatch(list, push, 1, row_groups)
	_dispatch(list, push, 2, sort_blocks)
	var merge := SORT_BLOCK * 2
	while merge <= _padded:
		var distance := merge >> 1
		while distance >= SORT_BLOCK:
			_dispatch(list, push, 3, ceili(float(_padded) / (2 * GROUP)), merge, distance)
			distance >>= 1
		_dispatch(list, push, 4, sort_blocks, merge)
		merge <<= 1
	_dispatch(list, push, 5, row_groups)
	_dispatch(list, push, 6, tile_count)
	_device.compute_list_end()


func _dispatch(list: int, push: PackedByteArray, stage: int, groups: int, merge := 0, distance := 0) -> void:
	push.encode_u32(64, stage)
	push.encode_u32(68, merge)
	push.encode_u32(72, distance)
	_device.compute_list_set_push_constant(list, push, push.size())
	_device.compute_list_dispatch(list, groups, 1, 1)
	_device.compute_list_add_barrier(list)


func _free_scratch() -> void:
	texture.texture_rd_rid = RID()
	for rid in [_set, _image, _tiles]:
		if rid.is_valid():
			_device.free_rid(rid)


func _release() -> void:
	if _device == null:
		return
	_free_scratch()
	for rid in [_pipeline, _shader] + _buffers:
		if rid.is_valid():
			_device.free_rid(rid)
	_buffers.clear()
