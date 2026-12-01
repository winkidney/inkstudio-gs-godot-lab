extends RefCounted
## W01 director take. The only new receivers are the four baked, occluded
## torch fields. Sun shadows still trace the existing splat companion CAD.

const WonderSun := preload("res://wonders/wonder_sun.gd")
const CatalogPlate := preload("res://fx/pixel_fx_catalog_plate.gd")
const FrameSplats := preload("res://ink_frame_splats.gd")
const SOLAR := preload("res://wonders/arena_daynight_sun.glsl")
const BOARD := preload("res://wonders/arena_torch_board.gdshader")
const SETUP := "res://wonders/arena_daynight_setup.json"
const FIELD := "res://wonders/arena_daynight_masks.rgba.gz"
const NATIVE := "res://assets/s16/native.bin"
const FPS := 60
const FRAMES := 348

var _sun: WonderSun
var _root: Node3D
var _sparks: FrameSplats
var _plates: Array[CatalogPlate] = []
var _keys: Array[Vector4] = []
var _cues := PackedInt32Array()
var _fires: Array[Array] = []
var _tracks: Array[Dictionary] = []
var _started := PackedByteArray()
var _last_frame := -1
var _last_light_frame := -1
var _sparks_live := false


func configure(app: Node) -> bool:
	if _root != null or not app.sub or not app.wonder_sun:
		return false
	var info: Variant = JSON.parse_string(FileAccess.get_file_as_string(SETUP))
	if not info is Dictionary or int(info.get("schema", 0)) != 1 or int(info.get("fps", 0)) != FPS \
			or int(info.get("frames", 0)) != FRAMES or info.get("torches", []).size() != 4 \
			or info.get("rows", 0) != app.style.native.rows \
			or info.get("cad_sha256", "") != app.style.wonderSun.geometry_sha256 \
			or info.get("native_sha256", "") != FileAccess.get_sha256(NATIVE):
		push_error("Arena torch data does not match W01 CAD and native splat order")
		return false
	var count := int(info.rows) * 4
	var weights := FileAccess.get_file_as_bytes(FIELD).decompress(count, FileAccess.COMPRESSION_GZIP)
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	if weights.size() != count or hash.update(weights) != OK or hash.finish().hex_encode() != info.receiver_sha256:
		push_error("Invalid arena torch receiver field")
		return false
	var previous := -1
	for row: Array in info.linear_sun_keys:
		if row.size() != 4 or int(row[0]) <= previous or int(row[0]) >= FRAMES:
			return false
		previous = int(row[0])
		_keys.append(Vector4(row[0], row[1], row[2], row[3]))
	if _keys.size() < 2 or _keys[0].x != 0.0:
		return false
	_root = Node3D.new()
	_root.name = "ArenaDayNight"
	app.sub.add_child(_root)
	for def: Dictionary in info.torches:
		if not _make_plate(app, def, float(info.world_texel)):
			return false
		_cues.append(int(def.cue))
		for row: Array in def.sparks:
			var positions := PackedFloat32Array(row[3])
			if positions.size() < 6 or positions.size() % 3 != 0:
				return false
			var rgb := int(row[2])
			_tracks.append({"at": int(def.cue) + int(row[0]), "radius": float(row[1]), "xyz": positions,
				"count": floori(float(positions.size()) / 3.0),
				"color": Vector3((rgb >> 16) & 255, (rgb >> 8) & 255, rgb & 255) / 255.0})
	_sparks = FrameSplats.new(_root, _tracks.size())
	_started.resize(_plates.size())
	if not app.wonder_sun.attach_arena(SOLAR.get_spirv(), weights):
		return false
	_sun = app.wonder_sun
	return true


func tick(frame: int) -> void:
	if _sun == null:
		return
	var at := posmod(frame, FRAMES)
	if at < _last_frame:
		for i in _plates.size():
			_hide_fire(i)
		_last_light_frame = -1
	_update_torches(at)
	if at == _last_frame:
		return
	_last_frame = at
	_update_sparks(at)
	# The original shadow caster runs at 30 Hz. Maintain its cadence in a 60 Hz
	# take and catch the exact, even ignition beats in the same dispatch.
	var lighting_frame := at - posmod(at, 2)
	if lighting_frame != _last_light_frame:
		_last_light_frame = lighting_frame
		var sun := _solar_key(lighting_frame)
		var gains := Vector4.ZERO
		for i in _cues.size():
			gains[i] = _torch_gain(lighting_frame - _cues[i], i)
		_sun.arena_light(sun.x, sun.y, sun.z, gains)


func clear() -> void:
	if _sun:
		_sun.detach_arena()
		_sun = null
	if is_instance_valid(_root):
		_root.hide()
		_root.queue_free()
	_root = null
	_sparks = null
	_plates.clear()
	_cues.clear()
	_fires.clear()
	_tracks.clear()
	_keys.clear()
	_started.clear()
	_last_frame = -1
	_last_light_frame = -1
	_sparks_live = false


