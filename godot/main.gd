extends Node
## Scene browser for the ten Ink Studio splat scenes.
## Keys: Left/Right switch scene, P toggles the pixel pass, O toggles orbit, Up/Down pixel size,
## R switches the static splats between GDGS and the Ink-native MultiMesh renderer.
## Mouse: left-drag orbits, wheel zooms, right/middle-drag pans, F resets the view.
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
var sprite_frames: Array[PackedByteArray] = []
var sprite_first := 0
var sprite_frame := -1
var moving: MultiMeshInstance3D
var dyn_nodes: Array[MultiMeshInstance3D] = []
var dyn_frames: Array = [] # per node: Array[PackedFloat32Array]
var dyn_fps := 30.0
var dyn_frame := -1
var bone_frames: Array[PackedVector4Array] = []
var bone_fps := 30.0
var bone_frame := -1
var native_nodes: Array[MultiMeshInstance3D] = []
var skin_nodes: Array[MultiMeshInstance3D] = []
# Static soft (blended) splat groups re-sorted back-to-front when the camera moves.
var soft_sorts: Array[Dictionary] = []
var sorted_from := Transform3D()
var renderer := "native" # or "gdgs" (R toggles); native matches Ink best (docs)
var post_enabled := true
var user_yaw := 0.0
var user_pitch := 0.0
var user_zoom := 1.0
var user_pan := Vector3.ZERO
var look_target := Vector3.ZERO
var weather: Dictionary = {}
var spot_tracks: Array = [] # [light index, PackedFloat32Array of xyz per frame]
var sky_mat: ShaderMaterial
var lines_mat: ShaderMaterial
var lines_quad: MeshInstance3D
var ao_mat: ShaderMaterial
var ao_quad: MeshInstance3D
var capture_dir := ""
var pixel_override := 0
var tour_seconds := 0.0
var bench_out := ""
# --still: keep the authored camera (and Ink camera rigs) but no generic orbit; for side-by-side videos.
var still := false

