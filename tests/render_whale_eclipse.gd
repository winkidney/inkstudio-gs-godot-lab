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
var _keys: Array[Dictionary]


func _initialize() -> void:
	_run.call_deferred()


func _frame(f: int, yaw := 0.0) -> void:
	var key: Dictionary = Director.camera_at(_keys,mini(f % 480,271)).duplicate()
	key.yaw += yaw
	_browser._showreel_step(float(f)/60.0,key)
	if _whale:
		_whale.tick(f)


func _dark_sample() -> void:
	_whale._native.set_shader_parameter("whale_phase",Vector3.ZERO)
	_whale._resolve_node.hide()
	_whale._dust_node.hide()


func _halo_mask_witness(name: String) -> void:
	# Compare this plate to the identically posed fog-OFF plate to measure
	# the *actual visible halo* rather than testing an arbitrary rectangle.
	var halo: float = _whale._resolve_mat.get_shader_parameter("swim_halo")
	_whale._resolve_mat.set_shader_parameter("swim_halo",0.0)
	await _save(name)
	_whale._resolve_mat.set_shader_parameter("swim_halo",halo)


func _fog_pairs(label: String, diagnostic: String) -> void:
	var spec: Dictionary = JSON.parse_string(WhaleEclipse.DATA.recipe)
	var dims := Vector3i(int(spec.dimensions[0]),int(spec.dimensions[1]),int(spec.dimensions[2]))
	var old_field := WhaleEclipse._density(FileAccess.get_file_as_bytes(diagnostic.path_join("previous-field.rg8")),dims)
	var old_contacts: Array = JSON.parse_string(FileAccess.get_file_as_string(diagnostic.path_join("previous-contacts.json")))
	assert(old_field != null and old_contacts.size() == 6)
	var calm := _whale._resolve_mat.get_shader_parameter("field_tex") as ImageTexture3D
	var drift_mat := _whale._dust_mat
	var active := drift_mat.get_shader_parameter("dust_track") as ImageTexture
	var drifting := ImageTexture.create_from_image(Image.create_from_data(spec.motes.size(),WhaleEclipse.PERIOD+1,
		false,Image.FORMAT_RGBAH,FileAccess.get_file_as_bytes(diagnostic.path_join("drift.rgba16f"))))
	_frame(134)
	await _save("fog-apex-on"+label)
	var rays: Vector2 = drift_mat.get_shader_parameter("dust_band_gain")
	drift_mat.set_shader_parameter("dust_band_gain",Vector2.ZERO)
	await _save("fog-apex-ambient-only"+label)
	drift_mat.set_shader_parameter("dust_band_gain",rays)
	_whale._dust_node.hide()
	await _save("fog-apex-off"+label)
	await _halo_mask_witness("fog-apex-halo-disabled"+label)
	_whale._set_contacts(old_contacts)
	_whale._resolve_mat.set_shader_parameter("field_tex",old_field)
	await _save("fan-apex-previous"+label)
	_whale._resolve_mat.set_shader_parameter("field_tex",calm)
	var mix: Vector2 = _whale._resolve_mat.get_shader_parameter("whale_density_mix")
	_whale._resolve_mat.set_shader_parameter("whale_density_mix",Vector2(0.0,mix.y))
	_whale._set_contacts([])
	await _save("fan-apex-disabled"+label)
	_whale._resolve_mat.set_shader_parameter("whale_density_mix",mix)
	_whale._set_contacts(spec.contacts)
	for f: int in [178,195]:
		var suffix := label if f == 178 else "-f195"+label
		_frame(f)
		await _save("wake-on"+suffix)
		drift_mat.set_shader_parameter("dust_track",drifting)
		await _save("wake-drift-only"+suffix)
		drift_mat.set_shader_parameter("dust_track",active)
		_whale._dust_node.hide()
		await _save("wake-fog-off"+suffix)
		if f == 178:
			await _halo_mask_witness("wake-halo-disabled"+suffix)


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
	if args.size() < 1 or args.size() > 3:
		quit(2)
		return
	_out = args[0]
	var authored := Director.new()
	var track := args[1] if args.size() >= 2 else ProjectSettings.globalize_path("res://../tools/showreel-whale-eclipse.json")
	if authored.load_timeline(track,_out.path_join("unused"),["s19"]) != "":
		quit(2)
		return
	_keys = authored.shots[0].keys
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
		if args.size() == 3:
			await _fog_pairs(dims,args[2])
		var witness := {0:"start",18:"lead",126:"fluke-ready",134:"peak",154:"pectoral-ready",
			182:"pectoral-stroke",201:"fluke-down",219:"opening",271:"tail-out",480:"closed"}
		for f: int in witness:
			_frame(f)
			await _save(witness[f]+dims)
		_frame(134)
		_dark_sample()
		await _save("pose-only"+dims)
		_frame(133)
		_frame(134)
		await _save("peak-seek"+dims)
		if grid.x == 480:
			await _save("peak-light-atlas",true)
			_frame(161)
			await _save("later-light-atlas",true)
			for yaw: float in [64.0,90.0,160.0,180.0]:
				_frame(134,yaw)
				await _save("peak-alt"+str(int(yaw))+dims)
		_frame(219)
		_dark_sample()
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
