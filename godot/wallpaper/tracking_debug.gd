extends CanvasLayer
## Draw on the root viewport after the pixel pass, including in the desktop frame bridge.

const HeadPose := preload("res://wallpaper/head_pose.gd")
const TrackingTuning := preload("res://wallpaper/tracking_tuning.gd")

var _receiver: HeadPose
var _tuning: TrackingTuning
var _interactive: bool
var _hud_text: Label
var _panel: PanelContainer
var _mode_picker: OptionButton
var _mode_hint: Label
var _framing_picker: OptionButton
var _feedback: Label
var _rows: Dictionary = {}
var _sliders: Dictionary = {}
var _readouts: Dictionary = {}
var _refresh_left := 0.0


func _init(receiver: HeadPose, tuning: TrackingTuning, interactive: bool) -> void:
	_receiver = receiver
	_tuning = tuning
	_interactive = interactive


func _ready() -> void:
	layer = 20
	set_process_input(_interactive)
	var hud := PanelContainer.new()
	hud.name = "TrackingHUD"
	hud.position = Vector2(12, 12)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_theme_stylebox_override("panel", _card(0.76))
	add_child(hud)
	_hud_text = Label.new()
	_hud_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_text.add_theme_font_size_override("font_size", 13)
	var mono := SystemFont.new()
	mono.font_names = PackedStringArray(["monospace"])
	_hud_text.add_theme_font_override("font", mono)
	hud.add_child(_hud_text)
	if _interactive:
		_build_panel()
	_refresh()


static func _card(opacity: float) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.04, 0.06, 0.09, opacity)
	box.border_color = Color(0.43, 0.65, 0.77, 0.55)
	box.set_border_width_all(1)
	box.set_corner_radius_all(5)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		box.set_content_margin(side, 10)
	return box


func _build_panel() -> void:
	_panel = PanelContainer.new()
	_panel.name = "TrackingTuning"
	_panel.add_theme_stylebox_override("panel", _card(0.94))
	add_child(_panel)
	_panel.anchor_right = 1.0
	_panel.anchor_left = 1.0
	_panel.offset_left = -304
	_panel.offset_right = -12
	_panel.offset_top = 12
	var controls := VBoxContainer.new()
	controls.add_theme_constant_override("separation", 6)
	_panel.add_child(controls)
	var title := Label.new()
	title.text = "HEAD TRACKING  /  TUNING"
	title.add_theme_font_size_override("font_size", 15)
	controls.add_child(title)
	var hint := Label.new()
	hint.text = "F3 close  ·  Edits apply live"
	hint.add_theme_font_size_override("font_size", 12)
	controls.add_child(hint)
	_mode_picker = OptionButton.new()
	_mode_picker.name = "TrackingMode"
	for id: String in TrackingTuning.MODES:
		_mode_picker.add_item(TrackingTuning.MODE_LABELS[id])
	_mode_picker.item_selected.connect(_on_mode_changed)
	controls.add_child(_mode_picker)
	_mode_hint = Label.new()
	_mode_hint.add_theme_font_size_override("font_size", 12)
	controls.add_child(_mode_hint)
	var framing_row := HBoxContainer.new()
	controls.add_child(framing_row)
	var framing_label := Label.new()
	framing_label.text = "Whale size"
	framing_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	framing_row.add_child(framing_label)
	_framing_picker = OptionButton.new()
	_framing_picker.name = "WhaleSize"
	for id: String in TrackingTuning.FRAMINGS:
		_framing_picker.add_item(TrackingTuning.FRAMING_LABELS[id])
	_framing_picker.item_selected.connect(_on_framing_changed)
	framing_row.add_child(_framing_picker)
	for key: String in TrackingTuning.FIELDS:
		var field: Dictionary = TrackingTuning.FIELDS[key]
		var row := VBoxContainer.new()
		row.add_theme_constant_override("separation", 2)
		controls.add_child(row)
		var heading := HBoxContainer.new()
		row.add_child(heading)
		var caption := Label.new()
		caption.text = field["label"]
		caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		heading.add_child(caption)
		var readout := Label.new()
		heading.add_child(readout)
		var slider := HSlider.new()
		slider.name = key
		slider.min_value = field["min"]
		slider.max_value = field["max"]
		slider.step = field["step"]
		slider.value_changed.connect(_on_value_changed.bind(key))
		row.add_child(slider)
		_rows[key] = row
		_sliders[key] = slider
		_readouts[key] = readout
	var actions := HBoxContainer.new()
	controls.add_child(actions)
	var save_button := Button.new()
	save_button.text = "Save"
	save_button.pressed.connect(_save)
	actions.add_child(save_button)
	var reset_button := Button.new()
	reset_button.text = "Reset defaults"
	reset_button.pressed.connect(_reset)
	actions.add_child(reset_button)
	_feedback = Label.new()
	_feedback.add_theme_font_size_override("font_size", 12)
	controls.add_child(_feedback)
	_sync_sliders()
	_panel.hide()