func _ready() -> void:
	var argv := OS.get_cmdline_user_args()
	var ci := argv.find("--capture")
	if ci >= 0 and ci + 1 < argv.size():
		capture_dir = argv[ci + 1]
		orbit = false
	still = argv.has("--still")
	var ti := argv.find("--tour")
	if ti >= 0:
		tour_seconds = float(argv[ti + 1]) if ti + 1 < argv.size() and argv[ti + 1].is_valid_float() else 6.0
	var bi := argv.find("--bench")
	if bi >= 0 and bi + 1 < argv.size():
		bench_out = argv[bi + 1]
		orbit = false
	var ri := argv.find("--renderer")
	if ri >= 0 and ri + 1 < argv.size():
		renderer = argv[ri + 1]
	var pi := argv.find("--pixel")
	if pi >= 0 and pi + 1 < argv.size():
		pixel_override = int(argv[pi + 1])
	for d in DirAccess.get_directories_at(ASSET_DIR):
		if FileAccess.file_exists("%s/%s/style.json" % [ASSET_DIR, d]):
			scenes.append(d)
	scenes.sort()
	var oi := argv.find("--only")
	if oi >= 0 and oi + 1 < argv.size():
		var keep := argv[oi + 1].split(",")
		scenes = scenes.filter(func(x): return keep.has(x))
	_build()
	if scenes.is_empty():
		push_error("no scenes under %s" % ASSET_DIR)
		return
	if argv.has("--gallery"):
		_gallery.call_deferred()
		return
	_show(0)
	if capture_dir != "":
		_capture_all.call_deferred()
	if tour_seconds > 0.0:
		_tour.call_deferred()
	if bench_out != "":
		_bench.call_deferred()
	if OS.get_cmdline_user_args().has("--selftest"):
		_selftest.call_deferred()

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
	env.background_mode = Environment.BG_SKY
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = load("res://ink_sky.gdshader")
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.process_mode = Sky.PROCESS_MODE_REALTIME
	env.sky = sky
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	we.environment = env
	var comp := Compositor.new()
	var eff: CompositorEffect = load(COMPOSITOR_EFFECT).new()
	comp.compositor_effects = [eff]
	we.compositor = comp
	sub.add_child(we)
	# Ink line passes (outline / ink silhouettes) as a full-screen quad drawn last; native renderer only.
	lines_mat = ShaderMaterial.new()
	lines_mat.shader = load("res://ink_lines.gdshader")
	lines_mat.render_priority = 127
	lines_quad = MeshInstance3D.new()
	var lq := QuadMesh.new()
	lq.size = Vector2(2, 2)
	lines_quad.mesh = lq
	lines_quad.material_override = lines_mat
	lines_quad.extra_cull_margin = 16384.0
	lines_quad.visible = false
	cam.add_child(lines_quad)
	ao_mat = ShaderMaterial.new()
	ao_mat.shader = load("res://ink_ao.gdshader")
	ao_mat.render_priority = 126
	ao_quad = MeshInstance3D.new()
	var aq := QuadMesh.new()
	aq.size = Vector2(2, 2)
	ao_quad.mesh = aq
	ao_quad.material_override = ao_mat
	ao_quad.extra_cull_margin = 16384.0
	ao_quad.visible = false
	cam.add_child(ao_quad)

	view = TextureRect.new()
	view.texture = sub.get_texture()
	view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	view.stretch_mode = TextureRect.STRETCH_SCALE
	view.set_anchors_preset(Control.PRESET_FULL_RECT)
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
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
	# GDGS rotates identity nodes 180° about Z for COLMAP captures; Ink data is already Y-up.
	var ctr: Array = style.get("center", [0, 0, 0])
	splat.transform = Transform3D(Basis.IDENTITY, Vector3(ctr[0], ctr[1], ctr[2]))
	if sprites:
		sprites.queue_free()
		sprites = null
	sprite_frames.clear()
	sprite_frame = -1
	if style.get("sprites") is Dictionary:
		sprites = _sprite_mesh(dir, style["sprites"])
		sub.add_child(sprites)
		var sd = style["sprites"].get("dyn")
		if sd is Dictionary:
			# Animated sprite vertices (fourth-gate diaphragm): per-frame position blocks for one range.
			sprite_first = int(sd["first"])
			var span := int(sd["count"]) * 12
			var all := FileAccess.get_file_as_bytes(dir + "/sprites_dyn.bin")
			for f in int(sd["frames"]):
				sprite_frames.append(all.slice(f * span, (f + 1) * span))
	# Sky/media first: splat materials built below copy these parameters.
	var bg: Array = style.get("bg", [0, 0, 0])
	_setup_sky(Color8(int(bg[0]), int(bg[1]), int(bg[2])))
	if moving:
		moving.queue_free()
		moving = null
	if style.get("motion") is Dictionary:
		moving = _motion_particles(dir, style["motion"], float(style.get("t", 0.0)))
		sub.add_child(moving)
	bone_frames.clear()
	bone_frame = -1
	if style.get("bones") is Dictionary:
		var bi: Dictionary = style["bones"]
		bone_fps = float(bi.get("fps", 30.0))
		var nb := int(bi["count"])
		var bv := FileAccess.get_file_as_bytes(dir + "/bones.bin").to_float32_array()
		for f in int(bi["frames"]):
			var rows := PackedVector4Array()
			rows.resize(192)
			for b in mini(nb, 64):
				var o := (f * nb + b) * 12
				for axis in 3:
					rows[b * 3 + axis] = Vector4(bv[o + axis * 3], bv[o + axis * 3 + 1], bv[o + axis * 3 + 2], bv[o + 9 + axis])
			bone_frames.append(rows)
	for node in dyn_nodes + native_nodes + skin_nodes:
		node.queue_free()
	dyn_nodes.clear()
	native_nodes.clear()
	skin_nodes.clear()
	soft_sorts.clear()
	sorted_from = Transform3D()
	if style.get("skin") is Dictionary:
		var si: Dictionary = style["skin"]
		var sb := _splat_meshes(FileAccess.get_file_as_bytes(dir + "/skin.bin").to_float32_array(),
			int(si["rows"]), 1, int(si["stride"]))
		skin_nodes.assign(sb[0])
	dyn_frames.clear()
	dyn_frame = -1
	if style.get("dyn") is Dictionary:
		var info: Dictionary = style["dyn"]
		dyn_fps = float(info.get("fps", 30.0))
		var built := _splat_meshes(FileAccess.get_file_as_bytes(dir + "/dyn.bin").to_float32_array(),
			int(info["rows"]), int(info["frames"]), int(info["stride"]))
		dyn_nodes.assign(built[0])
		dyn_frames = built[1]
	_apply_renderer()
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
	user_yaw = 0.0
	user_pitch = 0.0
	user_zoom = 1.0
	user_pan = Vector3.ZERO
	_place_camera(0.0)
	label.text = "%d/%d  %s  (%s splats)  [←/→ scene · drag/wheel camera · F reset · P pixel · O anim · ↑/↓ size · R renderer]" % [
		index + 1, scenes.size(), style.get("name", scenes[index]), int(style.get("count", 0))]
	label.text += "  ·  " + renderer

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
	var mat := ShaderMaterial.new()
	mat.shader = load("res://ink_sprite.gdshader")
	mat.set_shader_parameter("tex", ImageTexture.create_from_image(img))
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	return mi

