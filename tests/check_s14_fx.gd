extends SceneTree
## Requires a Forward+ window. Uses real authored FX, native splat depth and the Ink output pass.

const GRID := Vector2i(225, 155)
const OUT := Vector2i(900, 620)
const BG := "151e2b"
const SWATCHES := [BG, "253342", "3c5060", "667a84", "a8b9b8", "263a39", "3a5949", "64835d", "aabe72",
	"492f30", "863f33", "cb5b37", "ef8c42", "f6bc62", "ffe8a3", "244464", "366b8b", "54a2b2", "81cfcc", "daeee7"]
const ANCHORS := [
	{"id": "fire/campfire", "at": [-2.6, 0.61, 0.5], "width": 1.65},
	{"id": "weather/fireflies", "at": [0.05, 0.97, -0.9], "width": 2.75},
	{"id": "ice/frost-nova", "at": [2.6, 0.59, 0.55], "width": 2.35, "trigger": true},
]
class BrowserInput extends Node:
	var stage: Node
	func _unhandled_key_input(event: InputEvent) -> void:
		if stage.call("handle_key", event):
			get_viewport().set_input_as_handled()

var art: SubViewport
var camera: Camera3D
var occluder: MultiMeshInstance3D

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var stage_script := load("res://fx/pixel_fx_stage.gd") as GDScript
	if stage_script == null:
		_fail("Could not load PixelFX stage adapter")
		return
	_build()
	var stage = stage_script.new()
	art.add_child(stage)
	stage.configure(ANCHORS)
	var keys := BrowserInput.new()
	keys.stage = stage
	root.add_child(keys)
	var fire_zone := _zone(Vector3(-2.6, 1.1, 0.5), Vector2i(60, 90))
	var flies_zone := _zone(Vector3(0.05, 1.55, -0.9), Vector2i(70, 100))
	var frost_zone := _zone(Vector3(2.6, 1.16, 0.55), Vector2i(60, 103))
	await _draw(4)
	var bare := root.get_texture().get_image()
	if stage.trigger_frost_nova():
		_fail("A disabled FX stage accepted a frost nova trigger")
		return
	stage.set_enabled(true)
	await _draw(65)
	var running := root.get_texture().get_image()
	var flames := _changed(bare, running, fire_zone)
	var flies := _changed(bare, running, flies_zone)
	if flames < 12 or flies < 7 or _changed(bare, running, frost_zone) != 0:
		_fail("Expected campfire and fireflies but no untriggered frost crop (fire %d, flies %d)" % [flames, flies])
		return
	var space := InputEventKey.new()
	space.keycode = KEY_SPACE
	space.pressed = true
	# The pinned one-shot lasts 3.4 s of animation time, not a fixed number of draws.
	var expiry := create_timer(3.6)
	Input.parse_input_event(space)
	await create_timer(0.9).timeout
	await _draw(2)
	var nova := root.get_texture().get_image()
	var ice := _changed(bare, nova, frost_zone)
	if ice < 15:
		_fail("Space did not produce a visible frost-nova crop (changed %d art pixels)" % ice)
		return
	await expiry.timeout
	await _draw(3)
	if _changed(bare, root.get_texture().get_image(), frost_zone) != 0:
		_fail("Frost-nova pixels lingered after its authored duration")
		return
	stage.set_enabled(false)
	await _draw(4)
	if _changed(bare, root.get_texture().get_image(), Rect2i(Vector2i.ZERO, GRID)) != 0:
		_fail("Disable left pixels in the shared Ink grid")
		return

	# Same native splat and orthographic camera. Moving it across the effect plane may
	# change depth ordering, not the splat's projected footprint.
	occluder.visible = true
	_depth(2.0)
	await _draw(4)
	var cover := root.get_texture().get_image()
	stage.set_enabled(true)
	await _draw(65)
	var covered := root.get_texture().get_image()
	_depth(-2.0)
	await _draw(4)
	var visible := root.get_texture().get_image()
	var above := 0
	var behind := 0
	for y in range(fire_zone.position.y, fire_zone.end.y):
		for x in range(fire_zone.position.x, fire_zone.end.x):
			var p := Vector2i(x, y) * 4 + Vector2i(2, 2)
			if cover.get_pixelv(p) == bare.get_pixelv(p):
				continue
			above += int(visible.get_pixelv(p) != cover.get_pixelv(p))
			behind += int(covered.get_pixelv(p) != cover.get_pixelv(p))
	if above < 12 or behind != 0:
		_fail("Native splat depth did not separate foreground/back placement (%d / %d)" % [above, behind])
		return
	if not _check_palette(nova) or not _check_palette(visible):
		_fail("FX bypassed the Ink palette or 4x art-grid upscale")
		return
	var args := OS.get_cmdline_user_args()
	if args.size() == 1:
		for shot: Array in [["off", bare], ["live", running], ["nova", nova], ["depth-front", covered], ["depth-back", visible]]:
			if shot[1].save_png(args[0].path_join(str(shot[0]) + ".png")) != OK:
				_fail("Could not save FX evidence")
				return
	if not await _catalog_depth(stage):
		return
	print("s14 FX passed · fire=%d flies=%d nova=%d · foreground=%d behind=%d · exact final palette/grid" % [flames, flies, ice, above, behind])
	quit()


