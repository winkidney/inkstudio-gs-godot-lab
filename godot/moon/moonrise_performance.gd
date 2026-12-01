extends RefCounted
## Director-only moonrise. The original C01 / fireworks renders never call this.

const FRAMES := 480
const STRIDE := 20
const NATIVE_ROWS := 223064
const MOON_FIRST := 222374
const DISC_ROWS := NATIVE_ROWS - MOON_FIRST
const AMBER_RANGES := [Vector2i(110636, 428), Vector2i(221726, 648)]
const WEST_CASE := Vector2i(111064, 520)
const PAW_RANGES := [Vector2i(3900, 780), Vector2i(6240, 780)]
const ORIGINAL_MOON := Vector3(5.287737, 3.593971, -3.642615)
const MOON_START := Vector3(-7.81018966, 1.30, -9.02543076)
const MOON_END := Vector3(-8.42926477, 2.95, -8.63858970)
const MOON_RADIUS := 0.91
const EAST := Vector3(3.113107, 2.661, -1.328214)
const WEST := Vector3(-1.685, 2.585, -0.635)
const WEST_BRANCH := Vector3(-1.292626, 3.040224, -0.624732)
const MORTAR_AT := Vector3(1.623, 1.057, 0.817)
const FLIGHT_A := MORTAR_AT + Vector3(0.096, 0.239, 0.016)
const FLIGHT_B := Vector3(2.86, 5.26, 2.16)
const FLIGHT_C := Vector3(MOON_END.x * .51, 6.25, MOON_END.z * .55)
const TRAIL_ROWS := 23
const FIRST_DOT := 208
const HIT := 328
const PETAL_START := [12, 4]
const PETAL_HITS := [108, 116]
const PETAL_AT := [Vector3(1.97,.65,-.25), Vector3(-3.088,.65,-.089)]
const PETAL_WIND := [Vector3(.23,0,.125), Vector3(-.88,0,.26)]
const SCALE_WEST := 0.78
const SPHERE_SHADER := preload("res://moon/moonrise_splat.gdshader")
const PROP_SHADER := preload("res://moon/moonrise_prop.gdshader")
const Hall := preload("res://moon/moon_hall.gd")

var _stage: SubViewport
var _cam: Camera3D
var _pool: SubViewport
var _court: Variant
var _water: Variant
var _owned: Array[Node3D] = []
var _base: MultiMeshInstance3D
var _skin: MultiMeshInstance3D
var _base_rest := PackedFloat32Array()
var _skin_rest := PackedFloat32Array()
var _base_visible := -1
var _moon := MultiMesh.new()
var _moon_local := PackedFloat32Array()
var _moon_world := Vector3.INF
var _moon_mats: Array[ShaderMaterial] = []
var _west_mats: Array[ShaderMaterial] = []
var _east_mats: Array[ShaderMaterial] = []
var _pestle: MeshInstance3D
var _pestle_mirror: MeshInstance3D
var _halo: MeshInstance3D
var _trail: MultiMesh
var _trail_values := PackedFloat32Array()
var _hall := Hall.new()
var _petals: Array[MeshInstance3D] = []
var _petal_waves := PackedVector4Array()
var _last := -1
var _active := false
var _director_mirror := false
var _mirror_pose := Transform3D.IDENTITY
var _mirror_grid := Vector2i.ZERO
var _mirror_lens := Vector4.ZERO
var _mirror_projection := -1
var _mirror_source := Vector3.INF
var _mirror_tick := -1


