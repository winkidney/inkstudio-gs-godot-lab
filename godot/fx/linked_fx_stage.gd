extends Node3D
## Director-only PixelFX plates in the native art viewport. All cues are on the
## 60 Hz shot clock, and the director mixes the original sound separately.

const CatalogPlate := preload("res://fx/pixel_fx_catalog_plate.gd")
const CAST_BOARD := preload("res://fx/linked_fx_cast_board.gdshader")
const FPS := 60
const PROGRAMS := {
	"moon_fireworks": {"frames": 288, "plates": [
		{"id": "explosions/firework-burst", "frame": 24, "take": 1501,
			"at": Vector3(-3.922296, 5.102927, -4.799207), "texel": Vector2(0.047, 0.047)},
		{"id": "explosions/firework-burst", "frame": 48, "take": 1528,
			"at": Vector3(1.22458, 4.95676, -3.50113), "texel": Vector2(0.038, 0.038)}]},
	"arena_lightning": {"frames": 246, "plates": [
		{"id": "lightning/lightning-strike", "frame": 36, "take": 1601,
			"at": Vector3(0.420, 0.470, 0.120), "texel": Vector2(0.039, 0.029)}]},
	"summit_cast": {"frames": 288, "plates": [
		{"id": "arcane/magic-circle-cast", "frame": 32, "take": 1701, "layer": &"air",
			"at": Vector3(0, 5.970, 0), "texel": Vector2(0.065, 0.0205)},
		{"id": "arcane/magic-circle-cast", "frame": 32, "take": 1701, "layer": &"floor",
			"at": Vector3(0, 5.970, 0), "texel": Vector2(0.087, 0.168)}]},
}
const CAST_WINDOW := Rect2(29, 160, 142, 63)
const GROUND_PREFIXES := ["Circle", "FloorSide", "Pen", "Shock", "RuneFoot", "ThreadFoot"]
const LIGHTNING_PREVIEW_LAYERS := [^"Night", ^"HeroSky", ^"StrokeSky"]
const EXCLUDED_LAYER := 1 << 2

## The water mirror can adopt the same live meshes, textures and transforms.
## Only plates with board.visible should appear in the mirror.
var plates: Array[CatalogPlate] = []

var _timing: Array[Vector2i] = []
var _played: PackedByteArray
var _period := 0
var _last_frame := -1
var _enabled := true


func configure(sub: SubViewport, host: Node, program: String) -> bool:
	var spec: Dictionary = PROGRAMS.get(program, {})
	if spec.is_empty() or not is_instance_valid(sub) or (get_parent() != null and get_parent() != sub):
		return false
	clear()
	if get_parent() == null:
		sub.add_child(self)
	_period = spec.frames
	for def: Dictionary in spec.plates:
		var plate := CatalogPlate.new()
		add_child(plate)
		if not plate.configure(def.id, false, host):
			plate.queue_free()
			clear()
			return false
		_place(plate, def)
		plates.append(plate)
		_timing.append(Vector2i(int(def.frame), roundi(plate.seconds * FPS)))
	_played.resize(plates.size())
	_played.fill(0)
	return true


func set_enabled(on: bool) -> void:
	if _enabled == on:
		return
	_enabled = on
	_reset_plays()
	_last_frame = -1


func clear() -> void:
	_reset_plays()
	for plate in plates:
		plate.queue_free()
	plates.clear()
	_timing.clear()
	_played.clear()
	_period = 0
	_last_frame = -1


func tick(seconds: float, _camera: Camera3D) -> void:
	if not _enabled or _period == 0 or not is_finite(seconds):
		return
	var frame := floori(maxf(0.0, seconds) * FPS + 0.0000001)
	var at := posmod(frame, _period)
	@warning_ignore("integer_division")
	if frame < _last_frame or frame / _period != _last_frame / _period:
		_reset_plays()
	_last_frame = frame
	var dt := get_process_delta_time()
	for i in plates.size():
		var start := _timing[i].x
		var duration := _timing[i].y
		var plate := plates[i]
		if at < start or at >= start + duration:
			if _played[i] == 1:
				plate.hide_immediately()
				_played[i] = 2
			continue
		if _played[i] == 0:
			plate.play(false)
			_played[i] = 1
		# Frame n is drawn at the end of its 1/60 interval. The source's sub-frame
		# burst, strike and cast beats then land in the director sound intervals.
		# Preserve GPU particle history during sequential takes. A repeated
		# scene clock must not let the canvas advance under a stationary edit.
		if dt > 0.0 and plate.board.visible:
			var fx := plate.effect as PfxEffect
			var remaining := float(at - start + 1) / FPS - fx.t
			var speed := maxf(0.0, remaining / dt)
			if not is_equal_approx(fx.speed, speed):
				fx.speed = speed


func _reset_plays() -> void:
	for plate in plates:
		plate.hide_immediately()
	_played.fill(0)


func _place(plate: CatalogPlate, def: Dictionary) -> void:
	plate.position = def.at
	plate.effect.set("take", def.take)
	plate.effect.set("light", 0.0)
	plate.source_canvas.canvas_cull_mask = CatalogPlate.COLOR_AND_COVERAGE
	# Once local additive layers are excluded, the same render provides both
	# premultiplied colour and physical coverage. Avoid a redundant viewport.
	var material := plate.board.material_override as ShaderMaterial
	var redundant := plate.coverage_canvas
	plate.coverage_canvas = plate.source_canvas
	redundant.queue_free()
	material.set_shader_parameter("coverage_canvas", plate.source_canvas.get_texture())
	if def.id == "lightning/lightning-strike":
		# The author's preview sky belongs to the 2D scene, not the arena.
		for path in LIGHTNING_PREVIEW_LAYERS:
			var sky := plate.effect.get_node_or_null(path)
			if sky:
				_mask(sky)
	var quad := plate.board.mesh as QuadMesh
	var size := Vector2(plate.source_canvas.size)
	var pivot := plate.effect.position
	var scale_px: Vector2 = def.texel
	var layer: StringName = def.get("layer", &"")
	if not layer.is_empty():
		for child in plate.effect.get_children():
			if _cast_ground(child) != (layer == &"floor"):
				_mask(child)
		material.shader = CAST_BOARD
		material.set_shader_parameter("source_canvas", plate.source_canvas.get_texture())
		if layer == &"floor":
			size = CAST_WINDOW.size
			pivot -= CAST_WINDOW.position
			material.set_shader_parameter("billboard", false)
			material.set_shader_parameter("source_window", Vector4(
				CAST_WINDOW.position.x, CAST_WINDOW.position.y, size.x, size.y))
			plate.board.rotation.x = -PI * 0.5
		else:
			material.set_shader_parameter("taper", Vector4(100, 2, 34, 30))
	quad.size = size * scale_px
	quad.center_offset = Vector3((0.5 * size.x - pivot.x) * scale_px.x,
		(pivot.y - 0.5 * size.y) * scale_px.y, 0.0)
	plate.board.extra_cull_margin = quad.size.length()


static func _cast_ground(node: Node) -> bool:
	for prefix in GROUND_PREFIXES:
		if str(node.name).begins_with(prefix):
			return true
	return false


static func _mask(node: Node) -> void:
	if node is CanvasItem:
		node.visibility_layer = EXCLUDED_LAYER
	for child in node.get_children():
		_mask(child)
