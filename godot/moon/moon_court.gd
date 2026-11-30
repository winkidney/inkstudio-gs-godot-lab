extends RefCounted
## C01 sparse petals and pose. Evaluate the authored inputs for any 30 Hz tick,
## including a seek straight to a capture tick; no state or frame is replayed.

var recipe: Dictionary
var impacts: Array[Dictionary] = []
var bone_rows := PackedVector4Array()
var effects: MultiMeshInstance3D
var still_water: MeshInstance3D
var last_tick := -1
var native := true
var show_fx := true
var _island := PackedVector2Array()
var _buffer := PackedFloat32Array()


func _init(stage: SubViewport, spec: Dictionary) -> void:
	recipe = spec
	for point: Array in spec["island"]:
		_island.append(Vector2(point[0], point[1]))
	for drop: Dictionary in spec["drops"]:
		impacts.append(contact(drop))
	assert(impacts.size() == 2 and impacts[0]["kind"] == "water" and impacts[1]["kind"] == "island",
		"C01 petals must resolve to a wet hit and a dry hit")
	effects = MultiMeshInstance3D.new()
	effects.name = "C01PetalAndRippleSplats"
	effects.multimesh = MultiMesh.new()
	effects.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	effects.multimesh.use_colors = true
	effects.multimesh.use_custom_data = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	effects.multimesh.mesh = quad
	effects.multimesh.instance_count = spec["drops"].size() + int(spec["ring"]["capacity"])
	effects.custom_aabb = AABB(Vector3(-6, .4, -6), Vector3(12, 5, 12))
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://ink_splat_soft.gdshader")
	# The optical resolve uses the opaque color/depth. Small surface ripples
	# must draw after the water, still depth tested against the bank and arch.
	mat.render_priority = 121
	effects.material_override = mat
	effects.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_buffer.resize(20 * effects.multimesh.instance_count)
	stage.add_child(effects)
	still_water = _flat_water()
	still_water.visible = false
	stage.add_child(still_water)
	tick(0.0)


func in_island(x: float, z: float) -> bool:
	var hit := false
	var j := _island.size() - 1
	for i in _island.size():
		var a := _island[i]
		var b := _island[j]
		if ((a.y > z) != (b.y > z)) and x < (b.x - a.x) * (z - a.y) / (b.y - a.y) + a.x:
			hit = not hit
		j = i
	return hit


func wet(x: float, z: float) -> bool:
	var r: float = recipe["radius"]
	return x*x + z*z < r*r and not in_island(x,z)


func receiver(x: float, z: float) -> Array:
	var bridge: Dictionary = recipe["bridge"]
	var a: float = bridge["ends"][0]
	var c: float = bridge["ends"][1]
	if x >= a and x <= c and absf(z - float(bridge["z"])) <= float(bridge["width"]) *.5:
		var center := (a+c)*.5
		var half := (c-a)*.5
		var rise: float = bridge["rise"]
		var r := (half*half + rise*rise)/(2*rise)
		return ["bridge",float(recipe["deckY"])+rise-r+sqrt(maxf(0,r*r-(x-center)*(x-center)))]
	if in_island(x,z):
		return ["island",float(recipe["islandY"])]
	if wet(x,z):
		return ["water",float(recipe["waterY"])]
	var outer: float = recipe["ringOuter"]
	return ["bank",float(recipe["deckY"]) if x*x+z*z <= outer*outer else .46]


func position(drop: Dictionary, at_tick: int) -> Vector3:
	var dt := (at_tick-float(drop["tick"])) / float(recipe["hz"])
	var p: Array = drop["from"]
	var d: Array = drop["drift"]
	return Vector3(p[0]+d[0]*dt,p[1]-.5*float(recipe["gravity"])*dt*dt,p[2]+d[1]*dt)


func contact(drop: Dictionary) -> Dictionary:
	for t in range(int(drop["tick"])+1,int(recipe["cycle"])):
		var p := position(drop,t)
		var r := receiver(p.x,p.z)
		if p.y <= r[1]:
			return {"tick":t,"kind":r[0],"at":[p.x,r[1],p.z]}
	return {}


func sample(at_tick: int) -> Dictionary:
	var petals := []
	for i in recipe["drops"].size():
		var d: Dictionary = recipe["drops"][i]
		var h := impacts[i]
		if at_tick < int(d["tick"]) or (not h.is_empty() and at_tick >= int(h["tick"])):
			petals.append(null)
		else:
			var p := position(d,at_tick)
			petals.append([p.x,p.y,p.z])
	var rings := []
	var r: Dictionary = recipe["ring"]
	for h in impacts:
		if h.is_empty() or h["kind"] != "water":
			continue
		var age := at_tick-int(h["tick"])
		if age < 0 or age >= int(r["life"]):
			continue
		var strength := 1.0-age/float(r["life"])
		rings.append({"at":h["at"],"radius":float(r["start"])+age*float(r["speed"]),
			"alpha":float(r["gain"])*strength*strength})
	return {"petals":petals,"rings":rings}