func configure(app: Node) -> bool:
	var native: Array = app.get("native_nodes")
	var skin: Array = app.get("skin_nodes")
	_stage = app.get("sub")
	_cam = app.get("cam")
	_water = app.get("garden_water")
	_court = app.get("moon_court")
	if _active or not _stage or not _cam or not _water or not _court or native.size() != 1 or skin.size() != 1:
		return false
	if _water.pass_nodes.size() != 1 or _water.cameras.size() != 1:
		return false
	_pool = _water.pass_nodes[0]
	_director_mirror = app.get("reel") != null
	_base = native[0] as MultiMeshInstance3D
	_skin = skin[0] as MultiMeshInstance3D
	if _base.multimesh.instance_count != NATIVE_ROWS or _skin.multimesh.instance_count != 7800:
		push_error("Moonrise needs the verified C01 native and original rabbit row counts")
		return false
	_base_rest = _base.multimesh.buffer
	_skin_rest = _skin.multimesh.buffer
	if not _row_layout_matches():
		push_error("Moonrise assumes the C01-A01 moon, lamp and forepaw rows in the verified export")
		return false
	var support: Array = _court.receiver(MORTAR_AT.x, MORTAR_AT.z)
	if support[0] != "island" or absf(float(support[1]) - MORTAR_AT.y) > 0.008:
		push_error("Moonrise mortar has lost its actual C01 island support")
		return false
	for at: Vector3 in PETAL_AT:
		var wet: Array = _court.receiver(at.x, at.z)
		if wet[0] != "water" or not is_equal_approx(float(wet[1]), at.y):
			push_error("Moonrise petal no longer lands on the verified pool surface")
			return false

	# Remove only the old disk suffix and two east diffuser runs. Upload the
	# original full scene once, never on a per-frame path. Its mirror still
	# shares exactly the same large MultiMesh.
	_base_visible = _base.multimesh.visible_instance_count
	var house := _base_rest.duplicate()
	for span: Vector2i in AMBER_RANGES:
		for i in range(span.x, span.x + span.y):
			house[i * STRIDE + 15] = 0.0
	_base.multimesh.buffer = house
	_base.multimesh.visible_instance_count = MOON_FIRST
	var paws := _skin_rest.duplicate()
	for group in PAW_RANGES.size():
		var span: Vector2i = PAW_RANGES[group]
		for i in range(span.x, span.x + span.y):
			paws[i * STRIDE + 16] = 4.0 + group
			paws[i * STRIDE + 17] = 4.0 + group
	_skin.multimesh.buffer = paws

	_make_moon()
	_make_lamps()
	_make_mortar_and_pestle()
	_make_stars()
	_make_petals()
	_water.set_moonrise_sources(true)
	_active = true
	if not _hall.configure(_base, _stage, _pool, _water, _cam, app._stage_program_name() == "moonrise_orbit"):
		push_error("Moonrise hall requires the verified C01 window, surface and wet data")
		clear()
		return false
	tick(0)
	return true


func _read_at(bytes: PackedFloat32Array, row: int) -> Vector3:
	var o := row * STRIDE
	return Vector3(bytes[o + 3], bytes[o + 7], bytes[o + 11])


func _row_layout_matches() -> bool:
	if _base_rest.size() != NATIVE_ROWS * STRIDE or _skin_rest.size() != 7800 * STRIDE:
		return false
	for i in range(MOON_FIRST, NATIVE_ROWS):
		if absf(_read_at(_base_rest, i).distance_to(ORIGINAL_MOON) - 0.584) > 0.001:
			return false
	for span: Vector2i in AMBER_RANGES:
		for i in range(span.x, span.x + span.y):
			if _read_at(_base_rest, i).distance_to(EAST) > 0.43:
				return false
	for span: Vector2i in PAW_RANGES:
		for i in range(span.x, span.x + span.y):
			if _read_at(_skin_rest, i).distance_to(Vector3(1.293, 1.05, 0.795)) > 0.16:
				return false
	return true


func _slice(span: Vector2i) -> PackedFloat32Array:
	return _base_rest.slice(span.x * STRIDE, (span.x + span.y) * STRIDE)


func _new_mm(mesh: Mesh, n: int, custom: bool) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = custom
	mm.mesh = mesh
	mm.instance_count = n
	return mm


