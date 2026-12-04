extends Node
## Scene browser for the Ink Studio splat ports and the FX courtyard.
## Keys: Left/Right switch scene, P toggles the pixel pass, O toggles orbit, Up/Down pixel size,
## R switches the static splats between GDGS and the Ink-native MultiMesh renderer.
## Mouse: left-drag orbits, wheel zooms, right/middle-drag pans, F resets the view.
## `godot --path godot -- --capture <dir>` saves one PNG per scene and quits.

const ASSET_DIR := "res://assets"
const COMPOSITOR_EFFECT := "res://addons/gdgs/runtime/compositor/gaussian_compositor_effect.gd"
const WIN := Vector2i(900, 620)
const TICK_HZ := 30.0
const FourthGate := preload("res://ink_fourth_gate.gd")
const GearLantern := preload("res://ink_gear_lantern.gd")
const InkWeather := preload("res://ink_weather.gd")
const InkRainRipple := preload("res://ink_rain_ripple.gd")
const CabinetSmoke := preload("res://ink_cabinet_smoke.gd")
const CabinetRig := preload("res://ink_cabinet_rig.gd")
const InkMask := preload("res://ink_mask_pass.gd")
const InkGlassResolve := preload("res://ink_glass_resolve.gd")
const InkGardenWater := preload("res://ink_garden_water.gd")
const MoonCourt := preload("res://moon/moon_court.gd")
const FallingSakura := preload("res://shrine/falling_sakura.gd")
const ShrineSeasons := preload("res://shrine/seasons.gd")
const InkWonderSun := preload("res://wonders/wonder_sun.gd")
const KilnPerformance := preload("res://legendary/kiln_performance.gd")
const InkStuff := preload("res://realtime/ink_stuff.gd")
const InkBurn := preload("res://realtime/ink_burn.gd")
const InkIdol := preload("res://realtime/ink_idol.gd")
const PixelFxStage := preload("res://fx/pixel_fx_stage.gd")
const LinkedFxRuntime := preload("res://fx/linked_fx_runtime.gd")
const ShowreelDirector := preload("res://showreel/director.gd")
const StagePrograms := preload("res://showreel/stage_programs.gd")
const PIX_OWNER := preload("res://ink_pix_owner.gdshader")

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
var fourth_gate: FourthGate
var gear_lantern: GearLantern
var cabinet_smoke: CabinetSmoke
var cabinet_rig: CabinetRig
var tap_active := false
var tap_dragged := false
var tap_start := Vector2.ZERO
var glass_pass: InkMask
var glass_resolve: InkGlassResolve
var pix_pass: InkMask
var garden_water: InkGardenWater
var moon_court: MoonCourt
var falling_sakura: FallingSakura
var shrine_seasons: ShrineSeasons
var wonder_sun: InkWonderSun
var kiln_performance: KilnPerformance
var legendary_tick := -1
var reel_performance := ""
var reel_performance_seconds := 0.0
var live_stage_program := ""
var stage_program: Variant
var stage_mirror_stamp: Array = []
var live_linked_program := ""
var linked_fx: LinkedFxRuntime
var lab_root: Node3D
var lab_runtime: Variant
var external_fx: PixelFxStage
var force_fx := false
var suppress_fx := false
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
var weather_program: InkWeather
var rain_ripple: InkRainRipple
var rain_materials: Array[ShaderMaterial] = []
var weather_time := -INF
var splat_motion := PackedFloat32Array()
var soft_sort_time := -INF
var spot_tracks: Array = [] # [light index, PackedFloat32Array of xyz per frame]
var spot_programs: Array = [] # [light index, base, sine amplitude, cosine amplitude, omega]
var volume_time := -INF
var sky_mat: ShaderMaterial
var lines_mat: ShaderMaterial
var lines_quad: MeshInstance3D
var ao_mat: ShaderMaterial
var ao_quad: MeshInstance3D
var capture_dir := ""
var pixel_override := 0
var tour_seconds := 0.0
var bench_out := ""
var frames_out := ""
var frame_request: Dictionary = {}
var reel: ShowreelDirector
var reel_view: SubViewport
var trace_pokes := false
var traced_idol_second := -1
# --still: keep the authored camera (and Ink camera rigs) but no generic orbit; for side-by-side videos.
var still := false
const HeadPose := preload("res://wallpaper/head_pose.gd")
var head_pose: HeadPose
const TrackingTuning := preload("res://wallpaper/tracking_tuning.gd")
const TrackingDebug := preload("res://wallpaper/tracking_debug.gd")
var wallpaper_tuning: TrackingTuning
var wallpaper_sky_ndc_shift := Vector2.ZERO
var wallpaper_sky_scale := Vector2.ONE
var _wallpaper_reference_grid := Vector2.ZERO
const WallpaperFrameBridge := preload("res://wallpaper/frame_bridge.gd")
var wallpaper_frames: WallpaperFrameBridge

func _ready() -> void:
	var argv := OS.get_cmdline_user_args()
	if argv.has("--wallpaper"):
		_start_wallpaper(argv)
		return
	force_fx = argv.has("--show-fx")
	suppress_fx = argv.has("--no-fx")
	trace_pokes = argv.has("--trace-pokes")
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
	var fi := argv.find("--frames")
	if fi >= 0:
		if fi + 2 >= argv.size() or capture_dir != "" or tour_seconds > 0.0 or bench_out != "" or argv.has("--selftest") or argv.has("--gallery"):
			push_error("--frames requires a reference manifest and output directory, with no other capture mode")
			get_tree().quit(2)
			return
		var manifest = JSON.parse_string(FileAccess.get_file_as_string(argv[fi + 1]))
		if not manifest is Dictionary or manifest.get("version") != 1 or manifest.get("hz") != TICK_HZ or not manifest.get("frames") is Array:
			push_error("Expected a version 1 / 30 Hz Ink frame manifest")
			get_tree().quit(2)
			return
		frame_request = manifest
		frames_out = argv[fi + 2]
		orbit = false
		still = true
	for d in DirAccess.get_directories_at(ASSET_DIR):
		if FileAccess.file_exists("%s/%s/style.json" % [ASSET_DIR, d]):
			scenes.append(d)
	scenes.sort()
	var oi := argv.find("--only")
	if oi >= 0 and oi + 1 < argv.size():
		var keep := argv[oi + 1].split(",")
		scenes = scenes.filter(func(x): return keep.has(x))
	var link_arg := argv.find("--linked-fx")
	if link_arg >= 0:
		if link_arg + 1 >= argv.size() or not LinkedFxRuntime.FRAMES.has(argv[link_arg + 1]) or scenes.size() != 1 or frames_out != "" or capture_dir != "":
			push_error("--linked-fx needs a linked program and one imported --only scene")
			get_tree().quit(2)
			return
		live_linked_program = argv[link_arg + 1]
	var stage_arg := argv.find("--performance")
	if stage_arg >= 0:
		if stage_arg + 1 >= argv.size() or not StagePrograms.PROFILES.has(argv[stage_arg + 1]) \
				or renderer != "native" or scenes.size() != 1 or link_arg >= 0 \
				or frames_out != "" or capture_dir != "" or argv.has("--gallery") or argv.has("--selftest"):
			push_error("--performance needs a stage name and its one native --only scene")
			get_tree().quit(2)
			return
		live_stage_program = argv[stage_arg + 1]
	var reel_arg := argv.find("--showreel")
	if reel_arg >= 0:
		set_process(false)
		set_process_unhandled_input(false)
		if not _configure_showreel(argv, reel_arg):
			get_tree().quit(2)
			return
	_build()
	if reel:
		label.hide()
		reel.record.call_deferred(self)
		return
	if frames_out != "":
		_capture_frames.call_deferred()
		return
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

func _start_wallpaper(argv: PackedStringArray) -> void:
	var port := 49385
	var at := argv.find("--pose-port")
	if at >= 0:
		if at + 1 >= argv.size() or not argv[at + 1].is_valid_int():
			push_error("--pose-port requires a UDP port")
			get_tree().quit(2)
			return
		port = int(argv[at + 1])
	if port < 1024 or port > 65535 or not FileAccess.file_exists(ASSET_DIR + "/s19/style.json"):
		push_error("Wallpaper needs s19 assets and a UDP port in 1024–65535")
		get_tree().quit(2)
		return
	var debug_panel := argv.has("--wallpaper-debug")
	var debug_hud := argv.has("--wallpaper-debug-hud")
	wallpaper_tuning = TrackingTuning.new()
	var err := wallpaper_tuning.load_saved()
	if err != OK and err != ERR_FILE_NOT_FOUND:
		push_warning("Cannot read wallpaper tuning, using defaults: " + error_string(err))
	at = argv.find("--wallpaper-mode")
	if at >= 0 and (at + 1 >= argv.size() or not wallpaper_tuning.select_mode(argv[at + 1])):
		push_error("--wallpaper-mode requires turn or translate")
		get_tree().quit(2)
		return
	head_pose = HeadPose.new(wallpaper_tuning, debug_panel or debug_hud)
	if head_pose.listen(port) != OK:
		push_error("Cannot bind wallpaper pose port %d" % port)
		get_tree().quit(2)
		return
	scenes = ["s19"]
	live_stage_program = "whale_eclipse"
	orbit = false
	set_process_unhandled_input(false)
	Engine.max_fps = 60
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	_build()
	view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_show(0)
	label.hide()
	get_viewport().size_changed.connect(_apply_pixel)
	RenderingServer.frame_post_draw.connect(_remember_wallpaper_reference)
	var output := OS.get_environment("INK_WALLPAPER_FRAME_DIR")
	if not output.is_empty() and DirAccess.dir_exists_absolute(output):
		Engine.max_fps = 30
		wallpaper_frames = WallpaperFrameBridge.new(get_viewport(), output)
	if debug_panel or debug_hud:
		add_child(TrackingDebug.new(head_pose, wallpaper_tuning, debug_panel and not debug_hud and wallpaper_frames == null))
	print("Wallpaper s19 ready on UDP %d" % port)


