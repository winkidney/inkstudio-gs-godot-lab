extends RefCounted
## Water-garden column optics. Each mirror camera renders the same live geometry above its own pool.

const MOONRISE_WATER := preload("res://moon/moonrise_water.gdshader")
const SHARED_PARAMETERS := [&"columns", &"body_count", &"body_base", &"style_base", &"reflection_base",
	&"water_background", &"reflect0", &"reflect1", &"reflect2", &"scene_clock"]

var pass_nodes: Array[SubViewport] = []
var cameras: Array[Camera3D] = []
var plane_y: Array
var boat_meshes: Array
var edge_meshes: Array[MultiMeshInstance3D] = []
var animated_mirrors: Array[ShaderMaterial] = []
var native_mirrors: Array[ShaderMaterial] = []
var boat_rest: Array[PackedFloat32Array] = []
var boat_at: Vector3
var last_time := -INF
var material: ShaderMaterial
var _base_material: ShaderMaterial
var quad: MeshInstance3D
var enabled := false

func _init(parent: Node, stage: SubViewport, camera: Camera3D, dir: String, info: Dictionary,
		native: Array[MultiMeshInstance3D], sprites: MeshInstance3D, boat: Array, bg: Array,
		animated: Array[MultiMeshInstance3D] = []) -> void:
	plane_y = info["planes"]
	boat_meshes = boat[0]
	var p: Array = info["boat"]["origin"]
	boat_at = Vector3(p[0], p[1], p[2])
	for bufs in boat[1]:
		boat_rest.append(bufs[0])
	material = ShaderMaterial.new()
	material.shader = preload("res://ink_garden_water.gdshader")
	material.render_priority = 120
	_base_material = material
	var art := Image.create_from_data(info["width"], info["height"], false, Image.FORMAT_RGBAF,
		FileAccess.get_file_as_bytes(dir + "/water-columns.bin"))
	material.set_shader_parameter("columns", ImageTexture.create_from_image(art))
	material.set_shader_parameter("body_count", int(info["bodies"]))
	material.set_shader_parameter("body_base", int(info["bodyBase"]))
	material.set_shader_parameter("style_base", int(info["styleBase"]))
	material.set_shader_parameter("reflection_base", int(info["reflectionBase"]))
	material.set_shader_parameter("water_background", Vector3(bg[0], bg[1], bg[2]) / 255.0)
	var capture_geometry: Array[GeometryInstance3D] = []
	capture_geometry.append_array(native)
	capture_geometry.append_array(boat_meshes)
	var edge_material := ShaderMaterial.new()
	edge_material.shader = preload("res://ink_garden_edges.gdshader")
	edge_material.render_priority = 110
	for src in capture_geometry:
		if src.material_override.shader.resource_path != "res://ink_splat_solid.gdshader":
			continue
		var edge := MultiMeshInstance3D.new()
		edge.multimesh = src.multimesh
		edge.transform = src.transform
		edge.custom_aabb = src.custom_aabb
		edge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		edge.material_override = edge_material
		stage.add_child(edge)
		edge_meshes.append(edge)
	if sprites:
		capture_geometry.append(sprites)
	capture_geometry.append_array(animated)
	for i in plane_y.size():
		var mask := 1 << (i + 3)
		var pass_view := SubViewport.new()
		pass_view.world_3d = stage.find_world_3d()
		pass_view.transparent_bg = true
		pass_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		parent.add_child(pass_view)
		var mirror := Camera3D.new()
		var env := Environment.new()
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.0, 0.0, 0.0, 0.0)
		mirror.environment = env
		mirror.cull_mask = mask
		pass_view.add_child(mirror)
		mirror.make_current()
		pass_nodes.append(pass_view)
		cameras.append(mirror)
		for src in capture_geometry:
			var instance: GeometryInstance3D
			if src is MultiMeshInstance3D:
				instance = MultiMeshInstance3D.new()
				instance.multimesh = src.multimesh
			else:
				instance = MeshInstance3D.new()
				instance.mesh = src.mesh
			instance.layers = mask
			instance.transform = src.transform
			instance.custom_aabb = src.custom_aabb
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var clip: ShaderMaterial = src.material_override.duplicate()
			clip.set_shader_parameter("ink_clip_y", true)
			clip.set_shader_parameter("ink_min_y", float(plane_y[i]) + .001)
			instance.material_override = clip
			if src is MultiMeshInstance3D and src in animated:
				animated_mirrors.append(clip)
			if src is MultiMeshInstance3D and src in native:
				native_mirrors.append(clip)
			pass_view.add_child(instance)
		material.set_shader_parameter("reflect%d" % i, pass_view.get_texture())
	quad = MeshInstance3D.new()
	var mesh := QuadMesh.new()
	mesh.size = Vector2(2, 2)
	quad.mesh = mesh
	quad.extra_cull_margin = 16384
	quad.material_override = material
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	camera.add_child(quad)

