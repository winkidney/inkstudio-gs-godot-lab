extends RefCounted
## Explicit director performance only. Stage geometry and the original solar
## backdrop remain the source of truth. The 3D density is static; every frame
## rasterizes the real posed CAD from the registered source.

const DATA := preload("res://legendary/whale_eclipse_data.tres")
const SPLAT := preload("res://ink_splat_solid.gdshader")
const SPLAT_BODY := preload("res://ink_splat.gdshaderinc")
const MEDIA_BODY := preload("res://ink_media.gdshaderinc")
const RESOLVE := preload("res://legendary/whale_eclipse_resolve.gdshader")
const MAP := preload("res://legendary/whale_eclipse_lightmap.gdshader")
const DUST := preload("res://legendary/whale_eclipse_dust.gdshader")
const WIDTH := 512
const SHADOW_SIZE := Vector2i(288, 224)
const SHADOW_RANGE := 30.0
const PERIOD := 480
const SWIM_STRIDE := 26
const SHADE: Array[Vector2] = [
	Vector2(65, 0), Vector2(91, .28), Vector2(112, .68), Vector2(129, 1),
	Vector2(147, 1), Vector2(169, .76), Vector2(191,.33), Vector2(211,0),
]
const SHAFTS: Array[Vector2] = [
	Vector2(0,.11), Vector2(18,.21), Vector2(61,.21), Vector2(95,.31),
	Vector2(119,.83), Vector2(128,.99), Vector2(134,1), Vector2(151,.96),
	Vector2(174,.65), Vector2(196,.28), Vector2(219,.21), Vector2(244,.04),
	Vector2(251,0), Vector2(415,0), Vector2(480,.11),
]
const CLOUDS: Array[Vector2] = [
	Vector2(0,.23), Vector2(18,.45), Vector2(66,.40), Vector2(109,.23),
	Vector2(134,.22), Vector2(164,.26), Vector2(187,.38), Vector2(219,.49),
	Vector2(246,.27), Vector2(272,0), Vector2(415,0), Vector2(480,.23),
]
const RETURN: Array[Vector2] = [
	Vector2(179,0), Vector2(194,.19), Vector2(205,.68), Vector2(216,1),
	Vector2(229,.50), Vector2(254,0),
]
const SUNWARD_RETURN: Array[Vector2] = [
	Vector2(216,1), Vector2(248,.59), Vector2(373,.66), Vector2(434,.65),
	Vector2(455,.53), Vector2(480,0),
]

static var _splat_variant: Shader
static var _resolve_variant: Shader
var _actor: MultiMeshInstance3D
var _old: Material
var _native: ShaderMaterial
var _resolve_mat: ShaderMaterial
var _map_mat: ShaderMaterial
var _dust_mat: ShaderMaterial
var _resolve_node: MeshInstance3D
var _map_view: SubViewport
var _dust_node: MultiMeshInstance3D
var _pose := PackedFloat32Array()
var _rig := PackedFloat32Array()
var _spine := PackedFloat32Array()
var _last := -1
var _app: Node
var _camera: Camera3D
var _sky_lens := 0.0
var _sunward := false
var _wallpaper_light := false