## Rain, snow and embers: Ink motion kinds 2/3/15 replayed by ink_motion.gdshader.
func _motion_particles(dir: String, info: Dictionary, _t0: float) -> MultiMeshInstance3D:
	var stride := int(info["stride"])
	var v := FileAccess.get_file_as_bytes(dir + "/motion.bin").to_float32_array()
	var n := v.size() / stride
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	mm.mesh = quad
	mm.instance_count = n
	for i in n:
		var o := i * stride
		var basis := Basis.from_scale(Vector3(v[o + 12], v[o + 13], v[o + 7]))
		mm.set_instance_transform(i, Transform3D(basis, Vector3(v[o], v[o + 1], v[o + 2])))
		mm.set_instance_custom_data(i, Color(v[o + 3], v[o + 4], v[o + 5], v[o + 6]))
		mm.set_instance_color(i, Color(v[o + 8], v[o + 9], v[o + 10], minf(v[o + 11] / 4.0, 1.0)))
	var mat := ShaderMaterial.new()
	mat.shader = load("res://ink_motion.gdshader")
	weather = style.get("weather") if style.get("weather") is Dictionary else {}
	mat.set_shader_parameter("weather_on", not weather.is_empty())
	if weather.has("cum"):
		var cum: Array = weather["cum"]
		var wc := PackedVector2Array()
		for i in 240:
			wc.append(Vector2(cum[i * 2], cum[i * 2 + 1]))
		mat.set_shader_parameter("wind_cum", wc)
		mat.set_shader_parameter("wind_cum_on", true)
	var occ = style.get("occluder")
	if occ is Dictionary:
		var on := int(occ["n"])
		var img := Image.create_from_data(on, on, false, Image.FORMAT_RF, FileAccess.get_file_as_bytes(dir + "/occluder.bin"))
		mat.set_shader_parameter("has_occluder", true)
		mat.set_shader_parameter("occluder", ImageTexture.create_from_image(img))
		mat.set_shader_parameter("occ_lo", Vector2(occ["lo"][0], occ["lo"][1]))
		mat.set_shader_parameter("occ_hi", Vector2(occ["hi"][0], occ["hi"][1]))
	var lamps = style.get("lamps")
	if lamps is Dictionary:
		var lp := PackedVector4Array()
		var lc := PackedVector4Array()
		for l in lamps["lights"]:
			lp.append(Vector4(l["p"][0], l["p"][1], l["p"][2], l["radius"]))
			lc.append(Vector4(l["color"][0], l["color"][1], l["color"][2], l["intensity"]))
		var lamp_count := mini(lp.size(), 8)
		lp.resize(8)
		lc.resize(8)
		mat.set_shader_parameter("lamp_n", lamp_count)
		mat.set_shader_parameter("lamp_p", lp)
		mat.set_shader_parameter("lamp_c", lc)
		mat.set_shader_parameter("lamp_strength", float(lamps["strength"]))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.custom_aabb = AABB(Vector3(-200, -200, -200), Vector3(400, 400, 400))
	return mmi

## Ink-native splats as MultiMesh instances (Ink's hard-edged coverage, see ink_splat.gdshaderinc).
## v holds `frames` × `rows` records of `stride` floats (x y z density r g b c00 c01 c02 c11 c12 c22 kind).
## Returns [nodes, per-node Array[PackedFloat32Array] of instance buffers, one per frame].
## Rows that ever reach density 1 are solid (alpha scissor); the rest are blended.
func _splat_meshes(v: PackedFloat32Array, rows: int, frames: int, stride: int) -> Array:
	var groups := [PackedInt32Array(), PackedInt32Array()]
	for r in rows:
		var solid := false
		for f in frames:
			if v[(f * rows + r) * stride + 3] >= 1.0:
				solid = true
				break
		groups[0 if solid else 1].append(r)
	var shaders := ["res://ink_splat_solid.gdshader", "res://ink_splat_soft.gdshader"]
	var nodes: Array[MultiMeshInstance3D] = []
	var all_bufs: Array = []
	for g in 2:
		var ids: PackedInt32Array = groups[g]
		if ids.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE
		mm.mesh = quad
		mm.instance_count = ids.size()
		var bufs: Array[PackedFloat32Array] = []
		for f in frames:
			var b := PackedFloat32Array()
			b.resize(ids.size() * 20)
			for k in ids.size():
				var o := (f * rows + ids[k]) * stride
				var q := k * 20
				# Transform rows (3x4, row-major): symmetric covariance in the basis, centre in origin.
				b[q] = v[o + 7]; b[q + 1] = v[o + 8]; b[q + 2] = v[o + 9]; b[q + 3] = v[o]
				b[q + 4] = v[o + 8]; b[q + 5] = v[o + 10]; b[q + 6] = v[o + 11]; b[q + 7] = v[o + 1]
				b[q + 8] = v[o + 9]; b[q + 9] = v[o + 11]; b[q + 10] = v[o + 12]; b[q + 11] = v[o + 2]
				b[q + 12] = v[o + 4]; b[q + 13] = v[o + 5]; b[q + 14] = v[o + 6]; b[q + 15] = minf(v[o + 3] / 4.0, 1.0)
				# Custom: bone a, bone b, blend weight, kind (Ink skinning for kinds 12/13).
				if stride >= 17:
					b[q + 16] = v[o + 14]; b[q + 17] = v[o + 15]; b[q + 18] = v[o + 16]; b[q + 19] = v[o + 13]
			bufs.append(b)
		mm.buffer = bufs[0]
		if g == 1 and frames == 1:
			var centers := PackedVector3Array()
			centers.resize(ids.size())
			for k in ids.size():
				var o := ids[k] * stride
				centers[k] = Vector3(v[o], v[o + 1], v[o + 2])
			soft_sorts.append({"mm": mm, "buf": bufs[0], "pos": centers})
		var mat := ShaderMaterial.new()
		mat.shader = load(shaders[g])
		# Native rows carry unfogged colours (dyn rows always do): apply the media live per splat.
		_apply_media(mat)
		mat.set_shader_parameter("live_media", media_params.get("media_n", 0) > 0 or media_params.get("has_field", false))
		var rl = style.get("reflections")
		if rl is Array:
			var rs := PackedVector3Array(); var rh := PackedVector3Array(); var rg := PackedVector3Array(); var rp := PackedVector4Array()
			for L in rl:
				rs.append(Vector3(L["sky"][0], L["sky"][1], L["sky"][2]))
				rh.append(Vector3(L["horizon"][0], L["horizon"][1], L["horizon"][2]))
				rg.append(Vector3(L["ground"][0], L["ground"][1], L["ground"][2]))
				rp.append(Vector4(L["f0"], L["power"], L["strength"], 1.0 if L.get("scene", false) else 0.0))
			var rn := rs.size()
			rs.resize(4); rh.resize(4); rg.resize(4); rp.resize(4)
			mat.set_shader_parameter("refl_n", rn)
			mat.set_shader_parameter("refl_sky", rs)
			mat.set_shader_parameter("refl_horizon", rh)
			mat.set_shader_parameter("refl_ground", rg)
			mat.set_shader_parameter("refl_params", rp)
		var lf = style.get("legacyFog")
		if lf is Dictionary:
			mat.set_shader_parameter("legacy_fog", true)
			mat.set_shader_parameter("legacy_color", Vector3(lf["color"][0], lf["color"][1], lf["color"][2]))
			mat.set_shader_parameter("legacy_params", Vector4(lf["start"], lf["max"], lf["near"], lf["span"]))
		# Ink's CPU renderer (the reference) draws skinned rows in rest pose unless pose correctives exist
		# (cli/render.js); captures follow it, playback skins like Ink's live view.
		if not bone_frames.is_empty():
			mat.set_shader_parameter("skinning", capture_dir == "")
			mat.set_shader_parameter("bone_rows", bone_frames[maxi(bone_frame, 0)])
		media_mats.append(mat)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = mat
		mmi.custom_aabb = AABB(Vector3(-200, -200, -200), Vector3(400, 400, 400))
		sub.add_child(mmi)
		nodes.append(mmi)
		all_bufs.append(bufs)
	return [nodes, all_bufs]

