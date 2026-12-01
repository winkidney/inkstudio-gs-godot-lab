extends RefCounted
## S20 only. Fixed geometry remains in native.bin. The sidecar contains the CCD
## keys for the head/neck, per-dab CAD light visibility and fixed-step embers.

const ART_HZ := 60.0
const WIDTH := 512
const SPARK_STRIDE := 8
const FIRE_SHADER := preload("res://legendary/kiln_fire.gdshader")
const FIRE := [
	Color("#9c4026"), Color("#bf5727"), Color("#d36826"), Color("#e58029"), Color("#f09634"),
	Color("#ffa942"), Color("#ffbc57"), Color("#ffc96b"), Color("#ffd783"), Color("#ffe8a6"),
]

var stage: MeshInstance3D
var _splat_mat: ShaderMaterial
var _meta: Dictionary
var _pose_time: PackedFloat64Array
var _pose_layer: PackedInt32Array
var _heat_time: PackedFloat64Array
var _spark_offsets: PackedInt32Array
var _sparks: PackedFloat32Array
var _fixed_jet: Dictionary
var _fixed_vent: Dictionary
var _mouth: Vector3
var _axis: Vector3
var _portal: float
var _flue: Vector3
var _p := PackedVector3Array()
var _c := PackedColorArray()
var _last_time := -INF
var _last_camera := Transform3D()
var _last_size := 0.0


func configure(dir: String, nodes: Array[MultiMeshInstance3D], viewport: SubViewport) -> bool:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("manifest.json")))
	if (not data is Dictionary or data.get("schema") != 1 or data.get("width") != WIDTH
			or nodes.size() != 1 or data.get("rows") != nodes[0].multimesh.instance_count):
		push_error("S20 performance does not match the opaque native rows")
		return false
	_meta = data
	_pose_time = PackedFloat64Array(_meta.pose_time)
	_pose_layer = PackedInt32Array(_meta.pose_layer)
	_heat_time = PackedFloat64Array(_meta.heat_time)
	_spark_offsets = PackedInt32Array(_meta.spark_offsets)
	_fixed_jet = _meta.jet
	_fixed_vent = _meta.vent
	_mouth = _cad(_fixed_jet.mouth_cad)
	_axis = _cad(_fixed_jet.unit_cad).normalized()
	_portal = -float(_fixed_jet.portal_front_y)
	_flue = _cad(_fixed_vent.origin_cad)
	var row_height := int(_meta.row_height)
	var pose_height := int(_meta.pose_height)
	var textures := {
		"bind": _texture(dir, "bind", row_height),
		"tri": _texture(dir, "tri", int(_meta.triangle_height)),
		"pose": _texture(dir, "pose", pose_height * int(_meta.pose_layer_count)),
		"heat": _texture(dir, "heat", row_height * _heat_time.size(), true),
	}
	_splat_mat = nodes[0].material_override as ShaderMaterial
	for table: String in textures:
		if not textures[table]:
			return false
		_splat_mat.set_shader_parameter("kiln_" + table, textures[table])
	_splat_mat.set_shader_parameter("kiln_row_height", row_height)
	_splat_mat.set_shader_parameter("kiln_pose_height", pose_height)
	_sparks = FileAccess.get_file_as_bytes(dir.path_join(_meta.files.spark.file)).to_float32_array()
	if (_spark_offsets.size() != roundi(_meta.period * ART_HZ) + 2
			or _spark_offsets[-1] * SPARK_STRIDE != _sparks.size() or _pose_time.size() != _pose_layer.size()):
		push_error("S20 key or spark table size does not match its manifest")
		return false
	stage = MeshInstance3D.new()
	var paint := ShaderMaterial.new()
	paint.shader = FIRE_SHADER
	stage.material_override = paint
	viewport.add_child(stage)
	return true


func _texture(dir: String, key: String, height: int, byte_data := false) -> ImageTexture:
	var bytes := FileAccess.get_file_as_bytes(dir.path_join(_meta.files[key].file))
	if bytes.size() != WIDTH * height * (4 if byte_data else 16):
		push_error("S20 invalid data texture " + key)
		return null
	return ImageTexture.create_from_image(Image.create_from_data(WIDTH, height, false,
		Image.FORMAT_RGBA8 if byte_data else Image.FORMAT_RGBAF, bytes))


func close() -> void:
	stage.hide()
	stage.queue_free()


static func _cad(xyz: Array) -> Vector3:
	return Vector3(xyz[0], xyz[2], -float(xyz[1]))


static func _key(times: PackedFloat64Array, t: float) -> Vector3:
	if t <= times[0]:
		return Vector3.ZERO
	if t >= times[-1]:
		return Vector3(times.size() - 1, times.size() - 1, 0)
	var hi := times.bsearch(t)
	if absf(t - times[hi]) < 0.00000001:
		return Vector3(hi, hi, 0)
	var lo := hi - 1
	return Vector3(lo, hi, inverse_lerp(times[lo], times[hi], t))