func _remember_wallpaper_reference() -> void:
	# The first displayed frame can differ from the requested Wayland size.
	# Resizing thereafter opens the lens around this original framing.
	var window := get_window()
	if sub == null or not window.visible or window.mode == Window.MODE_MINIMIZED:
		return
	_wallpaper_reference_grid = Vector2(sub.size)
	RenderingServer.frame_post_draw.disconnect(_remember_wallpaper_reference)


func _configure_showreel(argv: PackedStringArray, at: int) -> bool:
	if at + 2 >= argv.size() or renderer != "native":
		push_error("--showreel requires a timeline, an output directory and the native renderer")
		return false
	for option in ["--capture", "--frames", "--tour", "--bench", "--selftest", "--gallery", "--pixel", "--fx", "--fx-act", "--linked-fx", "--performance"]:
		if argv.has(option):
			push_error("--showreel cannot be combined with " + option)
			return false
	if DisplayServer.get_name() == "headless":
		push_error("--showreel needs a Forward+ graphical session")
		return false
	var director := ShowreelDirector.new()
	var problem := director.load_timeline(argv[at + 1], argv[at + 2], scenes)
	if problem != "":
		push_error(problem)
		return false
	reel = director
	orbit = false
	still = false
	return true

func _build() -> void:
	var host: Node = self
	if reel:
		# The final art pass has its own 16:9 framebuffer. Neither the
		# 3D camera nor the palette shader sees the legacy window aspect.
		reel_view = SubViewport.new()
		reel_view.size = reel.grid
		reel_view.disable_3d = true
		reel_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(reel_view)
		host = reel_view
	sub = SubViewport.new()
	sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	host.add_child(sub)
	cam = Camera3D.new()
	cam.fov = 38.0
	cam.near = 0.05
	cam.far = 500.0
	cam.set_cull_mask_value(2, false)
	cam.set_cull_mask_value(3, false)
	for layer in range(4, 7):
		cam.set_cull_mask_value(layer, false)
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
	if reel:
		view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		view.size = Vector2(reel.grid)
	else:
		view.set_anchors_preset(Control.PRESET_FULL_RECT)
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	post = ShaderMaterial.new()
	post.shader = load("res://pixel_post.gdshader")
	view.material = post
	host.add_child(view)

	label = Label.new()
	label.position = Vector2(8, 4)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 4)
	add_child(label)

func _show(i: int) -> void:
	_clear_stage_program()
	index = posmod(i, scenes.size())
	var dir := "%s/%s" % [ASSET_DIR, scenes[index]]
	style = JSON.parse_string(FileAccess.get_file_as_string(dir + "/style.json"))
	legendary_tick = -1
	reel_performance_seconds = 0.0
	if linked_fx:
		linked_fx.clear()
		linked_fx = null
	if live_linked_program != "" and style.get("linkedFx", "") != live_linked_program:
		push_error("This scene has not imported the requested linked PixelFX program")
		get_tree().quit(2)
		return
	if live_stage_program != "" and not StagePrograms.matches(live_stage_program, scenes[index], style):
		push_error("This scene does not match the requested performance")
		get_tree().quit(2)
		return
	if lab_runtime != null:
		lab_runtime.clear()
		lab_runtime = null
	if lab_root:
		lab_root.hide()
		lab_root.queue_free()
		lab_root = null
	if external_fx:
		external_fx.set_enabled(false)
		external_fx.queue_free()
		external_fx = null
	post.set_shader_parameter("burn_dusk", 0.0)
	traced_idol_second = -1
	if garden_water:
		garden_water.clear()
		garden_water = null
	if moon_court:
		moon_court.clear()
		moon_court = null
	if falling_sakura:
		falling_sakura.clear()
		falling_sakura = null
	if shrine_seasons:
		shrine_seasons.clear()
		shrine_seasons = null
	if wonder_sun:
		wonder_sun.close()
		wonder_sun = null
	if kiln_performance:
		kiln_performance.close()
		kiln_performance = null
	if glass_resolve:
		post.set_shader_parameter("glass_mask", null)
		glass_resolve.close()
		glass_resolve = null
	if glass_pass:
		glass_pass.clear()
		glass_pass = null
	if float(style.get("glassBend", 0.0)) > 0.0:
		if style.get("glassResolve", false):
			var resolve := InkGlassResolve.new()
			if resolve.configure(dir, int(style.native.rows), int(style.skin.rows)):
				glass_resolve = resolve
				resolve.texture_ready.connect(_bind_glass_texture)
		if glass_resolve == null:
			glass_pass = InkMask.new(_pass_host(), sub)
			post.set_shader_parameter("glass_mask", glass_pass.viewport.get_texture())
	post.set_shader_parameter("glass_mask_linear", glass_resolve != null)
	if pix_pass:
		pix_pass.clear()
		pix_pass = null
	if style.get("pix") is Dictionary:
		_setup_pix(dir, style["pix"])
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
	if fourth_gate:
		fourth_gate.clear()
		fourth_gate = null
	if gear_lantern:
		gear_lantern.clear()
		gear_lantern = null
	if cabinet_smoke:
		cabinet_smoke.clear()
		cabinet_smoke = null
	cabinet_rig = null
	tap_active = false
	tap_dragged = false
	post.set_shader_parameter("cabinet_flash", 0.0)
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
		if style.get("fourthGate") is Dictionary:
			fourth_gate = FourthGate.new(sub, sprites.mesh as ArrayMesh, style["fourthGate"])
	if style.get("gearLantern") is Dictionary:
		gear_lantern = GearLantern.new(sub, style["gearLantern"])
	if style.get("cabinetSmoke") is Dictionary:
		var fog = style.get("legacyFog")
		cabinet_smoke = CabinetSmoke.new(sub, style["cabinetSmoke"], fog if fog is Dictionary else {})
	# Sky/media first: splat materials built below copy these parameters.
	var bg: Array = style.get("bg", [0, 0, 0])
	_setup_sky(Color8(int(bg[0]), int(bg[1]), int(bg[2])))
	if style.get("moonCourt") is Dictionary:
		moon_court = MoonCourt.new(sub, style["moonCourt"])
		moon_court.show_fx = not suppress_fx
		moon_court.tick(float(style.get("t", 0.0)))
	rain_materials.clear()
	rain_ripple = InkRainRipple.new(dir, style) if style.get("rainRipple") is Dictionary else null
	if moving:
		moving.queue_free()
		moving = null
	if style.get("motion") is Dictionary:
		moving = _motion_particles(dir, style["motion"], float(style.get("t", 0.0)))
		sub.add_child(moving)
	bone_frames.clear()
	bone_frame = -1
	if style.get("cabinetRig") is Dictionary:
		var program: Dictionary = style["cabinetRig"]
		var pick := FileAccess.get_file_as_bytes(dir + "/cabinet-pick.bin").to_float32_array()
		assert(pick.size() == int(program["pickCount"]) * CabinetRig.PICK_STRIDE, "Incomplete Cabinet pick data")
		cabinet_rig = CabinetRig.new(program, pick)
		cabinet_rig.advance_to(0 if frames_out != "" else roundi(float(style.get("t", 0.0)) * TICK_HZ))
	elif style.get("bones") is Dictionary:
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
	soft_sort_time = -INF
	if style.get("skin") is Dictionary:
		var si: Dictionary = style["skin"]
		var sb := _splat_meshes(FileAccess.get_file_as_bytes(dir + "/skin.bin").to_float32_array(),
			int(si["rows"]), 1, int(si["stride"]), true)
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
	if style.get("runtime") is Dictionary:
		_setup_lab_runtime(dir, style["runtime"])
	if style.get("shrinePetals") is Dictionary:
		falling_sakura = FallingSakura.new(sub, style["shrinePetals"])
	if style.get("externalFx") is Array:
		external_fx = PixelFxStage.new()
		sub.add_child(external_fx)
		external_fx.configure(style["externalFx"])
		var fx_args := OS.get_cmdline_user_args()
		var fx_arg := fx_args.find("--fx")
		if fx_arg >= 0:
			if fx_arg + 1 >= fx_args.size() or not external_fx.select_catalog(fx_args[fx_arg + 1], fx_args.has("--fx-act")):
				push_error("Unknown --fx catalog entry or unavailable --fx-act")
				get_tree().quit(2)
		if not reel and frames_out == "" and capture_dir == "" and bench_out == "":
			external_fx.attach_catalog_ui(self)
	_apply_renderer(false)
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
	if lab_runtime != null and frames_out == "":
		lab_runtime.advance_to_tick(roundi(_scene_time() * TICK_HZ))
		lab_runtime.update_view(cam)
	_apply_stage_program()
	_update_native_animation(0.0 if frames_out != "" else _scene_time())
	_update_weather()
	_update_volume()
	_update_stage_program()
	label.text = "%d/%d  %s  (%s splats)  [←/→ scene · drag/wheel camera · F reset · P pixel · O anim · ↑/↓ size · R renderer]" % [
		index + 1, scenes.size(), style.get("name", scenes[index]), int(style.get("count", 0))]
	label.text += "  ·  " + renderer
	if external_fx:
		label.text = "%d/%d  FX courtyard  ·  F4 catalog  ·  Space play/replay  ·  ←/→ scene  ·  R renderer" % [index + 1, scenes.size()]

