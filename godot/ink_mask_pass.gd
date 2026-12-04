extends RefCounted
## Auxiliary visibility/thickness pass matching the native art grid.

const FRONT := preload("res://ink_glass_front.gdshader")
const THICKNESS := preload("res://ink_glass_thickness.gdshader")
var _layer: int
var viewport: SubViewport
var camera: Camera3D


func _init(parent: Node, preview: SubViewport, layer := 2) -> void:
	_layer = layer
	viewport = SubViewport.new()
	viewport.world_3d = preview.find_world_3d()
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	parent.add_child(viewport)
	camera = Camera3D.new()
	camera.cull_mask = _layer
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	camera.environment = env
	viewport.add_child(camera)
	camera.make_current()


func clear() -> void:
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport.queue_free()


func set_enabled(value: bool) -> void:
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if value else SubViewport.UPDATE_DISABLED


func sync(source: Camera3D, size: Vector2i) -> void:
	viewport.size = size
	camera.global_transform = source.global_transform
	camera.projection = source.projection
	camera.fov = source.fov
	camera.size = source.size
	camera.frustum_offset = source.frustum_offset
	camera.keep_aspect = source.keep_aspect
	camera.near = source.near
	camera.far = source.far


func draw(node: MultiMeshInstance3D, solid: bool, override_shader: Shader = null) -> ShaderMaterial:
	var proxy := MultiMeshInstance3D.new()
	proxy.layers = _layer
	proxy.multimesh = node.multimesh
	proxy.custom_aabb = node.custom_aabb
	proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = override_shader if override_shader else (FRONT if solid else THICKNESS)
	proxy.material_override = mat
	viewport.add_child(proxy)
	return mat
