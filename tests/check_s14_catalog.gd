extends SceneTree
## Forward+ catalog acceptance. A standalone pinned 2D instance provides each
## reference, and the target is the real native s14 browser and Ink post pass.
## Use --fixed-fps 30 -- --only s14 --still --fx-check-out <abs dir>.

const EFFECTS := preload("res://addons/pixelfx_particles/fx/registry.gd").EFFECTS
const BROWSER := preload("res://main.tscn")
const ACTS := "res://addons/pixelfx_particles/actor/acts/"
const HZ := 30.0

var _browser: Node
var _stage: Node
var _bare: Image
var _out: String
var _keep_images := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless" or EFFECTS.size() != 244:
		_fail("The catalog requires Forward+ rendering and the fixed 244-entry inventory")
		return
	var args := OS.get_cmdline_user_args()
	var out_arg := args.find("--fx-check-out")
	if out_arg < 0 or out_arg + 1 >= args.size():
		_fail("Supply --fx-check-out <absolute directory>")
		return
	_out = args[out_arg + 1]
	_keep_images = args.has("--fx-check-images")
	if not _out.is_absolute_path() or DirAccess.make_dir_recursive_absolute(_out) != OK:
		_fail("Could not create FX evidence output " + _out)
		return
	var ids := PackedStringArray(EFFECTS.keys())
	var ids_arg := args.find("--fx-cases")
	if ids_arg >= 0 and ids_arg + 1 < args.size():
		ids = args[ids_arg + 1].split(",", false)
	_browser = BROWSER.instantiate()
	root.add_child(_browser)
	if not is_instance_valid(_browser.external_fx) or _browser.renderer != "native":
		_fail("Generate s14 and run with --only s14 --still")
		return
	_browser.label.hide()
	_stage = _browser.external_fx
	_stage.set_enabled(false)
	await _draw(4)
	_bare = _image(root)
	if _keep_images:
		_bare.save_png(_out.path_join("courtyard-off.png"))

	var rows: Array = []
	var ledger := FileAccess.open(_out.path_join("cases.jsonl"), FileAccess.WRITE)
	var bad := 0
	for id: String in ids:
		if not EFFECTS.has(id):
			_fail("Unknown effect " + id)
			return
		var modes := [false]
		if args.has("--fx-check-acts") and EFFECTS[id].act:
			modes.append(true)
		if args.has("--fx-check-acts-only"):
			modes = [true] if EFFECTS[id].act else []
		for acted: bool in modes:
			var result := await _case(id, acted)
			rows.append(result)
			bad += int(not result.pass)
			var line := JSON.stringify(result)
			ledger.store_line(line)
			ledger.flush()
			print(line)
	var report := FileAccess.open(_out.path_join("report.json"), FileAccess.WRITE)
	report.store_line(JSON.stringify({"tested": rows.size(), "failed": bad, "effects": rows}, "  "))
	print("Catalog cases %d, failed %d" % [rows.size(), bad])
	quit(1 if bad or rows.is_empty() else 0)