func _bind_glass_texture(mask: Texture2DRD) -> void:
	if glass_resolve and glass_resolve.texture == mask:
		# Texture2DRD has no renderer RID until its storage image is allocated.
		post.set_shader_parameter("glass_mask", null)
		post.set_shader_parameter("glass_mask", mask)

func _setup_lab_runtime(dir: String, info: Dictionary) -> void:
	match info.get("kind"):
		"stuff": lab_runtime = InkStuff.new()
		"burn": lab_runtime = InkBurn.new()
		"idol": lab_runtime = InkIdol.new()
		_:
			push_error("Unknown lab runtime " + str(info.get("kind")))
			get_tree().quit(2)
			return
	lab_root = Node3D.new()
	sub.add_child(lab_root)
	var ok: bool = lab_runtime.configure(dir, lab_root, info) if lab_runtime is InkStuff else lab_runtime.configure(dir, lab_root)
	if not ok:
		push_error("Could not initialize the " + str(info.get("kind")) + " runtime")
		get_tree().quit(2)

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
	mat.set_shader_parameter("precipitation_ewa", bool(info.get("ewa", false)))
	weather = style.get("weather") if style.get("weather") is Dictionary else {}
	mat.set_shader_parameter("weather_on", weather_program.weather_active if weather_program else not weather.is_empty())
	if weather_program and weather_program.weather_active:
		mat.set_shader_parameter("flight_samples", weather_program.wind_steps)
		mat.set_shader_parameter("flight_dt", weather_program.wind_period)
	elif weather.has("cum"):
		var cum: Array = weather["cum"]
		var wc := PackedVector2Array()
		for i in 240:
			wc.append(Vector2(cum[i * 2], cum[i * 2 + 1]))
		mat.set_shader_parameter("wind_cum", wc)
		mat.set_shader_parameter("wind_cum_on", true)
	var occ = style.get("occluder")
	var path_sdf = style.get("flightSdf")
	if path_sdf is Dictionary:
		var params := _sdf_params(dir, path_sdf)
		for k in params:
			mat.set_shader_parameter(k, params[k])
		mat.set_shader_parameter("flight_segments", int(path_sdf["segments"]))
	elif occ is Dictionary:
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
func _splat_meshes(v: PackedFloat32Array, rows: int, frames: int, stride: int,
		skinned := false, solid_shader := "res://ink_splat_solid.gdshader") -> Array:
	var groups := [PackedInt32Array(), PackedInt32Array()]
	for r in rows:
		var solid := false
		for f in frames:
			if v[(f * rows + r) * stride + 3] >= 1.0:
				solid = true
				break
		groups[0 if solid else 1].append(r)
	var shaders := [solid_shader, "res://ink_splat_soft.gdshader"]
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
			soft_sorts.append({"mm": mm, "buf": bufs[0], "pos": centers, "skinned": skinned})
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
				if L.get("water") is Dictionary:
					var water: Dictionary = L["water"]
					var wave: Array = water["wave"]
					var sun: Array = water["light"]
					var spark: Array = water["spark"]
					var shape: Array = water["sparkShape"]
					var color: Array = water["sparkColor"]
					var shot: Dictionary = style["camera"]
					mat.set_shader_parameter("water_wave", Vector4(wave[0], wave[1], wave[2], water["radius"]))
					mat.set_shader_parameter("water_footprint", float(shot["size"]) / float(style["grid"][1]))
					mat.set_shader_parameter("water_sun", Vector3(sun[0], sun[1], sun[2]))
					mat.set_shader_parameter("water_spark", Vector4(spark[0], spark[1], spark[2], spark[3]))
					mat.set_shader_parameter("water_spark_shape", Vector4(shape[0], shape[1], shape[2], shape[3]))
					mat.set_shader_parameter("water_spark_color", Vector3(color[0], color[1], color[2]))
			var rn := rs.size()
			rs.resize(4); rh.resize(4); rg.resize(4); rp.resize(4)
			mat.set_shader_parameter("refl_n", rn)
			mat.set_shader_parameter("refl_sky", rs)
			mat.set_shader_parameter("refl_horizon", rh)
			mat.set_shader_parameter("refl_ground", rg)
			mat.set_shader_parameter("refl_params", rp)
			if rain_ripple:
				rain_ripple.bind_material(mat)
				rain_materials.append(mat)
		var lf = style.get("legacyFog")
		if lf is Dictionary:
			mat.set_shader_parameter("legacy_fog", true)
			mat.set_shader_parameter("legacy_color", Vector3(lf["color"][0], lf["color"][1], lf["color"][2]))
			mat.set_shader_parameter("legacy_params", Vector4(lf["start"], lf["max"], lf["near"], lf["span"]))
		# Ink's CPU renderer (the reference) draws skinned rows in rest pose unless pose correctives exist
		# (cli/render.js); captures follow it, playback skins like Ink's live view.
		if skinned:
			mat.set_shader_parameter("skinning", _skinning_enabled())
			mat.set_shader_parameter("bone_rows", _active_bones())
		media_mats.append(mat)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = mat
		mmi.custom_aabb = AABB(Vector3(-200, -200, -200), Vector3(400, 400, 400))
		sub.add_child(mmi)
		nodes.append(mmi)
		all_bufs.append(bufs)
		if glass_pass:
			var proxy_mat := glass_pass.draw(mmi, g == 0)
			_apply_media(proxy_mat)
			if skinned:
				proxy_mat.set_shader_parameter("skinning", _skinning_enabled())
				proxy_mat.set_shader_parameter("bone_rows", _active_bones())
			media_mats.append(proxy_mat)
		if pix_pass and g == 0:
			pix_pass.draw(mmi, true, PIX_OWNER)
	return [nodes, all_bufs]

## GDGS draws the static splats by default; "native" hides it and draws the same rows with
## _splat_meshes (built lazily, freed with the scene).
func _apply_renderer(apply_stage := true) -> void:
	var native := renderer == "native"
	var kiln := _wants_performance("kilnPerformance", "kiln_breath")
	var seasonal := _wants_performance("shrineSeasons", "shrine_seasons")
	var link_program := reel_performance if reel else live_linked_program
	var link_now: bool = native and not suppress_fx and link_program != "" and style.get("linkedFx", "") == link_program
	if lab_root:
		lab_root.visible = native
	post.set_shader_parameter("burn_dusk", lab_runtime.dusk if native and lab_runtime is InkBurn else 0.0)
	if external_fx:
		external_fx.set_enabled(native and not suppress_fx and (force_fx or frames_out == "" and capture_dir == ""))
	if pix_pass:
		pix_pass.set_enabled(native)
	post.set_shader_parameter("pix_on", native and pix_pass != null)
	if glass_pass:
		glass_pass.set_enabled(native)
	post.set_shader_parameter("glass_bend", float(style.get("glassBend", 0.0)) if native else 0.0)
	sky_mat.set_shader_parameter("has_backdrop", not style.has("wonderSky") and style.get("backdrop") is Dictionary and (not native or weather_program == null))
	if native and not lab_root and native_nodes.is_empty() and style.get("native") is Dictionary:
		var info: Dictionary = style["native"]
		var dir := "%s/%s" % [ASSET_DIR, scenes[index]]
		var shader_path := "res://ink_splat_solid.gdshader"
		if kiln:
			shader_path = "res://legendary/kiln_splat.gdshader"
		elif seasonal:
			shader_path = "res://shrine/season_splat.gdshader"
		elif not suppress_fx:
			var profile: Dictionary = StagePrograms.PROFILES.get(_stage_program_name(), {})
			shader_path = profile.get("solid_shader", shader_path)
		var built := _splat_meshes(FileAccess.get_file_as_bytes(dir + "/native.bin").to_float32_array(),
			int(info["rows"]), 1, int(info["stride"]), false, shader_path)
		native_nodes.assign(built[0])
	if kiln and not kiln_performance:
		var stage := KilnPerformance.new()
		if not stage.configure("%s/%s/kiln" % [ASSET_DIR, scenes[index]], native_nodes, sub):
			get_tree().quit(2)
			return
		kiln_performance = stage
	if kiln_performance:
		kiln_performance.stage.visible = kiln
	if seasonal and not shrine_seasons:
		var seasons := ShrineSeasons.new()
		var dir := "%s/%s/seasons" % [ASSET_DIR, scenes[index]]
		if not seasons.load_tables(dir, int(style.native.rows), style.wonderSun.geometry_sha256):
			get_tree().quit(2)
			return
		var snow := _splat_meshes(seasons.snow_rows, int(seasons.snow_rows.size() / 17.0), 1, 17, false,
			"res://shrine/season_snow.gdshader")
		if not seasons.bind(native_nodes, snow[0], sub, post):
			get_tree().quit(2)
			return
		shrine_seasons = seasons
	if shrine_seasons:
		shrine_seasons.set_enabled(seasonal)
	if native and not wonder_sun and style.get("wonderSun") is Dictionary:
		var solar := InkWonderSun.new()
		var dir := "%s/%s" % [ASSET_DIR, scenes[index]]
		if not solar.configure(dir, style["wonderSun"], int(style["native"]["rows"])):
			get_tree().quit(2)
			return
		wonder_sun = solar
		solar.enabled = not OS.get_cmdline_user_args().has("--wonder-no-sun")
		solar.texture_ready.connect(_bind_wonder_sun)
		solar.tick(roundi(float(style.get("t", 0.0)) * TICK_HZ), suppress_fx)
	if native and style.get("legendaryMotion") is Dictionary:
		legendary_tick = -1
		for n in native_nodes:
			(n.material_override as ShaderMaterial).set_shader_parameter("legendary_kind", int(style["legendaryMotion"]["kind"]))
	if native and not garden_water and style.get("gardenWater") is Dictionary:
		var water: Dictionary = style["gardenWater"]
		var dir := "%s/%s" % [ASSET_DIR, scenes[index]]
		var boat := _splat_meshes(FileAccess.get_file_as_bytes(dir + "/water-boat.bin").to_float32_array(),
			int(water["boat"]["rows"]), 1, int(water["boat"]["stride"]))
		var reflected_skin: Array[MultiMeshInstance3D] = []
		if moon_court:
			reflected_skin.assign(skin_nodes)
		garden_water = InkGardenWater.new(_pass_host(), sub, cam, dir, water, native_nodes, sprites, boat, style["bg"], reflected_skin)
	if garden_water:
		garden_water.set_enabled(native)
	if link_now and not linked_fx:
		var fx := LinkedFxRuntime.new()
		var dir := "%s/%s/linked-fx" % [ASSET_DIR, scenes[index]]
		if not fx.configure(link_program, dir, self, sub, native_nodes, garden_water):
			push_error("Could not load linked PixelFX program " + link_program)
			get_tree().quit(2)
			return
		linked_fx = fx
	if linked_fx:
		linked_fx.set_enabled(link_now)
	if moon_court:
		moon_court.mode(native)
	if falling_sakura:
		falling_sakura.set_enabled(native and not suppress_fx)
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
	if apply_stage:
		_apply_stage_program()
	if label:
		label.text = label.text.get_slice("  ·  ", 0) + "  ·  " + renderer


