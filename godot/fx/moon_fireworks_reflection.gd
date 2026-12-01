extends RefCounted
## Mirrors the two actual PixelFX world boards in the C01 pool's existing pass.
## No new water surface, screen copy, playback, or light proxy is created.

const CatalogPlate := preload("res://fx/pixel_fx_catalog_plate.gd")
const GardenWater := preload("res://ink_garden_water.gd")
const MATERIAL := preload("res://fx/moon_fireworks_reflection.gdshader")

var _source: Array[CatalogPlate] = []
var _mirrors: Array[MeshInstance3D] = []
var _pool: SubViewport
var _enabled := true


func configure(water: GardenWater, plates: Array) -> bool:
	if not water or water.pass_nodes.size() != 1 or water.cameras.size() != 1 or water.plane_y.size() != 1 \
			or plates.size() != 2 or is_instance_valid(_pool):
		return false
	for value in plates:
		if not value is CatalogPlate:
			return false
		var p := value as CatalogPlate
		if not is_instance_valid(p.board) or not p.board.mesh is QuadMesh or not is_instance_valid(p.source_canvas) \
				or not is_instance_valid(p.coverage_canvas) or not p.is_inside_tree():
			return false

	_pool = water.pass_nodes[0]
	for value in plates:
		var p := value as CatalogPlate
		_source.append(p)
		# Sources must draw before the reflection, then the wet-column pass
		# reads that reflection in the main stage in the same frame.
		p.source_canvas.reparent(_pool, false)
		if p.coverage_canvas != p.source_canvas:
			p.coverage_canvas.reparent(_pool, false)

		var material := ShaderMaterial.new()
		material.shader = MATERIAL
		material.set_shader_parameter("source_canvas", p.source_canvas.get_texture())
		material.set_shader_parameter("coverage_canvas", p.coverage_canvas.get_texture())
		material.set_shader_parameter("water_y", float(water.plane_y[0]))
		var proxy := MeshInstance3D.new()
		proxy.mesh = p.board.mesh
		proxy.material_override = material
		proxy.layers = water.cameras[0].cull_mask
		proxy.extra_cull_margin = p.board.extra_cull_margin
		proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		proxy.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		proxy.visible = false
		_pool.add_child(proxy)
		_mirrors.append(proxy)
	return true


func sync(camera: Camera3D, enabled := true) -> void:
	for i in _mirrors.size():
		var proxy := _mirrors[i]
		if not is_instance_valid(proxy):
			continue
		var p := _source[i]
		var shown := _enabled and enabled and is_instance_valid(p) and is_instance_valid(p.board) and p.board.is_visible_in_tree()
		proxy.visible = shown
		if not shown:
			continue
		proxy.global_transform = p.board.global_transform
		var mat := proxy.material_override as ShaderMaterial
		mat.set_shader_parameter("source_right", camera.global_basis.x)
		mat.set_shader_parameter("source_up", camera.global_basis.y)


func set_enabled(value: bool) -> void:
	_enabled = value
	if not value:
		for proxy in _mirrors:
			if is_instance_valid(proxy):
				proxy.hide()


func clear() -> void:
	# Give the same play/coverage canvases back to their original owner. This
	# also lets the normal stage cleanup work if only this response is disabled.
	for p in _source:
		if not is_instance_valid(p) or not p.is_inside_tree() or p.is_queued_for_deletion():
			continue
		for vp in [p.source_canvas, p.coverage_canvas]:
			if is_instance_valid(vp) and vp.get_parent() == _pool:
				vp.reparent(p, false)
	for proxy in _mirrors:
		if is_instance_valid(proxy):
			proxy.visible = false
			proxy.queue_free()
	_source.clear()
	_mirrors.clear()
	_pool = null
	_enabled = true
