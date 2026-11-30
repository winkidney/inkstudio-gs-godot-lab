extends RefCounted
## Live evaluator for Night Cabinet's authored puppet. Ink Studio (c) 2026 siliconjungle, MIT.
## Sources: demos/labscenes.js, kh-animate.js, kj-acts.js, ki-deform.js and k1-stage.js.
## Bone layout matches the existing Ink-native skin shader (three vec4 rows per bone).

const CabinetTail := preload("res://ink_cabinet_tail.gd")
const DT := 1.0 / 30.0
const PICK_STRIDE := 5
const REACH2 := 0.16 * 0.16
const WIGGLE := [Vector2(4.3, 3.0), Vector2(6.1, 7.0)]
const EARS := ["ear-l", "ear-r"]
const EYES := ["eye-l", "eye-r"]
const PUPILS := ["pupil-l", "pupil-r"]

var tick := -1
var bone_rows := PackedVector4Array()
var camera_kick := Vector3.ZERO
var flash := 0.0
var _layers: Array[Layer] = []
var _parts: Array[Part] = []
var _parts_by_name: Dictionary = {}
var _pick: PackedFloat32Array
var _tail: CabinetTail
var _face: Dictionary
var _face_anchor: Vector3
var _clock := 0.0
var _quiet := 0.0
var _impact_at := -INF
var _poke_at := -INF
var _seen_at := -INF
var _force_at := -INF
var _field_center := Vector3.ZERO
var _field_blow := false
var _seen := Vector3.ZERO
var _trigger := false
var _look := Vector2.ZERO
var _gaze := Vector2.ZERO
var _eye_open := 1.0
var _face_time := 0.0
var _forced_blink := -INF
var _spring_time := 0.0
var _spring_strength := 0.0


class Layer:
	var spec: Dictionary
	var state: String
	var elapsed := 0.0
	var blend := {}

	func _init(authored: Dictionary) -> void:
		spec = authored
		state = spec["entry"]

	func clip(id: String) -> Dictionary:
		for s in spec["states"]:
			if s["id"] == id and s.has("clip"):
				return s["clip"]
		return {}

	func eligible(poke: bool, drowsy: bool) -> Dictionary:
		if not blend.is_empty():
			return {}
		for tr in spec["transitions"]:
			if not tr["enabled"] or not (tr["from"] == state or tr["from"] == "any" and tr["to"] != state):
				continue
			if tr["exitTime"] != null and elapsed < float(clip(state).get("dur", 1.0)) * float(tr["exitTime"]):
				continue
			var allowed := true
			for condition in tr["conditions"]:
				if condition["input"] == "poke":
					allowed = allowed and poke
				elif condition["input"] == "drowsy":
					allowed = allowed and (drowsy == condition["value"])
			if allowed:
				return tr
		return {}

	func enter(tr: Dictionary) -> void:
		var duration := float(tr["duration"])
		if duration > 0.0:
			blend = {"from": state, "elapsed": elapsed, "time": 0.0, "duration": duration, "easing": tr["easing"]}
		state = tr["to"]
		elapsed = 0.0

	func advance(dt: float, poke: bool, drowsy: bool) -> void:
		var tr := eligible(poke, drowsy)
		var moved := not tr.is_empty()
		if moved:
			enter(tr)
		var before := elapsed
		elapsed += dt
		if not blend.is_empty():
			blend["elapsed"] += dt
			blend["time"] += dt
			if blend["time"] >= blend["duration"]:
				blend.clear()
		if moved:
			return
		tr = eligible(poke, drowsy)
		if tr.is_empty():
			return
		var threshold := elapsed if tr["exitTime"] == null else float(clip(state)["dur"]) * float(tr["exitTime"])
		var carry := clampf(elapsed - maxf(before, threshold), 0.0, dt)
		elapsed -= carry
		enter(tr)
		elapsed = carry
		if not blend.is_empty():
			blend["elapsed"] += carry
			blend["time"] = carry
			if carry >= blend["duration"]:
				blend.clear()


class Part:
	var name: String
	var parent: Part
	var pivot: Vector3
	var base: Vector3
	var frame: Basis
	var height: float
	var first: int
	var cells := PackedVector3Array()
	var transform := Transform3D.IDENTITY
	var body := false
	var stretch := 1.0
	var waist := 0.0
	var bend := Vector2.ZERO