func _stage_program_name() -> String:
	return reel_performance if reel else live_stage_program


func _apply_stage_program() -> void:
	var program := _stage_program_name()
	var profile: Dictionary = StagePrograms.PROFILES.get(program, {})
	if profile.is_empty() or renderer != "native" or suppress_fx:
		_clear_stage_program()
	elif stage_program == null:
		var script: Script = load(profile["script"])
		if script == null or not script.can_instantiate():
			push_error("Stage script is not available for " + program)
			get_tree().quit(2)
			return
		var stage: Variant = script.new()
		if not stage.configure(self):
			stage.clear()
			push_error("Could not configure stage " + program)
			get_tree().quit(2)
			return
		stage_program = stage


func _clear_stage_program() -> void:
	stage_mirror_stamp.clear()
	if stage_program == null:
		return
	stage_program.clear()
	stage_program = null


func _update_stage_program() -> void:
	if stage_program == null:
		if not reel and suppress_fx and renderer == "native" and live_stage_program == "moonrise" and garden_water and moon_court:
			_refresh_moonrise_reference_mirror()
		return
	if reel:
		stage_program.tick(roundi(reel_performance_seconds * ShowreelDirector.FPS))
	else:
		var period := int(StagePrograms.PROFILES[live_stage_program]["frames"])
		stage_program.tick(posmod(floori(elapsed * ShowreelDirector.FPS + 1e-7), period))


func _refresh_moonrise_reference_mirror() -> void:
	# With no stage layers the C01 mirror only changes with lens or 30 Hz
	# rabbit pose. Reuse identical reflections between those samples.
	var stamp := [cam.global_transform, cam.projection, cam.size, cam.fov, cam.near, cam.far,
		sub.size, moon_court.last_tick]
	if stage_mirror_stamp != stamp:
		stage_mirror_stamp = stamp
		garden_water.pass_nodes[0].render_target_update_mode = SubViewport.UPDATE_ONCE


func _wants_performance(key: String, program: String) -> bool:
	if renderer != "native" or suppress_fx or style.get(key, false) != true:
		return false
	return reel_performance == program if reel else force_fx or (frames_out == "" and capture_dir == "")

func _setup_pix(dir: String, info: Dictionary) -> void:
	pix_pass = InkMask.new(_pass_host(), sub, 4)
	var rows := FileAccess.get_file_as_bytes(dir + "/pix.bin")
	var page_height := ceili(float(info["rows"]) * 3.0 / 256.0)
	rows.resize(256 * page_height * 16)
	var ramps: Array = info["ramps"]
	var width := 1
	for ramp in ramps:
		width = maxi(width, ramp.size())
	var ramp_table := PackedFloat32Array()
	ramp_table.resize(width * ramps.size() * 4)
	for r in ramps.size():
		var ramp: Array = ramps[r]
		for s in ramp.size():
			var c := int(ramp[s])
			var offset := (r * width + s) * 4
			ramp_table[offset] = ((c >> 16) & 255) / 255.0
			ramp_table[offset + 1] = ((c >> 8) & 255) / 255.0
			ramp_table[offset + 2] = (c & 255) / 255.0
			ramp_table[offset + 3] = ramp.size()
	post.set_shader_parameter("pix_owner", pix_pass.viewport.get_texture())
	post.set_shader_parameter("pix_rows", ImageTexture.create_from_image(
		Image.create_from_data(256, page_height, false, Image.FORMAT_RGBAF, rows)))
	post.set_shader_parameter("pix_ramps", ImageTexture.create_from_image(
		Image.create_from_data(width, ramps.size(), false, Image.FORMAT_RGBAF, ramp_table.to_byte_array())))
	post.set_shader_parameter("pix_depth_span", float(style["lines"]["span"]))
	var ink = info.get("ink")
	post.set_shader_parameter("pix_ink_on", ink is Dictionary)
	if ink is Dictionary:
		var light: Array = ink["light"]
		var shadow: Array = ink["shadow"]
		post.set_shader_parameter("pix_ink_light", Vector3(light[0], light[1], light[2]))
		post.set_shader_parameter("pix_ink_shadow", Vector3(shadow[0], shadow[1], shadow[2]))
		post.set_shader_parameter("pix_ink_thresholds", Vector3(ink["litAt"], ink["gap"], ink["cosine"]))

## Sky + media parameters for the current scene, in sRGB values like the exporter's fog bake.
## Applied to the sky and to every Ink-native splat material (see ink_media.gdshaderinc).
var media_params: Dictionary = {}
var media_mats: Array[ShaderMaterial] = []

func _setup_sky(bg: Color) -> void:
	var p := {}
	p["bg"] = Vector3(bg.r, bg.g, bg.b)
	weather_program = InkWeather.new(style["environment"]) if style.get("environment") is Dictionary else null
	weather_time = -INF
	var bd = style.get("backdrop")
	p["has_backdrop"] = bd is Dictionary and not style.has("wonderSky")
	var dir := "%s/%s" % [ASSET_DIR, scenes[index]]
	p["has_wonder_sky"] = style.get("wonderSky") is Dictionary
	if p["has_wonder_sky"]:
		var backdrop: Dictionary = style["wonderSky"]
		var size := Vector2i(int(backdrop["w"]), int(backdrop["h"]))
		var rgba := FileAccess.get_file_as_bytes(dir.path_join("wonder-horizon.rgba"))
		p["wonder_horizon"] = ImageTexture.create_from_image(Image.create_from_data(
			size.x, size.y * 2, false, Image.FORMAT_RGBA8, rgba))
		p["wonder_band_size"] = Vector2(size)
		p["wonder_sky_tangent"] = tan(deg_to_rad(float(backdrop.get("orthoFov", 38.0))) * 0.5)
		var solar_bands := PackedVector4Array()
		for band: Array in backdrop["bands"]:
			solar_bands.append(Vector4(band[0],band[1],band[2],band[3]))
		p["wonder_bands"] = solar_bands
	var motion_count := int(style.get("renderMotion", 0))
	splat_motion = PackedFloat32Array()
	p["render_motion_rows"] = motion_count
	p["anim_time"] = float(style.get("t", 0.0))
	if motion_count > 0:
		var bytes := FileAccess.get_file_as_bytes(dir + "/render-motion.bin")
		splat_motion = bytes.to_float32_array()
		var height := ceili(float(motion_count) / 256.0)
		bytes.resize(256 * height * 16)
		p["render_motion_table"] = ImageTexture.create_from_image(Image.create_from_data(
			256, height, false, Image.FORMAT_RGBAF, bytes))
	if bd is Dictionary:
		var img := Image.create_from_data(int(bd["w"]), int(bd["h"]), false, Image.FORMAT_RGB8,
			FileAccess.get_file_as_bytes(dir + "/backdrop.rgb"))
		p["backdrop"] = ImageTexture.create_from_image(img)
	var sky = style.get("sky")
	p["has_gradient"] = not weather_program.sky.is_empty() if weather_program else sky is Dictionary
	p["sun_shape"] = Vector3(0.0, 0.99975, 0.99982)
	if not weather_program and sky is Dictionary:
		for k in ["zenith", "horizon", "ground"]:
			var c := Color.html(sky[k])
			p[k] = Vector3(c.r, c.g, c.b)
	var a := PackedVector4Array()
	var col := PackedVector3Array()
	var lo := PackedVector3Array()
	var hi := PackedVector3Array()
	var slabs := 0
	p["has_field"] = false
	p["field_lighthouse"] = false
	p["ink_has_sdf"] = false
	p["field_time"] = 0.0
	p["light_n"] = 0
	spot_tracks.clear()
	spot_programs.clear()
	volume_time = -INF
	if style.get("lightSdf") is Dictionary:
		p.merge(_sdf_params(dir, style["lightSdf"]), true)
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

