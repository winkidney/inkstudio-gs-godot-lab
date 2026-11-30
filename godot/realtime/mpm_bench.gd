extends SceneTree
## Compare the native C++ and Compute implementations on the same authored Stuff fixture.

const WINDOW := Vector2i(900, 620)
const STRIDE := 20
var stage: SubViewport
var camera: Camera3D
var base := PackedFloat32Array()
var base_ids := PackedInt32Array()
var row_ids := PackedInt32Array()
var layers: Array[Dictionary] = []

func _initialize() -> void:
	_run.call_deferred()

func _xyz(v: Array) -> Vector3:
	return Vector3(v[0], v[1], v[2])

func _read(folder: String, name: String) -> PackedFloat32Array:
	return FileAccess.get_file_as_bytes(folder.path_join(name)).to_float32_array()

func _display(fixture: Dictionary, rest: PackedFloat32Array) -> void:
	root.size = WINDOW
	RenderingServer.global_shader_parameter_set("ink_srgb_space", true)
	var px := int(fixture["pixel"])
	stage = SubViewport.new()
	stage.size = Vector2i(ceili(float(WINDOW.x) / px), ceili(float(WINDOW.y) / px))
	stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(stage)
	camera = Camera3D.new()
	stage.add_child(camera)
	var shot: Dictionary = fixture["camera"]
	camera.fov = shot["fov"]
	camera.near = .05
	camera.far = 500
	camera.position = _xyz(shot["eye"])
	camera.look_at(_xyz(shot["target"]), _xyz(shot["up"]))
	camera.make_current()
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_SKY
	env.environment.sky = Sky.new()
	var sky := ShaderMaterial.new()
	sky.shader = load("res://ink_sky.gdshader")
	sky.set_shader_parameter("bg", _xyz(fixture["bg"]) / 255.0)
	env.environment.sky.sky_material = sky
	stage.add_child(env)
	for group in _make_groups(base):
		_render_rows(group, base)
	layers = _make_groups(rest)
	for group in layers:
		_render_rows(group, rest)
	var view := TextureRect.new()
	view.texture = stage.get_texture()
	view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var post := ShaderMaterial.new()
	post.shader = load("res://pixel_post.gdshader")
	var palette := PackedVector3Array()
	for c in fixture["palette"]:
		var p := int(c)
		palette.append(Vector3((p >> 16) & 255, (p >> 8) & 255, p & 255) / 255.0)
	post.set_shader_parameter("pal_n", palette.size())
	palette.resize(64)
	post.set_shader_parameter("pal", palette)
	post.set_shader_parameter("dither", fixture["dither"])
	post.set_shader_parameter("grid", Vector2(stage.size))
	view.material = post
	root.add_child(view)

func _make_groups(rows: PackedFloat32Array) -> Array[Dictionary]:
	var ids: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array()]
	@warning_ignore("integer_division")
	for i in rows.size() / STRIDE:
		ids[0 if rows[i * STRIDE + 15] >= .25 else 1].append(i)
	var out: Array[Dictionary] = []
	for g in 2:
		if ids[g].is_empty():
			continue
		var mm := MultiMesh.new()
		mm.mesh = QuadMesh.new()
		(mm.mesh as QuadMesh).size = Vector2.ONE
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.instance_count = ids[g].size()
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.custom_aabb = AABB(Vector3(-100, -100, -100), Vector3(200, 200, 200))
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := ShaderMaterial.new()
		mat.shader = load("res://ink_splat_solid.gdshader" if g == 0 else "res://ink_splat_soft.gdshader")
		mmi.material_override = mat
		stage.add_child(mmi)
		out.append({"ids": ids[g], "mm": mm, "soft": g != 0, "whole": ids.size() > 0 and ids[g].size() * STRIDE == rows.size()})
	return out