## GDGS draws the static splats by default; "native" hides it and draws the same rows with
## _splat_meshes (built lazily, freed with the scene).
func _apply_renderer() -> void:
	var native := renderer == "native"
	if native and native_nodes.is_empty() and style.get("native") is Dictionary:
		var info: Dictionary = style["native"]
		var dir := "%s/%s" % [ASSET_DIR, scenes[index]]
		var built := _splat_meshes(FileAccess.get_file_as_bytes(dir + "/native.bin").to_float32_array(),
			int(info["rows"]), 1, int(info["stride"]))
		native_nodes.assign(built[0])
	var ao = style.get("ao")
	ao_quad.visible = native and ao is Dictionary
	if ao is Dictionary:
		ao_mat.set_shader_parameter("ao_k", float(ao["k"]))
		ao_mat.set_shader_parameter("ao_range", float(ao["range"]))
		ao_mat.set_shader_parameter("near_d", float(style["lines"]["near"]))
		ao_mat.set_shader_parameter("span_d", float(style["lines"]["span"]))
	var lines = style.get("lines")
	var has_lines: bool = lines is Dictionary and (lines.get("outline") is Dictionary or lines.get("silhouette") is Dictionary)
	lines_quad.visible = native and has_lines
	if has_lines:
		lines_mat.set_shader_parameter("near_d", float(lines["near"]))
		lines_mat.set_shader_parameter("span_d", float(lines["span"]))
		var ol = lines.get("outline")
		lines_mat.set_shader_parameter("outline_on", ol is Dictionary)
		if ol is Dictionary:
			lines_mat.set_shader_parameter("outline_edge", float(ol["edge"]))
			lines_mat.set_shader_parameter("outline_color", Vector3(ol["color"][0], ol["color"][1], ol["color"][2]))
		var si = lines.get("silhouette")
		lines_mat.set_shader_parameter("silhouette_on", si is Dictionary)
		if si is Dictionary:
			lines_mat.set_shader_parameter("silhouette_gap", float(si["gap"]))
			lines_mat.set_shader_parameter("lit_at", float(si["litAt"]))
			lines_mat.set_shader_parameter("silhouette_color", Vector3(si["color"][0], si["color"][1], si["color"][2]))
	RenderingServer.global_shader_parameter_set("ink_srgb_space", native)
	if cam:
		_place_camera(elapsed)
	if splat:
		splat.visible = not native
	for node in native_nodes:
		node.visible = native
	if label:
		label.text = label.text.get_slice("  ·  ", 0) + "  ·  " + renderer

## Sky + media parameters for the current scene, in sRGB values like the exporter's fog bake.
## Applied to the sky and to every Ink-native splat material (see ink_media.gdshaderinc).
var media_params: Dictionary = {}
var media_mats: Array[ShaderMaterial] = []