func _rf_volume(dir: String, info: Dictionary) -> ImageTexture3D:
	var dims: Array = info["dims"]
	var nx := int(dims[0])
	var ny := int(dims[1])
	var nz := int(dims[2])
	var bytes := FileAccess.get_file_as_bytes(dir + "/" + str(info["file"]))
	var slices: Array[Image] = []
	for z in nz:
		slices.append(Image.create_from_data(nx, ny, false, Image.FORMAT_RF, bytes.slice(z * nx * ny * 4, (z + 1) * nx * ny * 4)))
	var tex := ImageTexture3D.new()
	tex.create(Image.FORMAT_RF, nx, ny, nz, false, slices)
	return tex

func _sdf_params(dir: String, info: Dictionary) -> Dictionary:
	var lo: Array = info["lo"]
	var hi: Array = info["hi"]
	return {
		"ink_has_sdf": true, "ink_sdf": _rf_volume(dir, info),
		"ink_sdf_lo": Vector3(lo[0], lo[1], lo[2]), "ink_sdf_hi": Vector3(hi[0], hi[1], hi[2]),
		"ink_sdf_march": Vector4(info["bias"], info["step"], info["safety"], info["steps"]),
	}

func _field_params(p: Dictionary, dir: String, m: Dictionary) -> void:
	p["has_field"] = true
	p["field_tex"] = _rf_volume(dir, m) if m.has("file") else null
	p["field_lighthouse"] = m.get("profile") == "lighthouse"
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
	var shadow := Vector4.ZERO
	var lights: Array = vl["lights"]
	for i in 4:
		if i < lights.size():
			var L: Dictionary = lights[i]
			shadow[i] = 1.0 if L.get("castsShadow", true) else 0.0
			pos.append(Vector4(L["at"][0], L["at"][1], L["at"][2], L["radius"]))
			col.append(Vector4(L["rgb"][0], L["rgb"][1], L["rgb"][2], L["intensity"]))
			if L.has("dir"):
				sdir.append(Vector4(L["dir"][0], L["dir"][1], L["dir"][2], 1.0))
				scos.append(Vector2(L["innerCos"], L["outerCos"]))
				if L.get("dirTrack") is Array:
					spot_tracks.append([i, PackedFloat32Array(L["dirTrack"])])
				var program = L.get("sweep")
				if program is Dictionary:
					var base: Array = program["base"]
					var s: Array = program["sin"]
					var c: Array = program["cos"]
					spot_programs.append([i, Vector3(base[0], base[1], base[2]),
						Vector3(s[0], s[1], s[2]), Vector3(c[0], c[1], c[2]), float(program["omega"])])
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
	p["light_shadow"] = shadow

func _apply_pixel() -> void:
	# Same art grid as Ink (cli/render.js: W = ceil(w / px), H = ceil(h / px)); floor drops a row at
	# px 3 and 6 and shifts every dither pattern against Ink's backdrop.
	var size := Vector2i(maxi(1, ceili(float(WIN.x) / pixel)), maxi(1, ceili(float(WIN.y) / pixel)))
	if head_pose:
		var output := get_viewport().get_visible_rect().size
		size = Vector2i((output / float(pixel)).ceil()).max(Vector2i.ONE)
	if reel:
		size = reel.grid
	sub.size = size
	if glass_pass:
		glass_pass.viewport.size = size
	if pix_pass:
		pix_pass.viewport.size = size
	post.set_shader_parameter("grid", Vector2(size))

func _pass_host() -> Node:
	# In the director graph these viewports must update before the splat
	# stage that samples them, not on a sibling's previous render.
	return sub if reel else self

func _showreel_step(seconds: float, pose: Dictionary, fx_seconds := 0.0) -> void:
	elapsed = seconds
	reel_performance_seconds = fx_seconds
	user_yaw = deg_to_rad(pose.yaw)
	user_pitch = deg_to_rad(pose.pitch)
	user_zoom = pose.zoom
	user_pan = pose.pan
	_animate_scene()
	if not soft_sorts.is_empty() and (cam.global_transform != sorted_from or _soft_motion_dirty()):
		_sort_soft()

func _showreel_frost(take: int) -> bool:
	return external_fx != null and external_fx.trigger_frost_nova(take)

func _place_camera(t: float) -> void:
	# style.camera is Ink's resolved camera (CameraLens.frame): eye, framed target, fov, ortho size.
	var c: Dictionary = style.get("camera", {})
	var e: Array = c.get("eye", [0, 2, 10])
	var tg: Array = c.get("target", [0, 0, 0])
	var target := Vector3(tg[0], tg[1], tg[2])
	var eye := Vector3(e[0], e[1], e[2])
	var fov := float(c.get("fov", 38.0))
	var track = style.get("cameraTrack")
	if (orbit or still) and gear_lantern:
		eye = gear_lantern.eye(float(style.get("t", 0.0)) + t)
		target = gear_lantern.target
		fov = gear_lantern.fov
	elif (orbit or still) and track is Dictionary:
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
	if user_pitch != 0.0 and not right.is_zero_approx():
		# Clamp before rotating: rejecting an excessive tilt silently made some
		# --views top shots fall back to the authored angle.
		var pitch := asin(off.normalized().y)
		var limit := asin(0.98)
		off = off.rotated(right, clampf(pitch + user_pitch, -limit, limit) - pitch)
	target += user_pan
	if cabinet_rig:
		target += cabinet_rig.camera_kick
	elif renderer == "native" and lab_runtime is InkIdol:
		target += lab_runtime.camera_kick
	eye = target + off * user_zoom
	cam.fov = fov
	cam.far = 500.0
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	if c.get("ortho", false) and renderer == "native":
		# The native splat shader handles a true orthographic projection, like Ink.
		if style.has("wonderSky") and not is_equal_approx(user_zoom, 1.0):
			# Zoom the nominal lens distance, not the fixed orthographic setback.
			var nominal := float(c["size"]) * 0.5 / tan(deg_to_rad(fov) * 0.5)
			eye = target + off + off.normalized() * nominal * (user_zoom - 1.0)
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
	if head_pose:
		# s19's authored lens is orthographic. Match its vertical span on the
		# subject plane with a perspective lens, then shift the eye and frustum.
		var distance := eye.distance_to(target)
		# A little extra headroom keeps the animated fin inside the frame.
		var span := float(c.get("size", 10.8)) * 1.08
		var p := head_pose.view_motion
		var grid := Vector2(sub.size)
		var aspect := grid.aspect()
		var reference := grid
		if wallpaper_tuning.framing == TrackingTuning.FRAMING_FIXED and _wallpaper_reference_grid != Vector2.ZERO:
			reference = _wallpaper_reference_grid
		var aperture := grid / reference
		# Open the frustum rather than magnifying it, unless a smaller window
		# needs to fit the original composition along its shorter axis.
		aperture /= minf(1.0, minf(aperture.x, aperture.y))
		var travel := Vector2(p.x / TrackingTuning.MAX_HORIZONTAL, p.y / TrackingTuning.MAX_VERTICAL).length()
		# Keep a minimum framing margin at extremes, independent of the
		# adjustable motion widening. Both vanish at the calibrated centre.
		var motion_scale := 1.0 + 0.12 * smoothstep(0.55, 1.0, travel) + head_pose.view_widen
		wallpaper_sky_scale = aperture * motion_scale
		span *= motion_scale
		var offset := Vector3(p.x * span * reference.aspect(), p.y * span, -p.z * distance)
		var remaining := distance + offset.z
		cam.position += cam.transform.basis * offset
		cam.keep_aspect = Camera3D.KEEP_HEIGHT
		# Keep the reference plane framed when leaning in, otherwise the tall part
		# of the swim arc can climb out of frame before the horizontal limits.
		var near_height := span * aperture.y * cam.near / remaining
		var frustum_offset := -Vector2(offset.x, offset.y) * cam.near / remaining
		cam.set_frustum(near_height, frustum_offset, cam.near, cam.far)
		# The artwork uses its own sky lens. Share the screen-space shift instead of
		# replacing that lens, so the sky and sun masks agree at every head position.
		wallpaper_sky_ndc_shift = Vector2(frustum_offset.x / aspect, -frustum_offset.y) * (2.0 / near_height)
	if style.has("wonderSky"):
		var basis := cam.global_transform.basis
		var dist := float(c.get("size", 10.0)) * user_zoom * 0.5 / tan(deg_to_rad(fov) * 0.5)
		sky_mat.set_shader_parameter("wonder_eye", target + basis.z * dist)
		sky_mat.set_shader_parameter("wonder_right", basis.x)
		sky_mat.set_shader_parameter("wonder_up", basis.y)
		sky_mat.set_shader_parameter("wonder_back", basis.z)
		if head_pose:
			sky_mat.set_shader_parameter("wallpaper_sky_ndc_shift", wallpaper_sky_ndc_shift)
			sky_mat.set_shader_parameter("wallpaper_sky_scale", wallpaper_sky_scale)
	if garden_water:
		garden_water.sync(cam, sub.size)
	if glass_pass:
		glass_pass.sync(cam, sub.size)
	if glass_resolve and renderer == "native":
		glass_resolve.update(cam, sub.size, _active_bones() if _skinning_enabled() else PackedVector4Array(), _scene_time())
	if pix_pass:
		pix_pass.sync(cam, sub.size)
		post.set_shader_parameter("pix_back", cam.global_transform.basis.z)