func _render_rows(group: Dictionary, rows: PackedFloat32Array) -> void:
	if group["whole"] and not group["soft"]:
		group["mm"].buffer = rows
		return
	var ids: PackedInt32Array = group["ids"]
	if group["soft"]:
		var axis := camera.global_transform.basis.z
		var depth_order := Array(ids)
		depth_order.sort_custom(func(a: int, b: int) -> bool:
			var x := a * STRIDE
			var y := b * STRIDE
			return axis.dot(Vector3(rows[x + 3], rows[x + 7], rows[x + 11])) < axis.dot(Vector3(rows[y + 3], rows[y + 7], rows[y + 11])))
		ids = PackedInt32Array(depth_order)
	var buf := PackedFloat32Array()
	buf.resize(ids.size() * STRIDE)
	for i in ids.size():
		var offset := ids[i] * STRIDE
		for f in STRIDE:
			buf[i * STRIDE + f] = rows[offset + f]
	group["mm"].buffer = buf

func _pick(origin: Vector3, direction: Vector3, moving: PackedFloat32Array) -> Dictionary:
	var best := INF
	var id := -1
	for set_index in 2:
		var rows := base if set_index == 0 else moving
		var ids := base_ids if set_index == 0 else row_ids
		for i in ids.size():
			var q := i * STRIDE
			if rows[q + 15] < .25 or rows[q + 7] < -50:
				continue
			var v := Vector3(rows[q + 3], rows[q + 7], rows[q + 11]) - origin
			var t := v.dot(direction)
			if t > 0.0 and (t < best or (t == best and ids[i] < id)) and (v - t * direction).length_squared() < .16 * .16:
				best = t
				id = ids[i]
	return {"row": id, "position": origin + best * direction if id >= 0 else Vector3.ZERO}

func _errors(a: PackedFloat32Array, b: PackedFloat32Array) -> Dictionary:
	var peak := 0.0
	var sq := 0.0
	var cov := 0.0
	var deleted := 0
	var rgb := 0.0
	var finite := true
	var count := 0
	for o in range(0, a.size(), STRIDE):
		var ga := a[o + 15] > 0
		var rb := b[o + 15] > 0
		if ga != rb:
			deleted += 1
		if not ga or not rb:
			continue
		var error := Vector3(a[o + 3] - b[o + 3], a[o + 7] - b[o + 7], a[o + 11] - b[o + 11]).length()
		finite = finite and is_finite(error)
		peak = maxf(peak, error)
		sq += error * error
		count += 1
		for k in [0, 1, 2, 4, 5, 6, 8, 9, 10]:
			finite = finite and is_finite(a[o + k])
			cov = maxf(cov, absf(a[o + k] - b[o + k]))
		for k in [12, 13, 14, 15]:
			rgb = maxf(rgb, absf(a[o + k] - b[o + k]))
	return {"position_max": peak, "position_rms": sqrt(sq / maxi(1, count)), "covariance_max": cov,
		"rgba_max": rgb, "visibility_mismatches": deleted, "finite": finite}