func _init(program: Dictionary, pick: PackedFloat32Array) -> void:
	_pick = pick
	bone_rows.resize(192)
	_tail = CabinetTail.new(program["tail"])
	_face = program["face"]
	_face_anchor = _vec(program["faceAnchor"])
	for l in program["layers"]:
		_layers.append(Layer.new(l))
	for entry in program["parts"]:
		var p := Part.new()
		p.name = entry["name"]
		if entry["parent"] != null:
			p.parent = _parts_by_name[entry["parent"]]
		p.pivot = _vec(entry["pivot"])
		p.base = _vec(entry["base"])
		p.height = entry["height"]
		p.first = entry["first"]
		var up := _vec(entry["axis"]).normalized()
		var across := Vector3.RIGHT if absf(up.y) > 0.9 else Vector3.UP.cross(up).normalized()
		p.frame = Basis(across, up, across.cross(up))
		for c in entry["cells"]:
			p.cells.append(_vec(c))
		_parts_by_name[p.name] = p
		_parts.append(p)


static func _vec(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


static func _hash(a: float, b: float, c: float = 0.0) -> float:
	var n := sin(a * 127.1 + b * 311.7 + c * 74.7) * 43758.5453
	return n - floorf(n)


## Advance the fixed clock, even if a capture asks only for sparse output frames.
func advance_to(target: int) -> bool:
	assert(target >= tick)
	if target <= tick:
		return false
	while tick < target:
		tick += 1
		_step(tick / 30.0, 0.0 if tick == 0 else DT)
	return true


func body_state() -> String:
	return _layers[0].state


func mood_state() -> String:
	return _layers[1].state


func poke(origin: Vector3, direction: Vector3) -> Variant:
	var nearest := 1e9
	var hit := -1
	for i in range(0, _pick.size(), PICK_STRIDE):
		var x := _pick[i + 1] - float(origin.x)
		var y := _pick[i + 2] - float(origin.y)
		var z := _pick[i + 3] - float(origin.z)
		var along := x * direction.x + y * direction.y + z * direction.z
		if along <= 0.0 or along >= nearest:
			continue
		var dx := x - direction.x * along
		var dy := y - direction.y * along
		var dz := z - direction.z * along
		if dx * dx + dy * dy + dz * dz < REACH2:
			nearest = along
			hit = i
	if hit < 0:
		return null
	var p := origin + direction * nearest
	var t := tick / 30.0
	_quiet = 0.0
	_force_at = t
	_field_center = p
	_field_blow = _pick[hit + 4] > 0.5
	if _field_blow:
		_impact_at = t
		_poke_at = _clock
		_forced_blink = _face_time
		_trigger = true
	else:
		_seen_at = t
		_seen = p
	return {"row": int(_pick[hit]), "position": [p.x, p.y, p.z], "role": "beast" if _field_blow else "scene"}


static func _easing(x: float, name: String) -> float:
	var u := clampf(x, 0.0, 1.0)
	match name:
		"out-back":
			return 1.0 + 2.70158 * pow(u - 1.0, 3.0) + 1.70158 * pow(u - 1.0, 2.0)
		"out-elastic":
			return u if u <= 0.0 or u >= 1.0 else 1.0 + pow(2.0, -10.0 * u) * sin((10.0 * u - 0.75) * TAU / 3.0)
		"smooth":
			return u * u * (3.0 - 2.0 * u)
	return u


static func _value(v: Variant) -> Variant:
	return _vec(v) if v is Array else float(v)


static func _keys(keys: Array, t: float) -> Variant:
	if t <= keys[0]["t"]:
		return _value(keys[0]["v"])
	for i in range(1, keys.size()):
		var b: Dictionary = keys[i]
		if t < b["t"]:
			var a: Dictionary = keys[i - 1]
			var w := _easing(inverse_lerp(a["t"], b["t"], t), a.get("ease", "smooth"))
			var v: Variant = _value(a["v"])
			return v + (_value(b["v"]) - v) * w
	return _value(keys[-1]["v"])


static func _plain(clip: Dictionary, t: float) -> Dictionary:
	var pose := {}
	for tr in clip["tracks"]:
		var part: String = tr["part"]
		if not pose.has(part):
			pose[part] = {}
		pose[part][tr["ch"]] = _keys(tr["keys"], t)
	return pose


static func _sample(clip: Dictionary, age: float) -> Dictionary:
	if clip.is_empty():
		return {}
	var dur := float(clip["dur"])
	var t := fposmod(age, dur) if clip["loop"] else clampf(age, 0.0, dur)
	var pose := _plain(clip, t)
	for f in clip["tools"].get("follow", []):
		# Cabinet uses the stock loose preset (5-frame delay, 0.9 strength).
		var name: String = f["part"]
		var src: String = clip["parents"][name]
		var prev := t - 5.0 / float(clip["fps"])
		var old: Vector3 = _plain(clip, fposmod(prev, dur) if clip["loop"] else maxf(prev, 0.0))[src]["rot"]
		var now: Vector3 = pose[src]["rot"]
		var rotation := Vector3.ZERO
		for axis in 3:
			rotation[axis] = clampf(fposmod(old[axis] - now[axis] + 180.0, 360.0) - 180.0, -f["limit"], f["limit"]) * 0.9
		pose[name] = {"rot": rotation}
	return pose


func _layer_pose(layer: Layer, pose: Dictionary) -> void:
	var w := 1.0
	var before := {}
	if not layer.blend.is_empty():
		w = _easing(float(layer.blend["time"]) / float(layer.blend["duration"]), layer.blend["easing"])
		before = _sample(layer.clip(layer.blend["from"]), layer.blend["elapsed"])
	var after := _sample(layer.clip(layer.state), layer.elapsed)
	var sums := {}
	var weights := {}
	for i in 2:
		var channels := before if i == 0 else after
		var share := 1.0 - w if i == 0 else w
		for name in channels:
			if not sums.has(name):
				sums[name] = {}
				weights[name] = {}
			for ch in channels[name]:
				var v: Variant = channels[name][ch]
				sums[name][ch] = sums[name].get(ch, Vector3.ZERO if v is Vector3 else 0.0) + v * share
				weights[name][ch] = weights[name].get(ch, 0.0) + share
	for name in sums:
		if not pose.has(name):
			pose[name] = {}
		for ch in sums[name]:
			var sum: Variant = sums[name][ch]
			var rest: Variant = Vector3.ZERO if sum is Vector3 else (1.0 if ch == "stretch" else 0.0)
			pose[name][ch] = sum + pose[name].get(ch, rest) * maxf(0.0, 1.0 - weights[name][ch])


static func _euler(d: Vector3) -> Basis:
	return Basis(Vector3.RIGHT, deg_to_rad(d.x)) * Basis(Vector3.UP, deg_to_rad(d.y)) * Basis(Vector3.BACK, deg_to_rad(d.z))


static func _polar(b: Basis) -> Basis:
	for i in 6:
		var inv := b.inverse().transposed()
		b = Basis((b.x + inv.x) * 0.5, (b.y + inv.y) * 0.5, (b.z + inv.z) * 0.5)
	return b


func _map(p: Part, point: Vector3) -> Vector3:
	if p.name == "tail":
		return _tail.place(point)
	var v := point
	if p.body:
		var q := p.frame.transposed() * (point - p.base)
		var half := p.height * 0.5
		var u := q.y / half - 1.0
		var a := 1.0 - p.waist
		var stretch := maxf(0.05, p.stretch)
		var r := (a + p.waist * u * u) / sqrt(stretch * (a * a + 2.0 * a * p.waist / 3.0 + p.waist * p.waist / 5.0))
		var lean := q.y * q.y / (4.0 * half)
		v = p.base + p.frame * Vector3(q.x * r + p.bend.x * lean, q.y * stretch, q.z * r + p.bend.y * lean)
	if p.name == "coat" and _spring_strength > 0.0:
		# The startled coat's reaction field, after the body's squash map.
		var wave := sin(_spring_time * 15.0) * exp(-_spring_time * 2.0) * _spring_strength
		var top := clampf((v.y - 1.45) / 1.9, -0.5, 0.5) + 0.5
		v += Vector3(-(v.x - p.pivot.x) * 0.14 * wave, 0.1 * 1.9 * top * wave, 0.0)
	return v


func _has_map(p: Part) -> bool:
	return p.body or p.name == "tail" or p.name == "coat" and _spring_strength > 0.0


func _jacobian(p: Part, at: Vector3) -> Basis:
	const E := 0.001
	return Basis((_map(p, at + Vector3(E, 0, 0)) - _map(p, at - Vector3(E, 0, 0))) * 500.0,
		(_map(p, at + Vector3(0, E, 0)) - _map(p, at - Vector3(0, E, 0))) * 500.0,
		(_map(p, at + Vector3(0, 0, E)) - _map(p, at - Vector3(0, 0, E))) * 500.0)


func _solve(pose: Dictionary, head_only: bool = false) -> void:
	for p in _parts:
		var c: Dictionary = pose.get(p.name, {})
		p.stretch = c.get("stretch", 1.0)
		p.waist = c.get("waist", 0.0)
		p.bend = c.get("bend", Vector2.ZERO)
		p.body = p.stretch != 1.0 or p.waist != 0.0 or p.bend != Vector2.ZERO
		var parent := Transform3D.IDENTITY
		if p.parent:
			parent = p.parent.transform
			if _has_map(p.parent):
				var turn := _polar(_jacobian(p.parent, p.pivot))
				parent *= Transform3D(turn, _map(p.parent, p.pivot) - turn * p.pivot)
		var basis: Basis = c.get("turn", Basis.IDENTITY) * _euler(c.get("rot", Vector3.ZERO))
		basis *= Basis.from_scale(c.get("scale", Vector3.ONE))
		var pos: Vector3 = c.get("pos", Vector3.ZERO)
		p.transform = parent * Transform3D(basis, p.pivot + pos - basis * p.pivot)
		if head_only and p.name == "head":
			return


func _write_bones() -> void:
	for p in _parts:
		for i in p.cells.size():
			var c := p.cells[i]
			var a := p.transform.basis
			var b := p.transform.origin
			if _has_map(p):
				a *= _jacobian(p, c)
				b = p.transform * _map(p, c) - a * c
			var at := (p.first + i) * 3
			for j in 3:
				bone_rows[at + j] = Vector4(a.x[j], a.y[j], a.z[j], b[j])


func _ear_response(at: Vector3, time: float) -> Vector2:
	var d := at - _field_center
	var radius := 6.0 if _field_blow else 9.0
	var impact := 0.50 if _field_blow else 0.35
	var speed := 14.0 if _field_blow else 12.0
	var decay := 5.0 if _field_blow else 4.0
	var distance := d.length()
	if distance >= radius or distance == 0.0 or time < _force_at:
		return Vector2.ZERO
	var mag := 0.0
	var sum := 0.0
	for i in 12:
		var lag := i * 0.64 / 11.0
		var w := exp(-lag / 0.16)
		sum += w
		var age := time - lag - _force_at
		var phase := age - distance / speed
		if phase >= 0.0 and age <= 2.0:
			mag += exp(-phase * decay) * w
	mag *= impact * pow(1.0 - distance / radius, 2.0) / (sum * distance)
	return Vector2(d.x, d.z) * mag


func _blink_pulse(t: float) -> float:
	var d: Dictionary = _face["blink"]
	if t < 0.0 or t > d["duration"]:
		return 0.0
	if t < d["close"]:
		return smoothstep(0.0, d["close"], t)
	if t < d["holdEnd"]:
		return 1.0
	return 1.0 - smoothstep(d["holdEnd"], d["holdEnd"] + d["open"], t)


func _step(time: float, dt: float) -> void:
	var age := time - _impact_at
	var ct := time - clampf(age, 0.0, 0.045) if _impact_at != -INF else time
	var cdt := maxf(0.0, ct - _clock)
	_clock = ct
	_quiet += cdt
	for layer in _layers:
		layer.advance(cdt, _trigger, _quiet > 16.0)
	_trigger = false
	var pose := {}
	for layer in _layers:
		_layer_pose(layer, pose)
	var since := ct - _poke_at
	var drowse := mood_state() == "doze"
	_face_time += cdt
	var expression := "surprised" if since < 1.3 else ("sleepy" if drowse else "neutral")
	_eye_open = lerpf(_eye_open, _face["expressions"][expression]["open"], 1.0 - exp(-cdt * float(_face["response"])))
	var blink := _blink_pulse(_face_time - _forced_blink)
	var blink_cycle := fposmod(_face_time, float(_face["blink"]["cycle"]))
	for at in _face["blink"]["at"]:
		blink = maxf(blink, _blink_pulse(blink_cycle - float(at)))
	var gaze: Dictionary = _face["gaze"]
	var want := Vector2(sin(_face_time * gaze["frequency"][0]) * gaze["amplitude"][0],
		sin(_face_time * gaze["frequency"][1]) * gaze["amplitude"][1])
	_gaze = _gaze.lerp(want, 1.0 - exp(-cdt * float(gaze["response"])))
	var breath := sin(ct * (1.0 if drowse else 1.7))
	var gain := 0.05 if drowse else 0.032
	var coat: Dictionary = pose.get("coat", {})
	coat["stretch"] = float(coat.get("stretch", 1.0)) * (1.0 + 0.5 * gain * breath)
	coat["waist"] = -gain * (1.0 + breath)
	pose["coat"] = coat
	var env := smoothstep(0.0, 0.18, since) * (1.0 - smoothstep(1.05, 1.4, since))
	_spring_time = since
	_spring_strength = 1.5 * env
	_tail.sample(ct, env)
	for i in 2:
		var ear: Dictionary = pose.get(EARS[i], {})
		var rot: Vector3 = ear.get("rot", Vector3.ZERO)
		var k: Vector2 = WIGGLE[i]
		var n := floorf(ct / k.x)
		var flutter := ct - (n + 0.2 + 0.6 * _hash(n, k.y)) * k.x
		if flutter >= 0.0 and flutter < 0.55:
			var u := flutter / 0.55
			rot.z += 16.0 * cos(flutter * 5.5 * TAU) * exp(-4.0 * u) * (1.0 - u) * (0.4 if drowse else 1.0)
		ear["rot"] = rot
		ear["bend"] = _ear_response(Vector3(_face_anchor.x + (-0.4 if i == 0 else 0.4), 2.7, _face_anchor.z), time)
		pose[EARS[i]] = ear
		pose[EYES[i]] = {"scale": Vector3(1.0, clampf(_eye_open * (1.0 - blink), 0.08, 1.15), 1.0)}
		pose[PUPILS[i]] = {"pos": Vector3(_gaze.x, _gaze.y, 0.0) * 0.035}
	var head: Dictionary = pose.get("head", {})
	var looking := time - _seen_at < 4.0
	var direction := Vector3.BACK
	if looking:
		_solve(pose, true)
		var part: Part = _parts_by_name["head"]
		direction = _seen - part.transform * _face_anchor
	if direction.length_squared() > 1e-12:
		var angles := Vector2(clampf(atan2(direction.x, direction.z), -0.6, 0.6),
			clampf(atan2(direction.y, Vector2(direction.x, direction.z).length()), -0.22, 0.4))
		_look = _look.lerp(angles, 1.0 - exp(-dt * (7.0 if looking else 2.5)))
	var aim := Vector3(sin(_look.x) * cos(_look.y), sin(_look.y), cos(_look.x) * cos(_look.y))
	head["turn"] = Basis(Quaternion(Vector3.BACK, aim.normalized()))
	pose["head"] = head
	_solve(pose)
	_write_bones()
	camera_kick = Vector3.ZERO
	if age >= 0.0 and age < 0.075:
		var phase := age * 28.0
		var i := floorf(phase)
		var mix := smoothstep(0.0, 1.0, phase - i)
		var amp := 0.04 * exp(-4.0 * age / 0.075) * (1.0 - age / 0.075)
		camera_kick = Vector3(
			lerpf(_hash(1.48, i, 1.0), _hash(1.48, i + 1.0, 1.0), mix) * 2.0 - 1.0,
			1.0 - lerpf(_hash(1.48, i, 2.0), _hash(1.48, i + 1.0, 2.0), mix) * 2.0, 0.0) * amp
	flash = 0.16 * (1.0 - smoothstep(0.0, 0.14, age)) if age >= 0.0 else 0.0