func _input(event: InputEvent) -> void:
	if not _interactive or not event is InputEventKey or not event.pressed or event.echo or event.keycode != KEY_F3:
		return
	_panel.visible = not _panel.visible
	get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_refresh_left -= delta
	if _refresh_left <= 0.0:
		_refresh()


func _refresh() -> void:
	_refresh_left = 0.1
	var sample := _receiver.diagnostic_snapshot(Time.get_ticks_msec(), Time.get_unix_time_from_system() * 1000.0)
	var text := "HEAD TRACKING  [%s]\n" % str(sample.state).replace("_", " ").to_upper()
	text += "MODE %s\n" % TrackingTuning.MODE_LABELS[sample.mode]
	text += "FILTER %s\n" % str(sample.filter_state).to_upper()
	if sample.valid:
		# At saturation these are the protocol limits, not extrapolated angles.
		var yaw := rad_to_deg(float(sample.turn.x) * 0.5)
		var pitch := rad_to_deg(-float(sample.turn.y) * 0.4)
		text += "LOOK yaw %+.1f°  pitch %+.1f°\n" % [yaw, pitch]
		if sample.mode == TrackingTuning.TRANSLATE:
			text += "SLIDE x %+.2f  [%s]\n" % [sample.wide_x, "WIDE" if sample.have_wide_x else "LEGACY"]
	else:
		text += "LOOK yaw --     pitch --\n"
		if sample.mode == TrackingTuning.TRANSLATE:
			text += "SLIDE x --\n"
	text += "EYE  %s\n" % _axes(sample.motion)
	text += "WIDEN +%.0f%%\n" % (sample.widen * 100.0)
	text += "POSE %2d Hz   DRAW %2d FPS\n" % [sample.hz, Engine.get_frames_per_second()]
	text += "INFER %s    SAMPLE %s" % [_ms(sample.infer_ms), _ms(sample.age_ms)]
	if _interactive:
		text += "\nF3   Tuning"
	_hud_text.text = text


static func _axes(value: Vector3) -> String:
	return "x %+0.2f y %+0.2f z %+0.2f" % [value.x, value.y, value.z]


static func _ms(value: float) -> String:
	return "%3.0f ms" % value if value >= 0.0 else " -- ms"


func _sync_sliders() -> void:
	var translating := _tuning.mode == TrackingTuning.TRANSLATE
	_mode_picker.select(TrackingTuning.MODES.find(_tuning.mode))
	_framing_picker.select(TrackingTuning.FRAMINGS.find(_tuning.framing))
	_mode_hint.text = "Slide left/right, look up/down" if translating else "Look left/right and up/down"
	for key: String in _sliders:
		var value := _tuning.number(key)
		_rows[key].visible = translating or key not in ["depth", "deadzone"]
		_sliders[key].set_value_no_signal(value)
		_readouts[key].text = _format_value(key, value)


static func _format_value(key: String, value: float) -> String:
	return "%.0f ms" % value if key == "moving_ms" else "%.1f%%" % (value * 100.0)


func _on_mode_changed(index: int) -> void:
	if _tuning.select_mode(TrackingTuning.MODES[index]):
		_sync_sliders()
		_feedback.text = "Unsaved mode"


func _on_framing_changed(index: int) -> void:
	if _tuning.select_framing(TrackingTuning.FRAMINGS[index]):
		_feedback.text = "Unsaved whale size"


func _on_value_changed(value: float, key: String) -> void:
	_tuning.set_number(key, value)
	_readouts[key].text = _format_value(key, _tuning.number(key))
	_feedback.text = "Unsaved changes"


func _save() -> void:
	var err := _tuning.save()
	_feedback.text = "Saved for next launch" if err == OK else "Save failed: " + error_string(err)


func _reset() -> void:
	_tuning.reset()
	_sync_sliders()
	_feedback.text = "Defaults applied (unsaved)"