func _setup_sky(bg: Color) -> void:
	var p := {}
	p["bg"] = Vector3(bg.r, bg.g, bg.b)
	var bd = style.get("backdrop")
	p["has_backdrop"] = bd is Dictionary
	var dir := "%s/%s" % [ASSET_DIR, scenes[index]]
	if bd is Dictionary:
		var img := Image.create_from_data(int(bd["w"]), int(bd["h"]), false, Image.FORMAT_RGB8,
			FileAccess.get_file_as_bytes(dir + "/backdrop.rgb"))
		p["backdrop"] = ImageTexture.create_from_image(img)
	var sky = style.get("sky")
	p["has_gradient"] = sky is Dictionary
	if sky is Dictionary:
		for k in ["zenith", "horizon", "ground"]:
			var c := Color.html(sky[k])
			p[k] = Vector3(c.r, c.g, c.b)
	var a := PackedVector4Array()
	var col := PackedVector3Array()
	var lo := PackedVector3Array()
	var hi := PackedVector3Array()
	var slabs := 0
	p["has_field"] = false
	p["light_n"] = 0
	spot_tracks.clear()
	for m in style.get("media", []):
		if m.get("type", "") == "field":
			_field_params(p, dir, m)
		elif slabs < 4:
			slabs += 1
			a.append(Vector4(m["density"], m["near"], m["far"], 0.0))
			col.append(Vector3(m["color"][0], m["color"][1], m["color"][2]))
			lo.append(Vector3(m["lo"][0], m["lo"][1], m["lo"][2]))
			hi.append(Vector3(m["hi"][0], m["hi"][1], m["hi"][2]))
	while a.size() < 4:
		a.append(Vector4.ZERO)
		col.append(Vector3.ZERO)
		lo.append(Vector3.ZERO)
		hi.append(Vector3.ZERO)
	p["media_n"] = slabs
	p["media_a"] = a
	p["media_color"] = col
	p["media_lo"] = lo
	p["media_hi"] = hi
	media_params = p
	media_mats = [sky_mat]
	_apply_media(sky_mat)

func _apply_media(mat: ShaderMaterial) -> void:
	for k in media_params:
		mat.set_shader_parameter(k, media_params[k])

func _field_params(p: Dictionary, dir: String, m: Dictionary) -> void:
	var dims: Array = m["dims"]
	var nx := int(dims[0])
	var ny := int(dims[1])
	var nz := int(dims[2])
	var bytes := FileAccess.get_file_as_bytes(dir + "/" + str(m["file"]))
	var slices: Array[Image] = []
	for z in nz:
		slices.append(Image.create_from_data(nx, ny, false, Image.FORMAT_RF, bytes.slice(z * nx * ny * 4, (z + 1) * nx * ny * 4)))
	var tex := ImageTexture3D.new()
	tex.create(Image.FORMAT_RF, nx, ny, nz, false, slices)
	p["has_field"] = true
	p["field_tex"] = tex
	p["field_lo"] = Vector3(m["lo"][0], m["lo"][1], m["lo"][2])
	p["field_hi"] = Vector3(m["hi"][0], m["hi"][1], m["hi"][2])
	p["field_density"] = float(m["density"])
	p["field_step"] = float(m.get("step", 0.3))
	p["field_range"] = Vector2(float(m.get("near", 0.0)), float(m.get("far", 1e6)))
	p["field_color"] = Vector3(m["color"][0], m["color"][1], m["color"][2])
	p["field_lit"] = m.get("lit", false)
	p["field_aniso"] = float(m.get("anisotropy", 0.0))
	p["field_ambient"] = 0.25
	var vl = style.get("volumeLights")
	if not vl is Dictionary:
		return
	p["field_ambient"] = float(vl["ambient"])
	var pos := PackedVector4Array()
	var col := PackedVector4Array()
	var sdir := PackedVector4Array()
	var scos := PackedVector2Array()
	var lights: Array = vl["lights"]
	for i in 4:
		if i < lights.size():
			var L: Dictionary = lights[i]
			pos.append(Vector4(L["at"][0], L["at"][1], L["at"][2], L["radius"]))
			col.append(Vector4(L["rgb"][0], L["rgb"][1], L["rgb"][2], L["intensity"]))
			if L.has("dir"):
				sdir.append(Vector4(L["dir"][0], L["dir"][1], L["dir"][2], 1.0))
				scos.append(Vector2(L["innerCos"], L["outerCos"]))
				if L.get("dirTrack") is Array:
					spot_tracks.append([i, PackedFloat32Array(L["dirTrack"])])
			else:
				sdir.append(Vector4.ZERO)
				scos.append(Vector2.ZERO)
		else:
			pos.append(Vector4.ZERO)
			col.append(Vector4.ZERO)
			sdir.append(Vector4.ZERO)
			scos.append(Vector2.ZERO)
	p["light_n"] = mini(lights.size(), 4)
	p["light_pos"] = pos
	p["light_col"] = col
	p["spot_dir"] = sdir
	p["spot_cos"] = scos

func _apply_pixel() -> void:
	# Same art grid as Ink (cli/render.js: W = ceil(w / px), H = ceil(h / px)); floor drops a row at
	# px 3 and 6 and shifts every dither pattern against Ink's backdrop.
	var size := Vector2i(maxi(1, ceili(float(WIN.x) / pixel)), maxi(1, ceili(float(WIN.y) / pixel)))
	sub.size = size
	post.set_shader_parameter("grid", Vector2(size))