## Exported animation clips are finite (--dyn-frames); play them back and forth so the loop never pops.
func _pingpong(count: int) -> int:
	if count <= 1:
		return 0
	var p := maxi(0, floori(elapsed * TICK_HZ + 1e-7)) % (2 * count - 2)
	return p if p < count else 2 * count - 2 - p

## Blended splats have no depth writes, so draw order is instance order: sort far-to-near.
func _sort_soft() -> void:
	var fwd := -cam.global_transform.basis.z
	var cp := cam.global_position
	var t := _scene_time()
	var skeleton := PackedVector4Array()
	if _skinning_enabled():
		skeleton = _active_bones()
	for entry in soft_sorts:
		var pos: PackedVector3Array = entry["pos"]
		var buf: PackedFloat32Array = entry["buf"]
		var is_skin: bool = entry["skinned"]
		var keys: Array[Vector2] = []
		keys.resize(pos.size())
		for k in pos.size():
			var p := pos[k]
			var q := k * 20
			var packed_tag := int(buf[q + 19] + 0.5)
			var tag := packed_tag % 1000
			var kind := tag % 50
			if is_skin and not skeleton.is_empty():
				p = _bone_position(skeleton, int(buf[q + 16]), p).lerp(
					_bone_position(skeleton, int(buf[q + 17]), p), buf[q + 18])
				if kind == 13:
					p = _sway(p, t, 1.0, 1.9, 0.022)
			elif tag < 100 and packed_tag < 8000 and not is_skin:
				var movement := int(buf[q + 16]) - 1
				if movement >= 0 and movement * 4 + 3 < splat_motion.size():
					p = _splat_position(p, movement * 4, kind, t)
			keys[k] = Vector2(-(p - cp).dot(fwd), k)
		keys.sort()
		var out := PackedFloat32Array()
		for key in keys:
			var k := int(key.y) * 20
			out.append_array(buf.slice(k, k + 20))
		(entry["mm"] as MultiMesh).buffer = out
	sorted_from = cam.global_transform
	soft_sort_time = t

func _bone_position(rows: PackedVector4Array, i: int, p: Vector3) -> Vector3:
	var v := Vector4(p.x, p.y, p.z, 1.0)
	return Vector3(rows[i * 3].dot(v), rows[i * 3 + 1].dot(v), rows[i * 3 + 2].dot(v))

func _skinning_enabled() -> bool:
	return moon_court != null or (capture_dir == "" and (frames_out == "" or frame_request.get("posed", false)))

func _active_bones() -> PackedVector4Array:
	if moon_court:
		return moon_court.bone_rows
	if cabinet_rig:
		return cabinet_rig.bone_rows
	return bone_frames[maxi(0, bone_frame)] if not bone_frames.is_empty() else PackedVector4Array()

func _sway(p: Vector3, t: float, phase: float, speed: float, span: float) -> Vector3:
	return p + Vector3(span * sin(t * speed + p.y * 1.3 + p.z * 0.9 + phase),
		span * 0.6 * sin(t * speed * 1.3 + p.x * 1.1 + phase), 0.0)

func _splat_position(p: Vector3, j: int, kind: int, t: float) -> Vector3:
	var phase := splat_motion[j]
	var speed := splat_motion[j + 1]
	var span := splat_motion[j + 2]
	var extra := splat_motion[j + 3]
	var a := t * speed + phase
	match kind:
		5: return p.rotated(Vector3.UP, t * speed)
		6: p.y += sin(a) * span
		8:
			var gain := 0.2 + 0.8 * absf(sin(a))
			p = Vector3(lerpf(span, p.x, gain), p.y + 0.14 * sin(t * speed * 0.31 + phase), lerpf(extra, p.z, gain))
		9:
			var gain := 1.0 + span * sin(a - p.y * extra)
			p = Vector3(p.x * gain, p.y, p.z * gain)
		11: return _sway(p, t, phase, speed, span)
		14:
			var height := maxf(0.0, p.y - extra)
			p += Vector3(span * height * sin(a), 0.0, span * 0.6 * height * sin(t * speed * 0.73 + phase * 1.7))
	return p

func _process(delta: float) -> void:
	if cam == null or frames_out != "":
		return
	if head_pose:
		head_pose.update(delta)
	elapsed += delta
	_animate_scene()
	if not soft_sorts.is_empty() and Engine.get_process_frames() % 2 == 0:
		var t := cam.global_transform
		if t.origin.distance_to(sorted_from.origin) > 0.05 or t.basis.z.dot(sorted_from.basis.z) < 0.9995 or _soft_motion_dirty():
			_sort_soft()

func _soft_motion_dirty() -> bool:
	return _scene_time() != soft_sort_time and (not splat_motion.is_empty() or (capture_dir == "" and (cabinet_rig or not bone_frames.is_empty())))

func _animate_scene() -> void:
	# Captures stay on the exported --t frame (what Ink's reference shows); everything else animates.
	if not dyn_nodes.is_empty() and capture_dir == "":
		var count: int = (dyn_frames[0] as Array).size()
		var f := _pingpong(count)
		if f != dyn_frame:
			dyn_frame = f
			for i in dyn_nodes.size():
				dyn_nodes[i].multimesh.buffer = dyn_frames[i][f]
	var t := _scene_time()
	if cabinet_rig:
		_advance_cabinet(roundi(t * TICK_HZ) if frames_out != "" else floori(t * TICK_HZ + 1e-7))
	if lab_runtime != null and renderer == "native":
		lab_runtime.advance_to_tick(roundi(t * TICK_HZ) if frames_out != "" else floori(t * TICK_HZ + 1e-7))
	_place_camera(elapsed)
	if lab_runtime != null and renderer == "native":
		lab_runtime.update_view(cam)
		if lab_runtime is InkBurn:
			post.set_shader_parameter("burn_dusk", lab_runtime.dusk)
		elif trace_pokes and capture_dir == "" and frames_out == "" and lab_runtime is InkIdol:
			var second := floori(t)
			if second != traced_idol_second:
				traced_idol_second = second
				print("idol ", JSON.stringify(lab_runtime.status()))
	if garden_water:
		garden_water.update(t)
	_update_native_animation(t)
	_update_weather()
	_update_volume()
	_update_stage_program()
	if not splat_motion.is_empty() or not bone_frames.is_empty() or cabinet_rig:
		for mat in media_mats:
			if mat != sky_mat:
				mat.set_shader_parameter("anim_time", t)
	if moving:
		# Particles run on scene time (export --t + elapsed), like the weather track and Ink's frames.
		# Captures stay on the exported frame, like dyn rows and bones.
		(moving.material_override as ShaderMaterial).set_shader_parameter("scene_time", _scene_time())
	if moving and not weather_program and not weather.is_empty():
		# Interpolate the 10 Hz weather track at scene time (export --t + elapsed), looping.
		var data: Array = weather["data"]
		var n := data.size() / 4
		var x := fposmod(_scene_time() * float(weather["hz"]), float(n))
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

func _update_volume() -> void:
	if spot_tracks.is_empty() and spot_programs.is_empty() and not media_params.get("field_lighthouse", false):
		return
	var t := _scene_time()
	if volume_time == t:
		return
	volume_time = t
	var sdir: PackedVector4Array = media_params["spot_dir"]
	for tr in spot_tracks:
		var d: PackedFloat32Array = tr[1]
		@warning_ignore("integer_division")
		var o := posmod(floori(elapsed * TICK_HZ), d.size() / 3) * 3
		sdir[tr[0]] = Vector4(d[o], d[o + 1], d[o + 2], 1.0)
	for program in spot_programs:
		var phase := t * float(program[4])
		var direction: Vector3 = program[1] + program[2] * sin(phase) + program[3] * cos(phase)
		direction = direction.normalized()
		sdir[program[0]] = Vector4(direction.x, direction.y, direction.z, 1.0)
	media_params["spot_dir"] = sdir
	media_params["field_time"] = t
	for mat in media_mats:
		mat.set_shader_parameter("spot_dir", sdir)
		mat.set_shader_parameter("field_time", t)

func _update_native_animation(t: float) -> void:
	if renderer == "native" and style.get("legendaryMotion") is Dictionary:
		var p: Dictionary = style["legendaryMotion"]
		var period := int(p["period"])
		var at := 0 if suppress_fx else posmod(roundi(t * float(p["hz"])), period)
		if at != legendary_tick:
			legendary_tick = at
			var a := TAU * float(at) / period
			var drive := Vector3(sin(a), 0.5 - 0.5 * cos(a), sin(a * 2.0))
			for n in native_nodes:
				(n.material_override as ShaderMaterial).set_shader_parameter("legendary_beat", drive)
	var petal_time := t
	if shrine_seasons and renderer == "native":
		shrine_seasons.tick(t, cam)
		if falling_sakura:
			falling_sakura.set_enabled(shrine_seasons.keeps_spring_petals())
			petal_time = shrine_seasons.spring_time()
	if falling_sakura:
		falling_sakura.tick(petal_time, cam)
	if wonder_sun and renderer == "native":
		var director_minutes := t if reel else -1.0
		if not reel and live_linked_program == "summit_cast":
			director_minutes = float(style.wonderSun.sun.director_path.hero_minute) + 32.0
		wonder_sun.tick(roundi(t*TICK_HZ) if frames_out != "" else floori(t*TICK_HZ + 1e-7), suppress_fx, director_minutes)
	if kiln_performance and renderer == "native":
		kiln_performance.tick(t, cam)
	if moon_court and moon_court.tick(t):
		for mat in media_mats:
			if mat != sky_mat:
				mat.set_shader_parameter("bone_rows", moon_court.bone_rows)
		if garden_water:
			garden_water.update_bones(moon_court.bone_rows)
	if fourth_gate:
		fourth_gate.update(t, cam)
	if gear_lantern:
		gear_lantern.update(t, cam)
	if cabinet_smoke:
		cabinet_smoke.update(t, cam)
	if linked_fx and renderer == "native":
		linked_fx.tick(reel_performance_seconds if reel else elapsed, cam)

