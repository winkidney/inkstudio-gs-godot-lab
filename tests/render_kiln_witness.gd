extends SceneTree

const Director := preload("res://showreel/director.gd")


class WitnessBrowser:
	extends "res://main.gd"
	func _ready() -> void:
		set_process(false)
		set_process_unhandled_input(false)


func _initialize() -> void:
	_capture.call_deferred()


func _capture() -> void:
	var argv := OS.get_cmdline_user_args()
	if argv.size() != 2:
		quit(1)
		return
	var plan: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(argv[0]))
	var receipt := argv[1]
	for grid: Vector2i in [Vector2i(480, 270), Vector2i(450, 310)]:
		var browser := WitnessBrowser.new()
		root.add_child(browser)
		browser.scenes.append("s20")
		browser.orbit = false
		browser.reel = Director.new()
		browser.reel.grid = grid
		browser.reel_performance = "kiln_breath"
		browser._build()
		browser.label.hide()
		for off: bool in [false, true]:
			browser.suppress_fx = off
			browser._show(0)
			for shot: Dictionary in plan.shots:
				var p: Dictionary = shot.camera[0].duplicate()
				p["pan"] = Vector3(p.pan[0], p.pan[1], p.pan[2])
				browser._showreel_step(shot.clock.start, p)
				for settle in 3:
					await RenderingServer.frame_post_draw
				var image := browser.reel_view.get_texture().get_image()
				if browser.sub.size != grid or image.get_size() != grid:
					push_error("Unexpected non-native S20 witness dimensions")
					quit(2)
					return
				var name := "%s-%dx%d-%s.png" % [shot.id, grid.x, grid.y, "off" if off else "on"]
				image.convert(Image.FORMAT_RGB8)
				if image.save_png(receipt.path_join(name)) != OK:
					quit(2)
					return
		browser.queue_free()
		await process_frame
	quit()
