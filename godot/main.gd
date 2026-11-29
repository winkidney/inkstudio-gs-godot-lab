extends Node
## Scene browser for the ten Ink Studio splat scenes.
## Keys: Left/Right switch scene, P toggles the pixel pass, O toggles orbit, Up/Down pixel size.
## `godot --path godot -- --capture <dir>` saves one PNG per scene and quits.

const ASSET_DIR := "res://assets"
const COMPOSITOR_EFFECT := "res://addons/gdgs/runtime/compositor/gaussian_compositor_effect.gd"
const WIN := Vector2i(900, 620)

var scenes: Array[String] = []
var index := 0
var pixel := 3
var orbit := true
var style: Dictionary = {}
var elapsed := 0.0

var sub: SubViewport
var cam: Camera3D
var env: Environment
var view: TextureRect
var post: ShaderMaterial
var label: Label
var splat: Node3D
var sprites: MeshInstance3D
var capture_dir := ""
var pixel_override := 0

func _ready() -> void:
	var argv := OS.get_cmdline_user_args()
	var ci := argv.find("--capture")
	if ci >= 0 and ci + 1 < argv.size():
		capture_dir = argv[ci + 1]
		orbit = false
	var pi := argv.find("--pixel")
	if pi >= 0 and pi + 1 < argv.size():
		pixel_override = int(argv[pi + 1])
	for d in DirAccess.get_directories_at(ASSET_DIR):
		if FileAccess.file_exists("%s/%s/style.json" % [ASSET_DIR, d]):
			scenes.append(d)
	scenes.sort()
	_build()
	if scenes.is_empty():
		push_error("no scenes under %s" % ASSET_DIR)
		return
	_show(0)
	if capture_dir != "":
		_capture_all.call_deferred()

func _build() -> void:
	sub = SubViewport.new()
	sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(sub)
	cam = Camera3D.new()
	cam.fov = 38.0
	cam.near = 0.05
	cam.far = 500.0
	sub.add_child(cam)
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	we.environment = env
	var comp := Compositor.new()
	var eff: CompositorEffect = load(COMPOSITOR_EFFECT).new()
	comp.compositor_effects = [eff]
	we.compositor = comp
	sub.add_child(we)

	view = TextureRect.new()
	view.texture = sub.get_texture()
	view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	view.stretch_mode = TextureRect.STRETCH_SCALE
	view.set_anchors_preset(Control.PRESET_FULL_RECT)
	post = ShaderMaterial.new()
	post.shader = load("res://pixel_post.gdshader")
	view.material = post
	add_child(view)

	label = Label.new()
	label.position = Vector2(8, 4)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 4)
	add_child(label)

func _show(i: int) -> void:
	index = posmod(i, scenes.size())
	var dir := "%s/%s" % [ASSET_DIR, scenes[index]]
	style = JSON.parse_string(FileAccess.get_file_as_string(dir + "/style.json"))
	# Free the previous scene's splats before loading the next (one scene resident at a time).
	if splat:
		splat.queue_free()
		splat = null
	var res = load(dir + "/scene.ply")
	splat = ClassDB.instantiate("GaussianSplatNode") if ClassDB.class_exists("GaussianSplatNode") else load("res://addons/gdgs/runtime/nodes/gaussian_splat_node.gd").new()
	splat.set("gaussian", res)
	sub.add_child(splat)
	if OS.get_cmdline_user_args().has("--markers"):
		var b: Array = style.get("bounds", [[0,0,0],[0,0,0]])
		for corner in [Vector3(b[0][0], b[0][1], b[0][2]), Vector3(b[1][0], b[0][1], b[0][2]), Vector3(b[0][0], b[0][1], b[1][2]), Vector3(b[1][0], b[0][1], b[1][2]), Vector3(b[0][0], b[1][1], b[0][2])]:
			var m := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.15
			sm.height = 0.3
			m.mesh = sm
			m.position = corner
			sub.add_child(m)
	# GDGS rotates identity nodes 180° about Z for COLMAP captures; Ink data is already Y-up.
	var ctr: Array = style.get("center", [0, 0, 0])
	splat.transform = Transform3D(Basis.IDENTITY, Vector3(ctr[0], ctr[1], ctr[2]))
	if sprites:
		sprites.queue_free()
		sprites = null
	if style.get("sprites") is Dictionary:
		sprites = _sprite_mesh(dir, style["sprites"])
		sub.add_child(sprites)
	var bg: Array = style.get("bg", [0, 0, 0])
	env.background_color = Color8(int(bg[0]), int(bg[1]), int(bg[2]))
	pixel = pixel_override if pixel_override > 0 else int(style.get("pixel", 3))
	_apply_pixel()
	var pal: Array = style.get("pal", [])
	var cols := PackedVector3Array()
	for h in pal:
		var c := Color.html(h)
		cols.append(Vector3(c.r, c.g, c.b))
	cols.append(Vector3(bg[0] / 255.0, bg[1] / 255.0, bg[2] / 255.0))
	while cols.size() < 64:
		cols.append(Vector3.ZERO)
	post.set_shader_parameter("pal", cols)
	post.set_shader_parameter("pal_n", mini(pal.size() + 1, 64))
	post.set_shader_parameter("dither", float(style.get("dither", 0.1)))
	elapsed = 0.0
	_place_camera(0.0)
	label.text = "%d/%d  %s  (%s splats)  [←/→ scene · P pixel · O orbit · ↑/↓ size]" % [
		index + 1, scenes.size(), style.get("name", scenes[index]), style.get("count", "?")]