func _bind_wonder_sun(colors: Texture2DRD) -> void:
	for n in native_nodes:
		var m := n.material_override as ShaderMaterial
		m.set_shader_parameter("wonder_sun_colors", colors)
		m.set_shader_parameter("wonder_sun_on", true)

func _advance_cabinet(tick: int) -> void:
	if cabinet_rig.advance_to(tick):
		for mat in media_mats:
			if mat != sky_mat:
				mat.set_shader_parameter("bone_rows", cabinet_rig.bone_rows)
		post.set_shader_parameter("cabinet_flash", cabinet_rig.flash)
	if cabinet_smoke:
		cabinet_smoke.advance_to(tick)

func _poke_scene(origin: Vector3, direction: Vector3) -> Variant:
	if lab_runtime != null and renderer == "native":
		var picked: Variant = lab_runtime.poke_ray(origin, direction)
		if trace_pokes:
			var entry := {"tick": floori(_scene_time() * TICK_HZ + 1e-7), "hit": picked}
			if lab_runtime is InkIdol:
				entry["state"] = lab_runtime.status()
			print("poke ", JSON.stringify(entry))
		return picked
	if not cabinet_rig:
		return null
	var hit: Variant = cabinet_rig.poke(origin, direction)
	if hit != null and hit["role"] == "scene" and cabinet_smoke:
		var p: Array = hit["position"]
		cabinet_smoke.burst(Vector3(p[0], float(p[1]) + 0.2, p[2]), 10)
	if trace_pokes:
		var count := cabinet_smoke.count() if cabinet_smoke else 0
		print("poke ", JSON.stringify({"tick": cabinet_rig.tick, "hit": hit, "puffs": count}))
	return hit

func _scene_time() -> float:
	# Lab scenes open at the beginning. Their static sheet can use a later
	# authored time to show the scene after its reveal has actually finished.
	if lab_runtime != null and capture_dir == "" and frames_out == "":
		return elapsed
	return float(style.get("t", 0.0)) + (0.0 if capture_dir != "" else elapsed)

func _update_weather() -> void:
	if not weather_program:
		return
	var t := _scene_time()
	if weather_time == t:
		return
	weather_time = t
	var sky := weather_program.sky
	if not sky.is_empty():
		var overcast := weather_program.overcast(t)
		var keys := ["zenith", "horizon", "ground"]
		var weights := [0.82, 0.68, 0.35]
		for i in 3:
			var rgb: Array = sky[keys[i]]
			var c := Vector3(rgb[0], rgb[1], rgb[2]).lerp(weather_program.overcast_color, overcast * weights[i])
			sky_mat.set_shader_parameter(keys[i], c)
		var sun_dir: Array = sky["sun"]
		var sun_rgb: Array = sky["sunColor"]
		sky_mat.set_shader_parameter("sun_direction", Vector3(sun_dir[0], sun_dir[1], sun_dir[2]))
		sky_mat.set_shader_parameter("sun_color", Vector3(sun_rgb[0], sun_rgb[1], sun_rgb[2]))
		sky_mat.set_shader_parameter("sun_shape", Vector3(float(sky["sunStrength"]) * (1.0 - overcast), sky["sunEdge"], sky["sunCore"]))
	if moving and weather_program.weather_active:
		var v := weather_program.sample(t)
		var m: ShaderMaterial = moving.material_override
		m.set_shader_parameter("rain_gain", minf(1.0, v.x / weather_program.rain_full))
		m.set_shader_parameter("snow_gain", minf(1.0, v.y / weather_program.snow_full))
		m.set_shader_parameter("wind", Vector2(v.z, v.w))
		if weather_program.wind_steps > 0:
			var flight := weather_program.history(t, v)
			m.set_shader_parameter("flight_wind", flight)
			if rain_ripple and not rain_materials.is_empty():
				var footprint := 2.0 * cam.global_position.distance_to(look_target) * tan(deg_to_rad(cam.fov) * 0.5) / sub.size.y
				rain_ripple.update(t, weather_program, flight, footprint, rain_materials)

func _unhandled_input(e: InputEvent) -> void:
	if external_fx and external_fx.handle_key(e):
		get_viewport().set_input_as_handled()
		return
	if e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_LEFT and (cabinet_rig or lab_runtime != null and renderer == "native") and frames_out == "" and capture_dir == "":
			if e.pressed:
				tap_active = true
				tap_dragged = false
				tap_start = e.position
			elif tap_active:
				tap_active = false
				if not tap_dragged and tap_start.distance_squared_to(e.position) < 16.0:
					var p: Vector2 = e.position * Vector2(sub.size) / get_viewport().get_visible_rect().size
					_poke_scene(cam.project_ray_origin(p), cam.project_ray_normal(p))
		elif e.pressed and e.button_index == MOUSE_BUTTON_WHEEL_UP:
			user_zoom = maxf(user_zoom / 1.1, 0.15)
		elif e.pressed and e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			user_zoom = minf(user_zoom * 1.1, 6.0)
		return
	if e is InputEventMouseMotion:
		if e.button_mask & MOUSE_BUTTON_MASK_LEFT:
			var drag: Vector2 = e.relative
			if tap_active and not tap_dragged:
				drag = e.position - tap_start
				if drag.length_squared() < 16.0:
					return
				tap_dragged = true
			orbit = false # hand the camera to the user; O resumes the animation
			user_yaw -= drag.x * 0.008
			user_pitch = clampf(user_pitch - drag.y * 0.008, -1.4, 1.4)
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
	if DirAccess.make_dir_recursive_absolute(capture_dir) != OK:
		push_error("Cannot create capture directory: " + capture_dir)
		get_tree().quit(2)
		return
	label.visible = false
	var novel_views := OS.get_cmdline_user_args().has("--views")
	var shots: Array[Dictionary] = []
	for i in scenes.size():
		_show(i)
		for f in 20:
			await RenderingServer.frame_post_draw
		if not _save_capture(scenes[i]):
			return
		post.set_shader_parameter("enabled", false)
		for f in 3:
			await RenderingServer.frame_post_draw
		if not _save_capture(scenes[i] + "-raw"):
			return
		post.set_shader_parameter("enabled", true)
		if novel_views:
			# Novel views: how the authored-for-one-camera scene holds up from the side, back and above.
			for v in [[PI * 0.5, 0.0, "side"], [PI, 0.0, "back"], [0.0, 0.9, "top"]]:
				user_yaw = v[0]
				user_pitch = v[1]
				# Leave room around the entire cutaway in the orthographic top view.
				if v[2] == "top" and style.has("wonderSun"):
					user_zoom = 1.47 if style.get("id") == "kukulcan" else 1.18
				elif v[2] == "side" and style.has("legendaryMotion"):
					# Side elevation of a tall object spans more of the
					# image than its hero, especially the guardian's horn.
					user_zoom = 1.13
				else:
					user_zoom = 1.0
				for f in 6:
					await RenderingServer.frame_post_draw
				var stem := "%s-%s" % [scenes[i], v[2]]
				if not _save_capture(stem):
					return
				shots.append({"stem": stem, "scene": scenes[i], "source": style.get("id"), "input": style.get("source"),
					"seed": style.get("seed"), "tick": roundi(_scene_time() * TICK_HZ), "camera": _camera_record()})
			user_yaw = 0.0
			user_pitch = 0.0
			user_zoom = 1.0
	if novel_views:
		var manifest := FileAccess.open(capture_dir.path_join("views.json"), FileAccess.WRITE)
		if manifest == null:
			push_error("Cannot save novel-view manifest")
			get_tree().quit(2)
			return
		manifest.store_string(JSON.stringify({"version": 1, "hz": TICK_HZ, "width": WIN.x, "height": WIN.y,
			"renderer": renderer, "views": shots}, "  ") + "\n")
		manifest.close()
	get_tree().quit()

func _exit_tree() -> void:
	_clear_stage_program()
	# The active scene can own a local RenderingDevice. Release it before Godot
	# shuts down the rendering server, as when switching scenes in the browser.
	if lab_runtime != null:
		lab_runtime.clear()
		lab_runtime = null
	if glass_resolve:
		glass_resolve.close()
	if wonder_sun:
		wonder_sun.close()
		wonder_sun = null
	if moon_court:
		if garden_water:
			garden_water.clear()
			garden_water = null
		moon_court.clear()
		moon_court = null

func _save_capture(stem: String) -> bool:
	if get_viewport().get_texture().get_image().save_png(capture_dir.path_join(stem + ".png")) == OK:
		return true
	push_error("Cannot save capture: " + stem)
	get_tree().quit(2)
	return false

func _camera_record() -> Dictionary:
	var ep := cam.global_position
	var up := cam.global_transform.basis.y
	return {"eye": [ep.x, ep.y, ep.z], "target": [look_target.x, look_target.y, look_target.z],
		"up": [up.x, up.y, up.z], "fov": cam.fov, "ortho": cam.projection == Camera3D.PROJECTION_ORTHOGONAL,
		"size": cam.size}

