extends SceneTree
## Run under Wayland with --resolution 1280x720 in a larger display, and pass --wallpaper --wallpaper-debug.

const FRAME := 2.25
const TrackingDebug := preload("res://wallpaper/tracking_debug.gd")
var _failures := 0
var _output := OS.get_environment("INK_WALLPAPER_TEST_IMAGES")


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, detail: String) -> void:
	if not ok:
		_failures += 1
		print("FAIL: ", detail)


func _draw(app: Node) -> void:
	for i in 8:
		app.call("_animate_scene")
		await RenderingServer.frame_post_draw


func _save_image(name: String) -> void:
	if not _output.is_empty():
		var image := root.get_texture().get_image()
		_check(image != null and image.save_png(_output.path_join(name + ".png")) == OK, "capture " + name)


func _subject_size(app: Node) -> Vector2:
	# Measure two fixed 3D points on the subject plane in output pixels,
	# not the changing silhouette of a whale swimming between frames.
	var camera: Camera3D = app.get("cam")
	var centre: Vector3 = app.get("look_target")
	var radius := camera.global_basis * Vector3(2.5, 2.5, 0.0)
	var size := (camera.unproject_position(centre + radius) - camera.unproject_position(centre - radius)).abs()
	var scene: SubViewport = app.get("sub")
	return size * root.get_visible_rect().size / Vector2(scene.size)


func _same_size(actual: Vector2, expected: Vector2, detail: String) -> void:
	var ratio := actual / expected
	_check(absf(ratio.x - 1.0) < 0.01 and absf(ratio.y - 1.0) < 0.01,
		"%s, size ratio %s" % [detail, ratio])


func _look_off_centre(app: Node) -> void:
	var pose: RefCounted = app.get("head_pose")
	var now := Time.get_ticks_msec()
	var packet := {"v": 1, "session": "size_fixture0001", "valid": true,
		"x": 0.5, "y": 0.0, "z": 0.0, "yaw": 0.5, "pitch": -0.28}
	for seq in [1, 2]:
		packet.seq = seq
		pose.call("ingest", JSON.stringify(packet).to_utf8_buffer(), now)
	pose.call("advance", 1.0, now)


func _run() -> void:
	var config := "/tmp/ink-wallpaper-framing-%d.cfg" % OS.get_process_id()
	OS.set_environment("INK_WALLPAPER_CONFIG", config)
	var app := (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(app)
	if app.get("head_pose") == null or DisplayServer.get_name() != "Wayland":
		print("Framing test requires a native Wayland wallpaper window")
		quit(2)
		return
	app.set_process(false)
	app.set("elapsed", FRAME)
	var debug: CanvasLayer
	for child in app.get_children():
		if child.get_script() == TrackingDebug:
			debug = child
			debug.hide()
			break
	await _draw(app)
	var initial_size := root.get_visible_rect().size
	var subject := _subject_size(app)
	_save_image("fixed-window")
	root.mode = Window.MODE_MAXIMIZED
	await _draw(app)
	var larger := root.get_visible_rect().size
	_check(larger.y > initial_size.y * 1.05, "maximize actually expanded the viewport")
	var maximized := _subject_size(app)
	print("Window %s → maximized %s, subject %s → %s" % [initial_size, larger, subject, maximized])
	_same_size(maximized, subject, "fixed framing on maximize")
	_save_image("fixed-maximized")
	root.mode = Window.MODE_WINDOWED
	await _draw(app)
	_check(root.get_visible_rect().size == initial_size, "restore actually resized the viewport")
	_same_size(_subject_size(app), subject, "fixed framing on restore")
	_look_off_centre(app)
	await _draw(app)
	var camera: Camera3D = app.get("cam")
	var eye := camera.position
	var off_centre := _subject_size(app)
	_check(off_centre.y < subject.y * 0.99, "deliberate head movement can still widen the view")
	root.mode = Window.MODE_MAXIMIZED
	await _draw(app)
	_same_size(_subject_size(app), off_centre, "fixed framing also holds at a nonzero pose")
	_check(camera.position.is_equal_approx(eye), "resize does not move the virtual eye")
	_save_image("fixed-maximized-looking")
	root.mode = Window.MODE_WINDOWED
	await _draw(app)
	root.size = Vector2i(initial_size * Vector2(0.65, 0.85))
	await _draw(app)
	var smaller := root.get_visible_rect().size / initial_size
	_check(smaller.x < smaller.y and smaller.y < 0.95, "test narrow window actually shrank")
	_same_size(_subject_size(app), off_centre * smaller.x, "shrink to fit without stretching the subject")
	root.size = Vector2i(initial_size)
	await _draw(app)
	if debug != null:
		debug.show()
		var key := InputEventKey.new()
		key.keycode = KEY_F3
		key.pressed = true
		Input.parse_input_event(key)
		await _draw(app)
		var panel := debug.get_node_or_null("TrackingTuning") as PanelContainer
		var picker := panel.find_child("WhaleSize", true, false) as OptionButton if panel else null
		_check(panel != null and panel.visible and picker != null and picker.selected == 0
			and panel.find_child("stillness", true, false) is HSlider, "F3 exposes both new controls")
		if picker != null:
			_save_image("tracking-tuning")
			picker.select(1)
			picker.item_selected.emit(1)
			await _draw(app)
			var scale_size := _subject_size(app)
			root.mode = Window.MODE_MAXIMIZED
			await _draw(app)
			var height_ratio := root.get_visible_rect().size.y / initial_size.y
			_same_size(_subject_size(app), scale_size * height_ratio, "legacy zoom follows viewport height")
			debug.hide()
			await _draw(app)
			_save_image("scale-maximized-looking")
	else:
		_check(false, "pass --wallpaper-debug to exercise window controls")
	print("Wallpaper framing: ", "PASS" if _failures == 0 else "FAIL")
	quit(0 if _failures == 0 else 1)
