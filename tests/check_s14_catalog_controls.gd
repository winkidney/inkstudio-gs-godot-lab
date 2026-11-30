extends SceneTree
## Verify the real browser control path in a private Forward+ window.
## Run with --only s14 --still and optionally --fx-ui-shot <absolute PNG>.

const BROWSER := preload("res://main.tscn")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var browser := BROWSER.instantiate()
	root.add_child(browser)
	var stage: Node = browser.external_fx
	if not is_instance_valid(stage) or browser.renderer != "native":
		_fail("Generate and select the native s14 courtyard")
		return
	var panel: Control = stage._catalog_panel
	await _frames(4)
	_press(KEY_F4)
	await _frames(3)
	if not panel.visible or panel._list.item_count != 244:
		_fail("F4 catalog opened=%s count=%d" % [panel.visible, panel._list.item_count])
		return
	panel._search.text = "holy smite"
	panel._search.text_changed.emit(panel._search.text)
	if panel._list.item_count != 1:
		_fail("The effect search did not filter the actual 244-entry catalog")
		return
	panel._list.select(0)
	panel._list.item_selected.emit(0)
	if stage.catalog_selection().id != "moves/holy-smite" or not stage.catalog_plate().is_playing():
		_fail("The filtered list did not start the selected effect")
		return
	panel._act.button_pressed = true
	if not stage.catalog_plate().acted:
		_fail("Act did not switch to the pinned actor track")
		return
	await _frames(18)
	var args := OS.get_cmdline_user_args()
	var shot := args.find("--fx-ui-shot")
	if shot >= 0 and root.get_texture().get_image().save_png(args[shot + 1]) != OK:
		_fail("Could not save the browser screenshot")
		return
	_press(KEY_F4)
	await _frames(2)
	if panel.visible:
		_fail("F4 did not close the panel")
		return
	_press(KEY_SPACE)
	await _frames(2)
	if not stage.catalog_plate().acted or not stage.catalog_plate().is_playing():
		_fail("Space did not replay the selected authored act")
		return
	stage.catalog_set_sound(true)
	stage.select_catalog("fire/campfire")
	await _frames(3)
	if PfxEffect.sound_info("fire/campfire").get("sound", false) or stage.catalog_plate().effect.is_sounding():
		_fail("Campfire should respect the pinned source's intentional silence")
		return
	var sound_id := "lightning/lightning-strike"
	stage.select_catalog(sound_id)
	await _frames(3)
	if not PfxEffect.sound_info(sound_id).get("sound", false) or not stage.catalog_plate().effect.is_sounding():
		_fail("Preview did not start the pinned lightning sound with Sound enabled")
		return
	stage.catalog_set_sound(false)
	await _frames(3)
	if stage.catalog_plate().effect.is_sounding():
		_fail("Disabling Sound left the selected effect playing audio")
		return
	stage.catalog_reset()
	if not stage.catalog_selection().id.is_empty() or not stage.trigger_frost_nova():
		_fail("Returning to the courtyard did not restore the authored frost-nova trigger")
		return
	print("s14 controls passed · F4 catalog 244 · filter/selection · Act · replay · audio · original courtyard")
	quit(0)


func _press(code: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	Input.parse_input_event(ev)


func _frames(n: int) -> void:
	for _i in n:
		await RenderingServer.frame_post_draw


func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)