## Capture independently evaluated Godot frames on Ink's schedule, not Ink's camera poses.
func _capture_frames() -> void:
	var scene_idx := scenes.find(str(frame_request.get("scene", "")))
	if scene_idx < 0 or frame_request["frames"].is_empty() or frame_request.get("width") != WIN.x or frame_request.get("height") != WIN.y:
		push_error("Frame manifest scene, ticks or viewport size do not match this project")
		get_tree().quit(2)
		return
	_show(scene_idx)
	var seeds_match: bool = style.get("seed") == frame_request.get("seed")
	if not seeds_match or style.get("id") != frame_request.get("source"):
		push_error("Frame manifest source or seed does not match the imported scene")
		get_tree().quit(2)
		return
	var events: Variant = frame_request.get("events", [])
	if not events is Array or not _valid_pokes(events):
		push_error("Invalid poke replay. Expected sorted integer ticks and finite unit rays.")
		get_tree().quit(2)
		return
	if not events.is_empty() and not cabinet_rig and lab_runtime == null:
		push_error("This scene runtime does not implement poke replay yet")
		get_tree().quit(2)
		return
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(frames_out)) != OK:
		push_error("Cannot create frame output directory: " + frames_out)
		get_tree().quit(2)
		return
	var manifest_path := frames_out.path_join("manifest.json")
	if FileAccess.file_exists(manifest_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(manifest_path))
	label.visible = false
	var output: Dictionary = frame_request.duplicate()
	output["frames"] = []
	output["renderer"] = renderer
	output["hits"] = []
	var previous_tick := -1
	var next_event := 0
	for request in frame_request["frames"]:
		var at = request.get("tick", -1)
		if not (at is float or at is int) or at != floorf(at) or int(at) <= previous_tick:
			push_error("Frame manifest ticks must be increasing nonnegative integers")
			get_tree().quit(2)
			return
		previous_tick = int(at)
		while next_event < events.size() and int(events[next_event]["tick"]) <= previous_tick:
			var event: Dictionary = events[next_event]
			var event_tick := int(event["tick"])
			if cabinet_rig:
				_advance_cabinet(event_tick)
			elif lab_runtime != null:
				lab_runtime.advance_to_tick(event_tick)
			var o: Array = event["origin"]
			var d: Array = event["direction"]
			var hit: Variant = _poke_scene(Vector3(o[0], o[1], o[2]), Vector3(d[0], d[1], d[2]))
			if hit != null:
				hit.erase("role")
			var captured_event := {"event": next_event, "tick": event_tick, "hit": hit}
			if lab_runtime is InkIdol:
				captured_event["state"] = lab_runtime.status()
			output["hits"].append(captured_event)
			next_event += 1
		elapsed = previous_tick / TICK_HZ - float(style.get("t", 0.0))
		_animate_scene()
		if not soft_sorts.is_empty() and (cam.global_transform != sorted_from or _soft_motion_dirty()):
			_sort_soft()
		await RenderingServer.frame_post_draw
		# The optical resolve reads a rendered mirror texture. The first draw
		# of a new C01 viewport allocates it, so record the settled first tick.
		if (moon_court or wonder_sun) and output["frames"].is_empty():
			await RenderingServer.frame_post_draw
		var file := "f%04d.png" % output["frames"].size()
		var img := get_viewport().get_texture().get_image()
		if img == null or img.save_png(frames_out.path_join(file)) != OK:
			push_error("Cannot save Godot frame " + file)
			get_tree().quit(2)
			return
		var captured_frame := {"tick": previous_tick, "file": file, "camera": _camera_record()}
		if lab_runtime is InkIdol:
			captured_frame["state"] = lab_runtime.status()
		output["frames"].append(captured_frame)
	if next_event < events.size():
		push_error("Poke replay ends after the final capture tick")
		get_tree().quit(2)
		return
	var manifest := FileAccess.open(manifest_path, FileAccess.WRITE)
	if manifest == null:
		push_error("Cannot save Godot frame manifest")
		get_tree().quit(2)
		return
	manifest.store_string(JSON.stringify(output, "  ") + "\n")
	manifest.close()
	print("captured ", output["frames"].size(), " frames for ", scenes[scene_idx], " → ", frames_out)
	get_tree().quit()

func _valid_pokes(events: Array) -> bool:
	var previous := -1
	for e in events:
		if not e is Dictionary:
			return false
		var at = e.get("tick", -1)
		if not (at is int or at is float) or not is_finite(at) or int(at) != at or at < 0 or at < previous:
			return false
		previous = int(at)
		for key in ["origin", "direction"]:
			var xyz = e.get(key)
			if not xyz is Array or xyz.size() != 3:
				return false
			for value in xyz:
				if not (value is int or value is float) or not is_finite(value):
					return false
		var d: Array = e["direction"]
		if absf(Vector3(d[0], d[1], d[2]).length() - 1.0) > 1e-5:
			return false
	return true

## --tour [seconds]: orbit through every scene once, then quit (pair with --write-movie).
func _tour() -> void:
	for i in scenes.size():
		_show(i)
		await get_tree().create_timer(tour_seconds).timeout
	get_tree().quit()

## --bench <file.json>: GPU/CPU render time of the splat SubViewport per scene (authored camera).
func _bench() -> void:
	var rid := sub.get_viewport_rid()
	var window_rid := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	RenderingServer.viewport_set_measure_render_time(window_rid, true)
	var report := {}
	for i in scenes.size():
		_show(i)
		var aux := {}
		if renderer == "native" and glass_pass:
			aux["glass"] = glass_pass.viewport.get_viewport_rid()
		if renderer == "native" and pix_pass:
			aux["pix"] = pix_pass.viewport.get_viewport_rid()
		if renderer == "native" and garden_water:
			for p in garden_water.pass_nodes.size():
				aux["reflection%d" % p] = garden_water.pass_nodes[p].get_viewport_rid()
		var auxiliary_gpu := {}
		for pass_name: String in aux:
			RenderingServer.viewport_set_measure_render_time(aux[pass_name], true)
			auxiliary_gpu[pass_name] = 0.0
		for f in 30:
			await RenderingServer.frame_post_draw
		var frost_bench: bool = force_fx and style.get("id", "") == "fx-courtyard" and external_fx != null
		if frost_bench and not suppress_fx:
			external_fx.trigger_frost_nova(0)
		if lab_runtime != null:
			while _scene_time() < 2.0:
				await RenderingServer.frame_post_draw
		var gpu := 0.0
		var cpu := 0.0
		var window_gpu := 0.0
		var full_loop: bool = wonder_sun != null or style.get("kilnPerformance", false) == true or live_linked_program != "" or live_stage_program != "" or frost_bench
		var cycle_seconds := ShrineSeasons.PERIOD if style.get("shrineSeasons", false) == true else 8.0
		if live_linked_program != "":
			cycle_seconds = float(LinkedFxRuntime.FRAMES[live_linked_program]) / 60.0
		elif live_stage_program != "":
			cycle_seconds = float(StagePrograms.PROFILES[live_stage_program]["frames"]) / ShowreelDirector.FPS
		var minimum_frames := 900 if moon_court or full_loop else (480 if lab_runtime != null else 120)
		var wall_samples := PackedFloat64Array()
		var first_scene_time := _scene_time()
		var first_us := Time.get_ticks_usec()
		var last_us := first_us
		while wall_samples.size() < minimum_frames or (full_loop and _scene_time() - first_scene_time < cycle_seconds):
			await RenderingServer.frame_post_draw
			var now_us := Time.get_ticks_usec()
			wall_samples.append((now_us - last_us) / 1000.0)
			last_us = now_us
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(rid)
			cpu += RenderingServer.viewport_get_measured_render_time_cpu(rid)
			window_gpu += RenderingServer.viewport_get_measured_render_time_gpu(window_rid)
			for pass_name: String in aux:
				auxiliary_gpu[pass_name] += RenderingServer.viewport_get_measured_render_time_gpu(aux[pass_name])
		var frames := wall_samples.size()
		var frame_wall_ms := (last_us - first_us) / (1000.0 * frames)
		wall_samples.sort()
		var display_size := get_viewport().get_visible_rect().size
		for pass_name: String in aux:
			auxiliary_gpu[pass_name] = snappedf(auxiliary_gpu[pass_name] / frames, 0.001)
		var sort_us := Time.get_ticks_usec()
		_sort_soft()
		sort_us = Time.get_ticks_usec() - sort_us
		report[scenes[i]] = {"name": style.get("name"), "splats": style.get("count"),
			"soft_sort_ms": snappedf(sort_us / 1000.0, 0.01) if not soft_sorts.is_empty() else 0.0,
			"moving": (style.get("motion") as Dictionary).get("count", 0) if style.get("motion") is Dictionary else 0,
			"gpu_ms": snappedf(gpu / frames, 0.001), "cpu_ms": snappedf(cpu / frames, 0.001),
			"window_gpu_ms": snappedf(window_gpu / frames, 0.001), "aux_gpu_ms": auxiliary_gpu,
			"frame_wall_ms": snappedf(frame_wall_ms, 0.001),
			"p95_ms": wall_samples[ceili(0.95 * frames) - 1],
			"fps": 1000.0 / frame_wall_ms, "timed_frames": frames,
			"window": [int(display_size.x), int(display_size.y)],
			"scene_seconds": [first_scene_time, _scene_time()],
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
