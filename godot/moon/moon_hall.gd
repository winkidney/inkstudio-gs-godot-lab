extends RefCounted
## Shader-only colour animation on the verified C01 surface rows and pool.

const HALL_ROOT := "res://moon/"
const HALL_SURFACE := preload("res://moon/hall_splat.gdshader")
const HALL_EDGE := preload("res://moon/hall_edges.gdshader")
const HALL_AIR := preload("res://moon/hall_air.gdshader")
const FIRST_LAMPS := [23,43,62,79]
const NIGHT := Vector3(.46,.52,.655)
const RISE_END := 112
const INSERT_EYE := Vector3(3.503176,8.195693,10.778757)
const INSERT_BACK := Vector3(.1743694,.5446390,.8203436)
const INSERT_SIZE := 2.82162
const INSERT_SURFACE_GAIN := .46
const INSERT_WET_GAIN := .19
const INSERT_MIRROR_PAPER_GAIN := .66
const INSERT_AIR_GAIN := .34

var _camera: Camera3D
var _stage: SubViewport
var _water: ShaderMaterial
var _air: MeshInstance3D
var _air_mat: ShaderMaterial
var _mirror: ShaderMaterial
var _mats: Array[ShaderMaterial] = []
var _targets: Array[GeometryInstance3D] = []
var _original: Array[Material] = []
var _corners := PackedVector3Array()
var _view_state: Array = []
var _frame := -1
var _insert := 0.0
var _orbit_insert := false


static func phase(frame: int) -> Vector4:
	var q := Vector4.ZERO
	for lane in 4:
		q[lane] = .50 + .50*sin(float(frame)*(.192+.059*lane)+.81*lane)
	return q


static func light(frame: int) -> Vector4:
	var q := Vector4.ZERO
	var rock := phase(frame)
	for lane in 4:
		var age: float = float(frame-FIRST_LAMPS[lane])
		var pulse := .935 + .065*(rock[lane]-.5) + .027*sin(float(frame)*.62+2.73*lane)
		var click := .36*smoothstep(0.,2.,age)*(1.-smoothstep(3.,8.,age))
		q[lane] = smoothstep(0.,3.,age)*(pulse+click)
	return q


static func is_island_insert(f: int, size: float, eye: Vector3, back: Vector3) -> bool:
	return f >= 138 and f <= 222 and absf(size - INSERT_SIZE) < .04 \
		and eye.distance_squared_to(INSERT_EYE) < .04 and back.dot(INSERT_BACK) > .9995


static func _vec3(a: Array) -> Vector3:
	return Vector3(a[0],a[1],a[2])


func _load_texture(p: Dictionary, file: String, width: int, height: int) -> ImageTexture:
	var size := width*height*4
	if p.get("file")!=file or int(p.get("width",0))!=width or int(p.get("height",0))!=height or int(p.get("bytes",0))!=size:
		return null
	var location := HALL_ROOT.path_join(file)
	if FileAccess.get_sha256(location)!=p.get("gzip_sha256",""):
		return null
	var data := FileAccess.get_file_as_bytes(location).decompress(size,FileAccess.COMPRESSION_GZIP)
	if data.size()!=size:
		return null
	return ImageTexture.create_from_image(Image.create_from_data(width,height,false,Image.FORMAT_RGBA8,data))


func configure(base: MultiMeshInstance3D, stage: SubViewport, pool: SubViewport, optics: Variant, camera: Camera3D, orbit_insert := false) -> bool:
	_orbit_insert = orbit_insert
	var p: Variant = JSON.parse_string(FileAccess.get_file_as_string(HALL_ROOT.path_join("hall-light.json")))
	if not p is Dictionary or int(p.get("schema",0))!=1 or p.get("design")!="C01-A01" or int(p.get("width",0))!=512 \
		or int(p.get("native_rows",0))!=base.multimesh.instance_count or p.get("textures",[]).size()!=2:
		return false
	if FileAccess.get_sha256("res://assets/s15/native.bin")!=p.get("native_sha256",""):
		return false
	var row_height := int(p["row_height"])
	if row_height!=436:
		return false
	var receiver := _load_texture(p["textures"][0], "hall-surfaces.rgba.gz", 512, row_height*3)
	var wet := _load_texture(p["textures"][1], "hall-wet.rgba.gz", 160, 320)
	if not receiver or not wet:
		return false
	var mirror_node: MultiMeshInstance3D
	for src in pool.get_children():
		if src is MultiMeshInstance3D and src.multimesh == base.multimesh:
			mirror_node = src
			break
	if not mirror_node:
		return false
	_camera = camera
	_stage = stage
	_water = optics.material as ShaderMaterial
	var tangent := _vec3(p["wall_axis"])
	var normal := _vec3(p["wall_normal"])
	var centers := Vector4(p["panel_centers"][0],p["panel_centers"][1],p["panel_centers"][2],p["panel_centers"][3])
	_bind(base,HALL_SURFACE)
	_mirror = _bind(mirror_node,HALL_SURFACE)
	_mirror.set_shader_parameter("ink_clip_y",true)
	_mirror.set_shader_parameter("ink_min_y",float(optics.plane_y[0])+.001)
	for src: MultiMeshInstance3D in optics.edge_meshes:
		if src.multimesh == base.multimesh:
			_bind(src,HALL_EDGE)
	for mat in _mats:
		mat.set_shader_parameter("hall_surfaces",receiver)
		mat.set_shader_parameter("hall_row_height",row_height)
		mat.set_shader_parameter("hall_night_tint",NIGHT)
		mat.set_shader_parameter("hall_panel_centers",centers)
		mat.set_shader_parameter("hall_wall_axis",tangent)

	_water.set_shader_parameter("hall_wet_atlas",wet)
	_air = MeshInstance3D.new()
	_air.name = "C01HallWindowAir"
	var quad := QuadMesh.new()
	quad.size = Vector2(2,2)
	_air.mesh = quad
	_air.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_air.extra_cull_margin = 16000.0
	_air_mat = ShaderMaterial.new()
	_air_mat.shader = HALL_AIR
	_air_mat.render_priority = 122
	_air_mat.set_shader_parameter("facade_right",tangent)
	_air_mat.set_shader_parameter("facade_normal",normal)
	_air_mat.set_shader_parameter("centers",centers)
	_air_mat.set_shader_parameter("plane",float(p["plane"]))
	_air.material_override = _air_mat
	_camera.add_child(_air)
	for u: float in [centers.x-.62,centers.w+.62]:
		for y: float in [.69,2.91]:
			for d: float in [float(p["plane"])+.04,float(p["plane"])+1.50]:
				_corners.append(tangent*u + normal*d + Vector3.UP*y)
	return true


