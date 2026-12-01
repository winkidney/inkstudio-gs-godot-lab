extends SceneTree

const Moonrise := preload("res://moon/moonrise_performance.gd")
const Hall := preload("res://moon/moon_hall.gd")

func _initialize() -> void:
	assert(Moonrise.FRAMES == 480 and Moonrise.FIRST_DOT == 208 and Moonrise.HIT == 328)
	var initial := Moonrise.moon_position(0)
	assert(Vector2(initial.x, initial.z).length() > 10.0)
	assert(Moonrise.moon_position(112) == Moonrise.MOON_END)
	assert(Moonrise.moon_position(479) == Moonrise.MOON_END)
	assert(Moonrise.MOON_END.y > initial.y + 1.6)
	assert(Moonrise.trail_position(0.0).is_equal_approx(Moonrise.FLIGHT_A))
	assert(Moonrise.trail_position(1.0).is_equal_approx(Moonrise.MOON_END))
	assert(Hall.light(0) == Vector4.ZERO)
	for f: int in [138,151,164,188,222]:
		assert(Hall.is_island_insert(f,Hall.INSERT_SIZE,Hall.INSERT_EYE,Hall.INSERT_BACK))
	for f: int in [0,137,223,299,332,479]:
		assert(not Hall.is_island_insert(f,Hall.INSERT_SIZE,Hall.INSERT_EYE,Hall.INSERT_BACK))
	assert(not Hall.is_island_insert(164,9.0223,Hall.INSERT_EYE,Hall.INSERT_BACK))
	assert(not Hall.is_island_insert(164,Hall.INSERT_SIZE,Hall.INSERT_EYE,Vector3.BACK))
	assert(not Hall.is_island_insert(164,Hall.INSERT_SIZE,Hall.INSERT_EYE + Vector3.ONE,Hall.INSERT_BACK))
	var stable := Hall.light(133)
	for i in Hall.FIRST_LAMPS.size():
		var start: int = Hall.FIRST_LAMPS[i]
		assert(Hall.light(start-1)[i] == 0.0)
		assert(Hall.light(start+3)[i] > 1.17)
		assert(stable[i] > .88 and stable[i] < 1.02)
	var rise: Array = []
	var flight: Array = []
	var widths: Array = []
	var petals: Array = []
	var previous := initial
	for f in Hall.RISE_END + 1:
		var p := Moonrise.moon_position(f)
		assert(p.y >= previous.y)
		rise.append(_v(p))
		previous = p
	for i in 321:
		var u := float(i) / 320.0
		flight.append(_v(Moonrise.trail_position(u)))
		widths.append(Moonrise.trail_guard(u))
	for i in Moonrise.PETAL_AT.size():
		var start: int = Moonrise.PETAL_START[i]
		var at: int = Moonrise.PETAL_HITS[i]
		var samples: Array = []
		for f in range(start, at+1):
			samples.append(_v(Moonrise.petal_position(i,f)))
		assert(Moonrise.petal_position(i,at) == Moonrise.PETAL_AT[i])
		petals.append({"start_frame":start,"hit_frame":at,"positions":samples})
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		var data := {"rise":rise, "flight":flight, "widths":widths, "petals":petals, "moon_radius":Moonrise.MOON_RADIUS,
			"east":_v(Moonrise.EAST), "west":_v(Moonrise.WEST), "west_branch":_v(Moonrise.WEST_BRANCH),
			"mortar":_v(Moonrise.MORTAR_AT), "duration":Moonrise.FRAMES, "flash_frame":Moonrise.HIT}
		var fp := FileAccess.open(args[0], FileAccess.WRITE)
		assert(fp)
		fp.store_string(JSON.stringify(data,"  ",true,true)+"\n")
	print("Moonrise: runtime paths, 113 rise samples, 321 flight knots, four stable windows and 480 ticks")
	quit(0)


func _v(a: Vector3) -> Array:
	return [a.x,a.y,a.z]