func _make_plate(app: Node, def: Dictionary, unit: float) -> bool:
	var p := CatalogPlate.new()
	var position: Array = def.pivot
	p.position = Vector3(position[0], position[1], position[2])
	_root.add_child(p)
	if not p.configure("fire/torch", false, app):
		return false
	var fx := p.effect as PfxEffect
	fx.take = int(def.take)
	fx.light = 0.0
	p.source_canvas.canvas_cull_mask = CatalogPlate.COLOR_AND_COVERAGE
	var material := p.board.material_override as ShaderMaterial
	material.shader = BOARD
	material.set_shader_parameter("source_canvas", p.source_canvas.get_texture())
	var redundant := p.coverage_canvas
	p.coverage_canvas = p.source_canvas
	redundant.queue_free()
	var size := Vector2(p.source_canvas.size)
	var quad := p.board.mesh as QuadMesh
	quad.size = size * unit
	quad.center_offset = Vector3((0.5 * size.x - fx.position.x) * unit,
		(fx.position.y - 0.5 * size.y) * unit, 0.0)
	p.board.extra_cull_margin = quad.size.length()
	p.board.show()
	p.source_canvas.render_target_update_mode = SubViewport.UPDATE_ONCE
	var fire: Array[CanvasItem] = []
	for child in fx.get_children():
		if child is GPUParticles2D:
			child.hide()
			fire.append(child)
	_plates.append(p)
	_fires.append(fire)
	return not fire.is_empty()


func _hide_fire(i: int) -> void:
	var plate := _plates[i]
	var fx := plate.effect as PfxEffect
	fx.speed = 0.0
	for child: CanvasItem in _fires[i]:
		child.hide()
	plate.source_canvas.render_target_update_mode = SubViewport.UPDATE_ONCE
	_started[i] = 0


func _update_torches(frame: int) -> void:
	var delta := _root.get_process_delta_time()
	for i in _plates.size():
		var age := frame - _cues[i]
		if age < 0:
			if _started[i]:
				_hide_fire(i)
			continue
		var plate := _plates[i]
		var fx := plate.effect as PfxEffect
		var just_started := _started[i] == 0
		if just_started:
			for child: CanvasItem in _fires[i]:
				child.show()
			plate.play(false)
			_started[i] = 1
		if delta > 0.0:
			var remaining := float(age + 1) / FPS - fx.t
			var speed := maxf(0.0, remaining / delta)
			if not is_equal_approx(fx.speed, speed):
				fx.speed = speed
		if just_started or age <= 8:
			var alpha := smoothstep(0.0, 7.0, float(age + 1))
			for child: CanvasItem in _fires[i]:
				child.self_modulate.a = alpha


func _solar_key(frame: int) -> Vector3:
	for i in range(1, _keys.size()):
		var a := _keys[i - 1]
		var b := _keys[i]
		if frame <= b.x:
			var u := (float(frame) - a.x) / (b.x - a.x)
			return Vector3(a.y, a.z, a.w).lerp(Vector3(b.y, b.z, b.w), u)
	var end: Vector4 = _keys.back()
	return Vector3(end.y, end.z, end.w)


static func _torch_gain(age: int, i: int) -> float:
	if age < 0:
		return 0.0
	var f := float(age + 1)
	var t := f / FPS
	var live := .93 + .065 * sin(TAU * ((3.32 + .24 * i) * t + .13 * i)) \
		+ .028 * sin(TAU * ((7.38 - .31 * i) * t + .087 * i))
	var flare := .22 * smoothstep(0.0, 4.0, f) * (1.0 - smoothstep(5.0, 15.0, f))
	return smoothstep(0.0, 8.0, f) * live + flare


static func _position(xyz: PackedFloat32Array, i: int) -> Vector3:
	i *= 3
	return Vector3(xyz[i], xyz[i + 1], xyz[i + 2])


func _update_sparks(frame: int) -> void:
	if frame < _cues[0] and not _sparks_live:
		return
	var active := false
	_sparks.begin()
	for d in _tracks:
		var age := frame - int(d.at)
		var count := int(d.count)
		if age < 0 or age >= count:
			continue
		active = true
		var xyz: PackedFloat32Array = d.xyz
		var p := _position(xyz, age)
		var q := _position(xyz, maxi(age - 1, 0))
		var fade := minf(1.0, float(count - age) / 5.0)
		_sparks.streak(p, p.lerp(q, .72), float(d.radius) * lerpf(.5, 1.0, fade),
			d.color, lerpf(1.05, 3.2, fade))
	if active or _sparks_live:
		_sparks.finish()
	_sparks_live = active
