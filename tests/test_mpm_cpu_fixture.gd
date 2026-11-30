extends SceneTree
## Compare the running C++ solver to checkpoints captured from pinned Ink Stuff.

const Solver := preload("res://realtime/mpm_cpu.gd")
const STRIDE := 20
const POSITION_FIELDS := [3, 7, 11]
const POSITION_TOLERANCE := 0.0001
const COVARIANCE_TOLERANCE := 0.00001


func _initialize() -> void:
	call_deferred("_check")


func _check() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("Pass one or more Stuff MPM fixture directories after --")
		quit(1)
		return
	var failed := false
	for folder in args:
		if not _fixture(folder):
			failed = true
	quit(int(failed))


func _vec(data: Array) -> Vector3:
	return Vector3(data[0], data[1], data[2])


func _fixture(folder: String) -> bool:
	var solver := Solver.new()
	if not solver.is_available():
		push_error("Build the C++ MPM GDExtension before running this test")
		return false
	var fixture: Variant = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("fixture.json")))
	if not fixture is Dictionary or fixture.get("scene") != "stuff":
		push_error("Not an Ink Stuff fixture: " + folder)
		return false
	var rest := FileAccess.get_file_as_bytes(folder.path_join("rest.f32")).to_float32_array()
	var kinds := FileAccess.get_file_as_bytes(folder.path_join("matter.i32")).to_int32_array()
	var grid := FileAccess.get_file_as_bytes(folder.path_join("grid.f32")).to_float32_array()
	solver.configure(rest, kinds, grid)
	if solver.read_rows().size() != int(fixture.rows) * STRIDE:
		push_error("Native MPM solver did not configure the fixture")
		return false
	var event: Variant = fixture.event
	var passed := true
	for item: Dictionary in fixture.ticks:
		solver.step_tick(_vec(item.center), _vec(item.velocity))
		if event is Dictionary and item.tick == event.tick:
			var hits := solver.poke(_vec(event.position), _vec(event.direction))
			if hits != int(event.removed):
				push_error("Scoop at tick %d affected %d points; expected %d" % [item.tick, hits, event.removed])
				passed = false
		if not item.has("expected"):
			continue
		var expected := FileAccess.get_file_as_bytes(folder.path_join(item.expected)).to_float32_array()
		var actual := solver.read_rows()
		if actual.size() != expected.size() or actual.is_empty():
			push_error("Checkpoint size mismatch at tick %d" % item.tick)
			return false
		var max_pos := 0.0
		var max_cov := 0.0
		var draw_fields := 0
		for index in actual.size():
			var delta := absf(actual[index] - expected[index])
			if not is_finite(delta):
				push_error("Non-finite draw row at tick %d float %d" % [item.tick, index])
				return false
			var field := index % STRIDE
			if field in POSITION_FIELDS:
				max_pos = maxf(max_pos, delta)
			elif field < 12:
				max_cov = maxf(max_cov, delta)
			elif delta != 0.0:
				draw_fields += 1
		print("%s tick=%d position Δ=%.8f covariance Δ=%.8f material mismatches=%d" % [
			folder.get_file(), item.tick, max_pos, max_cov, draw_fields,
		])
		if max_pos > POSITION_TOLERANCE or max_cov > COVARIANCE_TOLERANCE or draw_fields > 0:
			passed = false
	if not passed:
		push_error("Native MPM draw rows differ from pinned Ink: " + folder)
	return passed
