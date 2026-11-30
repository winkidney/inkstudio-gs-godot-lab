extends Node3D
## A single live PixelFX catalog entry in the native art viewport.
## Color and coverage render the same 2D world, so particle clocks never diverge.
## This preserves authored local additive glows without adding 3D light to splats.

const BOARD := preload("res://fx/pixel_fx_catalog_board.gdshader")
const EFFECTS := preload("res://addons/pixelfx_particles/fx/registry.gd").EFFECTS
const ACTS := "res://addons/pixelfx_particles/actor/acts/"
const COLOR_AND_COVERAGE := 1
const COLOR_ONLY := 1 << 1

var source_canvas: SubViewport
var coverage_canvas: SubViewport
var effect: Node2D
var board: MeshInstance3D
var seconds := 0.0
var loop := false
var acted := false
var finished_count := 0
var _audio_host: Node


func configure(id: String, use_act: bool, audio_host: Node) -> bool:
	var entry: Dictionary = EFFECTS.get(id, {})
	if entry.is_empty() or (use_act and not entry.act):
		return false
	_audio_host = audio_host
	acted = use_act
	var canvas_size := Vector2i(entry.size[0], entry.size[1])
	var origin := Vector2(entry.origin[0], entry.origin[1])
	if acted:
		var data = JSON.parse_string(FileAccess.get_file_as_string(ACTS + id.replace("/", "-") + "/act.json"))
		if not data is Dictionary or not data.has("frames") or data.frames.is_empty():
			return false
		canvas_size = Vector2i(data.w, data.h)
		origin = Vector2(data.pivot[0], data.pivot[1])
		seconds = float(data.frames.size() - 1) / float(data.fps)
		var act := PfxAct.new()
		act.effect_id = id
		act.speed = 0.0
		effect = act
	else:
		var packed: PackedScene = load(entry.path)
		if not packed:
			return false
		var node := packed.instantiate() as PfxEffect
		if not node:
			return false
		seconds = node.duration
		loop = node.loop
		node.speed = 0.0
		effect = node
	effect.set("autoplay", false)
	effect.set("sound", false)
	effect.set("sound_parent", audio_host)
	effect.position = origin

	var world := World2D.new()
	source_canvas = _canvas(canvas_size, world, COLOR_AND_COVERAGE | COLOR_ONLY)
	coverage_canvas = _canvas(canvas_size, world, COLOR_AND_COVERAGE)
	source_canvas.add_child(effect)
	_mark_additive(effect)

	var quad := QuadMesh.new()
	# An open stage in front of the courtyard's center garden. Fit the actual
	# authored canvas, including screen-origin effects, without moving its pivot.
	var world_px := minf(5.7 / canvas_size.x, 3.85 / canvas_size.y)
	quad.size = Vector2(canvas_size) * world_px
	var material := ShaderMaterial.new()
	material.shader = BOARD
	material.set_shader_parameter("source_canvas", source_canvas.get_texture())
	material.set_shader_parameter("coverage_canvas", coverage_canvas.get_texture())
	board = MeshInstance3D.new()
	board.mesh = quad
	board.material_override = material
	board.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	board.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	board.extra_cull_margin = quad.size.length()
	board.visible = false
	add_child(board)
	effect.connect("finished", _finished)
	return true


func _canvas(size_: Vector2i, world: World2D, mask: int) -> SubViewport:
	var viewport := SubViewport.new()
	viewport.size = size_
	viewport.transparent_bg = true
	viewport.disable_3d = true
	viewport.world_2d = world
	viewport.canvas_cull_mask = mask
	viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	viewport.snap_2d_transforms_to_pixel = true
	viewport.snap_2d_vertices_to_pixel = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	return viewport


func _mark_additive(node: Node, inherited: Material = null) -> void:
	var material := inherited
	if node is CanvasItem:
		if not node.use_parent_material:
			material = node.material
		node.visibility_layer = COLOR_AND_COVERAGE
		if material is ShaderMaterial and material.shader and material.shader.code.contains("render_mode blend_add;"):
			node.visibility_layer = COLOR_ONLY
	for child in node.get_children():
		_mark_additive(child, material)


func play(audible: bool) -> void:
	if not effect:
		return
	effect.set("sound", audible and is_instance_valid(_audio_host))
	effect.set("speed", 1.0)
	source_canvas.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	coverage_canvas.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	board.visible = true
	effect.call("play")


func stop() -> void:
	if not effect or not is_playing():
		return
	if acted:
		hide_immediately()
	else:
		effect.call("stop")


func is_playing() -> bool:
	return is_instance_valid(board) and board.visible


func hide_immediately() -> void:
	_set_display(false)
	if is_instance_valid(effect):
		effect.set("speed", 0.0)
		effect.set("sound", false)


func _finished() -> void:
	finished_count += 1
	_set_display(false)


func _set_display(shown: bool) -> void:
	if is_instance_valid(board):
		board.visible = shown
	if is_instance_valid(source_canvas):
		source_canvas.render_target_update_mode = SubViewport.UPDATE_ALWAYS if shown else SubViewport.UPDATE_DISABLED
	if is_instance_valid(coverage_canvas):
		coverage_canvas.render_target_update_mode = SubViewport.UPDATE_ALWAYS if shown else SubViewport.UPDATE_DISABLED


func _exit_tree() -> void:
	if is_instance_valid(effect):
		effect.set("sound", false)
