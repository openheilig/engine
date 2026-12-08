extends "res://checks/check.gd"

const Source := preload("res://formats/armalion_source.gd")
const ModelCanvas := preload("res://view/model_canvas.gd")
const ActorModel := preload("res://view/armalion_actor_model.gd")


func _init() -> void:
	super()
	allow_frames(15000)
	_exercise.call_deferred()


func _exercise() -> void:
	var args := OS.get_cmdline_user_args()
	if not expect(args.size() == 2, "pass an owned Armalion source and a PNG output path"):
		finish(); return
	var source := Source.new(args[0])
	if not expect(source.build in ["2001-09-20", "2001-12-11"], "the owned source must mount"):
		finish(); return
	var session := GameSession.new()
	session.registry = ActorRegistry.new()
	session.items = ItemInstances.new()
	var september := source.build == "2001-09-20"
	var coordinates := Vector2i(43, 44) if september else Vector2i(51, 34)
	var sector_key := coordinates.y * 100 + coordinates.x
	var birth := session.run_armalion_init(source, 1) if september else session.run_armalion_sector_hook(source, coordinates)
	if not expect(birth["ok"] and birth["born"].size() == (30 if september else 1),
			"the original initializer or sector callback owns the rendered soldier"):
		finish(); return
	var actor_id: int = birth["born"][0]
	var actor := session.registry.get_actor(actor_id)
	var body := ActorModel.build_live(source, session, actor_id)
	var anchor := Vector2(-768.313, -67645.257) if september else Vector2(25463.895, -66095.711)
	if not expect(body != null and body.textured_surfaces == 1 \
			and Vector2(body.position.x, body.position.y).distance_to(anchor) < 0.01 \
			and body.worn_attached == (1 if september else 0),
			"live soldier draws the owned rig, projected native altitude and committed worn slots"):
		if body != null: body.free()
		finish(); return
	if september:
		var cold_items := ItemInstances.from_snapshot(session.items.snapshot())
		session.items.despawn(1)
		var unarmed := ActorModel.build_live(source, session, actor_id)
		if not expect(unarmed != null and unarmed.worn_attached == 0,
				"removing the committed item removes the blade, without altering the authored actor"):
			if unarmed != null: unarmed.free()
			body.free(); finish(); return
		unarmed.free()
		session.items = cold_items
		body.free()
		body = ActorModel.build_live(source, session, actor_id)
		if not expect(body != null and body.worn_attached == 1,
				"cold item state restores that exact visible weapon"):
			if body != null: body.free()
			finish(); return
	var floor := ArmalionFloorView.new()
	if not expect(floor.has_method("set_armalion_sector"), "v4 terrain cannot reach the shared floor compositor"):
		body.free(); floor.free(); finish(); return
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 320.0 if september else 264.0
	camera.position = Vector3(-856, -67582, 512) if september else Vector3(25464.0, -66096.0, 512.0)
	# Neutral light only for this projection/crop check, not the original scene's light.
	var light := Environment.new()
	light.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	light.ambient_light_color = Color.WHITE
	light.ambient_light_energy = 0.75
	camera.environment = light
	root.add_child(camera)
	var problem: String = floor.call("set_armalion_sector", source, coordinates)
	if not expect(problem.is_empty(), problem):
		body.free(); floor.free(); finish(); return
	floor.configure(camera, null)
	floor.settle_mode = true
	root.add_child(floor)
	await process_frame
	var sector: FloorView.SectorData = floor._sectors.get(sector_key)
	if not expect(sector != null and (september or (sector.metadata[0].size() == 4563 * 3 \
			and sector.metadata[1].size() == 1450 * 3)),
			"the native terrain contributes its opaque and masked layers in the existing painter"):
		body.free(); finish(); return
	var props: Dictionary = floor._object_sectors[sector_key]
	var prop_id := 179106 if september else 253308
	var prop: Dictionary = {}
	for span: Dictionary in props["spans"]:
		if span["static"] == prop_id: prop = span; break
	var admitted := not prop.is_empty()
	if admitted:
		var v: int = props["idx"][prop["start"]]
		var atlas: Vector2i = props["layer_arrays"][3500 if september else 12383]
		var image: Image = props["textures"][atlas.x].get_layer_data(atlas.y)
		admitted = props["pos"][v] == (Vector3(-1032, -67496, 0) if september else Vector3(25618, -66043, 0)) \
			and props["pos"][v + 2] == (Vector3(-1000, -67528, 0) if september else Vector3(25650, -66075, 0)) \
			and image.get_size() == (Vector2i(256, 256) if september else Vector2i(64, 64)) \
			and image.get_used_rect().has_area()
	if not expect(admitted, "the placed prop reaches the shared painter at native half-scale with its own TEX atlas"):
		body.free(); finish(); return
	var refused: String = floor.call("set_armalion_sector", source, Vector2i(-1, 100) if september else Vector2i(8, 69))
	if not expect(not refused.is_empty() and floor._sectors.size() == 1 and floor._object_sectors.size() == 1,
			"a missing source sector never replaces a committed floor payload"):
		body.free(); finish(); return
	root.add_child(body)
	var capture := ModelCanvas.new()
	root.add_child(capture)
	capture.capture(body)
	var cell: Vector2i = actor.native_runtime["occupancy_cell"]
	floor.set_actor(body, capture, (cell.x + cell.y) * 6400 + cell.x,
		actor.native_runtime["cell_entry_order"], [Vector3i(3, -1, 0)])
	while not floor.is_settled():
		await process_frame
	await RenderingServer.frame_post_draw
	if not expect(floor.has_actor_phase(body.get_instance_id())
			and capture.texture().get_image().get_used_rect().has_area(),
			"the old body emits actual raster coverage into the shared floor painter"):
		finish(); return
	var image := root.get_texture().get_image()
	finish(0 if expect(not image.is_empty() and image.save_png(args[1]) == OK,
		"rendered native sector frame can be captured") else 1)
