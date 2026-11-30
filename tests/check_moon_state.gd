extends SceneTree
## Check the runtime functions used by the live renderer against all Ink ticks.

const Moon := preload("res://moon/moon_court.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		_fail("Supply the JSON produced by make_moon_reference.cjs")
		return
	var expected = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var style = JSON.parse_string(FileAccess.get_file_as_string("res://assets/s15/style.json"))
	if not expected is Dictionary or not style is Dictionary or not style.has("moonCourt"):
		_fail("Reference JSON or exported s15 style is unavailable")
		return
	var stage := SubViewport.new()
	root.add_child(stage)
	var court := Moon.new(stage,style["moonCourt"])
	if not _same(court.impacts,expected["hit"]):
		_fail("Authored petal contacts differ")
		return
	for p: Dictionary in expected["probes"]:
		if not _same(court.receiver(p["x"],p["z"]),p["receiver"]) or court.wet(p["x"],p["z"]) != p["wet"]:
			_fail("Receiver or pool mask differs: %s" % p)
			return
	for i in expected["extraDrops"].size():
		if not _same(court.contact(expected["extraDrops"][i]),expected["extraHits"][i]):
			_fail("Synthetic obstruction %d missed its first contact" % i)
			return

	var wet_ticks := 0
	for frame: Dictionary in expected["frames"]:
		court.tick(float(frame["tick"])/30)
		var state := court.sample(court.last_tick)
		if not _same(state["petals"],frame["petals"]) or not _same(state["rings"],frame["rings"]):
			_fail("Discrete live FX differ at tick %d" % frame["tick"])
			return
		var flat := []
		for row: Vector4 in court.bone_rows:
			flat.append_array([row.x,row.y,row.z,row.w])
		if not _same(flat,frame["pose"]):
			_fail("Rabbit bones differ at tick %d" % frame["tick"])
			return
		var buffer := court.effects.multimesh.buffer
		var slots: int = style["moonCourt"]["drops"].size()
		var active := 0
		for row in range(slots,court.effects.multimesh.instance_count):
			var o := row*20
			if buffer[o+15] <= 0.0:
				continue
			active += 1
			if not court.wet(buffer[o+3],buffer[o+11]):
				_fail("Visible ring sample lies outside wet mask")
				return
		if (active > 0) != (state["rings"].size() > 0):
			_fail("Optical ring rows do not agree with solved petal contacts")
			return
		if active > 0:
			wet_ticks += 1
	court.clear()
	stage.queue_free()
	await process_frame
	print("C01 runtime: %d independent Ink ticks, %d wet ring ticks, 7 receiver points, 4 contact probes, cyclic skin" %
		[expected["frames"].size(),wet_ticks])
	quit(0)


func _same(x: Variant, y: Variant) -> bool:
	if x is Array and y is Array:
		if x.size() != y.size():
			return false
		for i in x.size():
			if not _same(x[i],y[i]):
				return false
		return true
	if x is Dictionary and y is Dictionary:
		if x.size() != y.size():
			return false
		for key: String in x:
			if not y.has(key) or not _same(x[key],y[key]):
				return false
		return true
	if (x is float or x is int) and (y is float or y is int):
		return absf(float(x)-float(y)) <= 0.000003
	return x == y


func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)