func _catalog_depth(stage: Node) -> bool:
	stage.set_enabled(false)
	occluder.visible = false
	await _draw(3)
	var bare := root.get_texture().get_image()
	occluder.visible = true
	_catalog_guard(2.0)
	await _draw(3)
	var before := root.get_texture().get_image()
	stage.select_catalog("fire/campfire")
	stage.set_enabled(true)
	await create_timer(0.8).timeout
	var plate: Node = stage.catalog_plate()
	plate.effect.set("speed", 0.0)
	await _draw(3)
	var foreground := root.get_texture().get_image()
	_catalog_guard(-2.0)
	await _draw(3)
	var background := root.get_texture().get_image()
	var unsuppressed := 0
	var occluded := 0
	var area := _zone(plate.position, Vector2i(106, 105))
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var pixel := Vector2i(x, y) * 4 + Vector2i(2, 2)
			var cover := before.get_pixelv(pixel)
			if cover == bare.get_pixelv(pixel):
				continue
			unsuppressed += int(foreground.get_pixelv(pixel) != cover)
			occluded += int(background.get_pixelv(pixel) != cover)
	if occluded < 12 or unsuppressed != 0 or not _check_palette(background):
		_fail("Catalog board failed native depth or Ink palette/grid (%d vs %d)" % [occluded, unsuppressed])
		return false
	print("s14 catalog depth passed · foreground splat hides %d cells; %d leaked" % [occluded, unsuppressed])
	return true


func _catalog_guard(z: float) -> void:
	occluder.multimesh.buffer = PackedFloat32Array([
		0.25, 0.0, 0.0, 0.0, 0.0, 0.30, 0.0, 1.78, 0.0, 0.0, 0.04, z,
		0.39, 0.48, 0.52, 1.0, 0.0, 0.0, 0.0, 0.0,
	])


func _build() -> void:
	root.size = OUT
	RenderingServer.global_shader_parameter_set("ink_srgb_space", true)
	art = SubViewport.new()
	camera = Camera3D.new()
	occluder = MultiMeshInstance3D.new()
	art.size = GRID
	art.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(art)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 5.6
	camera.position = Vector3(0.0, 1.4, 9.0)
	art.add_child(camera)
	camera.current = true
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(BG)
	art.add_child(world)
	occluder.multimesh = MultiMesh.new()
	occluder.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	occluder.multimesh.use_colors = true
	occluder.multimesh.use_custom_data = true
	occluder.multimesh.mesh = QuadMesh.new()
	occluder.multimesh.instance_count = 1
	var material := ShaderMaterial.new()
	material.shader = load("res://ink_splat_solid.gdshader")
	occluder.material_override = material
	occluder.custom_aabb = AABB(Vector3(-10.0, -10.0, -10.0), Vector3(20.0, 20.0, 20.0))
	occluder.visible = false
	art.add_child(occluder)
	var view := TextureRect.new()
	view.texture = art.get_texture()
	view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	view.size = Vector2(OUT)
	var pixel := ShaderMaterial.new()
	pixel.shader = load("res://pixel_post.gdshader")
	var palette := PackedVector3Array()
	for swatch: String in SWATCHES:
		var c := Color(swatch)
		palette.append(Vector3(c.r, c.g, c.b))
	palette.resize(64)
	pixel.set_shader_parameter("pal", palette)
	pixel.set_shader_parameter("pal_n", SWATCHES.size())
	pixel.set_shader_parameter("grid", Vector2(GRID))
	view.material = pixel
	root.add_child(view)


func _depth(z: float) -> void:
	occluder.multimesh.buffer = PackedFloat32Array([
		0.14, 0.0, 0.0, -2.6, 0.0, 0.25, 0.0, 1.0, 0.0, 0.0, 0.04, z,
		0.39, 0.48, 0.52, 1.0, 0.0, 0.0, 0.0, 0.0,
	])


func _zone(point: Vector3, size: Vector2i) -> Rect2i:
	var center := Vector2i(camera.unproject_position(point))
	return Rect2i(center - size / 2, size).intersection(Rect2i(Vector2i.ZERO, GRID))


func _draw(frame_count: int) -> void:
	for i in frame_count:
		await RenderingServer.frame_post_draw


func _changed(a: Image, b: Image, rect: Rect2i) -> int:
	var n := 0
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var pt := Vector2i(x, y) * 4 + Vector2i(2, 2)
			if a.get_pixelv(pt) != b.get_pixelv(pt):
				n += 1
	return n


func _check_palette(img: Image) -> bool:
	var palette := {}
	for swatch: String in SWATCHES:
		palette[Color(swatch).to_rgba32()] = true
	for y in GRID.y:
		for x in GRID.x:
			var p := Vector2i(x, y) * 4
			var c := img.get_pixelv(p)
			if not palette.has(c.to_rgba32()) or c != img.get_pixelv(p + Vector2i(3, 3)):
				return false
	return true


func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)
