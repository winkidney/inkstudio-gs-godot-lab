extends SceneTree
## Real native 480 and 450 art rasters. The shadow atlas is also captured;
## it must change with the pose and be repeatable on a direct seek.

const Director := preload("res://showreel/director.gd")
const WhaleEclipse := preload("res://legendary/whale_eclipse_performance.gd")

class Browser:
	extends "res://main.gd"
	func _ready() -> void:
		set_process(false)
		set_process_unhandled_input(false)

var _browser: Browser
var _whale: WhaleEclipse
var _out: String


func _initialize() -> void:
	_run.call_deferred()


func _frame(f: int, yaw := 0.0) -> void:
	var key := {"yaw":yaw,"pitch":-3.0,"zoom":1.25,"pan":Vector3(0,.70,0)}
	_browser._showreel_step(float(f)/60.0,key)
	if _whale:
		_whale.tick(f)


func _save(name: String, shadow_atlas := false, settle := 4) -> void:
	for i in settle:
		await RenderingServer.frame_post_draw
	var texture := _whale._map_view.get_texture() if shadow_atlas else _browser.reel_view.get_texture()
	var raster := texture.get_image()
	if not shadow_atlas:
		assert(raster.get_size() == _browser.sub.size)
	else:
		# Read both HDR-encoded range bytes before PNG floors the colors.
		raster.convert(Image.FORMAT_RGBAF)
		var source := FileAccess.open(_out.path_join(name+".rgba32f"), FileAccess.WRITE)
		assert(source != null)
		source.store_buffer(raster.get_data())
		source.close()
	raster.convert(Image.FORMAT_RGB8)
	assert(raster.save_png(_out.path_join(name+".png")) == OK)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		quit(2)
		return
	_out = args[0]
	if DirAccess.make_dir_recursive_absolute(_out) != OK:
		quit(2)
		return
	for grid: Vector2i in [Vector2i(480,270),Vector2i(450,310)]:
		_browser = Browser.new()
		root.add_child(_browser)
		_browser.scenes.assign(["s19"])
		_browser.orbit = false
		_browser.reel = Director.new()
		_browser.reel.grid = grid
		_browser._build()
		_browser.label.hide()
		_browser._show(0)
		var dims := "-"+str(grid.x)
		_frame(18)
		await _save("legacy"+dims)
		_whale = WhaleEclipse.new()
		if not _whale.configure(_browser):
			quit(2)
			return
		var witness := {0:"start",18:"lead",134:"peak",219:"opening",480:"closed"}
		for f: int in witness:
			_frame(f)
			await _save(witness[f]+dims)
		_frame(134)
		_whale._native.set_shader_parameter("whale_phase",Vector3.ZERO)
		_whale._resolve_node.visible = false
		await _save("pose-only"+dims)
		_frame(133)
		_frame(134)
		await _save("peak-seek"+dims)
		if grid.x == 480:
			await _save("peak-light-atlas",true)
			_frame(161)
			await _save("later-light-atlas",true)
			for yaw: float in [64.0,160.0]:
				_frame(134,yaw)
				await _save("peak-alt"+str(int(yaw))+dims)
		_frame(219)
		_whale._native.set_shader_parameter("whale_phase",Vector3.ZERO)
		_whale._resolve_node.visible = false
		await _save("opening-pose-only"+dims)
		_frame(134)
		await _save("peak-firstdraw"+dims,false,1)
		_whale.clear()
		_whale = null
		_frame(18)
		await _save("cleared"+dims)
		_browser.queue_free()
		await process_frame
	quit()