func set_enabled(value: bool) -> void:
	enabled = value
	quad.visible = value
	for view in pass_nodes:
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if value else SubViewport.UPDATE_DISABLED
	for boat in boat_meshes:
		boat.visible = value
	for edge in edge_meshes:
		edge.visible = value

func set_moonrise_sources(value: bool) -> void:
	if value and material == _base_material:
		# Keep the unmodified water program on all accepted/default paths. The
		# stage's private optics variant is used only while moonrise owns C01.
		material = ShaderMaterial.new()
		material.shader = MOONRISE_WATER
		material.render_priority = _base_material.render_priority
		for key: StringName in SHARED_PARAMETERS:
			var parameter: Variant = _base_material.get_shader_parameter(key)
			if parameter != null:
				material.set_shader_parameter(key, parameter)
		quad.material_override = material
	elif not value and material != _base_material:
		material = _base_material
		if is_finite(last_time):
			material.set_shader_parameter("scene_clock", last_time)
		quad.material_override = material
		for view in pass_nodes:
			view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if enabled else SubViewport.UPDATE_DISABLED

func set_moonrise_optical_regions(bounds: PackedVector4Array) -> void:
	if material != _base_material:
		material.set_shader_parameter("moonrise_optical_regions", bounds)

func sync(source: Camera3D, size: Vector2i) -> void:
	if not enabled:
		return
	var basis := source.global_basis
	var reflected := Basis(-_mirror(basis.x), _mirror(basis.y), _mirror(basis.z))
	for i in cameras.size():
		var cam := cameras[i]
		pass_nodes[i].size = size
		var eye := _mirror(source.global_position) + Vector3.UP * (2.0 * float(plane_y[i]))
		cam.global_transform = Transform3D(reflected, eye)
		cam.projection = source.projection
		cam.size = source.size
		cam.fov = source.fov
		cam.near = source.near
		cam.far = source.far

func _mirror(v: Vector3) -> Vector3:
	return Vector3(v.x, -v.y, v.z)

func update_bones(rows: PackedVector4Array) -> void:
	for mat in animated_mirrors:
		mat.set_shader_parameter("bone_rows", rows)

func update(t: float) -> void:
	if not enabled or t == last_time:
		return
	last_time = t
	material.set_shader_parameter("scene_clock", t)
	var a := t * .28
	var center := boat_at + Vector3(.85 * cos(a), .015 * sin(t * 2.0), .65 * sin(a))
	var c := cos(.3 - a)
	var s := sin(.3 - a)
	for i in boat_meshes.size():
		var rows := boat_rest[i].duplicate()
		for k in range(0, rows.size(), 20):
			var x := rows[k + 3]
			var z := rows[k + 11]
			rows[k + 3] = center.x + x * c - z * s
			rows[k + 7] += center.y
			rows[k + 11] = center.z + x * s + z * c
		boat_meshes[i].multimesh.buffer = rows

func clear() -> void:
	set_enabled(false)
	for view in pass_nodes:
		view.queue_free()
	for boat in boat_meshes:
		boat.queue_free()
	for edge in edge_meshes:
		edge.queue_free()
	quad.queue_free()