static func _programs() -> bool:
	if _splat_variant and _resolve_variant:
		return true
	# Keep EWA single-sourced. This optional stage replaces only s19's slow
	# browser beat, then evaluates pose and shade before the native projection.
	var needle := "COLOR.rgb = legendary_colour(COLOR.rgb, tag, INSTANCE_CUSTOM.z);"
	var legacy := "\n\t\tp = legendary_position(p, tag);"
	if SPLAT_BODY.code.count(needle) != 1 or SPLAT_BODY.code.count(legacy) != 1:
		push_error("s19 original splat motion hook no longer matches")
		return false
	var source := SPLAT_BODY.code.replace(legacy, "\n\t\tif (legendary_kind != 19) p = legendary_position(p, tag);")
	var body := '#include "res://legendary/whale_eclipse_relief.gdshaderinc"\n' + source.replace(needle, needle + """
		if (legendary_kind == 19) {
			mat3 axes = mat3(1.0);
			if (tag > 0) {
				p = whale_orbit(swim_local(p,tag,axes));
				mat3 r = whale_basis()*axes;
				cov = r * cov * transpose(r);
			}
			COLOR.rgb = whale_tint(COLOR.rgb,p,INSTANCE_ID,tag,INV_VIEW_MATRIX[2].xyz,axes);
		}
""")
	var splat := Shader.new()
	splat.code = SPLAT.code.replace('#include "res://ink_splat.gdshaderinc"', body)
	var shade := "return o;"
	var density := "return texture(field_tex, (q - field_lo) / (field_hi - field_lo)).r;"
	var integral := "float tau = exp(-field_density * ink_field_density(q) * length);"
	if (MEDIA_BODY.code.count(shade) != 1 or MEDIA_BODY.code.count(integral) != 1
			or MEDIA_BODY.code.count(density) != 1):
		push_error("s19 original lighthouse light hook no longer matches")
		return false
	var media := MEDIA_BODY.code.replace(shade,
		"return vec3(field_ambient) + (o - vec3(field_ambient)) * whale_visibility(q, .055);")
	media = media.replace(density, """
		float density = dot(texture(field_tex, (q - field_lo) / (field_hi - field_lo)).rg, whale_density_mix);
		if (whale_wallpaper_light && density > 0.0) {
			// Subtle density variation in the volume, so it follows the rays
			// and moves with depth instead of looking like screen-space grain.
			float drift = sin(q.x * 2.7 + q.z * 1.4 + whale_backlight_drift)
				* sin(q.y * 3.0 - q.z * .9);
			density *= .96 + .15 * drift;
		}
		return density;
""")
	# Empty voxels contribute exactly zero and need no light projection.
	media = media.replace(integral, """
				float sample_density = ink_field_density(q);
				if (sample_density <= 0.0) continue;
				float tau = exp(-field_density * sample_density * length);""")
	var resolve := Shader.new()
	resolve.code = RESOLVE.code.replace('#include "res://ink_media.gdshaderinc"', media)
	_splat_variant = splat
	_resolve_variant = resolve
	return true


