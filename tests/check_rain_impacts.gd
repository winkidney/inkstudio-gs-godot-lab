extends SceneTree
## Compare actual exported receivers and live history to the pinned Ink renderer's contacts.

const Weather := preload("res://ink_weather.gd")
const Rain := preload("res://ink_rain_ripple.gd")

func _initialize() -> void:
	var dir := "res://assets/s07"
	var style: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "/style.json"))
	var weather := Weather.new(style["environment"])
	var impacts := Rain.new(dir, style)
	if not impacts.has_method("contacts"):
		push_error("Native rain still only exposes water rings")
		quit(1)
		return
	var oracle: Array = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]))
	var checked := 0
	var worst := 0.0
	for sample: Dictionary in oracle:
		var time := float(sample["time"])
		var result: Dictionary = impacts.call("contacts", time, weather, weather.history(time, weather.sample(time)))
		for id: String in sample["receivers"]:
			var expected: Array = sample["receivers"][id]
			var actual: PackedVector4Array = result.get(id, PackedVector4Array())
			if actual.size() != expected.size():
				push_error("%s at %.2fs: %d contacts, expected %d" % [id, time, actual.size(), expected.size()])
				quit(1)
				return
			for i in expected.size():
				var row: Array = expected[i]
				var error := actual[i].distance_to(Vector4(row[0], row[1], row[2], row[3]))
				if error > 0.00003:
					push_error("%s at %.2fs, event %d: %s vs %s" % [id, time, i, actual[i], row])
					quit(1)
					return
				worst = maxf(worst, error)
				checked += 1
	print("Ink rain: ", checked, " live receiver events match at ", oracle.size(), " times, max error ", worst)
	quit()
