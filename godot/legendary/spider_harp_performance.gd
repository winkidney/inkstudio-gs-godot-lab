extends RefCounted
## The arm solves the original two distal lengths. Moving silk and dew share
## the same world curve; only the original CAD receiver rows accept light.

const FRAMES := 324
const FLY_START := 136.0
const IMPACT := 196.0
const RECEIVERS := "res://legendary/spider_harp_receivers"

const FrameSplats := preload("res://ink_frame_splats.gd")
const P2 := Vector3(2.40, 5.13, 1.4454)
const P3 := Vector3(3.11, 4.68, 1.8018)
const P4 := Vector3(3.88, 2.466, 1.98)
const SPANS := [4.18, 4.20, 3.92]
const SAG := [0.84, 1.03, 0.81]
const H := [3.96, 3.69, 2.99]
const Z := [-1.85, -0.59, 0.69]
const AMBER := Vector3(0.96078431, 0.84705882, 0.67450980)
const PEARL := Vector3(0.95294118, 0.90196078, 0.80784314)
const AQUA := Vector3(0.72549020, 0.87058824, 0.88235294)
const PALE := Vector3(0.90588235, 0.94117647, 0.91372549)
const DULL := Vector3(0.808, 0.697, 0.537)

var _solid: ShaderMaterial
var _emit: FrameSplats
var _last := -1


func configure(app: Node) -> bool:
	var style: Dictionary = app.style
	if app.native_nodes.size() != 1 or not style.get("wonderSun") is Dictionary:
		return false
	var value: Variant = JSON.parse_string(FileAccess.get_file_as_string(RECEIVERS + ".json"))
	if not value is Dictionary:
		return false
	var meta: Dictionary = value
	var width := int(meta.get("width", 0))
	var height := int(meta.get("height", 0))
	if int(meta.get("schema", 0)) != 1 or width != 512 or height != 161 \
			or int(meta.get("rows", 0)) != int(style.native.rows) \
			or meta.get("scene_geometry_sha256") != style.wonderSun.geometry_sha256 \
			or meta.get("native_sha256") != FileAccess.get_sha256("res://assets/s21/native.bin"):
		push_error("Spider harp receivers do not match the imported CAD rows")
		return false
	var expected := 4 * width * (4 * height)
	var file := FileAccess.get_file_as_bytes(RECEIVERS + ".rgba.gz")
	if file.is_empty():
		return false
	var data := file.decompress_dynamic(expected, FileAccess.COMPRESSION_GZIP)
	if data.size() != expected:
		return false
	var checksum := HashingContext.new()
	checksum.start(HashingContext.HASH_SHA256)
	checksum.update(data)
	if checksum.finish().hex_encode() != meta.get("sha256"):
		push_error("Spider harp receiver atlas checksum mismatch")
		return false
	var texture := ImageTexture.create_from_image(Image.create_from_data(width, 4*height, false, Image.FORMAT_RGBA8, data))
	_solid = app.native_nodes[0].material_override
	_solid.set_shader_parameter("web_receiver", texture)
	_emit = FrameSplats.new(app.sub, 80)
	return true


func tick(frame: int) -> void:
	var f := clampi(frame, 0, FRAMES-1)
	if f == _last:
		return
	_last = f
	var pose := _leg(float(f))
	_solid.set_shader_parameter("spider_frame", float(f))
	_solid.set_shader_parameter("web_bones", pose.bones)
	_solid.set_shader_parameter("web_tip", pose.effective)
	_solid.set_shader_parameter("web_emitter", _emitters(float(f)))
	_update_splats(_emit, float(f))


func clear() -> void:
	if _solid:
		_solid.set_shader_parameter("spider_frame", -1.0)
		_solid.set_shader_parameter("web_receiver", null)
		_solid = null
	if _emit:
		_emit.clear()
		_emit = null
	_last = -1


func _pose_transform(anchor: Vector3, prev: Vector3, cur: Vector3, moved: Vector3) -> Array[Vector4]:
	var r := Basis(Quaternion(prev.normalized(), cur.normalized()))
	var d := moved-r*anchor
	return [Vector4(r.x.x,r.y.x,r.z.x,d.x), Vector4(r.x.y,r.y.y,r.z.y,d.y), Vector4(r.x.z,r.y.z,r.z.z,d.z)]

func _reflected(u: float) -> float:
	return 1.0-absf(fposmod(u+1.0,4.0)-2.0)

