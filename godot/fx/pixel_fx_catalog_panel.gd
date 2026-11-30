extends PanelContainer
## Searchable browser for the complete pinned PixelFX runtime catalog.

const EFFECTS := preload("res://addons/pixelfx_particles/fx/registry.gd").EFFECTS

var _stage: Node
var _search: LineEdit
var _list: ItemList
var _detail: Label
var _act: CheckButton
var _sound: CheckButton
var _selected := ""


func configure(stage: Node) -> void:
	_stage = stage
	hide()
	set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -326.0
	offset_right = -12.0
	offset_top = 44.0
	offset_bottom = 526.0
	var padding := MarginContainer.new()
	for side in ["top", "right", "bottom", "left"]:
		padding.add_theme_constant_override("margin_" + side, 12)
	add_child(padding)
	var column := VBoxContainer.new()
	padding.add_child(column)
	var heading := Label.new()
	heading.text = "PixelFX · %d effects" % EFFECTS.size()
	heading.add_theme_font_size_override("font_size", 19)
	column.add_child(heading)
	_search = LineEdit.new()
	_search.placeholder_text = "Filter by name, category or ID"
	_search.text_changed.connect(_filter)
	_search.text_submitted.connect(func(_text: String) -> void:
		if _list.item_count > 0:
			_list.select(0)
			_pick(0))
	column.add_child(_search)
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(_pick)
	_list.item_activated.connect(_pick)
	column.add_child(_list)
	_detail = Label.new()
	_detail.clip_text = true
	column.add_child(_detail)
	var options := HBoxContainer.new()
	column.add_child(options)
	_act = CheckButton.new()
	_act.text = "Act"
	_act.disabled = true
	_act.toggled.connect(func(_selected_value: bool) -> void: _start())
	options.add_child(_act)
	_sound = CheckButton.new()
	_sound.text = "Sound"
	_sound.toggled.connect(_stage.catalog_set_sound)
	options.add_child(_sound)
	var actions := HBoxContainer.new()
	column.add_child(actions)
	_button(actions, "Replay", _start)
	_button(actions, "Stop", _stage.catalog_stop)
	_button(actions, "Courtyard", _reset)
	_button(actions, "Close", hide)
	_filter("")
	_refresh_detail()


func show_catalog() -> void:
	var selection: Dictionary = _stage.catalog_selection()
	_selected = selection.id
	_act.disabled = _selected.is_empty() or not EFFECTS[_selected].act
	_act.set_pressed_no_signal(selection.act)
	_sound.set_pressed_no_signal(selection.sound)
	_filter(_search.text)
	_refresh_detail()
	show()
	_search.grab_focus()


func _button(parent: Control, text_: String, action: Callable) -> void:
	var button := Button.new()
	button.text = text_
	button.pressed.connect(action)
	parent.add_child(button)


func _filter(text_: String) -> void:
	_list.clear()
	var needle := text_.strip_edges().to_lower()
	for id: String in EFFECTS:
		var known: Dictionary = EFFECTS[id]
		var title: String = known.name
		if not needle.is_empty() and needle not in id.to_lower() and needle not in title.to_lower():
			continue
		var i := _list.add_item("%s  ·  %s" % [id.get_slice("/", 0), title])
		_list.set_item_metadata(i, id)
		_list.set_item_tooltip(i, id)
		if id == _selected:
			_list.select(i)


func _pick(i: int) -> void:
	_selected = str(_list.get_item_metadata(i))
	_act.disabled = not EFFECTS[_selected].act
	if _act.disabled:
		_act.set_pressed_no_signal(false)
	_refresh_detail()
	_start()


func _start() -> void:
	if not _selected.is_empty() and _stage.select_catalog(_selected, _act.button_pressed):
		_refresh_detail()


func _reset() -> void:
	_selected = ""
	_stage.catalog_reset()
	_list.deselect_all()
	_act.set_pressed_no_signal(false)
	_act.disabled = true
	_refresh_detail()


func _refresh_detail() -> void:
	if _selected.is_empty():
		_detail.text = "Select an effect · Space replays"
	else:
		var fx: Dictionary = EFFECTS[_selected]
		var plate = _stage.catalog_plate()
		var seconds: float = plate.seconds if is_instance_valid(plate) and _stage.catalog_selection().id == _selected else fx.duration
		_detail.text = "%s  ·  %.2f s%s" % [_selected, seconds, " loop" if fx.loop and not _act.button_pressed else ""]
