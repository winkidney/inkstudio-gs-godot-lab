extends SceneTree

const Moonrise := preload("res://moon/moonrise_performance.gd")

func _initialize() -> void:
	assert(Moonrise.FRAMES == 432)
	var initial := Moonrise.moon_position(0)
	assert(Vector2(initial.x, initial.z).length() > 6.9)
	assert(Moonrise.moon_position(70) == Moonrise.MOON_END)
	assert(Moonrise.moon_position(431) == Moonrise.MOON_END)
	assert(Moonrise.MOON_END.y - Moonrise.MOON_RADIUS > 5.0)
	assert(Moonrise.trail_position(0.0).is_equal_approx(Moonrise.FLIGHT_A))
	assert(Moonrise.trail_position(1.0).is_equal_approx(Moonrise.MOON_END))
	var previous := initial
	var rise: Array = []
	var flight: Array = []
	for f in 71:
		var p := Moonrise.moon_position(f)
		assert(p.y >= previous.y)
		rise.append(_v(p))
		previous = p
	for i in 161:
		flight.append(_v(Moonrise.trail_position(float(i) / 160.0)))
	var argv := OS.get_cmdline_user_args()
	if not argv.is_empty():
		var data := {"rise":rise, "flight":flight, "moon_radius":Moonrise.MOON_RADIUS,
			"east":_v(Moonrise.EAST), "west":_v(Moonrise.WEST), "west_branch":_v(Moonrise.WEST_BRANCH),
			"mortar":_v(Moonrise.MORTAR_AT), "duration":Moonrise.FRAMES, "flash_frame":Moonrise.HIT}
		var f := FileAccess.open(argv[0], FileAccess.WRITE)
		assert(f)
		f.store_string(JSON.stringify(data, "  ", true, true) + "\n")
	print("Moonrise: runtime path endpoints, 71 rise samples, 161 flight knots, 432 art ticks")
	quit(0)


func _v(p: Vector3) -> Array:
	return [p.x,p.y,p.z]
