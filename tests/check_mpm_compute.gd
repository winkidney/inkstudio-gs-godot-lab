extends SceneTree
## Standalone GPU sanity check. Run with a Vulkan window, not --headless.

const GRID_FLOATS := 69 * 27 * 33 * 4
const ROW_STRIDE := 20

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var script := load("res://realtime/mpm_compute.gd") as GDScript
	if script == null:
		_fail("Compute backend is not loadable")
		return
	var solver = script.new()
	var rows := PackedFloat32Array()
	rows.resize(ROW_STRIDE * 4)
	for i in 4:
		var at := i * ROW_STRIDE
		rows[at] = 0.04
		rows[at + 3] = -5.0 + i * 3.5
		rows[at + 5] = 0.04
		rows[at + 7] = 2.0
		rows[at + 10] = 0.04
		rows[at + 12] = 0.15 * (i + 1)
		rows[at + 15] = 0.15 if i == 3 else 0.75
	var solid := PackedFloat32Array()
	solid.resize(GRID_FLOATS)
	solver.configure(rows, PackedInt32Array([0, 1, 2, 3]), solid)
	if not solver.is_ready() or solver.read_rows() != rows:
		_fail("Compute did not preserve initial render rows")
		return
	# Measured with pinned Ink K.mpm, same four materials and 30 Hz updates.
	for y: float in [1.9947994947433472, 1.9781430959701538]:
		solver.step_tick(Vector3(20.0, 20.0, 20.0), Vector3.ZERO)
		var result: PackedFloat32Array = solver.read_rows()
		if result.size() != rows.size():
			_fail("Compute did not return one render row per point")
			return
		for i in 4:
			var at := i * ROW_STRIDE
			if absf(result[at + 7] - y) > 0.00001 or result[at + 12] != rows[at + 12]:
				_fail("Material %d failed the Ink free-fall reference: %s" % [i, result[at + 7]])
				return
	var clay := Vector3(-1.5, 1.9781430959701538, 0.0)
	if solver.poke(clay, Vector3.FORWARD) != 1 or solver.read_rows()[ROW_STRIDE + 15] != 0.0:
		_fail("Scoop did not remove the clicked clay point from the render rows")
		return
	if solver.poke(clay, Vector3.FORWARD) != 0:
		_fail("Scoop hit a point that had already been removed")
		return
	solver.step_tick(Vector3(20.0, 20.0, 20.0), Vector3.ZERO)
	if solver.read_rows()[ROW_STRIDE + 15] != 0.0:
		_fail("The scooped point reappeared on the following tick")
		return
	solver.close()
	print("Ink Compute MPM smoke passed: two reference ticks, one scoop and a miss")
	quit()

func _fail(message: String) -> void:
	push_error(message)
	quit(1)
