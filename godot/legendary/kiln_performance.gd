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

# Axial stations in the already verified air/portal passage. The deeper
# flame contracts before the arch and remains inside the 129-ray core.
const JET_STATIONS: Array[Vector2] = [
	Vector2(.032, .038), Vector2(.075, .071), Vector2(.14, .112), Vector2(.21, .158),
	Vector2(.28, .204), Vector2(.35, .242), Vector2(.42, .277), Vector2(.49, .262),
	Vector2(.58, .230), Vector2(.665, .143), Vector2(.735, .092), Vector2(.85, .088),
	Vector2(.96, .092), Vector2(1.09, .078), Vector2(1.24, .082), Vector2(1.50, .066),
]
const VENT_WIDTH := [.130, .177, .230, .320, .356, .291, .245, .169, .116, .067, .012]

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


func _tube(centers: PackedVector3Array, radius: PackedFloat32Array, u: Vector3, v: Vector3,
		sectors: int, time: float, base: int, phase: float, stagger: float) -> void:
	# Every cross-section closes in true world space. A curl is a second
	# volume touching the first, not a strip facing the camera or a soft shell.
	var rings: Array[PackedVector3Array] = []
	for j in centers.size():
		var ring := PackedVector3Array()
		for i in sectors:
			var angle := TAU * float(i) / sectors + phase + 0.14 * j
			var waft := 0.91 + 0.08 * sin(3.0 * angle + j * 0.52 - time * 13.4)
			var c := cos(angle)
			var d := sin(angle) * (0.91 + 0.10 * sin(j * 0.55 + phase))
			ring.append(centers[j] + (u * c + v * d) * radius[j] * waft)
		rings.append(ring)
	for j in rings.size() - 1:
		for i in sectors:
			var k := (i + 1) % sectors
			var angle := TAU * float(i) / sectors + phase + 0.14 * j
			var convection := sin(2.0 * angle + stagger * j - time * 19.0)
			var fold := cos(3.0 * angle - 0.58 * j + time * 9.2)
			var tone := base + roundi(1.29 * convection + 0.58 * fold)
			_face(rings[j][i], rings[j + 1][i], rings[j + 1][k], tone)
			_face(rings[j][i], rings[j + 1][k], rings[j][k], tone)
	for i in range(1, sectors - 1):
		_face(rings[0][0], rings[0][i + 1], rings[0][i], base)
		_face(rings[-1][0], rings[-1][i], rings[-1][i + 1], maxi(base - 1, 3))


static func _jet_radius(distance: float) -> float:
	for i in range(1, JET_STATIONS.size()):
		var a := JET_STATIONS[i - 1]
		var b := JET_STATIONS[i]
		if distance <= b.x:
			return lerpf(a.y, b.y, clampf(inverse_lerp(a.x, b.x, distance), 0.0, 1.0))
	return JET_STATIONS[-1].y