func _bind(target: GeometryInstance3D, shader: Shader) -> ShaderMaterial:
	var backup := target.material_override as ShaderMaterial
	var mat := backup.duplicate() as ShaderMaterial
	mat.shader = shader
	target.material_override = mat
	_targets.append(target)
	_original.append(backup)
	_mats.append(mat)
	return mat


func seek(f: int, petals: PackedVector4Array) -> void:
	_frame = f
	_insert = _camera_is_insert()
	_apply_lighting(f)
	_water.set_shader_parameter("hall_petals",petals)
	sync_camera()


func _camera_is_insert() -> float:
	if _camera.projection != Camera3D.PROJECTION_ORTHOGONAL:
		return 0.0
	if not _orbit_insert:
		return 1.0 if is_island_insert(_frame,_camera.size,_camera.global_position,_camera.global_basis.z) else 0.0
	# Carry the existing island contrast continuously through the slow push.
	# This does not touch window paper, lunar light or the wide exterior.
	var f := float(_frame)
	var scene_weight := smoothstep(101.0, 138.0, f) * (1.0 - smoothstep(222.0, 279.0, f))
	var framing := 1.0 - smoothstep(3.70, 6.80, _camera.size)
	var facing := smoothstep(.94, .99, _camera.global_basis.z.dot(INSERT_BACK))
	return scene_weight * framing * facing


func _insert_gain(gain: float) -> float:
	if _insert == 0.0:
		return 1.0
	if _insert == 1.0:
		return gain
	return lerpf(1.0,gain,_insert)


func _apply_lighting(f: int) -> void:
	var rock := phase(f)
	var lamps := light(f)
	var lunar := smoothstep(9.,96.,float(f))
	var rising := 2.*smoothstep(0.,float(RISE_END),float(f))
	# Keep the warm paper in the actual hall. Reduce the secondary light,
	# wet spill and reflected glow only for the verified rabbit insert.
	var reflected := lamps * _insert_gain(INSERT_MIRROR_PAPER_GAIN)
	for mat in _mats:
		mat.set_shader_parameter("hall_moon_power",lunar)
		mat.set_shader_parameter("hall_moon_phase",rising)
		mat.set_shader_parameter("hall_lamps",lamps)
		# Scale after receiver saturation, or four windows can still wash the island out.
		mat.set_shader_parameter("hall_receiver_scale",_insert_gain(INSERT_SURFACE_GAIN))
		mat.set_shader_parameter("hall_paper",reflected if mat == _mirror else lamps)
		mat.set_shader_parameter("hall_rock",rock)
	_air_mat.set_shader_parameter("gain",lamps * _insert_gain(INSERT_AIR_GAIN))
	_air.visible = lamps.length_squared() > .00001
	_water.set_shader_parameter("hall_water_lamps",lamps * _insert_gain(INSERT_WET_GAIN))
	_water.set_shader_parameter("hall_water_rock",rock)


func sync_camera() -> void:
	if not _air:
		return
	var insert := _camera_is_insert()
	if insert != _insert:
		_insert = insert
		_apply_lighting(_frame)
	if not _air.visible:
		return
	var view := [_camera.global_transform,_camera.size,_camera.fov,_camera.projection,_stage.size]
	if view==_view_state:
		return
	_view_state = view
	var lo := Vector2.INF
	var hi := -Vector2.INF
	for at in _corners:
		if _camera.is_position_behind(at):
			_air_mat.set_shader_parameter("viewport_clip",Vector4(-1.,-1.,1.,1.))
			return
		var cell := _camera.unproject_position(at)
		lo = lo.min(cell)
		hi = hi.max(cell)
	var size := Vector2(_stage.size)
	lo = (2.*(lo-Vector2.ONE*2.)/size-Vector2.ONE).clamp(-Vector2.ONE,Vector2.ONE)
	hi = (2.*(hi+Vector2.ONE*2.)/size-Vector2.ONE).clamp(-Vector2.ONE,Vector2.ONE)
	# The explicit POSITION is already in the Godot Vulkan canvas convention.
	_air_mat.set_shader_parameter("viewport_clip",Vector4(lo.x,lo.y,hi.x,hi.y))


func clear() -> void:
	for i in _targets.size():
		if is_instance_valid(_targets[i]):
			_targets[i].material_override = _original[i]
	_targets.clear()
	_original.clear()
	_mats.clear()
	if is_instance_valid(_air):
		_air.hide()
		_air.queue_free()
	_air = null
	_mirror = null
	_water = null
	_corners.clear()
	_view_state.clear()
	_frame = -1
	_insert = 0.0