## Ink sprite surfaces: textured triangles in world space, drawn unshaded with nearest filtering.
## They write depth, so GDGS composites the splats against them correctly.
func _sprite_mesh(dir: String, info: Dictionary) -> MeshInstance3D:
	var w := int(info["width"])
	var h := int(info["height"])
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, FileAccess.get_file_as_bytes(dir + "/sprites.rgba"))
	var v := FileAccess.get_file_as_bytes(dir + "/sprites.bin").to_float32_array()
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var n := v.size() / 5
	verts.resize(n)
	uvs.resize(n)
	for i in n:
		verts[i] = Vector3(v[i * 5], v[i * 5 + 1], v[i * 5 + 2])
		uvs[i] = Vector2(v[i * 5 + 3] / w, v[i * 5 + 4] / h)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = ImageTexture.create_from_image(img)
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.alpha_scissor_threshold = 0.5
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	return mi

func _apply_pixel() -> void:
	var size := Vector2i(maxi(1, WIN.x / pixel), maxi(1, WIN.y / pixel))
	sub.size = size
	post.set_shader_parameter("grid", Vector2(size))

func _place_camera(t: float) -> void:
	var c: Dictionary = style.get("cam", {})
	var tgt: Array = c.get("target", [0, 0, 0])
	var target := Vector3(tgt[0], tgt[1], tgt[2])
	var yaw: float = c.get("yaw", 0.0)
	var pitch: float = c.get("pitch", 0.2)
	var dist: float = c.get("dist", 10.0)
	if orbit:
		yaw += sin(t * 0.35) * 0.45
	var cp := cos(pitch)
	var back := Vector3(cp * sin(yaw), sin(pitch), cp * cos(yaw))
	cam.position = target + back * dist
	cam.look_at(target, Vector3.UP)

func _process(delta: float) -> void:
	elapsed += delta
	if orbit:
		_place_camera(elapsed)

func _unhandled_input(e: InputEvent) -> void:
	if not (e is InputEventKey and e.pressed):
		return
	match e.keycode:
		KEY_RIGHT: _show(index + 1)
		KEY_LEFT: _show(index - 1)
		KEY_P: post.set_shader_parameter("enabled", not bool(post.get_shader_parameter("enabled")))
		KEY_O:
			orbit = not orbit
			_place_camera(elapsed)
		KEY_UP:
			pixel = mini(pixel + 1, 8)
			_apply_pixel()
		KEY_DOWN:
			pixel = maxi(pixel - 1, 1)
			_apply_pixel()

func _capture_all() -> void:
	DirAccess.make_dir_recursive_absolute(capture_dir)
	label.visible = false
	for i in scenes.size():
		_show(i)
		for f in 20:
			await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [capture_dir, scenes[i]])
		post.set_shader_parameter("enabled", false)
		for f in 3:
			await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s-raw.png" % [capture_dir, scenes[i]])
		post.set_shader_parameter("enabled", true)
	get_tree().quit()