func _place_camera(t: float) -> void:
	# style.camera is Ink's resolved camera (CameraLens.frame): eye, framed target, fov, ortho size.
	var c: Dictionary = style.get("camera", {})
	var e: Array = c.get("eye", [0, 2, 10])
	var tg: Array = c.get("target", [0, 0, 0])
	var target := Vector3(tg[0], tg[1], tg[2])
	var eye := Vector3(e[0], e[1], e[2])
	var fov := float(c.get("fov", 38.0))
	var track = style.get("cameraTrack")
	if (orbit or still) and track is Dictionary:
		# Play Ink's authored camera move instead of the generic orbit.
		var data: Array = track["data"]
		var stride := int(track["stride"])
		var n := data.size() / stride
		var o := (int(t * float(track["fps"])) % n) * stride
		eye = Vector3(data[o], data[o + 1], data[o + 2])
		target = Vector3(data[o + 3], data[o + 4], data[o + 5])
		fov = float(data[o + 6])
	elif orbit and not still:
		eye = target + (eye - target).rotated(Vector3.UP, sin(t * 0.35) * 0.45)
	# User navigation on top of the authored/animated camera.
	var off := (eye - target).rotated(Vector3.UP, user_yaw)
	var right := off.cross(Vector3.UP).normalized()
	var tilted := off.rotated(right, user_pitch)
	if absf(tilted.normalized().y) < 0.98:
		off = tilted
	target += user_pan
	eye = target + off * user_zoom
	cam.fov = fov
	cam.far = 500.0
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	if c.get("ortho", false) and renderer == "native":
		# The native splat shader handles a true orthographic projection, like Ink.
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		cam.size = float(c.get("size", 10.0)) * user_zoom
		cam.far = (eye - target).length() * 2.0 + 100.0
	elif c.get("ortho", false):
		# GDGS projects splats with a perspective Jacobian only, so an orthographic Camera3D
		# draws nothing. Emulate Ink's ortho view with a distant telephoto of the same height.
		var k := 5.0  # keeps fov above Camera3D's 1° floor
		# size scales with user zoom; d is the authored distance (eye already carries the zoom).
		var size := float(c.get("size", 10.0)) * user_zoom
		var d := (eye - target).length() / user_zoom
		eye = target + (eye - target) / user_zoom * k
		cam.fov = rad_to_deg(2.0 * atan(size * 0.5 / (d * k)))
		cam.far = d * k * 2.0 + 100.0
	cam.position = eye
	look_target = target
	cam.look_at(target, Vector3.UP)

## Exported animation clips are finite (--dyn-frames); play them back and forth so the loop never pops.
func _pingpong(count: int) -> int:
	if count <= 1:
		return 0
	var p := int(elapsed * 30.0) % (2 * count - 2)
	return p if p < count else 2 * count - 2 - p

## Blended splats have no depth writes, so draw order is instance order: sort far-to-near.
func _sort_soft() -> void:
	var fwd := -cam.global_transform.basis.z
	var cp := cam.global_position
	for entry in soft_sorts:
		var pos: PackedVector3Array = entry["pos"]
		var buf: PackedFloat32Array = entry["buf"]
		var keys: Array[Vector2] = []
		keys.resize(pos.size())
		for k in pos.size():
			keys[k] = Vector2(-(pos[k] - cp).dot(fwd), k)
		keys.sort()
		var out := PackedFloat32Array()
		for key in keys:
			var k := int(key.y) * 20
			out.append_array(buf.slice(k, k + 20))
		(entry["mm"] as MultiMesh).buffer = out
	sorted_from = cam.global_transform