static func _pulse(t: float, onset: float, full: float, fall: float, off: float) -> float:
	return smoothstep(onset, full, t) * (1.0 - smoothstep(fall, off, t))


static func _envelope(t: float, spec: Dictionary) -> float:
	return _pulse(t, spec.onset_sec, spec.full_sec, spec.fall_sec, spec.off_sec)


func tick(seconds: float, camera: Camera3D) -> void:
	var t := fposmod(seconds, float(_meta.period))
	if t == _last_time and camera.transform == _last_camera and camera.size == _last_size:
		return
	_last_time = t
	_last_camera = camera.transform
	_last_size = camera.size
	var pose := _key(_pose_time, t)
	var a := _pose_layer[int(pose.x)]
	var b := _pose_layer[int(pose.y)]
	# Layer 0 is the exact rest geometry. No old tail drift while CCD is active.
	var moving := a != 0 or b != 0
	var inhale := 1.0 - smoothstep(0.0, 0.52, t) + smoothstep(float(_meta.pose_return), 7.14, t)
	_splat_mat.set_shader_parameter("kiln_pose_key", Vector3(a, b, pose.z))
	_splat_mat.set_shader_parameter("kiln_rig_active", moving)
	_splat_mat.set_shader_parameter("kiln_rest_breath", 0.0 if moving else clampf(inhale, 0.0, 1.0))
	_splat_mat.set_shader_parameter("kiln_heat_key", _key(_heat_time, t))
	var jet := _envelope(t, _fixed_jet)
	var vent := _envelope(t, _fixed_vent)
	var lick := 0.88 + 0.12 * sin(t * 70.0 + sin(t * 11.0))
	var door := maxf(_pulse(t, 2.04, 2.29, 2.58, 2.90) * 0.89, _pulse(t, 2.93, 3.22, 3.56, 4.27))
	var embers := _pulse(t, 2.14, 2.39, 3.48, 5.42)
	_splat_mat.set_shader_parameter("kiln_pulses", Vector4(jet * lick, 1.12 * door * lick, 1.46 * vent * lick, embers * 0.50))

	_p = PackedVector3Array()
	_c = PackedColorArray()
	if jet > 0.018:
		_jet(t, jet)
	if vent > 0.022:
		_vent(t, vent)
	if door > 0.14:
		_inner_hearth(t, door)
	_draw_sparks(t, camera)
	if _p.is_empty():
		stage.mesh = null
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _p
	arrays[Mesh.ARRAY_COLOR] = _c
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	stage.mesh = mesh


func _face(a: Vector3, b: Vector3, c: Vector3, index: int) -> void:
	var paint: Color = FIRE[clampi(index, 0, FIRE.size() - 1)]
	_p.append(a)
	_p.append(b)
	_p.append(c)
	_c.append(paint)
	_c.append(paint)
	_c.append(paint)


func _ribbon(points: PackedVector3Array, widths: PackedFloat32Array, normal: Vector3,
		tone: int, gain: float, front := -INF) -> void:
	for i in points.size() - 1:
		var crosswise := (points[i + 1] - points[i]).cross(normal).normalized()
		var a := points[i] - crosswise * widths[i] * gain
		var b := points[i] + crosswise * widths[i] * gain
		var c := points[i + 1] + crosswise * widths[i + 1] * gain
		var d := points[i + 1] - crosswise * widths[i + 1] * gain
		a.z = maxf(a.z, front)
		b.z = maxf(b.z, front)
		c.z = maxf(c.z, front)
		d.z = maxf(d.z, front)
		var paint := tone + (1 if i == 1 else 0)
		_face(a, b, c, paint)
		_face(a, c, d, paint)


