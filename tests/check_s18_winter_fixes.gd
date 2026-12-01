extends SceneTree
## Fixed tick and world-column checks for the private seasonal weather.

const Seasons := preload("res://shrine/seasons.gd")
const Snowfall := preload("res://shrine/season_snowfall.gd")
const PROOF := "S18_SNOWFALL_TEST_JSON"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var source := "res://assets/s18/seasons/snow.f32"
	var deposits := FileAccess.get_file_as_bytes(source).to_float32_array()
	assert(deposits.size() == 6492 * 17)
	var stage := SubViewport.new()
	root.add_child(stage)
	var flakes := Snowfall.new(stage, deposits)
	var display := stage.get_node("ShrineSeasonSnowfall") as MultiMeshInstance3D
	var mm := display.multimesh
	assert(mm.instance_count == Snowfall.TRACKS)

	# The winter colors and accumulation are still transitioning at 6.4 s,
	# but the late crown is already fully hidden.
	assert(Seasons.phase_at(6.4).is_equal_approx(Vector3(2, 3, 0.485002)))
	assert(is_equal_approx(Seasons.winter_leaf_at(5.44), 0.0))
	assert(is_equal_approx(Seasons.winter_leaf_at(6.4), 1.0))
	assert(Seasons.winter_leaf_at(5.87) > 0.0 and Seasons.winter_leaf_at(5.87) < 1.0)
	assert(Seasons.phase_at(0.0) == Vector3.ZERO and Seasons.phase_at(9.59) == Vector3.ZERO)
	assert(Seasons.snow_at(0.0) == 0.0 and Seasons.snow_at(9.59) == 0.0)

	var counts := {}
	for t: float in [0.0, 5.42, 6.26, 6.4, 6.73, 7.43, 8.32, 8.52, 9.6]:
		flakes.tick(t)
		counts[str(t)] = mm.visible_instance_count
	for key in ["0.0", "5.42", "6.26", "8.52", "9.6"]:
		assert(counts[key] == 0)
	for key in ["6.4", "6.73", "7.43", "8.32"]:
		assert(counts[key] > 0 and counts[key] <= Snowfall.TRACKS)

	flakes.tick(7.43)
	var a := flakes._buffer.slice(0, mm.visible_instance_count * Snowfall.INSTANCE_STRIDE)
	flakes.tick(6.4)
	flakes.tick(8.52)
	flakes.tick(7.43)
	var b := flakes._buffer.slice(0, mm.visible_instance_count * Snowfall.INSTANCE_STRIDE)
	assert(a == b, "Snowfall must be stateless and reversible at any director tick")
	flakes.set_enabled(false)
	flakes.tick(7.43)
	assert(not display.visible and mm.visible_instance_count == 0)
	flakes.set_enabled(true)
	flakes.tick(7.43)
	assert(flakes._buffer.slice(0, mm.visible_instance_count * Snowfall.INSTANCE_STRIDE) == a)

	var columns := []
	for i in flakes._receivers.size():
		var p := flakes._receivers[i]
		columns.append({"at": [p.x, p.y, p.z], "lift": flakes._lift[i],
			"start_frame": flakes._schedule[i].x, "length": flakes._schedule[i].y})
	var result := {"time_counts": counts, "columns": columns, "exact_reseek": true,
		"off_mode_hidden": true, "winter_crowns_hidden_by": 6.32,
		"old_accumulation_clock": Seasons.snow_at(6.4)}
	var out := OS.get_environment(PROOF)
	if not out.is_empty():
		var f := FileAccess.open(out, FileAccess.WRITE)
		assert(f)
		f.store_string(JSON.stringify(result, "  ", true, true) + "\n")
	print("s18 winter: deterministic 3D snowfall, crown cutoff, loop endpoints and weather-off passed; scene-time counts ", counts)
	flakes.clear()
	stage.queue_free()
	quit()