func pose(at_tick: int) -> PackedVector4Array:
	var w := at_tick*TAU/float(recipe["cycle"])
	var breath := .013*(1-cos(3*w))
	var pivot: Array = recipe["pivots"][2]
	var hinge: Array = recipe["pivots"][3]
	# Tilt the ears locally, then use the same world-Y gaze as the head.
	var gaze := Transform3D(Basis(Vector3.UP,.189*sin(w)),Vector3.ZERO)
	var center := Vector3(pivot[0],pivot[1],pivot[2])
	gaze.origin = center-gaze.basis*center+Vector3.UP*breath
	var ear := Transform3D(Basis(Vector3.BACK,.138*sin(2*w)),Vector3.ZERO)
	var attach := Vector3(hinge[0],hinge[1],hinge[2])
	ear.origin = attach-ear.basis*attach
	var rows := PackedVector4Array()
	for m: Transform3D in [Transform3D.IDENTITY,Transform3D(Basis.IDENTITY,Vector3.UP*breath),gaze,gaze*ear]:
		rows.append(Vector4(m.basis.x.x,m.basis.y.x,m.basis.z.x,m.origin.x))
		rows.append(Vector4(m.basis.x.y,m.basis.y.y,m.basis.z.y,m.origin.y))
		rows.append(Vector4(m.basis.x.z,m.basis.y.z,m.basis.z.z,m.origin.z))
	return rows

func tick(t: float) -> bool:
	var at := posmod(roundi(t*float(recipe["hz"])),int(recipe["cycle"]))
	if at == last_tick:
		return false
	last_tick = at
	bone_rows = pose(at)
	var current := sample(at)
	var r: Dictionary = recipe["ring"]
	var p: Dictionary = recipe["petal"]
	var petals: Array = current["petals"]
	var rings: Array = current["rings"]
	var petal_sigma := float(p["sigma"])*float(p["sigma"])
	var petal_thick := float(p["thickness"])*float(p["thickness"])
	for i in petals.size():
		_row(i,petals[i],p["density"],petal_sigma,petal_thick,petal_sigma,0.0,p["color"])
	for i in int(r["capacity"]):
		var u := cos(TAU*i/float(r["capacity"]))
		var v := sin(TAU*i/float(r["capacity"]))
		var a: Variant = null
		var width := .018
		var alpha := 0.0
		if rings.size()>0:
			var k: Dictionary = rings[0]
			var x := float(k["at"][0])+u*float(k["radius"])
			var z := float(k["at"][2])+v*float(k["radius"])
			if wet(x,z):
				a = [x,float(recipe["waterY"])+float(r["lift"]),z]
			width = maxf(.018,float(k["radius"])*TAU/float(r["capacity"])*.72)
			alpha = float(k["alpha"])
		var wide := width*width
		var narrow := .018*.018
		_row(petals.size()+i,a,alpha,u*u*narrow+v*v*wide,.006*.006,v*v*narrow+u*u*wide,u*v*(narrow-wide),r["color"])
	effects.multimesh.buffer = _buffer
	return true


func _row(i: int, at: Variant, alpha: float, xx: float, yy: float, zz: float, xz: float, color: Array) -> void:
	var o := i*20
	var put: Array = at if at is Array else [0.0,-40.0,0.0]
	_buffer[o] = xx
	_buffer[o+2] = xz
	_buffer[o+3] = put[0]
	_buffer[o+5] = yy
	_buffer[o+7] = put[1]
	_buffer[o+8] = xz
	_buffer[o+10] = zz
	_buffer[o+11] = put[2]
	_buffer[o+12] = float(color[0])/255.0
	_buffer[o+13] = float(color[1])/255.0
	_buffer[o+14] = float(color[2])/255.0
	_buffer[o+15] = alpha*.25 if at is Array else 0.0
	_buffer[o+19] = 50.0


func mode(value: bool) -> void:
	native = value
	effects.visible = native and show_fx
	still_water.visible = not native


func _flat_water() -> MeshInstance3D:
	# GDGS is a static comparison path without the native splat depth inputs
	# needed by the optical pass. A one-piece masked matte keeps the basin dark.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r: float = recipe["radius"]
	var grid := 64
	var step := 2.0*r/grid
	var y: float = recipe["waterY"]
	for j in grid:
		for i in grid:
			var x := -r+i*step
			var z := -r+j*step
			if not wet(x+step*.5,z+step*.5):
				continue
			for p in [Vector3(x,y,z),Vector3(x+step,y,z),Vector3(x+step,y,z+step),
					Vector3(x,y,z),Vector3(x+step,y,z+step),Vector3(x,y,z+step)]:
				st.add_vertex(p)
	var plate := MeshInstance3D.new()
	plate.name = "C01MatteWaterForGDGS"
	plate.mesh = st.commit()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_color = Color.html("#25314c")
	plate.material_override = material
	plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return plate


func clear() -> void:
	effects.hide()
	effects.queue_free()
	still_water.hide()
	still_water.queue_free()