func _process(delta: float) -> void:
	elapsed += delta
	if not soft_sorts.is_empty() and Engine.get_process_frames() % 2 == 0:
		var t := cam.global_transform
		if t.origin.distance_to(sorted_from.origin) > 0.05 or t.basis.z.dot(sorted_from.basis.z) < 0.9995:
			_sort_soft()
	# Captures stay on the exported --t frame (what Ink's reference shows); everything else animates.
	if not dyn_nodes.is_empty() and capture_dir == "":
		var count: int = (dyn_frames[0] as Array).size()
		var f := _pingpong(count)
		if f != dyn_frame:
			dyn_frame = f
			for i in dyn_nodes.size():
				dyn_nodes[i].multimesh.buffer = dyn_frames[i][f]
	_place_camera(elapsed)
	if moving:
		# Particles run on scene time (export --t + elapsed), like the weather track and Ink's frames.
		# Captures stay on the exported frame, like dyn rows and bones.
		var st := float(style.get("t", 0.0)) + (0.0 if capture_dir != "" else elapsed)
		(moving.material_override as ShaderMaterial).set_shader_parameter("scene_time", st)
	if moving and not weather.is_empty():
		# Interpolate the 10 Hz weather track at scene time (export --t + elapsed), looping.
		var data: Array = weather["data"]
		var n := data.size() / 4
		var x := fmod((float(style.get("t", 0.0)) + (0.0 if capture_dir != "" else elapsed)) * float(weather["hz"]), float(n))
		var i0 := int(x)
		var i1 := (i0 + 1) % n
		var k := x - i0
		var w := []
		for c in 4:
			w.append(lerpf(data[i0 * 4 + c], data[i1 * 4 + c], k))
		var mm: ShaderMaterial = moving.material_override
		mm.set_shader_parameter("rain_gain", w[0])
		mm.set_shader_parameter("snow_gain", w[1])
		mm.set_shader_parameter("wind", Vector2(w[2], w[3]))
	if not sprite_frames.is_empty() and capture_dir == "":
		var sf := _pingpong(sprite_frames.size())
		if sf != sprite_frame:
			sprite_frame = sf
			# Positions live in their own vertex stream (12 bytes per vertex, no normals).
			(sprites.mesh as ArrayMesh).surface_update_vertex_region(0, sprite_first * 12, sprite_frames[sf])
	if not bone_frames.is_empty() and capture_dir == "":
		# Frame 0 is the exported --t pose; bones, dyn rows and sprite vertices share the index.
		var bf := _pingpong(bone_frames.size())
		if bf != bone_frame:
			bone_frame = bf
			for mat in media_mats:
				if mat != sky_mat:
					mat.set_shader_parameter("bone_rows", bone_frames[bf])
					mat.set_shader_parameter("anim_time", float(style.get("t", 0.0)) + elapsed)
	if not spot_tracks.is_empty() and capture_dir == "":
		# Sweep spot beams (lighthouse) along the exported 30 fps direction track.
		var sdir: PackedVector4Array = media_params["spot_dir"]
		for tr in spot_tracks:
			var d: PackedFloat32Array = tr[1]
			var o := (int(elapsed * 30.0) % (d.size() / 3)) * 3
			sdir[tr[0]] = Vector4(d[o], d[o + 1], d[o + 2], 1.0)
		media_params["spot_dir"] = sdir
		for mat in media_mats:
			mat.set_shader_parameter("spot_dir", sdir)

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP:
			user_zoom = maxf(user_zoom / 1.1, 0.15)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			user_zoom = minf(user_zoom * 1.1, 6.0)
		return
	if e is InputEventMouseMotion:
		if e.button_mask & MOUSE_BUTTON_MASK_LEFT:
			orbit = false # hand the camera to the user; O resumes the animation
			user_yaw -= e.relative.x * 0.008
			user_pitch = clampf(user_pitch - e.relative.y * 0.008, -1.4, 1.4)
		elif e.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
			# Pan in the view plane, proportional to the distance to what we look at.
			var scale := cam.global_position.distance_to(look_target) * 0.0015
			var b := cam.global_transform.basis
			user_pan += (-b.x * e.relative.x + b.y * e.relative.y) * scale
		return
	if not (e is InputEventKey and e.pressed):
		return
	match e.keycode:
		KEY_RIGHT: _show(index + 1)
		KEY_LEFT: _show(index - 1)
		KEY_F:
			user_yaw = 0.0
			user_pitch = 0.0
			user_zoom = 1.0
			user_pan = Vector3.ZERO
		KEY_R:
			renderer = "native" if renderer == "gdgs" else "gdgs"
			_apply_renderer()
		KEY_P:
			post_enabled = not post_enabled
			post.set_shader_parameter("enabled", post_enabled)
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
		if OS.get_cmdline_user_args().has("--views"):
			# Novel views: how the authored-for-one-camera scene holds up from the side, back and above.
			for v in [[PI * 0.5, 0.0, "side"], [PI, 0.0, "back"], [0.0, 0.9, "top"]]:
				user_yaw = v[0]
				user_pitch = v[1]
				for f in 6:
					await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png("%s/%s-%s.png" % [capture_dir, scenes[i], v[2]])
			user_yaw = 0.0
			user_pitch = 0.0
	get_tree().quit()

## --tour [seconds]: orbit through every scene once, then quit (pair with --write-movie).
func _tour() -> void:
	for i in scenes.size():
		_show(i)
		await get_tree().create_timer(tour_seconds).timeout
	get_tree().quit()

## --bench <file.json>: GPU/CPU render time of the splat SubViewport per scene (authored camera).
func _bench() -> void:
	var rid := sub.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	var report := {}
	for i in scenes.size():
		_show(i)
		for f in 30:
			await RenderingServer.frame_post_draw
		var gpu := 0.0
		var cpu := 0.0
		var frames := 120
		for f in frames:
			await RenderingServer.frame_post_draw
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(rid)
			cpu += RenderingServer.viewport_get_measured_render_time_cpu(rid)
		var sort_us := Time.get_ticks_usec()
		_sort_soft()
		sort_us = Time.get_ticks_usec() - sort_us
		report[scenes[i]] = {"name": style.get("name"), "splats": style.get("count"),
			"soft_sort_ms": snappedf(sort_us / 1000.0, 0.01) if not soft_sorts.is_empty() else 0.0,
			"moving": (style.get("motion") as Dictionary).get("count", 0) if style.get("motion") is Dictionary else 0,
			"gpu_ms": snappedf(gpu / frames, 0.001), "cpu_ms": snappedf(cpu / frames, 0.001),
			"grid": [sub.size.x, sub.size.y], "renderer": renderer}
		print(scenes[i], " ", report[scenes[i]])
	var f := FileAccess.open(bench_out, FileAccess.WRITE)
	f.store_string(JSON.stringify(report, "  "))
	f.close()
	get_tree().quit()

