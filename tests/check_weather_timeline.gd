extends SceneTree

const Weather := preload("res://ink_weather.gd")

func _initialize() -> void:
	var weather_input := OS.get_cmdline_user_args()
	var expected: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(weather_input[0]))
	var checked := 0
	for scene in expected:
		var path := "res://assets/%s/style.json" % scene
		var assets: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		var program := Weather.new(assets["environment"])
		for row in expected[scene]:
			var sample := program.sample(float(row[0]))
			var values := Vector4(row[1], row[2], row[3], row[4])
			if not sample.is_equal_approx(values):
				push_error("%s at %s: %s vs %s" % [scene, row[0], sample, values])
				quit(1)
				return
			checked += 1
	print(checked, " live weather samples match Ink across 15 seconds")
	quit()