func _run() -> void:
	var argv := OS.get_cmdline_user_args()
	if argv.size() != 3 or argv[0] not in ["cpu", "compute"] or DisplayServer.get_name() == "headless":
		push_error("usage (Forward+ display): --script realtime/mpm_bench.gd -- <cpu|compute> <fixture-dir> <report.json>")
		quit(2)
		return
	var folder := argv[1]
	var fixture = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("fixture.json")))
	if not fixture is Dictionary or fixture.get("version") != 1 or fixture.get("scene") != "stuff":
		push_error("Expected an authored Stuff fixture from tools/ink-mpm-fixture.cjs")
		quit(2)
		return
	var solver_script: Script = load("res://realtime/mpm_%s.gd" % argv[0])
	if not solver_script or not solver_script.can_instantiate():
		quit(2)
		return
	var solver = solver_script.new()
	var rest := _read(folder, "rest.f32")
	var kinds := FileAccess.get_file_as_bytes(folder.path_join("matter.i32")).to_int32_array()
	base = _read(folder, "background.f32")
	base_ids = FileAccess.get_file_as_bytes(folder.path_join("background-ids.i32")).to_int32_array()
	row_ids = FileAccess.get_file_as_bytes(folder.path_join("row-ids.i32")).to_int32_array()
	if rest.size() != row_ids.size() * STRIDE or rest.size() != kinds.size() * STRIDE or base.size() != base_ids.size() * STRIDE:
		push_error("Fixture row and ID spans do not match")
		quit(2)
		return
	solver.configure(rest, kinds, _read(folder, "grid.f32"))
	if (solver.has_method("is_available") and not solver.is_available()) or (solver.has_method("is_ready") and not solver.is_ready()):
		push_error("Requested solver backend is unavailable")
		quit(2)
		return
	_display(fixture, rest)
	var sub_rid := stage.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(sub_rid, true)
	for _i in 24:
		await RenderingServer.frame_post_draw
	var event = fixture.get("event")
	var hit := {}
	var samples := PackedFloat64Array()
	var checks := {}
	var gpu_sum := 0.0
	var correct := true
	for item in fixture["ticks"]:
		var tick := int(item["tick"])
		var start := Time.get_ticks_usec()
		solver.step_tick(_xyz(item["center"]), _xyz(item["velocity"]))
		var rows: PackedFloat32Array = solver.read_rows()
		if rows.size() != rest.size():
			push_error("Solver returned an invalid row span")
			quit(2)
			return
		if event is Dictionary and tick == int(event["tick"]):
			hit = _pick(_xyz(event["origin"]), _xyz(event["direction"]), rows)
			var picked: Vector3 = hit["position"]
			var affected: int = solver.poke(picked, _xyz(event["direction"])) if hit["row"] >= 0 else 0
			hit["position_error"] = picked.distance_to(_xyz(event["position"]))
			hit["position"] = [picked.x, picked.y, picked.z]
			hit["affected"] = affected
			correct = hit["row"] == int(event["row"]) and affected == int(event["removed"]) and hit["position_error"] < .025
			rows = solver.read_rows()
		for group in layers:
			_render_rows(group, rows)
		await RenderingServer.frame_post_draw
		if tick >= 12:
			samples.append((Time.get_ticks_usec() - start) / 1000.0)
			gpu_sum += RenderingServer.viewport_get_measured_render_time_gpu(sub_rid)
		if item.has("expected"):
			var expected := _read(folder, item["expected"])
			if rows.size() != expected.size():
				push_error("Reference checkpoint has an invalid row span")
				quit(2)
				return
			var err := _errors(rows, expected)
			checks[str(tick)] = err
			correct = correct and err["finite"] and err["position_max"] < .025 and err["covariance_max"] < .002 and err["rgba_max"] < .0001 and err["visibility_mismatches"] == 0
	if solver.has_method("close"):
		solver.close()
	samples.sort()
	var size := samples.size()
	var report := {"backend": argv[0], "device": RenderingServer.get_video_adapter_name(), "seed": fixture["seed"],
		"ticks": fixture["ticks"].size(), "frames_timed": size, "rows": row_ids.size(), "background_rows": base_ids.size(),
		"correct": correct, "checkpoints": checks, "hit": hit, "p50_ms": samples[ceili(size * .50) - 1],
		"p95_ms": samples[ceili(size * .95) - 1], "p99_ms": samples[ceili(size * .99) - 1],
		"mean_splat_gpu_ms": gpu_sum / size, "samples_ms": samples}
	var f := FileAccess.open(argv[2], FileAccess.WRITE)
	if not f:
		push_error("Cannot save bench report")
		quit(2)
		return
	f.store_string(JSON.stringify(report, "  ") + "\n")
	f.close()
	root.get_texture().get_image().save_png(argv[2].get_basename() + ".png")
	print("%s: p50 %.3f ms, p95 %.3f ms, correct=%s" % [argv[0], report["p50_ms"], report["p95_ms"], correct])
	quit(0 if correct else 1)