func _jet(t: float, power: float) -> void:
	var side := _axis.cross(Vector3.UP).normalized()
	var high := side.cross(_axis).normalized()
	# The core continues to the coals. The wider envelope curls inward
	# before the brick face so the same cone does not clip through the arch.
	var end := float(_meta.jet_end) * lerpf(0.16, 1.0, power)
	var last: PackedFloat32Array = PackedFloat32Array([0.026, 0.035, 0.068, 0.101, 0.098])
	var rings: Array[PackedVector3Array] = []
	const SIDES := 14
	for j in last.size():
		var ring := PackedVector3Array()
		for i in SIDES:
			var az := TAU * i / SIDES + 0.025 * j * sin(38.0 * t)
			var r := last[j] * lerpf(0.51, 1.0, power) * (0.94 + 0.06 * sin(az * 3.0 + 37.0 * t - j * 0.92))
			ring.append(_mouth + _axis * lerpf(0.025, end, float(j) / (last.size() - 1.0)) +
				r * (side * cos(az) + high * sin(az)))
		rings.append(ring)
	for j in rings.size() - 1:
		for i in SIDES:
			var ni := (i + 1) % SIDES
			var bright := 6 + ((i + j + floori(t * 39.0)) % 4)
			_face(rings[j][i], rings[j + 1][i], rings[j + 1][ni], bright)
			_face(rings[j][i], rings[j + 1][ni], rings[j][ni], bright)
	if power < 0.25:
		return
	var shell: Array[PackedVector3Array] = []
	var profile: Array = _fixed_jet.outer_profile_m
	for j in profile.size():
		var ring := PackedVector3Array()
		for i in SIDES:
			var az := TAU * float(i) / SIDES + 0.26 * sin(27.0 * t - 0.39 * j) + 0.12 * j
			var wave := 0.80 + 0.12 * sin(az * 3.0 - 33.0 * t + 1.23 * j) + 0.08 * cos(az * 5.0 + 21.0 * t)
			var r := float(profile[j][1]) * wave * power
			var p := _mouth + _axis * float(profile[j][0]) + r * (cos(az) * side + sin(az) * high)
			ring.append(p)
		shell.append(ring)
	for j in shell.size() - 1:
		for i in SIDES:
			var ni := (i + 1) % SIDES
			var wave := sin(TAU * float(i) / SIDES * 3.0 + j * 1.52 - 32.0 * t)
			var tip := j > 2 and wave < -0.32
			var tone := 5 + roundi(1.8 * wave) + (1 if j < 2 else 0)
			# Varied end fronts expose small windows onto the brightest core.
			if not tip or j == 3:
				_face(shell[j][i], shell[j + 1][i], shell[j + 1][ni], tone)
			if not tip:
				_face(shell[j][i], shell[j + 1][ni], shell[j][ni], tone + 1)


func _vent(t: float, power: float) -> void:
	# Split ribbons taper back into the round chimney. They are crossed in
	# space so the bright crown remains legible from the side and from behind.
	for i in 9:
		var a := TAU * float(i) / 9.0
		var e := Vector3(cos(a), 0.0, sin(a))
		var side := Vector3(-e.z, 0, e.x)
		var wobble := 0.84 + 0.16 * sin(t * 29.0 + 4.0 * a)
		var h := float(_fixed_vent.rise_m) * power * wobble * (1.07 if i < 3 else 0.90)
		var bend := 0.23 + 0.34 * sin(a * 3.0 + t * 31.0)
		var p := PackedVector3Array([
			_flue + 0.035 * e,
			_flue + 0.075 * e + Vector3.UP * h * 0.17,
			_flue + 0.18 * e + Vector3.UP * h * 0.44,
			_flue + 0.39 * e + bend * side + Vector3.UP * h * 0.73,
			_flue + 0.50 * e + bend * side * 0.85 + Vector3.UP * h,
		])
		_ribbon(p, PackedFloat32Array([0.123, 0.245, 0.234, 0.156, 0.0]),
			e, 6 + (i % 3) if i < 3 else 2 + ((i + floori(t * 21.0)) % 5), power)


func _inner_hearth(t: float, power: float) -> void:
	# Just inside the original opening. Foreground brick can still occlude the
	# flash, including when the camera orbits past the side of the kiln.
	var c := Vector3(2.11, 1.206, _portal - 0.068)
	for i in 5:
		var x := (i - 2.0) * 0.153
		var r := sin(t * 46.0 + 2.6 * i)
		var f := c + Vector3(x, 0.015 * r, 0.003 * i)
		var h := (0.25 + 0.12 * r + 0.05 * ((i + 2) % 3)) * power
		_ribbon(PackedVector3Array([f, f + Vector3(r * 0.07, h * 0.33, 0),
			f + Vector3(-0.06 * r, h * 0.65, 0), f + Vector3(r * 0.12, h, 0)]),
			PackedFloat32Array([0.075, 0.115, 0.071, 0.0]), Vector3.FORWARD, 6 + i % 3, power)


func _draw_sparks(t: float, camera: Camera3D) -> void:
	var f := mini(floori(t * ART_HZ + 0.000001), _spark_offsets.size() - 2)
	var cell := camera.size / (camera.get_viewport() as SubViewport).size.y
	var view_z := camera.global_basis.z
	for i in range(_spark_offsets[f], _spark_offsets[f + 1]):
		var o := i * SPARK_STRIDE
		var previous := Vector3(_sparks[o], _sparks[o + 1], _sparks[o + 2])
		var p := Vector3(_sparks[o + 3], _sparks[o + 4], _sparks[o + 5])
		var life := _sparks[o + 7]
		var d := p - previous
		# Only unproject to art-cell size. This is a 3D trail with real depth, not
		# a high-resolution overlay or an extra screen blend.
		if d.cross(view_z).length() < cell * 0.60:
			d = camera.global_basis.y * cell * 1.20
		var width := maxf(cell * 0.51, _sparks[o + 6] * (0.30 + 0.37 * life))
		var side := d.cross(view_z).normalized() * width
		var q := p - d * (0.9 + life * 0.88)
		_face(q - side * 0.63, p - side, p + side, 2 + floori(6.7 * life))
		_face(q - side * 0.63, p + side, q + side * 0.63, 2 + floori(6.7 * life))
