extends RefCounted
## S18's additive seasonal stage. Phase zero never substitutes the original
## solar texture or original spring particles, including the loop endpoint.

const PERIOD := 9.60
const GUST := 0.75
const SPRING_RETURN := 9.40
const WIDTH := 512
const Snowfall := preload("res://shrine/season_snowfall.gd")

var snow_rows := PackedFloat32Array()
var _colors: ImageTexture
var _groups: ImageTexture
var _height := 0
var _green := PackedVector3Array()
var _stage_material: ShaderMaterial
var _snow: MultiMeshInstance3D
var _snow_material: ShaderMaterial
var _snowfall: Snowfall
var _post: ShaderMaterial
var _wind: Variant
var _enabled := true
var _time := 0.0
var _last := -INF


func load_tables(dir: String, original_rows: int, geometry_sha: String) -> bool:
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("manifest.json")))
	if (not doc is Dictionary or doc.get("schema") != 1 or doc.get("cad_sha256") != geometry_sha
			or doc.get("width") != WIDTH or doc.get("rows") != original_rows):
		push_error("S18 seasonal data does not match the native splats")
		return false
	_height = int(doc.row_height)
	var rgba := FileAccess.get_file_as_bytes(dir.path_join(doc.colors_file))
	var groups := FileAccess.get_file_as_bytes(dir.path_join(doc.groups_file))
	snow_rows = FileAccess.get_file_as_bytes(dir.path_join(doc.snow_file)).to_float32_array()
	if (_height != ceili(float(original_rows) / WIDTH) or rgba.size() != WIDTH * _height * 3 * 4
			or groups.size() != WIDTH * _height or snow_rows.size() != int(doc.snow_rows) * 17
			or doc.summer_palette.size() != 7):
		push_error("S18 seasonal tables are incomplete")
		return false
	_colors = ImageTexture.create_from_image(Image.create_from_data(WIDTH, _height * 3, false, Image.FORMAT_RGBA8, rgba))
	_groups = ImageTexture.create_from_image(Image.create_from_data(WIDTH, _height, false, Image.FORMAT_R8, groups))
	for hex: String in doc.summer_palette:
		var c := Color.html(hex)
		_green.append(Vector3(c.r, c.g, c.b))
	return true


func bind(native_rows: Array[MultiMeshInstance3D], snow: Array, viewport: SubViewport, post: ShaderMaterial) -> bool:
	# The original rows and accumulated snow are all opaque Ink splats.
	if native_rows.size() != 1 or snow.size() != 1:
		push_error("S18 seasonal materials require two opaque draw groups")
		return false
	var wind_script := load("res://shrine/season_wind.gd") as Script
	if wind_script == null or not wind_script.can_instantiate():
		push_error("S18 seasonal wind stage is missing")
		return false
	_wind = wind_script.new(viewport)
	_post = post
	_post.set_shader_parameter("summer_green", _green)
	_stage_material = native_rows[0].material_override as ShaderMaterial
	_stage_material.set_shader_parameter("shrine_season_colors", _colors)
	_stage_material.set_shader_parameter("shrine_season_groups", _groups)
	_stage_material.set_shader_parameter("shrine_row_height", _height)
	_snow = snow[0]
	_snow_material = _snow.material_override as ShaderMaterial
	_snow.hide()
	_snowfall = Snowfall.new(viewport, snow_rows)
	snow_rows.clear()
	return true


func clear() -> void:
	set_enabled(false)
	_snow.queue_free()
	_snowfall.clear()
	_wind.clear()


func set_enabled(value: bool) -> void:
	_enabled = value
	_last = -INF
	if not value:
		_stage_material.set_shader_parameter("shrine_season_active", false)
		_post.set_shader_parameter("shrine_summer_palette", false)
		_snow.hide()
	_wind.set_enabled(value)
	_snowfall.set_enabled(value)


func keeps_spring_petals() -> bool:
	return _enabled and (_time < GUST or _time >= SPRING_RETURN)


func spring_time() -> float:
	return _time if _time < GUST else 0.0


static func phase_at(t: float) -> Vector3:
	if t < GUST or t >= SPRING_RETURN:
		return Vector3.ZERO
	if t < 2.03:
		return Vector3(0, 1, smoothstep(0.88, 2.03, t))
	if t < 3.52:
		return Vector3(1, 1, 0)
	if t < 4.52:
		return Vector3(1, 2, smoothstep(3.52, 4.52, t))
	if t < 5.42:
		return Vector3(2, 2, 0)
	if t < 7.42:
		return Vector3(2, 3, smoothstep(5.42, 7.42, t))
	if t < 8.43:
		return Vector3(3, 3, 0)
	return Vector3(3, 0, smoothstep(8.43, SPRING_RETURN, t))


static func snow_at(t: float) -> float:
	# A single reversible growth parameter reveals the roof ridge before the
	# treads and preserves it longest when thawing.
	return smoothstep(5.52, 7.42, t) * (1.0 - smoothstep(8.43, 9.37, t))


static func winter_leaf_at(t: float) -> float:
	return clampf((t - 5.44) / (6.32 - 5.44), 0.0, 1.0)


func tick(seconds: float, camera: Camera3D) -> void:
	if not _enabled:
		return
	_time = fposmod(seconds, PERIOD)
	if _time != _last:
		_last = _time
		var phase := phase_at(_time)
		var fill := snow_at(_time)
		var active := phase.x != 0.0 or phase.z > 0.0
		var greener := phase.x == 1.0 or (phase.y == 1.0 and phase.z > 0.0)
		_stage_material.set_shader_parameter("shrine_season_active", active)
		_stage_material.set_shader_parameter("shrine_phase", phase)
		_stage_material.set_shader_parameter("shrine_winter_leaf", winter_leaf_at(_time))
		_post.set_shader_parameter("shrine_summer_palette", greener)
		_snow.visible = fill > 0.001
		_snow_material.set_shader_parameter("shrine_snow_fill", fill)
	_wind.tick(_time, camera)
	_snowfall.tick(_time)