## --selftest: drive every shortcut through the input pipeline on each scene, then quit.
func _selftest() -> void:
	var keys := [KEY_P, KEY_P, KEY_O, KEY_R, KEY_UP, KEY_DOWN, KEY_R, KEY_O]
	for i in scenes.size():
		for k in keys:
			var ev := InputEventKey.new()
			ev.keycode = k
			ev.pressed = true
			Input.parse_input_event(ev)
			for f in 3:
				await RenderingServer.frame_post_draw
		var before := cam.global_position
		var fov0 := cam.fov
		var size0 := cam.size
		var drag := InputEventMouseMotion.new()
		drag.button_mask = MOUSE_BUTTON_MASK_LEFT
		drag.relative = Vector2(60, 20)
		Input.parse_input_event(drag)
		var wheel := InputEventMouseButton.new()
		wheel.button_index = MOUSE_BUTTON_WHEEL_UP
		wheel.pressed = true
		Input.parse_input_event(wheel)
		var pan := InputEventMouseMotion.new()
		pan.button_mask = MOUSE_BUTTON_MASK_RIGHT
		pan.relative = Vector2(15, -10)
		Input.parse_input_event(pan)
		for f in 3:
			await RenderingServer.frame_post_draw
		assert(cam.global_position.distance_to(before) > 0.01)
		if style["camera"].get("ortho", false):
			# Emulated ortho zooms through the fov (the review caught this cancelling out).
			assert(absf(cam.fov - fov0) > 1e-3 or absf(cam.size - size0) > 1e-3)
		assert(not orbit)
		var reset := InputEventKey.new()
		reset.keycode = KEY_F
		reset.pressed = true
		Input.parse_input_event(reset)
		var resume := InputEventKey.new()
		resume.keycode = KEY_O
		resume.pressed = true
		Input.parse_input_event(resume)
		for f in 3:
			await RenderingServer.frame_post_draw
		assert(user_zoom == 1.0 and user_pan == Vector3.ZERO and orbit)
		assert(splat.visible == (renderer == "gdgs"))
		assert(post_enabled)
		print("selftest ", scenes[i], " ok renderer=", renderer, " pixel=", pixel, " orbit=", orbit)
		var right := InputEventKey.new()
		right.keycode = KEY_RIGHT
		right.pressed = true
		Input.parse_input_event(right)
		for f in 3:
			await RenderingServer.frame_post_draw
	print("selftest done, back at ", scenes[index])
	get_tree().quit()

## --gallery [--renderer native] [--bench file]: every scene's static splats at once in a 5x2 grid, to
## measure how the renderers scale (~0.6 M splats). No pixel pass, palettes differ per scene.
func _gallery() -> void:
	post_enabled = false
	post.set_shader_parameter("enabled", false)
	pixel = 1
	_apply_pixel()
	label.visible = false
	var total := 0
	var cell := 40.0 # widest scenes (lighthouse water, squall clouds) span ~35 units
	for i in scenes.size():
		index = i
		var dir := "%s/%s" % [ASSET_DIR, scenes[i]]
		style = JSON.parse_string(FileAccess.get_file_as_string(dir + "/style.json"))
		var ctr: Array = style.get("center", [0, 0, 0])
		var tg: Array = style["camera"]["target"]
		var offset := Vector3((i % 5 - 2) * cell, 0.0, (i / 5) * cell) - Vector3(tg[0], 0.0, tg[2])
		if renderer == "native":
			var info: Dictionary = style["native"]
			var built := _splat_meshes(FileAccess.get_file_as_bytes(dir + "/native.bin").to_float32_array(),
				int(info["rows"]), 1, int(info["stride"]))
			for node in built[0]:
				node.position = offset
		else:
			var node: Node3D = load("res://addons/gdgs/runtime/nodes/gaussian_splat_node.gd").new()
			node.set("gaussian", load(dir + "/scene.ply"))
			sub.add_child(node)
			node.transform = Transform3D(Basis.IDENTITY, Vector3(ctr[0], ctr[1], ctr[2]) + offset)
		total += int(style.get("count", 0))
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.06, 0.07, 0.09)
	cam.fov = 40.0
	cam.far = 1000.0
	cam.position = Vector3(0, 95, 150)
	cam.look_at(Vector3(0, 0, cell * 0.5), Vector3.UP)
	orbit = false
	set_process(false)
	for f in 30:
		await RenderingServer.frame_post_draw
	var rid := sub.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	var gpu := 0.0
	for f in 120:
		await RenderingServer.frame_post_draw
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(rid)
	var result := {"renderer": renderer, "splats": total, "gpu_ms": snappedf(gpu / 120.0, 0.001),
		"viewport": [sub.size.x, sub.size.y]}
	print("gallery ", result)
	if capture_dir != "":
		DirAccess.make_dir_recursive_absolute(capture_dir)
		get_viewport().get_texture().get_image().save_png("%s/gallery-%s.png" % [capture_dir, renderer])
	if bench_out != "":
		var f := FileAccess.open(bench_out, FileAccess.WRITE)
		f.store_string(JSON.stringify(result, "  "))
		f.close()
	get_tree().quit()
