extends SceneTree
## Capture native art-grid evidence without altering the production timeline.
## Supply sample JSON and output directory after the -- separator.

const Director := preload("res://showreel/director.gd")


class Browser:
	extends "res://main.gd"

	func _ready() -> void:
		set_process(false)
		set_process_unhandled_input(false)


func _initialize() -> void:
	_start.call_deferred()


func _start() -> void:
	var argv := OS.get_cmdline_user_args()
	if argv.size() != 2:
		_fail("render_stage_samples expects JSON and an output directory")
		return
	var spec: Variant = JSON.parse_string(FileAccess.get_file_as_string(argv[0]))
	if not spec is Dictionary or not spec.get("samples") is Array:
		_fail("Invalid stage sample plan")
		return
	var out := argv[1]
	if DirAccess.make_dir_recursive_absolute(out) != OK:
		_fail("Cannot create stage sample directory")
		return
	var grid := Vector2i(int(spec.grid[0]), int(spec.grid[1]))
	var browser := Browser.new()
	root.add_child(browser)
	browser.orbit = false
	browser.reel = Director.new()
	browser.reel.grid = grid
	for entry in DirAccess.get_directories_at("res://assets"):
		if FileAccess.file_exists("res://assets/%s/style.json" % entry):
			browser.scenes.append(entry)
	browser._build()
	browser.label.hide()
	var receipts: Array[Dictionary] = []
	var previous_shot := ""
	var previous_disabled := false
	var from := 0
	for sample: Dictionary in spec.samples:
		var timeline := str(sample["timeline"])
		var input: Variant = JSON.parse_string(FileAccess.get_file_as_string(timeline))
		if not input is Dictionary or not input.get("shots") is Array or input.shots.is_empty():
			_fail("Invalid timeline " + timeline)
			return
		var which := int(sample.get("shot", 0))
		var shot: Dictionary = input.shots[which]
		var keys := Director._camera_keys(shot)
		var target := int(sample["frame"])
		var disabled := bool(sample.get("disable_effect", false))
		var signature := timeline + "/" + str(which)
		if keys.is_empty() or target < 0 or target >= int(shot.frames):
			_fail("Invalid keys or frame for " + str(shot.id))
			return
		var scene := browser.scenes.find(str(shot.scene))
		if scene < 0:
			_fail("No Native asset for " + str(shot.scene))
			return
		var adjust: Dictionary = sample.get("camera_adjust", {})
		var clock: Dictionary = shot.get("clock", {})
		var fx: Dictionary = shot.get("fx_clock", {})
		if signature != previous_shot or target < from or disabled != previous_disabled:
			browser.reel_performance = shot.get("performance", "")
			browser.suppress_fx = disabled
			browser._show(scene)
			if int(browser.style["seed"]) != int(shot.seed):
				_fail("Scene seed mismatch")
				return
			_step(browser, keys, 0, adjust, clock, fx)
			for _f in Director.PREROLL:
				await RenderingServer.frame_post_draw
			from = 0
		for f in range(from, target + 1):
			_step(browser, keys, f, adjust, clock, fx)
			await RenderingServer.frame_post_draw
		from = target
		previous_shot = signature
		previous_disabled = disabled
		var image := browser.reel_view.get_texture().get_image()
		image.convert(Image.FORMAT_RGB8)
		var path := out.path_join("%s.png" % sample["id"])
		if image.get_size() != grid or image.save_png(path) != OK:
			_fail("Cannot write native art frame " + path)
			return
		receipts.append({"path": path, "frame":target,"stage":browser.reel_performance,"disabled":disabled,
			"sha256":FileAccess.get_sha256(path),"camera":browser._camera_record()})
	var file := FileAccess.open(out.path_join("samples.json"), FileAccess.WRITE)
	if not file:
		_fail("Cannot write sample receipt")
		return
	file.store_string(JSON.stringify(receipts, "  ", true, true) + "\n")
	file.close()
	quit()


func _step(browser: Browser, keys: Array[Dictionary], frame: int, adjust: Dictionary, clock: Dictionary, fx: Dictionary) -> void:
	var pose := Director.camera_at(keys, frame).duplicate()
	pose.yaw += float(adjust.get("yaw", 0.0))
	pose.pitch += float(adjust.get("pitch", 0.0))
	pose.zoom *= float(adjust.get("zoom", 1.0))
	var pan: Array = adjust.get("pan", [0, 0, 0])
	pose.pan += Vector3(pan[0], pan[1], pan[2])
	var t := float(frame) / Director.FPS
	browser._showreel_step(float(clock.get("start", 0.0)) + t*float(clock.get("rate", 1.0)), pose,
		float(fx.get("start", 0.0)) + t*float(fx.get("rate", 1.0)))


func _fail(message: String) -> void:
	push_error(message)
	quit(2)
