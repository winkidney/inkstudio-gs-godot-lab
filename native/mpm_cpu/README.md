# Ink Stuff C++ GDExtension

Build on Linux x86_64 with the same single-precision Godot 4.7 executable used at runtime, a C++20 compiler and Python 3. No source checkout of Godot or godot-cpp is needed. The build obtains the C interface and ABI constants from the executable and puts the untracked extension files under `godot/realtime/.mpm_cpu/`.

```sh
bash native/mpm_cpu/build.sh
godot --headless --path godot --script "$PWD/tests/test_mpm_cpu.gd"
godot --headless --path godot --script "$PWD/tests/test_mpm_cpu_fixture.gd" -- /absolute/fixture/idle /absolute/fixture/click
```

Use `INK_GODOT_BIN` to choose the Godot executable when it is not on `PATH`.
The fixture test takes the unmodified Ink checkpoints exported by the common benchmark tooling. The smoke and checkpoint tests exercise the native extension without drawing and do not establish a rendered frame rate.

Load `res://realtime/mpm_cpu.gd` as a `RefCounted` and check `is_available()` before configuring it.

- `configure(rows, kinds, solid)` takes native MultiMesh rows as 20 float32 values per point, one int32 per row for the Ink material kind (0 jelly, 1 clay, 2 sand, 3 water), and the 69 × 27 × 33 grid as float32 normals plus an inside flag. Node index is `x + 69 * (y + 27 * z)`.
- `step_tick(ball_center, ball_velocity)` advances exactly 1/30 s with Ink's material-dependent CFL subdivisions. The caller supplies the authored ram position and velocity.
- `poke(hit, direction)` consumes a resolved world-space ray hit and reports the number of affected points. A scoop erases density without compacting or moving the affected row IDs. Ink's decorative dust and spark emitters belong to the surrounding stage, not to the MPM solver.
- `read_rows()` returns an independent snapshot in original row order, ready for `MultiMesh.buffer`.

Solver equations and material options follow the pinned Ink Studio `kd-mpm.js` and `sceneStuff`. The port preserves the Ink Studio MIT attribution in [the third-party notice](../../docs/third-party/ink-studio-LICENSE.txt).