func _case(id: String, acted: bool) -> Dictionary:
	var row := {"id": id, "act": acted, "pass": false, "errors": []}
	# Both start from the same fixed process tick, but each instance simulates
	# independently. No source frames enter project rendering.
	await process_frame
	var reference := _reference(id, acted)
	_stage.set_enabled(false)
	if not _stage.select_catalog(id, acted):
		row.errors.append("selection")
		reference.queue_free()
		return row
	_stage.set_enabled(true)
	var plate: Node = _stage.catalog_plate()
	if not is_instance_valid(plate) or not plate.is_playing():
		row.errors.append("not playing")
		reference.queue_free()
		return row
	var original := reference.get_child(0)
	original.set("speed", 1.0)
	original.call("play")
	var duration := float(plate.seconds)
	var total := maxi(1, ceili(duration * HZ))
	row.seconds = duration
	row.loop = plate.loop
	var samples := {1: true, 2: true, 3: true}
	for phase: float in [0.06, 0.13, 0.23, 0.36, 0.50, 0.64, 0.77, 0.89, 0.95]:
		samples[maxi(1, floori(phase * total))] = true
	var largest_raw_mean := 0.0
	var frame_count := 0
	var exact := 0
	var raw_samples := {}
	var actual_samples := {}
	var view_changes := 0
	var light_frames := 0
	var best_scene: Image
	var best_ref: Image
	var best_layer: Image
	var best_coverage: Image
	var best_strength := -1.0
	for frame in range(1, total + 4):
		await RenderingServer.frame_post_draw
		if frame not in samples or not plate.is_playing():
			continue
		var expected := _image(reference)
		var layer := _image(plate.source_canvas)
		var coverage := _image(plate.coverage_canvas)
		var actual := _image(root)
		var raw_bytes := layer.get_data()
		var expected_bytes := expected.get_data()
		var visible_bytes := actual.get_data()
		var raw_exact := raw_bytes == expected_bytes
		exact += int(raw_exact)
		frame_count += 1
		if not raw_exact:
			var m := layer.compute_image_metrics(expected, false)
			largest_raw_mean = maxf(largest_raw_mean, m.mean)
		raw_samples[hash(expected_bytes)] = true
		actual_samples[hash(visible_bytes)] = true
		light_frames += int(raw_bytes != coverage.get_data())
		if visible_bytes != _bare.get_data():
			view_changes += 1
			if _keep_images:
				var strength: float = actual.compute_image_metrics(_bare, false).mean
				if strength > best_strength:
					best_strength = strength
					best_scene = actual
					best_ref = expected
					best_layer = layer
					best_coverage = coverage
	row.raw_frames = frame_count
	row.exact_raw = exact
	row.max_raw_mean_error = largest_raw_mean
	row.source_states = raw_samples.size()
	row.courtyard_states = actual_samples.size()
	row.courtyard_visible_frames = view_changes
	row.frames_with_local_light = light_frames
	if frame_count == 0 or largest_raw_mean > 0.20:
		row.errors.append("standalone source and embedded source pixels differ")
	if view_changes == 0:
		row.errors.append("effect never visible in the actual native courtyard")
	if raw_samples.size() > 1 and actual_samples.size() <= 1:
		row.errors.append("source animates but the courtyard projection does not change")
	var lifecycle_ok := true
	if plate.loop:
		lifecycle_ok = plate.is_playing() and plate.finished_count == 0
		_stage.catalog_stop()
		await _draw(13)
	lifecycle_ok = lifecycle_ok and not plate.is_playing() and plate.finished_count == 1
	row.lifecycle = lifecycle_ok
	if not lifecycle_ok:
		row.errors.append("wrong end or loop stop behavior")
	var space := InputEventKey.new()
	space.keycode = KEY_SPACE
	space.pressed = true
	var replay_ok: bool = _stage.handle_key(space) and _stage.catalog_plate().is_playing()
	var replay_started_at: float = _stage.catalog_plate().effect.get("t")
	row.replay = replay_ok and is_zero_approx(replay_started_at)
	if not row.replay:
		row.errors.append("Space did not restart from t=0")
	_stage.set_enabled(false)
	reference.queue_free()
	await _draw(3)
	row.restored_bare = _bare.get_data() == _image(root).get_data()
	if not row.restored_bare:
		row.errors.append("FX-off did not restore s14")
	if is_instance_valid(best_scene):
		var dir := _out.path_join(id) + ("/act" if acted else "")
		DirAccess.make_dir_recursive_absolute(dir)
		best_scene.save_png(dir.path_join("courtyard.png"))
		best_ref.save_png(dir.path_join("standalone.png"))
		best_layer.save_png(dir.path_join("embedded.png"))
		best_coverage.save_png(dir.path_join("coverage.png"))
	row.pass = row.errors.is_empty()
	return row


func _reference(id: String, acted: bool) -> SubViewport:
	var entry: Dictionary = EFFECTS[id]
	var view := SubViewport.new()
	var origin := Vector2(entry.origin[0], entry.origin[1])
	var effect: Node2D
	view.size = Vector2i(entry.size[0], entry.size[1])
	if acted:
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ACTS + id.replace("/", "-") + "/act.json"))
		view.size = Vector2i(data.w, data.h)
		origin = Vector2(data.pivot[0], data.pivot[1])
		var act := PfxAct.new()
		act.effect_id = id
		effect = act
	else:
		effect = load(entry.path).instantiate()
	effect.position = origin
	effect.set("autoplay", false)
	effect.set("speed", 0.0)
	effect.set("sound", false)
	view.world_2d = World2D.new()
	view.disable_3d = true
	view.transparent_bg = true
	view.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	view.snap_2d_transforms_to_pixel = true
	view.snap_2d_vertices_to_pixel = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.add_child(effect)
	root.add_child(view)
	return view


func _image(viewport: Viewport) -> Image:
	var image := viewport.get_texture().get_image()
	image.convert(Image.FORMAT_RGBA8)
	return image


func _draw(frames: int) -> void:
	for i in frames:
		await RenderingServer.frame_post_draw


func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)
