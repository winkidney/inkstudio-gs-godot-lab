extends RefCounted
## Each tracking mode has its own live tuning and saved profile.

const TURN := "turn"
const TRANSLATE := "translate"
const MODES := [TURN, TRANSLATE]
const MODE_LABELS := {TURN: "Seated turn", TRANSLATE: "Wide lateral move"}
const FRAMING_FIXED := "fixed"
const FRAMING_SCALE := "scale"
const FRAMINGS := [FRAMING_FIXED, FRAMING_SCALE]
const FRAMING_LABELS := {FRAMING_FIXED: "Fixed", FRAMING_SCALE: "Scale with window"}
const MAX_HORIZONTAL := 0.40
const MAX_VERTICAL := 0.32

const FIELDS := {
	"horizontal": {"label": "Horizontal reveal", "default": MAX_HORIZONTAL, "min": 0.0, "max": MAX_HORIZONTAL, "step": 0.005},
	"vertical": {"label": "Vertical reveal", "default": MAX_VERTICAL, "min": 0.0, "max": MAX_VERTICAL, "step": 0.005},
	"motion_widen": {"label": "Motion view widening", "default": 0.06, "min": 0.0, "max": 0.30, "step": 0.005},
	"depth": {"label": "Depth travel", "default": 0.0, "min": 0.0, "max": 0.12, "step": 0.005},
	"moving_ms": {"label": "Moving smooth (ms)", "default": 20.0, "min": 5.0, "max": 80.0, "step": 1.0},
	"stillness": {"label": "Stillness threshold", "default": 0.05, "min": 0.0, "max": 0.15, "step": 0.005},
	"angle_deadzone": {"label": "Angle deadzone", "default": 0.06, "min": 0.0, "max": 0.20, "step": 0.005},
	"deadzone": {"label": "Position deadzone", "default": 0.015, "min": 0.0, "max": 0.10, "step": 0.005},
}

var mode := TURN
var framing := FRAMING_FIXED
var _profiles: Dictionary = {}


func _init() -> void:
	_reset_all()


static func config_path() -> String:
	var override := OS.get_environment("INK_WALLPAPER_CONFIG")
	if override.is_absolute_path():
		return override
	return OS.get_config_dir().path_join("inkstudio-gs-wallpaper/tracking.cfg")


static func _defaults() -> Dictionary:
	var values := {}
	for key in FIELDS:
		values[key] = FIELDS[key]["default"]
	return values


func select_mode(value: String) -> bool:
	if value not in MODES:
		return false
	mode = value
	return true


func select_framing(value: String) -> bool:
	if value not in FRAMINGS:
		return false
	framing = value
	return true


func _reset_all() -> void:
	mode = TURN
	framing = FRAMING_FIXED
	for id in MODES:
		_profiles[id] = _defaults()


func reset() -> void:
	_profiles[mode] = _defaults()


func number(key: String) -> float:
	return _profiles[mode][key]


func set_number(key: String, value: Variant) -> void:
	_set_number(mode, key, value)


func _set_number(id: String, key: String, value: Variant) -> void:
	if not FIELDS.has(key) or not (value is float or value is int) or not is_finite(value):
		return
	var field: Dictionary = FIELDS[key]
	_profiles[id][key] = clampf(value, field["min"], field["max"])


func load_saved(path: String = "") -> Error:
	_reset_all()
	if path.is_empty():
		path = config_path()
	var config := ConfigFile.new()
	var err := config.load(path)
	if err != OK:
		return err
	select_framing(str(config.get_value("tracking", "framing", FRAMING_FIXED)))
	if config.has_section("tracking.turn") or config.has_section("tracking.translate"):
		for id: String in MODES:
			var section := "tracking." + id
			var prior_limits := not config.has_section_key(section, "motion_widen")
			for key: String in FIELDS:
				if not config.has_section_key(section, key):
					continue
				var value: Variant = config.get_value(section, key)
				# An old full-range setting follows the new full range; a
				# deliberately smaller setting remains unchanged.
				if prior_limits and (value is float or value is int):
					if key == "horizontal" and is_equal_approx(value, 0.20):
						value = MAX_HORIZONTAL
					elif key == "vertical" and is_equal_approx(value, 0.16):
						value = MAX_VERTICAL
				_set_number(id, key, value)
		select_mode(str(config.get_value("tracking", "mode", TURN)))
	else:
		# The old profile was position-first and measured X relative to
		# picture height. Carry it to the lateral mode at the preview's 16:9 ratio.
		if config.has_section_key("tracking", "horizontal"):
			var horizontal: Variant = config.get_value("tracking", "horizontal")
			if horizontal is float or horizontal is int:
				_set_number(TRANSLATE, "horizontal", float(horizontal) * 9.0 / 16.0)
		for key in ["vertical", "depth", "moving_ms", "deadzone"]:
			if config.has_section_key("tracking", key):
				_set_number(TRANSLATE, key, config.get_value("tracking", key))
	return OK


func save(path: String = "") -> Error:
	if path.is_empty():
		path = config_path()
	var err := DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if err != OK:
		return err
	var config := ConfigFile.new()
	config.set_value("tracking", "mode", mode)
	config.set_value("tracking", "framing", framing)
	for id: String in MODES:
		for key: String in FIELDS:
			config.set_value("tracking." + id, key, _profiles[id][key])
	var pending := "%s.%d.tmp" % [path, OS.get_process_id()]
	err = config.save(pending)
	if err == OK:
		err = DirAccess.rename_absolute(pending, path)
	if err != OK and FileAccess.file_exists(pending):
		DirAccess.remove_absolute(pending)
	return err