func _wave(u: float, band: int, f: float) -> Vector4:
	var grip := maxf(0.0, 1.0-u*u)
	var pull := smoothstep(57.0,70.0,f)*(1.0-smoothstep(71.0,78.0,f))
	var d := Vector3(0,-0.10,0.61)*grip*pull*exp(-pow((u-0.59)*4.7,2.0)) if band == 2 else Vector3.ZERO
	var sheen := 0.0
	var ghost := 2.0-float(band)
	var age := f-72.0-12.0*ghost
	if age >= 0.0 and age < 77.0:
		var a := u-_reflected(0.59-age*0.022)
		var b := u-_reflected(0.59+age*0.022)
		var v := exp(-pow(a*5.0,2.0))
		var w := exp(-pow(b*5.5,2.0))
		var power := 0.71*smoothstep(0.0,9.0,age)*(1.0-smoothstep(31.0,77.0,age))*pow(0.59,ghost)
		d += Vector3(0.0,0.57,0.29)*(v*cos(12.0*a)+w*cos(13.0*b))*power*grip
		sheen = power*maxf(v,w)
	var hit := f-196.0-absf(band-1.0)*4.0
	if hit >= 0.0 and hit < 91.0:
		var a := u-_reflected(-0.26-hit*0.032)
		var b := u-_reflected(-0.26+hit*0.032)
		var v := exp(-pow(a*3.6,2.0))
		var w := exp(-pow(b*4.7,2.0))
		var power := smoothstep(0.0,6.0,hit)*(1.0-smoothstep(18.0,91.0,hit))*pow(0.75,absf(band-1.0))
		d += Vector3(0.0,-0.33,-0.39)*(v*cos(10.0*a)+w*cos(11.0*b))*power*grip
		sheen = maxf(sheen, power*maxf(v,w))
	return Vector4(d.x,d.y,d.z,sheen)

func _strand(band: int, u: float, f: float) -> Vector4:
	var w := _wave(u,band,f)
	return Vector4(SPANS[band]*u+w.x, H[band]-SAG[band]*(1.0-u*u)+w.y, Z[band]-0.11*sin(PI*u)+w.z,w.w)

func _p(v: Vector4) -> Vector3:
	return Vector3(v.x,v.y,v.z)

func _leg(f: float) -> Dictionary:
	var before := _p(_strand(2,0.59,0.0))
	var contact := _p(_strand(2,0.59,f))
	var goal := P4
	if f >= 30.0 and f < 57.0:
		var q := smoothstep(30.0,57.0,f)
		goal = P4.lerp(before,q) + Vector3(0.04,0.85,0.39)*sin(PI*q)
	elif f >= 57.0 and f <= 72.0:
		# Keep the tarsus attached to the visible front of the deformed strand.
		goal = contact + Vector3(0.0,0.02,0.068)
	elif f > 72.0 and f < 124.0:
		var q := smoothstep(72.0,124.0,f)
		goal = (_p(_strand(2,0.59,71.95))+Vector3(0.0,0.02,0.068)).lerp(P4,q) + Vector3(0.24,0.99,0.4)*sin(PI*q)
	var axis := (goal-P2).normalized()
	var a := P3.distance_to(P2)
	var b := P4.distance_to(P3)
	var requested := goal.distance_to(P2)
	var d := clampf(requested,absf(a-b)+0.0001,a+b-0.0001)
	var pre := (P3-P2).normalized()
	var bend := (pre-axis*pre.dot(axis)).normalized()
	var longitudinal := (a*a-b*b+d*d)/(2.0*d)
	var middle := P2+longitudinal*axis+sqrt(maxf(0.0,a*a-longitudinal*longitudinal))*bend
	goal = P2+axis*d
	var bones := PackedVector4Array()
	bones.append_array(_pose_transform(P3,P4-P3,goal-middle,middle))
	bones.append_array(_pose_transform(P2,P3-P2,middle-P2,P2))
	bones.append_array(_pose_transform(P3,P4-P3,goal-middle,middle))
	return {"bones":bones,"effective":goal,"requested_m":requested,"reach_m":a+b,"tip_clearance_m":goal.distance_to(contact),"knee":middle,"length_error_m":maxf(absf(middle.distance_to(P2)-a),absf(goal.distance_to(middle)-b))}

func _shoot_firefly(f: float) -> Vector3:
	var target := _p(_strand(1,-0.26,195.99))
	if f <= IMPACT:
		var q := clampf((f-FLY_START)/(IMPACT-FLY_START),0.0,1.0)
		var begin := Vector3(-4.88,3.18,4.08)
		var ctl1 := Vector3(-3.70,4.49,3.44)
		var ctl2 := Vector3(-1.59,3.15,1.44)
		return begin.bezier_interpolate(ctl1,ctl2,target,q)
	var held := _p(_strand(1,-0.26,f))
	var q := smoothstep(203.0,269.0,f)
	return held.lerp(Vector3(-4.85,4.25,2.25),q) + Vector3(0.0,0.29*sin(PI*q),1.49*sin(PI*q))

