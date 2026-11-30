extends SceneTree
## Actual Forward+ browser pixels, after the authored palette pass.
## Keep the camera, clock, rain, light and pool ripple identical between shots.

const Browser := preload("res://main.tscn")

func _initialize() -> void:
	_run.call_deferred()


func _sample() -> Image:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func _difference(a: Image, b: Image) -> int:
	if a.get_size() != b.get_size():
		return -1
	var first := a.get_data()
	var second := b.get_data()
	var channels := 4 if a.get_format() == Image.FORMAT_RGBA8 else 3
	var changed := 0
	for o in range(0, first.size(), channels):
		if first[o] != second[o] or first[o + 1] != second[o + 1] or first[o + 2] != second[o + 2]:
			changed += 1
	return changed


func _failed(detail: String) -> void:
	push_error(detail)
	quit(1)


func _run() -> void:
	root.size = Vector2i(900, 620)
	var browser := Browser.instantiate()
	root.add_child(browser)
	browser.set_process(false)
	browser.label.hide()
	if browser.style.get("id") != "rain-cistern" or browser.rain_materials.is_empty():
		_failed("Open this test with --only s07 --still")
		return
	var shots := []
	var splash_pixels := 0
	var runoff_pixels := 0
	# Sample several original wet instants, not a single favorable screenshot.
	for t in [0.5, 1.8, 2.0, 2.66, 3.17]:
		browser.elapsed = float(t) - float(browser.style["t"])
		browser._animate_scene()
		var complete := await _sample()
		var splash_counts: Array[int] = []
		for mat: ShaderMaterial in browser.rain_materials:
			splash_counts.append(int(mat.get_shader_parameter("rain_splash_count")))
			mat.set_shader_parameter("rain_splash_count", 0)
		var without_splashes := await _sample()
		for mat: ShaderMaterial in browser.rain_materials:
			mat.set_shader_parameter("rain_runoff_count", 0)
		var no_coats := await _sample()
		for i in browser.rain_materials.size():
			browser.rain_materials[i].set_shader_parameter("rain_splash_count", splash_counts[i])
		var without_runoff := await _sample()
		splash_pixels = maxi(splash_pixels, _difference(complete, without_splashes))
		runoff_pixels = maxi(runoff_pixels, _difference(complete, without_runoff))
		if absf(float(t) - 2.0) < 1e-8:
			shots = [["wet", complete], ["no-splashes", without_splashes], ["no-runoff", without_runoff], ["coats-off", no_coats]]
	if splash_pixels <= 0 or runoff_pixels <= 0:
		_failed("An authored rain coat is not visible after palette output (paving %d, roof %d)" % [splash_pixels, runoff_pixels])
		return
	# The authored camera faces away from this narrow lobe. Orbit to the
	# mirror of the authored sun on the pool; do not amplify the material.
	var pool: Dictionary
	for receiver: Dictionary in browser.style["rainRipple"]["receivers"]:
		if receiver["kind"] == "water":
			pool = receiver
	var bounds_min: Array = pool["min"]
	var bounds_max: Array = pool["max"]
	var target := Vector3((bounds_min[0] + bounds_max[0]) * 0.5, pool["y"],
		(bounds_min[1] + bounds_max[1]) * 0.5)
	var light: Array = browser.style["rainRipple"]["specular"]["light"]
	var reflection_eye := target + Vector3(-light[0], light[1], -light[2]) * 10.0
	browser.style["camera"]["eye"] = [reflection_eye.x, reflection_eye.y, reflection_eye.z]
	browser.style["camera"]["target"] = [target.x, target.y, target.z]
	browser.elapsed = 2.0 - float(browser.style["t"])
	browser._animate_scene()
	browser._sort_soft()
	var with_specular := await _sample()
	var raw_pool: Image = browser.sub.get_texture().get_image()
	raw_pool.convert(Image.FORMAT_RGB8)
	for mat: ShaderMaterial in browser.rain_materials:
		var shape: Vector4 = mat.get_shader_parameter("rain_pool_spec_shape")
		shape.w = 0.0
		mat.set_shader_parameter("rain_pool_spec_shape", shape)
	var without_specular := await _sample()
	var raw_no_specular: Image = browser.sub.get_texture().get_image()
	raw_no_specular.convert(Image.FORMAT_RGB8)
	var specular_pixels := _difference(raw_pool, raw_no_specular)
	var post_specular_pixels := _difference(with_specular, without_specular)
	if specular_pixels <= 0 or post_specular_pixels <= 0:
		_failed("The pool's authored specular lobe did not reach the native art buffer")
		return
	shots.append(["pool-glint", with_specular])
	shots.append(["pool-glint-off", without_specular])
	browser.elapsed = 12.0 - float(browser.style["t"])
	browser._animate_scene()
	await _sample()
	for mat: ShaderMaterial in browser.rain_materials:
		if int(mat.get_shader_parameter("rain_splash_count")) != 0 or int(mat.get_shader_parameter("rain_runoff_count")) != 0:
			_failed("A retired surface retained expired rain contacts")
			return
	var args := OS.get_cmdline_user_args()
	var out := args.find("--out")
	if out >= 0 and out + 1 < args.size():
		DirAccess.make_dir_recursive_absolute(args[out + 1])
		for shot: Array in shots:
			var image: Image = shot[1]
			if image.save_png(args[out + 1].path_join(shot[0] + ".png")) != OK:
				_failed("Unable to save rain coat evidence")
				return
	print("s07 after palette: ", splash_pixels, " max changed splashes pixels, ", runoff_pixels,
		" max changed roof runoff pixels; both expire. At glancing sun, pool specular affects ",
		specular_pixels, " art cells and ", post_specular_pixels, " output pixels")
	quit()
