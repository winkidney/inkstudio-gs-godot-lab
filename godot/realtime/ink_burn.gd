extends RefCounted
## Live Burn controller. Voxel state stays in the compute runtime, and its
## spawn/paint updates drive the optical ink materials in the art viewport.

const Compute := preload("res://realtime/burn_compute.gd")
const EXTENSION := "res://realtime/.mpm_cpu/ink_mpm_cpu.gdextension"
const PRESENTER := &"InkBurnPresenter"

var _grid: Compute
var _painter: RefCounted
var _hard: MultiMeshInstance3D
var _soft: MultiMeshInstance3D
var _tick := -1
var _hard_dirty := true
var _soft_dirty := true
var _prior_back := Vector3.ZERO
var dusk := 0.0


func configure(dir: String, parent: Node) -> bool:
	clear()
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("burn.json")))
	if not parsed is Dictionary or parsed.get("version") != 1:
		push_error("Burn scene has no compatible authored voxel assets")
		return false
	var meta: Dictionary = parsed
	if not ClassDB.class_exists(PRESENTER) and FileAccess.file_exists(EXTENSION):
		GDExtensionManager.load_extension(EXTENSION)
	if not ClassDB.class_exists(PRESENTER):
		push_error("Build the native draw row helper via native/mpm_cpu/build.sh")
		return false
	_painter = ClassDB.instantiate(PRESENTER) as RefCounted
	var voxel := FileAccess.get_file_as_bytes(dir.path_join("burn-voxels.i32")).to_int32_array()
	var cell_count := int(meta.dim[0]) * int(meta.dim[1]) * int(meta.dim[2])
	var packing := PackedFloat32Array([
		meta.count, meta.pool.first, meta.pool.count, cell_count, meta.dim[0], meta.dim[1], meta.dim[2], meta.cell,
		meta.lo[0], meta.lo[1], meta.lo[2], meta.palette.size(), meta.ramps.size(),
		meta.ground.size[0], meta.ground.size[1], meta.ground.lo[0], meta.ground.lo[1], meta.ground.step,
		meta.obstacle.size[0], meta.obstacle.size[1], meta.obstacle.size[2],
		meta.obstacle.lo[0], meta.obstacle.lo[1], meta.obstacle.lo[2], meta.obstacle.step,
	])
	packing.append_array(PackedFloat32Array(meta.palette))
	for ramp: Array in meta.ramps:
		packing.append(ramp.size())
		packing.append_array(PackedFloat32Array(ramp))
	packing.append_array(PackedFloat32Array(Array(voxel.slice(cell_count * 2))))
	packing.append_array(FileAccess.get_file_as_bytes(dir.path_join("burn-rest.f32")).to_float32_array())
	packing.append_array(FileAccess.get_file_as_bytes(dir.path_join("burn-material.f32")).to_float32_array())
	var ground := FileAccess.get_file_as_bytes(dir.path_join("burn-ground.f32")).to_float32_array()
	var obstacle := FileAccess.get_file_as_bytes(dir.path_join("burn-obstacle.f32")).to_float32_array()
	if not _painter.call(&"configure", packing, ground, obstacle):
		push_error("Invalid Burn draw rows or authored obstacle buffers")
		clear()
		return false
	_grid = Compute.new()
	if not _grid.configure(meta, voxel):
		clear()
		return false
	var motion := FileAccess.get_file_as_bytes(dir.path_join("render-motion.bin"))
	_hard = _mesh(parent, false, motion)
	_soft = _mesh(parent, true, motion)
	return true


func advance_to_tick(tick: int) -> void:
	if _painter == null:
		return
	while _tick < tick:
		_tick += 1
		var states := _grid.step_tick(_tick)
		if not _painter.call(&"advance", _tick, states):
			push_error("Burn presenter rejected the GPU tick")
			return
		# A 3-tick light poll or a dirty voxel repaints the stone/ground.
		# Refresh after any elapsed step because a prior click can also queue paint.
		_hard_dirty = true
		_soft_dirty = true
	dusk = float(_painter.call(&"dusk"))


func poke_ray(origin: Vector3, direction: Vector3) -> Variant:
	if _painter == null:
		return null
	var hit: PackedFloat32Array = _painter.call(&"pick", origin, direction)
	if hit.size() != 4 or hit[0] < 0.0:
		return null
	var position := Vector3(hit[1], hit[2], hit[3])
	if not _painter.call(&"ingest", _grid.ignite(position)):
		push_error("Burn presenter rejected the GPU ignition")
	return {"row": int(hit[0]), "position": [position.x, position.y, position.z]}


func update_view(camera: Camera3D) -> void:
	if _hard == null or _soft == null:
		return
	var back := camera.global_transform.basis.z
	if _hard_dirty:
		_hard.multimesh.buffer = _painter.call(&"draw_rows", false, back)
		_hard_dirty = false
	if _soft_dirty or back.dot(_prior_back) < 0.999999:
		_soft.multimesh.buffer = _painter.call(&"draw_rows", true, back)
		_soft_dirty = false
		_prior_back = back
	var time := maxf(0.0, float(_tick) / 30.0)
	(_hard.material_override as ShaderMaterial).set_shader_parameter("anim_time", time)
	(_soft.material_override as ShaderMaterial).set_shader_parameter("anim_time", time)


func set_enabled(enabled: bool) -> void:
	if _hard:
		_hard.visible = enabled
	if _soft:
		_soft.visible = enabled


func _mesh(parent: Node, soft: bool, motion: PackedByteArray) -> MultiMeshInstance3D:
	var buffer: PackedFloat32Array = _painter.call(&"draw_rows", soft, Vector3.BACK)
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.use_colors = true
	mesh.use_custom_data = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	mesh.mesh = quad
	@warning_ignore("integer_division")
	mesh.instance_count = buffer.size() / 20
	mesh.buffer = buffer
	var obj := MultiMeshInstance3D.new()
	obj.multimesh = mesh
	obj.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	obj.custom_aabb = AABB(Vector3(-20, -100, -20), Vector3(40, 120, 40))
	var mat := ShaderMaterial.new()
	mat.shader = load("res://ink_splat_soft.gdshader" if soft else "res://ink_splat_solid.gdshader")
	if not motion.is_empty():
		@warning_ignore("integer_division")
		var n := motion.size() / 16
		var height := ceili(float(n) / 256.0)
		var padded := motion.duplicate()
		padded.resize(256 * height * 16)
		mat.set_shader_parameter("render_motion_rows", n)
		mat.set_shader_parameter("render_motion_table", ImageTexture.create_from_image(
			Image.create_from_data(256, height, false, Image.FORMAT_RGBAF, padded)))
	obj.material_override = mat
	parent.add_child(obj)
	return obj


func ink_rows() -> PackedFloat32Array:
	return _painter.call(&"ink_rows") if _painter else PackedFloat32Array()


func clear() -> void:
	if _hard:
		_hard.hide()
		_hard.queue_free()
	if _soft:
		_soft.hide()
		_soft.queue_free()
	if _grid:
		_grid.close()
	_hard = null
	_soft = null
	_grid = null
	_painter = null
	_tick = -1
	_hard_dirty = true
	_soft_dirty = true
	_prior_back = Vector3.ZERO
	dusk = 0.0
