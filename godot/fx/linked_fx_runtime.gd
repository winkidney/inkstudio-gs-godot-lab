extends RefCounted
## Three scene-bound PixelFX performances. The plate clock is independent
## of the scene clock: a shot can freeze sunlight but still play its effects.

const FRAMES := {"moon_fireworks": 288, "arena_lightning": 246, "summit_cast": 288}
const INK_TINTS := {
	"moon_fireworks": [Vector3(0.77, 0.65, 0.46), Vector3(0.64, 0.71, 0.91), Vector3.ZERO],
	"arena_lightning": [Vector3(0.10, 0.15, 0.24), Vector3(0.12, 0.17, 0.25), Vector3(0.24, 0.17, 0.09)],
	"summit_cast": [Vector3(0.74, 0.38, 0.18), Vector3(0.93, 0.63, 0.30), Vector3(0.61, 0.32, 0.12)],
}

var program := ""
var _stage: Variant
var _reflection: Variant
var _debris: Variant
var _debris_script: Variant
var _targets: Array[ShaderMaterial] = []
var _enabled := true
var _last_frame := -1


func configure(name: String, dir: String, host: Node, sub: SubViewport,
		native: Array[MultiMeshInstance3D], water: Variant) -> bool:
	if not FRAMES.has(name) or native.size() != 1:
		push_error("Linked PixelFX expects one opaque native draw group")
		return false
	program = name
	var meta: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("receivers.json")))
	var rows := native[0].multimesh.instance_count
	var height := ceili(float(rows) / 512)
	var packed := FileAccess.get_file_as_bytes(dir.path_join("receivers.rgba"))
	if (not meta is Dictionary or meta.get("rows") != rows or meta.get("width") != 512
			or meta.get("height") != height or packed.size() != height * 512 * 4):
		push_error("Linked PixelFX receiver atlas does not match native instances")
		return false
	var texture := ImageTexture.create_from_image(Image.create_from_data(512, height, false, Image.FORMAT_RGBA8, packed))
	var plate_script := load("res://fx/linked_fx_stage.gd") as Script
	if plate_script == null or not plate_script.can_instantiate():
		return false
	_stage = plate_script.new()
	if not _stage.configure(sub, host, program):
		_stage.queue_free()
		return false
	_targets.append(native[0].material_override as ShaderMaterial)
	if program == "moon_fireworks":
		var mirror_script := load("res://fx/moon_fireworks_reflection.gd") as Script
		if water == null or mirror_script == null or not mirror_script.can_instantiate():
			clear()
			return false
		_reflection = mirror_script.new()
		if not _reflection.configure(water, _stage.plates):
			clear()
			return false
		_targets.append_array(water.native_mirrors)
	else:
		_debris_script = load("res://fx/arena_summit_debris.gd") as Script
		if _debris_script == null or not _debris_script.can_instantiate():
			clear()
			return false
		_debris = _debris_script.new(sub, program, meta)
	var colors: Array = INK_TINTS[program]
	for mat in _targets:
		mat.set_shader_parameter("linked_fx_receivers", texture)
		mat.set_shader_parameter("linked_fx_light_a", colors[0])
		mat.set_shader_parameter("linked_fx_light_b", colors[1])
		mat.set_shader_parameter("linked_fx_light_c", colors[2])
	return true


static func _burst(frame: int, first: int, held: int, last: int) -> float:
	if frame < first:
		return 0.0
	return 1.0 - smoothstep(float(held), float(last), float(frame))


static func _moon_gain(frame: int) -> Vector4:
	return Vector4(1.30 * _burst(frame, 49, 51, 98),
		1.27 * _burst(frame, 73, 76, 123), 0.0, 0.0)


func tick(seconds: float, camera: Camera3D) -> void:
	if not _enabled:
		return
	var frame := posmod(floori(seconds * 60.0 + 0.000001), int(FRAMES[program]))
	_stage.tick(seconds, camera)
	if _reflection:
		_reflection.sync(camera)
	if frame == _last_frame:
		return
	_last_frame = frame
	var gain: Vector4
	if _debris:
		_debris.tick(frame)
		gain = _debris_script.response(program, frame)
	else:
		gain = _moon_gain(frame)
	for mat in _targets:
		mat.set_shader_parameter("linked_fx_gain", gain)
		mat.set_shader_parameter("linked_fx_light_on", gain != Vector4.ZERO)


func set_enabled(on: bool) -> void:
	_enabled = on
	_last_frame = -1
	_stage.set_enabled(on)
	if _reflection:
		_reflection.set_enabled(on)
	if _debris:
		_debris.set_enabled(on)
	if not on:
		for mat in _targets:
			mat.set_shader_parameter("linked_fx_light_on", false)


func clear() -> void:
	set_enabled(false)
	if _reflection:
		_reflection.clear()
	if _debris:
		_debris.clear()
	_stage.clear()
	_stage.queue_free()
