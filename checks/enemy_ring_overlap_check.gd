extends "res://checks/check.gd"
## Project the real world-ring painter into a small framebuffer. The front
## symbol has a transparent texel adjacent to an opaque texel; retail's point
## sampling cannot tint the rear symbol on the transparent side.

func _init() -> void:
	super()
	allow_frames(5000)
	_run.call_deferred()


func _run() -> void:
	var world := SubViewport.new()
	world.size = Vector2i(64, 64)
	root.add_child(world)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 64.0
	world.add_child(camera)
	camera.position.z = 10.0
	var floor := FloorView.new()
	world.add_child(floor)
	RenderingServer.frame_pre_draw.disconnect(floor.sync)
	floor._camera = camera
	floor._ensure_output()
	floor._target.size = world.size
	floor._target.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	floor._displayed = FloorView.Generation.new()
	floor._displayed.root = RenderingServer.canvas_item_create()
	RenderingServer.canvas_item_set_parent(floor._displayed.root, floor._canvas.get_canvas_item())
	var texture := Image.create_empty(2, 2, false, Image.FORMAT_RGBA8)
	for y in 2:
		texture.set_pixel(0, y, Color(1, 1, 1, 0))
		texture.set_pixel(1, y, Color.WHITE)
	floor._ring_fill = ImageTexture.create_from_image(texture)
	for i in 2:
		var actor := Node3D.new()
		world.add_child(actor)
		actor.position.x = -8.0 + 16.0 * i
		floor._actor_order.append({"order": Vector3i(3, i, 0), "actor": {
			"model": actor, "capture": actor, "rect": Rect2i(),
			"material": ShaderMaterial.new(), "shadow_material": null}})
		floor.enemy_rings[actor.get_instance_id()] = {"radius": 24.0, "fraction": 1.0,
			"tint": Color(0, 0, 1, 1) if i == 0 else Color(1, 0, 0, 0.5)}
	await process_frame
	floor._submit_actor_commands(0)
	floor._refresh_actor_commands(world.get_visible_rect())
	await RenderingServer.frame_post_draw
	var image := floor._target.get_texture().get_image()
	var clear_edge := image.get_pixel(32, 32)
	var overlap := image.get_pixel(44, 32)
	expect(clear_edge.r < 0.01 and clear_edge.b > 0.99,
		"a transparent front texel leaves the back ring unchanged: %s" % clear_edge)
	expect(absf(overlap.r - 0.5) < 0.015 and absf(overlap.b - 0.5) < 0.015,
		"both rings blend in source order on an opaque front texel: %s" % overlap)
	world.free()
	await _material_13_visibility()
	finish()


func _material_13_visibility() -> void:
	var view := SectorView.new()
	root.add_child(view)
	var floor := view._floor_view
	var path := Sacred.find_install().path_join("world")
	var terrain := Sacred.World.new(path)
	var statics := Sacred.Statics.new(Sacred.Pak.new(path.path_join("static.pak")))
	view._interior = Interior.new(terrain, statics, Interior.Triggers.new(path.path_join("triggers.pak")))
	view._interior.state_changed.connect(view._on_trigger_state_changed)
	view.refresh_material_13()
	RenderingServer.frame_pre_draw.disconnect(floor.sync)
	floor._ensure_output()
	floor._target.size = Vector2i(64, 64)
	floor._target.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var g := FloorView.Generation.new()
	g.root = RenderingServer.canvas_item_create()
	RenderingServer.canvas_item_set_parent(g.root, floor._canvas.get_canvas_item())
	g.rect = Rect2(0, 0, 64, 64)
	g.size = Vector2i(64, 64)
	var data := FloorView.SectorData.new()
	# Sharing a shader must not make neighboring materials share visibility.
	var mat := ShaderMaterial.new()
	for index in 3:
		var x := -0.85 + index * 0.6
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([
			Vector3(x, 0.3, 0), Vector3(x + 0.5, 0.3, 0),
			Vector3(x + 0.5, -0.3, 0), Vector3(x, -0.3, 0)])
		arrays[Mesh.ARRAY_COLOR] = PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE])
		arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
		data.liquids.append({"metadata": PackedInt32Array([index, 0, 0]), "arrays": arrays,
			"material": mat, "material_id": 0 if index == 1 else 13, "reflection": index == 0})
	g.sectors.append(data)
	floor._build = g
	expect(await floor._build_liquids(g), "liquid canvas builds surface and reflection commands")
	floor._build = null
	floor._displayed = g
	for state: int in [1, 2, 3, 2]:
		var hidden := state == 2
		if state == 2 and view._interior.state(2119) == 3:
			view._interior = Interior.new(terrain, statics, Interior.Triggers.new(path.path_join("triggers.pak")))
			expect(view._interior.replace_state(2119, state), "replacement Interior can restore state 2")
			view.refresh_material_13()
		elif state != 1:
			expect(view._interior.replace_state(2119, state), "authored trigger state can change")
		floor._apply_admission(g)
		await process_frame
		await RenderingServer.frame_post_draw
		var image := floor._target.get_texture().get_image()
		expect(image.get_pixel(32, 32).a > 0.99
			and (image.get_pixel(12, 32).a > 0.99) != hidden
			and (image.get_pixel(52, 32).a > 0.99) != hidden,
			"material-13 surface and reflection toggle without hiding ordinary water")
	view.free()