func _spark(s: FrameSplats, p: Vector3, f: float) -> void:
	if f < FLY_START or f > 268.0:
		return
	var gain := smoothstep(FLY_START,FLY_START+9.0,f)*(1.0-smoothstep(254.0,269.0,f))
	var wings := (0.12+0.09*pow(sin(f*1.1),2.0))*gain
	if gain > 0.15:
		s.point(p,0.164*gain,PEARL,2.7)
		s.point(p+Vector3(wings,0.10,0.0),0.063*gain,AQUA,1.85)
		s.point(p+Vector3(-wings,0.10,0.0),0.063*gain,AQUA,1.85)
	# A short history of the real world path shows the approach before the
	# cord moves. Each cell belongs to a tapered 3D segment at scene depth.
	if f >= FLY_START+3.0 and f <= IMPACT+4.0:
		var age := maxf(0.0, f-IMPACT)
		var leading := minf(f, IMPACT)
		for k in range(1, 12):
			var u := float(k) / 12.0
			var past := leading - float(k)*1.75
			if past <= FLY_START:
				break
			var w := _shoot_firefly(past)
			var tail := _shoot_firefly(maxf(FLY_START, past - 0.82))
			var amplitude := (1.0-u)*gain*(1.0-age/5.0)
			var cyan := AQUA.lerp(Vector3(0.3294,0.4510,0.5412),u)
			s.streak(w, tail, 0.053+0.033*amplitude, cyan, 1.06+0.93*amplitude)
	var impact := clampf((f-196.0)/17.0,0.0,1.0)
	if f >= 196.0 and impact < 1.0:
		var source := _p(_strand(1,-0.26,195.99))
		for i in 5:
			var a := 0.27+TAU*float(i)/5.0
			var d := Vector3(cos(a),sin(a),sin(2.0*a)*0.44)
			var reach := 0.18+impact*0.46
			s.streak(source+d*reach,source+d*(reach+0.13*(1.0-impact)),0.037,PALE,1.8)

func _update_splats(s: FrameSplats, f: float) -> void:
	s.begin()
	var appear := smoothstep(40.0,60.0,f)*(1.0-smoothstep(276.0,313.0,f))
	if appear > 0.01:
		for band in 3:
			for i in 11:
				var u := -0.88+float(i)*0.176+0.033*sin(float(i+band)*2.3)
				var c := _strand(band,u,f)
				var highlight := smoothstep(0.09,0.62,c.w)
				if appear < 0.65 and highlight < 0.40:
					continue
				var pt := _p(c)+Vector3(0,-0.073,0.019)
				var tip := pt+Vector3(0,-(0.054+0.061*highlight),0.0)
				var col := DULL.lerp(PEARL if f < 196.0 else AQUA,highlight)
				s.streak(pt,tip,0.044+0.076*highlight,col,1.45+1.15*highlight)
			# Leading drops stay on the same deformed CAD surface instead of floating on screen.
			var age := f-72.0-12.0*float(2-band)
			if age >= 0.0 and age < 70.0:
				var u := _reflected(0.59-age*0.022)
				var x := _p(_strand(band,u,f))
				var strength := (1.0-smoothstep(45.0,70.0,age))*pow(0.60,float(2-band))
				s.point(x+Vector3(0,-0.024,0.028),0.145*strength,PEARL,2.45)
				if band == 2 and strength > 0.40:
					s.streak(x+Vector3(0,-0.18,0.031),x+Vector3(0.0,0.18,0.033),0.038,AMBER,1.62)
	_spark(s,_shoot_firefly(f),f)
	s.finish()

func _emitters(f: float) -> Vector4:
	var a := f-72.0
	var b := f-196.0
	if a >= 0.0 and a < 77.0:
		return Vector4(_reflected(0.59-a*0.022),_reflected(0.59+a*0.022),
			1.48*smoothstep(0.0,14.0,a)*(1.0-smoothstep(34.0,77.0,a)),0.0)
	if b >= 0.0 and b < 91.0:
		return Vector4(_reflected(-0.26-b*0.032),_reflected(-0.26+b*0.032),
			1.84*smoothstep(0.0,9.0,b)*(1.0-smoothstep(26.0,91.0,b)),1.0)
	return Vector4.ZERO