static func _v(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


static func _axis_shader(mat: ShaderMaterial, orbit: Basis, shift: Vector3) -> void:
	mat.set_shader_parameter("whale_basis_x", orbit.x)
	mat.set_shader_parameter("whale_basis_y", orbit.y)
	mat.set_shader_parameter("whale_basis_z", orbit.z)
	mat.set_shader_parameter("whale_shift", shift)


func configure(app: Node) -> bool:
	if not _programs() or app == null:
		return false
	var style: Dictionary = app.get("style")
	var nodes: Array = app.get("native_nodes")
	var sub: SubViewport = app.get("sub")
	var options: Variant = JSON.parse_string(DATA.recipe)
	var camera: Camera3D = app.get("cam")
	if (not options is Dictionary or int(options.get("schema",0)) != 4
			or int(options.get("period",0)) != PERIOD or nodes.size() != 1 or not sub
			or int(options.get("swim_stride",0)) != SWIM_STRIDE or int(options.get("field_channels",0)) != 2
			or not camera or (camera.projection != Camera3D.PROJECTION_ORTHOGONAL
				and not (app.get("head_pose") != null and camera.projection == Camera3D.PROJECTION_FRUSTUM))
			or not style.has("legendaryMotion") or int(style.legendaryMotion.kind) != 19
			or style.get("wonderSun",{}).get("geometry_sha256","") != options.geometry_sha256):
		push_error("s19 eclipse needs the released L03-A01 native assembly and a supported camera")
		return false
	var geometry: PackedByteArray = DATA.bytes()
	if geometry.is_empty():
		return false
	var n := int(options.verts)
	var m := int(options.facets)
	var row_count := int(style.native.rows)
	var dims := Vector3i(int(options.dimensions[0]),int(options.dimensions[1]),int(options.dimensions[2]))
	var pose_start := n * 16 + m * 12
	var rig_start := pose_start + (PERIOD + 1) * 6 * 4
	var fog_start := rig_start + (PERIOD + 1) * SWIM_STRIDE * 4
	var mote_count: int = options.motes.size()
	var rho_start := fog_start + mote_count * (PERIOD + 1) * 8
	if (geometry.size() != rho_start + 2 * dims.x * dims.y * dims.z or options.spine_x.size() != 7
			or options.contacts.size() != 4 or mote_count < 1 or nodes[0].multimesh.instance_count != row_count):
		push_error("s19 eclipse resource offsets do not match native rows")
		return false
	var surf := FileAccess.get_file_as_bytes("res://assets/s19/sun-surfaces.bin")
	if surf.size() != row_count * 32:
		push_error("s19 physical normals do not match the CAD splats")
		return false
	var row_height := ceili(row_count * 2.0 / WIDTH)
	surf.resize(WIDTH * row_height * 16)
	var surfaces := ImageTexture.create_from_image(Image.create_from_data(
		WIDTH,row_height,false,Image.FORMAT_RGBAF,surf))
	var positions := PackedVector3Array()
	var tags := PackedColorArray()
	positions.resize(n)
	tags.resize(n)
	for i in n:
		var j := i * 16
		positions[i] = Vector3(geometry.decode_float(j),geometry.decode_float(j+4),geometry.decode_float(j+8))
		tags[i] = Color(geometry.decode_float(j+12)/255.0,0,0,1)
	var triangles := geometry.slice(n*16,pose_start).to_int32_array()
	_pose = geometry.slice(pose_start,rig_start).to_float32_array()
	_rig = geometry.slice(rig_start,fog_start).to_float32_array()
	_spine = PackedFloat32Array(options.spine_x)
	var density := _density(geometry.slice(rho_start),dims)
	if density == null:
		push_error("s19 eclipse density failed to upload")
		return false

	_app = app
	_camera = camera
	_sunward = app._stage_program_name() == "whale_sunward"
	_wallpaper_light = app.get("head_pose") != null
	_sky_lens = tan(deg_to_rad(float(style.camera.fov))*.5)
	var aperture := _v(options.source)
	# Use the same registered upper aperture, independent of the fan width.
	# Keep the original visual disk origin separate from this shadow sample.
	var light_eye := _v(options.shadow.source)
	var light := _shadow(sub, light_eye, positions, triangles, tags)
	_actor = nodes[0]
	_old = _actor.material_override
	_native = ShaderMaterial.new()
	_native.shader = _splat_variant
	_actor.material_override = _native
	_native.set_shader_parameter("legendary_kind",19)
	_native.set_shader_parameter("whale_surface",surfaces)
	var w: Variant = app.get("wonder_sun")
	if w and w.texture.texture_rd_rid.is_valid():
		_native.set_shader_parameter("wonder_sun_colors",w.texture)
		_native.set_shader_parameter("wonder_sun_on",true)
	_set_contacts(options.contacts)
	_resolve_mat = ShaderMaterial.new()
	_resolve_mat.shader = _resolve_variant
	_resolve_mat.render_priority = 114
	var sky: ShaderMaterial = app.get("sky_mat")
	var solar: Dictionary = style.wonderSky
	var band: Array = solar.bands[0]
	_resolve_mat.set_shader_parameter("whale_solar_backdrop",sky.get_shader_parameter("wonder_horizon"))
	_resolve_mat.set_shader_parameter("whale_solar_band",Vector4(band[0],band[1],band[2],band[3]))
	_resolve_mat.set_shader_parameter("whale_solar_size",Vector2(solar.w,solar.h))
	_resolve_mat.set_shader_parameter("whale_solar_tangent",tan(deg_to_rad(float(solar.orthoFov))*.5))
	_resolve_mat.set_shader_parameter("swim_sun_center",_v(options.solar_center))
	_resolve_mat.set_shader_parameter("swim_sun_radius",float(options.solar_radius))
	_resolve_mat.set_shader_parameter("swim_cloud_r",_v(options.cloud_basis[0]))
	_resolve_mat.set_shader_parameter("swim_cloud_u",_v(options.cloud_basis[1]))
	_resolve_mat.set_shader_parameter("swim_cloud_n",_v(options.cloud_basis[2]))
	_resolve_mat.set_shader_parameter("has_field",true)
	_resolve_mat.set_shader_parameter("field_lit",true)
	_resolve_mat.set_shader_parameter("field_lo",_v(options.field_lo))
	_resolve_mat.set_shader_parameter("field_hi",_v(options.field_hi))
	_resolve_mat.set_shader_parameter("field_tex",density)
	_resolve_mat.set_shader_parameter("field_ambient", .105 if _wallpaper_light else .028)
	_resolve_mat.set_shader_parameter("field_aniso", .18 if _wallpaper_light else .12)
	_resolve_mat.set_shader_parameter("field_density", .215 if _wallpaper_light else .205)
	_resolve_mat.set_shader_parameter("field_step",.32)
	_resolve_mat.set_shader_parameter("field_color",Vector3(.78,.73,.66))
	_resolve_mat.set_shader_parameter("light_n",1)
	_resolve_mat.set_shader_parameter("light_pos",PackedVector4Array([
		Vector4(light_eye.x,light_eye.y,light_eye.z,61.0),Vector4.ZERO,Vector4.ZERO,Vector4.ZERO]))
	_resolve_mat.set_shader_parameter("light_col",PackedVector4Array([
		Vector4(1.0,.81,.61,4.8 if _wallpaper_light else 4.1),Vector4.ZERO,Vector4.ZERO,Vector4.ZERO]))
	var tangent := tan(deg_to_rad(light.fov)*.5)
	var fit := Vector2(float(SHADOW_SIZE.y)/SHADOW_SIZE.x,1.0)/tangent
	_dust_mat = ShaderMaterial.new()
	_dust_mat.shader = DUST
	_dust_mat.render_priority = 116
	_dust_mat.set_shader_parameter("dust_field",density)
	_dust_mat.set_shader_parameter("dust_lo",_v(options.field_lo))
	_dust_mat.set_shader_parameter("dust_hi",_v(options.field_hi))
	_dust_mat.set_shader_parameter("dust_keep_silhouette",float(options.terrain_height))
	_dust_mat.set_shader_parameter("dust_solar_center",_v(options.solar_center))
	_dust_mat.set_shader_parameter("dust_solar_radius",float(options.solar_radius))
	_dust_mat.set_shader_parameter("dust_solar_tangent",tan(deg_to_rad(float(solar.orthoFov))*.5))
	_dust_mat.set_shader_parameter("dust_track",ImageTexture.create_from_image(
		Image.create_from_data(mote_count,PERIOD+1,false,Image.FORMAT_RGBAH,geometry.slice(fog_start,rho_start))))
	for mat: ShaderMaterial in [_resolve_mat,_native,_dust_mat]:
		mat.set_shader_parameter("whale_wallpaper_light", _wallpaper_light)
		mat.set_shader_parameter("whale_source",aperture)
		mat.set_shader_parameter("whale_shadow_eye",light_eye)
		mat.set_shader_parameter("whale_shadow_map",_map_view.get_texture())
		mat.set_shader_parameter("whale_shadow_x",light.global_basis.x)
		mat.set_shader_parameter("whale_shadow_y",light.global_basis.y)
		mat.set_shader_parameter("whale_shadow_z",light.global_basis.z)
		mat.set_shader_parameter("whale_shadow_lens",fit)
		mat.set_shader_parameter("whale_shadow_range",SHADOW_RANGE)

	_resolve_node = MeshInstance3D.new()
	_resolve_node.name = "WhaleEclipseArtDepth"
	var plane := QuadMesh.new()
	plane.size = Vector2(2,2)
	_resolve_node.mesh = plane
	_resolve_node.material_override = _resolve_mat
	_resolve_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_resolve_node.custom_aabb = AABB(Vector3(-200,-200,-200),Vector3(400,400,400))
	sub.add_child(_resolve_node)
	_make_dust(sub,options.motes)
	tick(0)
	return true


static func _density(bytes: PackedByteArray, dims: Vector3i) -> ImageTexture3D:
	var data: Array[Image] = []
	var stride := 2*dims.x*dims.y
	if bytes.size() != stride*dims.z:
		return null
	for z in dims.z:
		var i := stride*z
		data.append(Image.create_from_data(dims.x,dims.y,false,Image.FORMAT_RG8,bytes.slice(i,i+stride)))
	var result := ImageTexture3D.new()
	return result if result.create(Image.FORMAT_RG8,dims.x,dims.y,dims.z,false,data) == OK else null


func _set_contacts(contacts: Array) -> void:
	var hits := PackedVector4Array()
	var normals := PackedVector3Array()
	hits.resize(6)
	normals.resize(6)
	for i: int in contacts.size():
		var c: Dictionary = contacts[i]
		var p := _v(c.at)
		hits[i] = Vector4(p.x,p.y,p.z,c.footprint)
		normals[i] = _v(c.normal)
	_native.set_shader_parameter("whale_contacts",hits)
	_native.set_shader_parameter("whale_contacts_n",normals)


func _shadow(sub: SubViewport, source: Vector3, p: PackedVector3Array,
		f: PackedInt32Array, tags: PackedColorArray) -> Camera3D:
	_map_view = SubViewport.new()
	_map_view.name = "WhaleSolarDepth"
	_map_view.own_world_3d = true
	_map_view.size = SHADOW_SIZE
	_map_view.use_hdr_2d = true
	_map_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_map_view.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	sub.add_child(_map_view)
	var world_env := WorldEnvironment.new()
	world_env.environment = Environment.new()
	world_env.environment.background_mode = Environment.BG_COLOR
	world_env.environment.background_color = Color.WHITE
	_map_view.add_child(world_env)
	var camera := Camera3D.new()
	camera.fov = 79.0
	camera.near = .08
	camera.far = SHADOW_RANGE
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	_map_view.add_child(camera)
	camera.position = source
	camera.look_at(Vector3(0,3.20,0),Vector3.UP)
	camera.current = true
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = p
	arrays[Mesh.ARRAY_COLOR] = tags
	arrays[Mesh.ARRAY_INDEX] = f
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var stage := MeshInstance3D.new()
	stage.name = "WhalePosedCAD"
	stage.mesh = mesh
	stage.custom_aabb = AABB(Vector3(-9,0,-7),Vector3(18,11,15))
	stage.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_map_mat = ShaderMaterial.new()
	_map_mat.shader = MAP
	_map_mat.set_shader_parameter("whale_shadow_range",SHADOW_RANGE)
	stage.material_override = _map_mat
	_map_view.add_child(stage)
	return camera


func _make_dust(sub: SubViewport, points: Array) -> void:
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.use_custom_data = true
	var pearl := SphereMesh.new()
	pearl.radius = .5
	pearl.height = 1.0
	pearl.radial_segments = 7
	pearl.rings = 3
	mesh.mesh = pearl
	mesh.instance_count = points.size()
	for i: int in points.size():
		var p: Array = points[i]
		mesh.set_instance_transform(i, Transform3D.IDENTITY)
		mesh.set_instance_custom_data(i, Color(p[0],p[1],p[2],float(p[4])+.60*float(p[3])))
	_dust_node = MultiMeshInstance3D.new()
	_dust_node.name = "WhaleFloatingDust"
	_dust_node.multimesh = mesh
	_dust_node.material_override = _dust_mat
	_dust_node.custom_aabb = AABB(Vector3(-10,0,-9),Vector3(20,9,16))
	_dust_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sub.add_child(_dust_node)


static func _curve(frame: int, keys: Array[Vector2]) -> float:
	if frame < int(keys[0].x):
		return 0.0
	for i in range(1,keys.size()):
		var a := keys[i-1]
		var b := keys[i]
		if frame <= int(b.x):
			return lerpf(a.y,b.y,smoothstep(a.x,b.x,float(frame)))
	return keys[-1].y


static func phase_at(frame: int) -> Vector3:
	var t := posmod(frame,PERIOD)
	return Vector3(_curve(t,SHADE),_curve(t,SHAFTS),_curve(t,RETURN))


func tick(frame: int) -> void:
	if not is_instance_valid(_resolve_node):
		return
	var target: Vector3 = _app.get("look_target")
	# The wallpaper's frustum size is measured at the near plane, not at the artwork.
	var sky_span := _camera.size if _camera.projection == Camera3D.PROJECTION_ORTHOGONAL else float(_app.style.camera.size)
	var sky_eye := target + _camera.global_basis.z * (sky_span*.5/_sky_lens)
	_resolve_mat.set_shader_parameter("whale_sky_eye",sky_eye)
	_dust_mat.set_shader_parameter("dust_sky_eye",sky_eye)
	if _camera.projection == Camera3D.PROJECTION_FRUSTUM:
		var ndc_shift: Vector2 = _app.get("wallpaper_sky_ndc_shift")
		var sky_scale: Vector2 = _app.get("wallpaper_sky_scale")
		for mat: ShaderMaterial in [_resolve_mat, _dust_mat]:
			mat.set_shader_parameter("wallpaper_sky_ndc_shift", ndc_shift)
			mat.set_shader_parameter("wallpaper_sky_scale", sky_scale)
	var t := posmod(frame,PERIOD)
	if t == _last:
		return
	_last = t
	var j := t*6
	var shift := Vector3(_pose[j],_pose[j+1],_pose[j+2])
	var orbit := (Basis(Vector3.UP,deg_to_rad(_pose[j+3])) *
		Basis(Vector3.BACK,deg_to_rad(_pose[j+5])) *
		Basis(Vector3.RIGHT,deg_to_rad(_pose[j+4])))
	var k := t*SWIM_STRIDE
	var spine := PackedVector4Array()
	for i in 7:
		spine.append(Vector4(_spine[i],_rig[k+i],_rig[k+i+7],0.0))
	var state := phase_at(t)
	var cloud := _curve(t,CLOUDS)
	var lit_motes := 0.0
	if _sunward and t > 216:
		# Keep the same light point and shadow map after the eclipse. The
		# lens moves to the illuminated side; the four-shaft mix is unchanged.
		state.z = _curve(t,SUNWARD_RETURN)
		lit_motes = smoothstep(216.0, 255.0, float(t)) * state.z
	for mat: ShaderMaterial in [_native,_map_mat]:
		_axis_shader(mat,orbit,shift)
		mat.set_shader_parameter("swim_stations",spine)
		mat.set_shader_parameter("swim_glide",Vector3(_rig[k+14],_rig[k+15],_rig[k+16]))
		mat.set_shader_parameter("swim_jaw",Vector2(_rig[k+17],_rig[k+18]))
		mat.set_shader_parameter("swim_tail",Vector3(_rig[k+19],_rig[k+20],_rig[k+21]))
		mat.set_shader_parameter("swim_pec",Vector4(_rig[k+22],_rig[k+23],_rig[k+24],_rig[k+25]))
	_native.set_shader_parameter("whale_phase",state)
	_native.set_shader_parameter("whale_sunward_gain",lit_motes)
	_resolve_mat.set_shader_parameter("whale_phase",state)
	var mix := Vector2(state.y,cloud*1.12)
	if _wallpaper_light:
		# Keep a thinner layer even between eclipse beats in wallpaper mode.
		# The baked fan gaps, posed CAD shadows and timed peak stay intact.
		mix = (mix * Vector2(1.23, 1.14)).max(Vector2(.19, .14))
		_resolve_mat.set_shader_parameter("whale_backlight_drift", sin(TAU * float(t) / PERIOD) * .65)
	_resolve_mat.set_shader_parameter("whale_density_mix",mix)
	_resolve_mat.set_shader_parameter("swim_halo",maxf(cloud*1.23,state.x*.58))
	_resolve_node.visible = _wallpaper_light or state.x + state.y + cloud > .001
	_dust_node.show()
	_dust_mat.set_shader_parameter("dust_frame",t)
	_dust_mat.set_shader_parameter("dust_band_gain",mix)
	_dust_mat.set_shader_parameter("dust_sunward",lit_motes)
	_map_view.render_target_update_mode = (SubViewport.UPDATE_ONCE if _resolve_node.visible or state.z > .001
		else SubViewport.UPDATE_DISABLED)


func clear() -> void:
	if is_instance_valid(_actor):
		_actor.material_override = _old
	if is_instance_valid(_resolve_node):
		_resolve_node.hide()
		_resolve_node.queue_free()
	if is_instance_valid(_dust_node):
		_dust_node.hide()
		_dust_node.queue_free()
	if is_instance_valid(_map_view):
		_map_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_map_view.queue_free()
	_actor = null
	_resolve_node = null
	_dust_node = null
	_dust_mat = null
	_map_view = null
	_native = null
	_old = null
	_map_mat = null
	_resolve_mat = null
	_app = null
	_camera = null
	_last = -1