func _jet(t: float, power: float) -> void:
	var side := _axis.cross(Vector3.UP).normalized()
	var high := side.cross(_axis).normalized()
	var end := float(_meta.jet_end) * lerpf(.14, 1.0, pow(power, 0.62))
	var radial_gain := lerpf(.33, 1.0, pow(power, 0.67))
	var centers := PackedVector3Array()
	var profile := PackedFloat32Array()
	var at := PackedFloat32Array()
	for item in JET_STATIONS:
		if item.x < end - .008:
			at.append(item.x)
	at.append(end)
	for j in at.size():
		var distance := at[j]
		var limit := _jet_radius(distance) * radial_gain
		var before_wall := 1.0 - smoothstep(.61, .92, distance)
		var beat := t * 17.0 - distance * 12.5
		var walk := limit * 0.106 * before_wall * minf(1.0, distance / .18)
		var p := _mouth + _axis * distance + walk * (side * cos(beat) + high * sin(beat))
		var body := lerpf(0.88, 0.73 + 0.08 * sin(beat), before_wall)
		var tip := 1.0 - 0.72 * smoothstep(end * .89, end, distance)
		centers.append(p)
		profile.append(limit * body * tip)
	_tube(centers, profile, side, high, 14, t, 8, 0.14 * sin(t * 8.0), 0.90)

	if power < .27:
		return
	# Four lobes curl about the same nozzle. Their roots overlap the bright
	# interior, then spread into shoulders before folding back inside the
	# original clay portal. Small changes in longitudinal phase carry them on.
	for i in 4:
		centers.clear()
		profile.clear()
		var start := 0.048 + 0.038 * i
		var outer_end := minf(end - 0.015, 0.66 + 0.105 * i + 0.023 * sin(t * 15.0 + i))
		if outer_end <= start:
			continue
		for j in 9:
			var f := float(j) / 8.0
			var distance := lerpf(start, outer_end, f)
			var limit := _jet_radius(distance) * radial_gain
			var bulge := pow(maxf(0.0, sin(PI * f)), 0.62)
			var angle := TAU * i / 4.0 + t * 2.1 + 2.4 * f + 0.42 * sin(t * 15.0 - f * 8.0 + i)
			var center := _mouth + _axis * distance + (side * cos(angle) + high * sin(angle)) * limit * (0.28 + 0.48 * bulge)
			centers.append(center)
			profile.append(limit * (0.018 + bulge * (0.25 + 0.048 * sin(t * 23.0 - f * 13.0 + i))))
		_tube(centers, profile, side, high, 8, t, 5 + i % 2, i * 1.12, .55)


func _vent(t: float, power: float) -> void:
	# The first ring sits inside the real flue. Only open air above the lip
	# grows outward. A connected, asymmetric body keeps a readable flame
	# throughout the burst even if one curling lobe is seen end-on.
	var sway := t * 3.0 + 0.55 * sin(t * 7.0)
	var steer := Vector3(cos(sway), 0.0, sin(sway))
	var bank := Vector3(-steer.z, 0.0, steer.x)
	var height := float(_fixed_vent.rise_m) * power * (0.94 + .06 * sin(t * 14.0))
	var spread := lerpf(.31, 1.0, pow(power, .60))
	var centers := PackedVector3Array()
	var profile := PackedFloat32Array()
	for j in VENT_WIDTH.size():
		var f := float(j) / float(VENT_WIDTH.size() - 1)
		var curl := f * f * (0.21 + 0.16 * sin(t * 10.0 - f * 5.8))
		# With the head recovering behind the kiln, hot gas bends toward
		# the open side of the tray. The root and unaltered flue stay put.
		var draft := Vector3(.52, 0.0, -.33) * smoothstep(.34, .88, f)
		var shift := draft + steer * curl * .64 + bank * (0.16 * f * f * sin(t * 13.0 + f * 5.0))
		centers.append(_flue + Vector3.UP * (0.002 + pow(f, 1.13) * height) + shift * power)
		profile.append(float(VENT_WIDTH[j]) * spread * (0.95 + .05 * sin(f * 11.0 - t * 15.0)))
	_tube(centers, profile, Vector3.RIGHT, Vector3.BACK, 14, t, 7, .26, .63)

	for i in 3:
		centers.clear()
		profile.clear()
		var arm := sway + TAU * i / 3.0
		var radial := Vector3(cos(arm), 0.0, sin(arm))
		var tangent := Vector3(-radial.z, 0.0, radial.x)
		var after := (.57 + .15 * sin(t * 12.0 + TAU * i / 3.0)) * height
		for j in 8:
			var f := float(j) / 7.0
			var lobe := pow(maxf(0.0, sin(PI * f)), .68)
			var y := .089 * power + f * after
			var x := .057 + (0.46 + .045 * sin(t * 9.0 + i)) * f
			var z := .33 * f * f * sin(t * 9.4 + i * 2.2)
			centers.append(_flue + Vector3.UP * y + spread * (radial * x + tangent * z))
			profile.append(spread * (0.009 + (0.187 + 0.018 * i) * lobe))
		_tube(centers, profile, Vector3.RIGHT, Vector3.BACK, 8, t, 5 + (i % 2), arm, .82)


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
