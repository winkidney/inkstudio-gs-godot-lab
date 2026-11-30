extends Node3D
## Three pinned PixelFX Particle scenes mixed into the native Ink art viewport.
## Add this node to that SubViewport, configure the exported externalFx anchors,
## then enable it for native play. Leave it disabled for the Ink reference capture.

const FX_PATH := "res://addons/pixelfx_particles/fx/"
const BOARD := preload("res://fx/pixel_fx_board.gdshader")
const NOVA := "ice/frost-nova"
const EFFECTS := ["fire/campfire", "weather/fireflies", NOVA]

class Plate:
	var view: SubViewport
	var mesh: MeshInstance3D
	var effect: Node2D

var _anchors: Array[Dictionary] = []
var _plates: Dictionary = {}
var _enabled := false


func _ready() -> void:
	if _enabled:
		_build()


func configure(anchors: Array) -> void:
	_clear()
	_anchors.clear()
	for def in anchors:
		if not def is Dictionary or not EFFECTS.has(def.get("id")):
			continue
		var at = def.get("at")
		var width := float(def.get("width", 0.0))
		if not at is Array or at.size() != 3 or not is_finite(width) or width <= 0.0:
			continue
		var position3 := Vector3(float(at[0]), float(at[1]), float(at[2]))
		if position3.is_finite():
			_anchors.append({"id": def["id"], "at": position3, "width": width})
	if _enabled and is_inside_tree():
		_build()


func set_enabled(enabled: bool) -> void:
	if _enabled == enabled:
		return
	_enabled = enabled
	if not enabled:
		_clear()
	elif is_inside_tree():
		_build()


func trigger_frost_nova() -> bool:
	var plate: Plate = _plates.get(NOVA)
	if not _enabled or plate == null:
		return false
	plate.view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	plate.mesh.visible = true
	plate.effect.call("play")
	return true


## Forward the browser window's key event (the art SubViewport owns a separate input path).
func handle_key(event: InputEvent) -> bool:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:
		return trigger_frost_nova()
	return false


func _build() -> void:
	for anchor: Dictionary in _anchors:
		var id: String = anchor["id"]
		if _plates.has(id):
			continue
		var source := load(FX_PATH + id + ".tscn") as PackedScene
		if source == null:
			push_error("Missing pinned PixelFX scene " + id)
			continue
		var plate := Plate.new()
		plate.effect = source.instantiate() as Node2D
		var canvas_size: Vector2i = plate.effect.get("canvas_size")
		var origin: Vector2i = plate.effect.get("origin")
		var triggered := id == NOVA
		plate.effect.set("autoplay", not triggered)
		plate.effect.set("show_actor", false)
		plate.effect.set("sound", false)
		plate.effect.set("light", 0.0)
		_mute_scene_lighting(plate.effect)
		if id == "weather/fireflies":
			# Author's sky-preview haze is not part of the flies or meadow blades.
			plate.effect.get_node("Haze").hide()
		plate.effect.position = Vector2(origin)

		plate.view = SubViewport.new()
		plate.view.size = canvas_size
		plate.view.transparent_bg = true
		plate.view.world_2d = World2D.new()
		plate.view.disable_3d = true
		plate.view.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
		plate.view.snap_2d_transforms_to_pixel = true
		plate.view.snap_2d_vertices_to_pixel = true
		plate.view.render_target_update_mode = SubViewport.UPDATE_DISABLED if triggered else SubViewport.UPDATE_ALWAYS
		add_child(plate.view)
		plate.view.add_child(plate.effect)

		var quad := QuadMesh.new()
		var width: float = anchor["width"]
		quad.size = Vector2(width, width * float(canvas_size.y) / float(canvas_size.x))
		var pivot := Vector2(origin) / Vector2(canvas_size)
		quad.center_offset = Vector3((0.5 - pivot.x) * quad.size.x, (pivot.y - 0.5) * quad.size.y, 0.0)
		var material := ShaderMaterial.new()
		material.shader = BOARD
		material.set_shader_parameter("plate", plate.view.get_texture())
		plate.mesh = MeshInstance3D.new()
		plate.mesh.position = anchor["at"]
		plate.mesh.mesh = quad
		plate.mesh.material_override = material
		plate.mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		plate.mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		plate.mesh.extra_cull_margin = quad.size.length()
		plate.mesh.visible = not triggered
		add_child(plate.mesh)
		_plates[id] = plate
		if triggered:
			plate.effect.connect("finished", _hide_one_shot.bind(plate))


func _mute_scene_lighting(parent: Node) -> void:
	# Additive light passes use opaque alpha in the original 2D composition.
	# Hide them rather than allowing a black rectangle when their strength is 0.
	for child: Node in parent.get_children():
		if child is Light2D:
			child.enabled = false
		if child is CanvasItem and child.material is ShaderMaterial and child.material.shader:
			if child.material.shader.code.contains("render_mode blend_add"):
				child.hide()
		_mute_scene_lighting(child)


func _hide_one_shot(plate: Plate) -> void:
	if is_instance_valid(plate.mesh):
		plate.mesh.visible = false
	if is_instance_valid(plate.view):
		plate.view.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _clear() -> void:
	for plate: Plate in _plates.values():
		_hide_one_shot(plate)
		plate.mesh.queue_free()
		plate.view.queue_free()
	_plates.clear()
