extends SceneTree
## Run in Forward+ with --only s02,s15 --still --moon-evidence <absolute directory>.

const BROWSER := preload("res://main.tscn")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var arg := args.find("--moon-evidence")
	if arg < 0 or arg+1 >= args.size():
		_fail("Supply --moon-evidence <directory>")
		return
	var out := args[arg+1]
	if DirAccess.make_dir_recursive_absolute(out) != OK:
		_fail("Could not create the evidence folder")
		return
	var browser := BROWSER.instantiate()
	root.add_child(browser)
	browser.set_process(false)
	browser.label.hide()
	var moon_index: int = browser.scenes.find("s15")
	var garden_index: int = browser.scenes.find("s02")
	if moon_index < 0 or garden_index < 0:
		_fail("Both s02 and s15 are required for the switch test")
		return
	browser._show(moon_index)
	var court: RefCounted = browser.moon_court
	var water: RefCounted = browser.garden_water
	if court == null or water == null or not water.enabled or water.pass_nodes.size() != 1 or browser.skin_nodes.is_empty():
		_fail("The browser did not load the native C01 optics and rabbit")
		return
	var canvas: SubViewport = browser.sub
	browser.elapsed = 0.0
	browser._animate_scene()
	await _frames(30)
	var first := canvas.get_texture().get_image()
	if first.save_png(out.path_join("hero-art-grid.png")) != OK:
		_fail("Could not save the actual render")
		return

	var p: Array = court.recipe["moonAt"]
	var moon := Vector3(p[0],p[1],p[2])
	var mirrored: SubViewport = water.pass_nodes[0]
	var mirror_camera: Camera3D = water.cameras[0]
	var mirror := mirrored.get_texture().get_image()
	var m := Vector2i(mirror_camera.unproject_position(moon))
	var bounce := Vector2i(canvas.size.x-1-m.x,m.y)
	if not Rect2i(Vector2i.ZERO,canvas.size).has_point(bounce) or mirror.get_pixelv(m).r < .79:
		_fail("The bright moon is occluded in the actual mirror capture")
		return
	var black := Image.create_empty(4,4,false,Image.FORMAT_RGBA8)
	water.material.set_shader_parameter("reflect0",ImageTexture.create_from_image(black))
	await _frames(4)
	var without_mirror := canvas.get_texture().get_image()
	var moon_delta := first.get_pixelv(bounce).r-without_mirror.get_pixelv(bounce).r
	if moon_delta < .10 or mirror.save_png(out.path_join("mirror-buffer.png")) != OK or without_mirror.save_png(out.path_join("without-mirror.png")) != OK:
		_fail("The live optical buffer does not brighten the moon patch")
		return
	water.material.set_shader_parameter("reflect0",mirrored.get_texture())

	var rest: PackedVector4Array = court.bone_rows
	var skin: MultiMeshInstance3D = browser.skin_nodes[0]
	var skin_mat := skin.material_override as ShaderMaterial
	var mirror_mat: ShaderMaterial = water.animated_mirrors[0]
	browser.elapsed = 51.0/30
	browser._animate_scene()
	await _frames(3)
	var pose: PackedVector4Array = court.bone_rows
	if pose == rest or pose != skin_mat.get_shader_parameter("bone_rows") or pose != mirror_mat.get_shader_parameter("bone_rows"):
		_fail("Rabbit living pose did not reach both draws")
		return

	browser.elapsed = 110.0/30
	browser._animate_scene()
	await _frames(4)
	var water_hit: Array = court.impacts[0]["at"]
	var ring_center := Vector2i(browser.cam.unproject_position(Vector3(water_hit[0],water_hit[1],water_hit[2])))
	var with_ring := canvas.get_texture().get_image()
	court.show_fx = false
	court.mode(true)
	await _frames(4)
	var without_ring := canvas.get_texture().get_image()
	var changed := _changed(with_ring,without_ring,Rect2i(ring_center-Vector2i(24,15),Vector2i(48,30)))
	if changed < 5:
		_fail("Falling petal generated no discernible water ring (%d pixels)" % changed)
		return
	if root.get_texture().get_image().save_png(out.path_join("without-ring-window.png")) != OK:
		_fail("Could not save the no-FX control")
		return
	court.show_fx = true
	court.mode(true)
	await _frames(4)
	if root.get_texture().get_image().save_png(out.path_join("ring-window.png")) != OK:
		_fail("Could not save the live ring")
		return

	browser.elapsed = 8.0
	browser._animate_scene()
	await _frames(5)
	if _changed(first,canvas.get_texture().get_image(),Rect2i(Vector2i.ZERO,canvas.size)) != 0:
		_fail("Rendering Phase 8 s did not return to phase 0")
		return

	_press(KEY_R)
	await _frames(5)
	if browser.renderer != "gdgs" or water.enabled or court.effects.visible or not court.still_water.visible:
		_fail("R did not enter the static GDGS comparison")
		return
	if root.get_texture().get_image().save_png(out.path_join("gdgs-window.png")) != OK:
		_fail("Could not save GDGS controlled comparison")
		return
	_press(KEY_R)
	await _frames(5)
	if browser.renderer != "native" or not water.enabled or not court.effects.visible or court.still_water.visible:
		_fail("R did not restore the full native render")
		return

	var fx: WeakRef = weakref(court.effects)
	var floor_view: WeakRef = weakref(court.still_water)
	var old_buffer: WeakRef = weakref(water.pass_nodes[0])
	var old_resolve: WeakRef = weakref(water.quad)
	browser._show(garden_index)
	await _frames(10)
	if browser.moon_court != null or fx.get_ref() != null or floor_view.get_ref() != null or old_buffer.get_ref() != null or old_resolve.get_ref() != null:
		_fail("The C01 passes or meshes survived switching scenes")
		return
	if browser.garden_water.pass_nodes.size() != 3:
		_fail("The original Water Garden lost a mirror")
		return
	browser._show(moon_index)
	await _frames(10)
	if browser.moon_court == null or browser.garden_water.pass_nodes.size() != 1:
		_fail("The C01 passes did not rebuild after switching back")
		return
	print("C01 Forward+ controls · mirrored moon ΔR %.3f · ring %d changed grid cells · 8 s loop identical · live skin in both passes · native/GDGS · s02 round trip" %
		[moon_delta,changed])
	quit(0)


func _changed(a: Image,b: Image,rect: Rect2i) -> int:
	var area := rect.intersection(Rect2i(Vector2i.ZERO,a.get_size()))
	var result := 0
	for y in range(area.position.y,area.end.y):
		for x in range(area.position.x,area.end.x):
			var d := a.get_pixel(x,y)-b.get_pixel(x,y)
			if maxf(maxf(absf(d.r),absf(d.g)),absf(d.b)) > 2.0/255:
				result += 1
	return result


func _press(key: Key) -> void:
	for down in [true,false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.pressed = down
		Input.parse_input_event(event)


func _frames(n: int) -> void:
	for _i in n:
		await RenderingServer.frame_post_draw


func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)