func _source_material(kind: int, mirror: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SPHERE_SHADER
	m.set_shader_parameter("moonrise_source", kind)
	m.set_shader_parameter("moonrise_mirror", mirror)
	if mirror:
		m.set_shader_parameter("ink_clip_y", true)
		m.set_shader_parameter("ink_min_y", float(_water.plane_y[0]) + 0.001)
	return m


func _mm_layer(mesh: MultiMesh, material: ShaderMaterial, mirror := false) -> MultiMeshInstance3D:
	var n := MultiMeshInstance3D.new()
	n.multimesh = mesh
	n.material_override = material
	n.custom_aabb = AABB(Vector3(-13, -4, -13), Vector3(26, 20, 26))
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if mirror:
		n.layers = _water.cameras[0].cull_mask
		_pool.add_child(n)
	else:
		_stage.add_child(n)
	_owned.append(n)
	return n


func _small_splat_pair(mm: MultiMesh, kind: int) -> Array[ShaderMaterial]:
	var mats: Array[ShaderMaterial] = []
	for mirror: bool in [false, true]:
		var mat := _source_material(kind, mirror)
		_mm_layer(mm, mat, mirror)
		mats.append(mat)
	return mats


func _make_moon() -> void:
	_moon = _new_mm(_base.multimesh.mesh, DISC_ROWS, true)
	_moon_local = _slice(Vector2i(MOON_FIRST, DISC_ROWS))
	var ratio := MOON_RADIUS / 0.584
	for i in DISC_ROWS:
		var o := i * STRIDE
		var p := (_read_at(_moon_local, i) - ORIGINAL_MOON) * ratio
		_moon_local[o + 3] = p.x
		_moon_local[o + 7] = p.y
		_moon_local[o + 11] = p.z
		for a: int in [0,1,2,4,5,6,8,9,10]:
			_moon_local[o + a] *= ratio * ratio
	_moon_mats = _small_splat_pair(_moon, 1)


func _shift_to_west(source: PackedFloat32Array) -> PackedFloat32Array:
	var clone := source.duplicate()
	for i in int(source.size() / float(STRIDE)):
		var o := i * STRIDE
		var p := WEST + (_read_at(clone, i) - EAST) * SCALE_WEST
		clone[o + 3] = p.x
		clone[o + 7] = p.y
		clone[o + 11] = p.z
		for a: int in [0,1,2,4,5,6,8,9,10]:
			clone[o + a] *= SCALE_WEST * SCALE_WEST
	return clone


func _make_lamps() -> void:
	var glass := PackedFloat32Array()
	for span: Vector2i in AMBER_RANGES:
		glass.append_array(_slice(span))
	var east_glass := _new_mm(_base.multimesh.mesh, 1076, true)
	east_glass.buffer = glass
	_east_mats = _small_splat_pair(east_glass, 2)
	var west_glass := _new_mm(_base.multimesh.mesh, 1076, true)
	west_glass.buffer = _shift_to_west(glass)
	_west_mats = _small_splat_pair(west_glass, 2)

	var housing := _new_mm(_base.multimesh.mesh, WEST_CASE.y, true)
	housing.buffer = _shift_to_west(_slice(WEST_CASE))
	_mm_layer(housing, _base.material_override as ShaderMaterial)
	var bounced := _base.material_override.duplicate() as ShaderMaterial
	bounced.set_shader_parameter("ink_clip_y", true)
	bounced.set_shader_parameter("ink_min_y", float(_water.plane_y[0]) + 0.001)
	_mm_layer(housing, bounced, true)
	# The eave trial's source was behind the detailed native parapet in the
	# mirror. Use the existing west cassia branch as a real attachment point
	# over an unobstructed wet gap, still only one added lantern.
	var hanger_end := WEST + Vector3.UP * ((3.076 - EAST.y) * SCALE_WEST)
	var arm_end := Vector3(hanger_end.x, WEST_BRANCH.y, hanger_end.z)
	var iron := _prop_material(0x4b3e53)
	_rod(WEST_BRANCH, arm_end, 0.022, iron)
	_rod(arm_end, hanger_end, 0.012, iron)


func _pigment(hex: int) -> Vector3:
	return Vector3((hex >> 16) & 255, (hex >> 8) & 255, hex & 255) / 255.0


func _prop_material(hex: int, luminous := false, mode := 0) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = PROP_SHADER
	mat.set_shader_parameter("pigment", _pigment(hex))
	mat.set_shader_parameter("rim", _pigment(0xdcd7dd))
	mat.set_shader_parameter("luminous", luminous)
	mat.set_shader_parameter("pigment_mode", mode)
	return mat


func _prop(mesh: Mesh, material: ShaderMaterial, mirror := false) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = material
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if mirror:
		n.layers = _water.cameras[0].cull_mask
		_pool.add_child(n)
	else:
		_stage.add_child(n)
	_owned.append(n)
	return n


func _rod(from: Vector3, to: Vector3, radius: float, mat: ShaderMaterial) -> void:
	var s := CylinderMesh.new()
	s.height = from.distance_to(to)
	s.top_radius = radius
	s.bottom_radius = radius
	s.radial_segments = 6
	var axis := (to - from).normalized()
	var right := axis.cross(Vector3.FORWARD).normalized()
	var b := Basis(right, axis, right.cross(axis))
	for mirror: bool in [false, true]:
		_prop(s, mat, mirror).transform = Transform3D(b, (from + to) * 0.5)


func _lathe(p: Vector2, angle: float) -> Vector3:
	return Vector3(p.x * cos(angle), p.y, p.x * sin(angle))


func _make_mortar_and_pestle() -> void:
	# A closed 12-sided foot, actual rim and recessed stone interior.
	var profile := [
		Vector2(0.0, 0.0), Vector2(0.137, 0.0), Vector2(0.168, 0.058),
		Vector2(0.192, 0.174), Vector2(0.212, 0.223), Vector2(0.169, 0.223),
		Vector2(0.123, 0.103), Vector2(0.071, 0.091), Vector2(0.0, 0.091)]
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in range(profile.size() - 1):
		for i in 12:
			var u := i * TAU / 12.0
			var v := (i + 1) * TAU / 12.0
			var a := _lathe(profile[j], u)
			var b := _lathe(profile[j], v)
			var c := _lathe(profile[j + 1], u)
			var d := _lathe(profile[j + 1], v)
			for p: Vector3 in [a,c,b,b,c,d]:
				tool.set_color(Color(0,1,1,1) if j == 3 or j == 4 else Color.WHITE)
				tool.add_vertex(p)
	tool.generate_normals()
	var bowl := tool.commit()
	var stone := _prop_material(0xb4b4c8, false, 1)
	for mirror: bool in [false, true]:
		_prop(bowl, stone, mirror).position = MORTAR_AT
	var handle := CylinderMesh.new()
	handle.height = 0.36
	handle.top_radius = 0.045
	handle.bottom_radius = 0.053
	handle.radial_segments = 8
	var wooden := _prop_material(0xce9462)
	_pestle = _prop(handle, wooden)
	_pestle_mirror = _prop(handle, wooden, true)


func _halo_mesh() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Left/right broken rays, not a soft halo or a screen-space post pass.
	for i in 48:
		if i % 7 == 0 or i % 7 == 1:
			continue
		var a := i * TAU / 48.0
		var b := (i + 0.81) * TAU / 48.0
		var i0 := Vector3(cos(a), sin(a), 0.0)
		var i1 := Vector3(cos(b), sin(b), 0.0)
		for p: Vector3 in [i0, i0 * 1.065, i1, i1, i0 * 1.065, i1 * 1.065]:
			tool.add_vertex(p)
	return tool.commit()


func _make_stars() -> void:
	var glint := SphereMesh.new()
	glint.radial_segments = 4
	glint.rings = 2
	glint.radius = 1.0
	glint.height = 1.84
	_trail = _new_mm(glint, TRAIL_ROWS, false)
	_trail.visible_instance_count = 0
	_trail_values.resize(TRAIL_ROWS * 16)
	var star_mat := _prop_material(0xffffff, true, 2)
	_mm_layer(_trail, star_mat)
	_mm_layer(_trail, star_mat, true)
	_halo = _prop(_halo_mesh(), _prop_material(0xf1dfa8, true))
	_halo.hide()


static func moon_position(f: int) -> Vector3:
	# Actual background geometry climbs from behind the eaves. Its position
	# also drives the three occluded moonlight directions in the receiver atlas.
	return MOON_START.lerp(MOON_END, smoothstep(0.0, float(Hall.RISE_END), float(f)))


static func trail_position(u: float) -> Vector3:
	var q := 1.0 - u
	return FLIGHT_A*q*q*q + FLIGHT_B*3.0*q*q*u + FLIGHT_C*3.0*q*u*u + MOON_END*u*u*u


static func trail_guard(u: float) -> float:
	# Narrow the stars at the two verified canopy gaps; keep both the centreline
	# and the real tangent radius plus transverse motion clear of the old crown.
	var low := 1.0 - .63*smoothstep(.148,.194,u)*(1.0-smoothstep(.265,.315,u))
	var high := 1.0 - .83*smoothstep(.247,.304,u)*(1.0-smoothstep(.385,.437,u))
	return minf(low,high)


static func petal_position(i: int, f: int, gravity := 1.62) -> Vector3:
	var duration := float(PETAL_HITS[i] - PETAL_START[i]) / 60.0
	var remaining := float(PETAL_HITS[i] - f) / 60.0
	var height := .5 * gravity * (duration * duration - pow(duration - remaining, 2.0))
	return PETAL_AT[i] - PETAL_WIND[i] * remaining + Vector3.UP * height


func _make_petals() -> void:
	var body := SphereMesh.new()
	body.radius = .06
	body.height = .068
	body.radial_segments = 5
	body.rings = 2
	var pigment := _prop_material(0xe8e4ca, true)
	for i in PETAL_AT.size():
		_petals.append(_prop(body, pigment))
	_petal_waves.resize(PETAL_AT.size())


func _animate_petals(f: int) -> void:
	for i in _petals.size():
		var at: Vector3 = PETAL_AT[i]
		var age := float(f-int(PETAL_HITS[i])) / 60.0
		var p := _petals[i]
		p.visible = f >= int(PETAL_START[i]) and age < 0.0
		if p.visible:
			p.position = petal_position(i, f, float(_court.recipe["gravity"]))
			p.rotation.y = f * .09
		_petal_waves[i] = Vector4(at.x, at.z, age, 3.15 if age >= 0.0 and age < 3.0 else 0.0)


func _animate_moon(f: int) -> void:
	var at := moon_position(f)
	if at != _moon_world:
		_moon_world = at
		var now := _moon_local.duplicate()
		for i in DISC_ROWS:
			var o := i * STRIDE
			now[o + 3] += at.x
			now[o + 7] += at.y
			now[o + 11] += at.z
		_moon.buffer = now
	var brighten := smoothstep(float(HIT - 1), float(HIT + 3), float(f)) * (1.0 - smoothstep(float(HIT + 6), float(HIT + 22), float(f)))
	for m in _moon_mats:
		m.set_shader_parameter("moonrise_moon_flash", 0.54 * brighten)
	var spread := float(f - HIT) / 26.0
	_halo.visible = spread >= 0.0 and spread < 1.0
	if _halo.visible:
		var size := MOON_RADIUS * lerpf(1.07, 1.44, smoothstep(0.0, 1.0, spread))
		_halo.global_transform = Transform3D(_cam.global_basis.scaled(Vector3.ONE * size), at + _cam.global_basis.z * 0.06)


func _animate_lanterns(f: int) -> void:
	var west := smoothstep(51.0, 59.0, float(f))
	var east := smoothstep(91.0, 99.0, float(f))
	for m in _west_mats:
		m.set_shader_parameter("moonrise_lamp_mix", west)
	for m in _east_mats:
		m.set_shader_parameter("moonrise_lamp_mix", east)


func _pitch_about(at: Vector3, angle: float, lift: Vector3) -> Transform3D:
	var r := Basis(Vector3.BACK, angle)
	return Transform3D(r, at - r * at + lift)


func _rows_matrix(rows: PackedVector4Array, i: int) -> Transform3D:
	var x := rows[i * 3]
	var y := rows[i * 3 + 1]
	var z := rows[i * 3 + 2]
	return Transform3D(Basis(Vector3(x.x,y.x,z.x), Vector3(x.y,y.y,z.y), Vector3(x.z,y.z,z.z)), Vector3(x.w,y.w,z.w))


func _push_pose(rows: PackedVector4Array) -> void:
	_skin.material_override.set_shader_parameter("bone_rows", rows)
	_water.update_bones(rows)


func _animate_rabbit(f: int) -> void:
	f = maxi(0, f - 44)
	var live := smoothstep(70.0, 88.0, float(f)) * (1.0 - smoothstep(157.0, 174.0, float(f)))
	var press := 1.0 if f > 158 else 0.5 + 0.5 * cos((float(f) - 120.0) * TAU / 24.0)
	var angle := lerpf(0.67, 0.43, live)
	var height := 0.294 + 0.222 * (1.0 - press) * live
	var axis := Basis(Vector3.BACK, angle)
	_pestle.transform = Transform3D(axis, MORTAR_AT + Vector3(-0.069, height, 0.015))
	_pestle_mirror.transform = _pestle.transform
	var input: PackedVector4Array = _court.bone_rows
	input = input.duplicate()
	input.resize(18)
	var gaze := _pitch_about(Vector3(1.32,1.28,.795), -.11 - .14*press, Vector3(.048, .126 + .155*(1.0-press), 0.0))
	var ears := _pitch_about(Vector3(1.35,1.35,.795), -.095 * press, Vector3.ZERO)
	var body := _pitch_about(Vector3(1.125,1.10,.795), .34-.16*press, Vector3(.030,.051+.15*(1.0-press),0))
	var grip := _pestle.position + axis.y * 0.025
	var paw_centers := [Vector3(1.293,1.05,.842), Vector3(1.293,1.05,.748)]
	var a := grip + Vector3(-.070,-.021,+.026) - Vector3(paw_centers[0])
	var b := grip + Vector3(-.083,-.035,-.027) - Vector3(paw_centers[1])
	var staged := [Transform3D.IDENTITY, body, gaze, gaze*ears,
		Transform3D(Basis.IDENTITY,a), Transform3D(Basis.IDENTITY,b)]
	for i in staged.size():
		var original := _rows_matrix(input, i) if i < 4 else Transform3D.IDENTITY
		var m := original.interpolate_with(staged[i], live)
		input[i*3] = Vector4(m.basis.x.x,m.basis.y.x,m.basis.z.x,m.origin.x)
		input[i*3+1] = Vector4(m.basis.x.y,m.basis.y.y,m.basis.z.y,m.origin.y)
		input[i*3+2] = Vector4(m.basis.x.z,m.basis.y.z,m.basis.z.z,m.origin.z)
	_push_pose(input)


func _animate_flight(f: int) -> void:
	var used := 0
	var colors := [0xfff6de, 0xf1dfa8, 0xe8e4ca, 0xefb575]
	for i in TRAIL_ROWS:
		var u := (float(f) - FIRST_DOT - 2.56 * i) / float(HIT - FIRST_DOT)
		if u < 0.0 or u >= 1.0:
			continue
		var p := trail_position(u)
		var t := (trail_position(minf(1.0, u + .005)) - p).normalized()
		var n := Vector3.UP.cross(t).normalized()
		var k := t.cross(n).normalized()
		var plume := smoothstep(0.0, 0.125, u)
		var guard := trail_guard(u)
		p += (n * sin(i*2.04 + u*8.0) * .067 + k * cos(i*2.3) * .062) * plume * guard
		var release := lerpf(0.32, 1.0, plume)
		var radius := (0.170 if i % 4 == 0 else 0.126) * (1.0 - float(i) / 50.0) * release * guard
		var x := n * radius
		var y := k * radius
		var z := t * radius * (1.85 if i % 4 == 0 else 1.40)
		var o := used * 16
		_trail_values[o] = x.x
		_trail_values[o + 1] = y.x
		_trail_values[o + 2] = z.x
		_trail_values[o + 3] = p.x
		_trail_values[o + 4] = x.y
		_trail_values[o + 5] = y.y
		_trail_values[o + 6] = z.y
		_trail_values[o + 7] = p.y
		_trail_values[o + 8] = x.z
		_trail_values[o + 9] = y.z
		_trail_values[o + 10] = z.z
		_trail_values[o + 11] = p.z
		var color := _pigment(colors[i % colors.size()])
		_trail_values[o + 12] = color.x
		_trail_values[o + 13] = color.y
		_trail_values[o + 14] = color.z
		_trail_values[o + 15] = 1.0
		used += 1
	if used > 0:
		_trail.buffer = _trail_values
	_trail.visible_instance_count = used


func _source_region(mirror: Camera3D, center: Vector3, extent: float) -> Vector4:
	var lo := Vector2.INF
	var hi := -Vector2.INF
	for i in 8:
		var offset := Vector3(-1.0 if i & 1 else 1.0, -1.0 if i & 2 else 1.0, -1.0 if i & 4 else 1.0)
		var world := center + offset * extent
		if mirror.is_position_behind(world):
			return Vector4(0.0, 0.0, 1.0, 1.0)
		var p := mirror.unproject_position(world)
		lo = lo.min(p)
		hi = hi.max(p)
	# The optical shader sees the pre-flipped source UV. The guard pixels
	# cover rounding at the viewport edge as well as all native splat kernels.
	var grid := Vector2(_pool.size)
	return Vector4(1.0 - (hi.x + 2.0) / grid.x, (lo.y - 2.0) / grid.y,
		1.0 - (lo.x - 2.0) / grid.x, (hi.y + 2.0) / grid.y)


func _sync_mirror(f: int) -> void:
	var mirror: Camera3D = _water.cameras[0]
	var lens := Vector4(mirror.size, mirror.fov, mirror.near, mirror.far)
	var moved := _mirror_pose != mirror.global_transform or _mirror_grid != _pool.size or _mirror_lens != lens \
		or _mirror_projection != mirror.projection
	if not _director_mirror:
		# In stationary interactive playback a fresh capture every two 60 Hz
		# local ticks is enough. Never reuse one on a camera/zoom/grid change,
		# a seek, an ignition/arrival, or when writing the director frames.
		var cue := (f >= 51 and f <= 59) or (f >= 91 and f <= 99) or (f >= HIT - 1 and f <= HIT + 7)
		for start: int in Hall.FIRST_LAMPS:
			cue = cue or (f >= start and f < start + 9)
		if not moved and _mirror_tick >= 0 and f >= _mirror_tick and (f >> 1) == (_mirror_tick >> 1) and not (cue and _mirror_tick != f):
			return
		_pool.render_target_update_mode = SubViewport.UPDATE_ONCE
	_mirror_tick = f
	if not moved and _mirror_source == _moon_world:
		return
	_mirror_pose = mirror.global_transform
	_mirror_grid = _pool.size
	_mirror_lens = lens
	_mirror_projection = mirror.projection
	_mirror_source = _moon_world
	_water.set_moonrise_optical_regions(PackedVector4Array([
		_source_region(mirror, _moon_world, 1.04), _source_region(mirror, EAST, 0.49),
		_source_region(mirror, WEST, 0.41)]))


func tick(frame: int) -> void:
	if not _active:
		return
	var f := posmod(frame, FRAMES)
	if f == _last:
		if _halo.visible:
			_animate_moon(f)
		_hall.sync_camera()
		_sync_mirror(f)
		return
	_last = f
	_animate_moon(f)
	_animate_lanterns(f)
	_animate_rabbit(f)
	_animate_flight(f)
	_animate_petals(f)
	_hall.seek(f, _petal_waves)
	_sync_mirror(f)


func clear() -> void:
	if not _active:
		return
	_active = false
	_hall.clear()
	_water.set_moonrise_sources(false)
	if is_instance_valid(_base):
		_base.multimesh.buffer = _base_rest
		_base.multimesh.visible_instance_count = _base_visible
	if is_instance_valid(_skin):
		_skin.multimesh.buffer = _skin_rest
		_push_pose(_court.bone_rows)
	for n in _owned:
		if is_instance_valid(n):
			n.hide()
			n.queue_free()
	_owned.clear()
	_petals.clear()
	_petal_waves.clear()
	_last = -1
	_moon_world = Vector3.INF
	_base_rest.clear()
	_skin_rest.clear()
