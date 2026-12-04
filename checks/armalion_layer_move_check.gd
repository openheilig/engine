extends "res://checks/check.gd"

const Source := preload("res://formats/armalion_source.gd")
const Checkpoint := preload("res://world/armalion_checkpoint.gd")
const Play := preload("res://view/armalion_play.gd")
const DOOR_ROUTE := [[Vector2i(3255, 2252), 243863, 1], [Vector2i(3254, 2252), 243863, 1],
	[Vector2i(3255, 2252), 243863, 1], [Vector2i(3256, 2252), 0, 0], [Vector2i(3257, 2252), 0, 0]]
const STAIR_ROUTE := [[Vector2i(3249, 2249), 243864, 2, Vector2i(3250, 2250)],
	[Vector2i(3250, 2249), 243864, 2], [Vector2i(3250, 2250), 243863, 1, Vector2i(3249, 2249)],
	[Vector2i(3249, 2250), 243863, 1]]
const PORTAL_ROUTE := [[Vector2i(2504, 1938), 0, 0, Vector2i(4362, 5642)],
	[Vector2i(4362, 5641), 0, 0, Vector2i(2503, 1938)]]
const SEPTEMBER_DOOR_ROUTE := [[Vector2i(4012, 6192), 341830, 1],
	[Vector2i(4012, 6193), 0, 0], [Vector2i(4012, 6194), 0, 0]]


func _init() -> void:
	super()
	var args := OS.get_cmdline_user_args()
	if not expect(args.size() in [1, 2] or (args.size() == 3 and args[2] in ["doorway", "stairs", "portal", "inn"]),
			"pass the owned prototype source, optionally a capture path and doorway, stairs, portal or inn"):
		finish(); return
	var source := Source.new(args[0])
	var session := GameSession.new()
	session.registry = ActorRegistry.new()
	session.items = ItemInstances.new()
	var started := session.run_armalion_september_character(source, 8, 1) if source.build == "2001-09-20" \
		else session.run_armalion_december_character(source, 3)
	if not expect(started["ok"], "create the actual selected character: " + str(started.get("error", ""))):
		finish(); return
	var hero := session.registry.get_actor(session.player_id)
	if args.size() == 3:
		_threshold_fixture(session, hero, args[0], args[1], args[2])
		return
	# Observe movement on the real upstairs floor without claiming a stair transition.
	var start := Vector2i(3253, 2250)
	var target := Vector2i(3253, 2251)
	var wall := Vector2i(3254, 2250)
	hero.support_ref = 243864
	hero.support_layer = 2
	var origin := Movement.cell_center(start)
	hero.native_movement.bind_native_position(origin, hero.facing)
	hero.cell = Movement.world_to_cell(origin)
	session._stamp_native_cell(hero, true)
	var opening: Dictionary
	if args.size() == 2:
		session._armalion_triggers.replace_state(1158, 4)
		opening = Checkpoint.capture(session)
	if not expect(session.plan_armalion_route(target) == PackedVector2Array([Vector2(start), Vector2(target)])
			and not session.request_armalion_move(Movement.cell_center(wall), 1)
			and session.request_armalion_move(Movement.cell_center(target), 1),
			"move admission reads the original upstairs floor, not the exterior under its walls"):
		finish(); return
	for _i in 160: session.tick_armalion_move(1.0 / 60.0)
	expect(hero.native_runtime["occupancy_cell"] == target and hero.native_runtime["occupancy_support"] == 243864
		and hero.native_runtime["occupancy_layer"] == 2 and hero.native_motion.action_name() == "IDLE",
		"the original actor crosses a raised floor cell without changing its support")
	var saved := Checkpoint.capture(session)
	var loaded := Checkpoint.restore(source, JSON.parse_string(JSON.stringify(saved, "", true, true)))
	if expect(loaded.has("session"), str(loaded.get("error", "restore the raised selected actor"))):
		var cold: GameSession = loaded["session"]
		var retained := cold.registry.get_actor(cold.player_id)
		expect(retained.native_movement.world_position == hero.native_movement.world_position
			and retained.support_ref == 243864 and retained.support_layer == 2,
			"restoring elsewhere does not flatten the selected actor to layer zero")
	if args.size() == 2:
		var path := "user://upper-floor-checkpoint.json"
		var problem := SaveStore.save(path, opening)
		if not expect(problem.is_empty(), problem): finish(); return
		allow_frames(16000)
		_view.call_deferred(args[0], path, args[1], target)
		return
	finish()


func _view(image: String, snapshot: String, picture: String, cell: Vector2i) -> void:
	var play := Play.new()
	var problem := play.start(image, 3, snapshot)
	if not expect(problem.is_empty(), problem):
		play.free(); finish(); return
	root.add_child(play)
	var camera := root.get_camera_3d()
	var floor: FloorView = play.get("_floor")
	while not floor.is_settled(): await process_frame
	var point := Vector3((cell.x - cell.y) * 24, -(cell.x + cell.y + 1) * 12 + 48.0844, 0)
	var click := InputEventMouseButton.new()
	click.position = camera.unproject_position(point)
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	Input.parse_input_event(click)
	var release := click.duplicate() as InputEventMouseButton
	release.pressed = false
	Input.parse_input_event(release)
	var actor: ActorState = play.get("_hero")
	for _i in 160:
		await physics_frame
		if actor.native_runtime["occupancy_cell"] == cell and actor.native_motion.action_name() == "IDLE": break
	expect(actor.native_runtime["occupancy_cell"] == cell and actor.support_ref == 243864,
		"ordinary click crosses the actual elevated floor at the native projected height")
	await RenderingServer.frame_post_draw
	expect(root.get_texture().get_image().save_png(picture) == OK, "capture the ordinary upstairs route after input")
	finish()


func _threshold_fixture(session: GameSession, hero: ActorState, image: String, picture: String, mode: String) -> void:
	var start := Vector2i(3249, 2250) if mode == "stairs" else Vector2i(3257, 2252)
	if mode == "portal": start = Vector2i(2503, 1938)
	if mode == "inn": start = Vector2i(4012, 6194)
	var doorway := Vector2i(3255, 2252)
	var position := Movement.cell_center(start)
	hero.native_movement.bind_native_position(position, hero.facing)
	hero.cell = Movement.world_to_cell(position)
	session._stamp_native_cell(hero)
	var triggers := session._armalion_triggers
	var selector := 1202 if mode == "inn" else 1158
	if mode == "stairs":
		hero.support_ref = 243863
		hero.support_layer = 1
		session._stamp_native_cell(hero)
		triggers.replace_state(1158, 2)
	elif mode == "portal":
		var pad := Vector2i(2504, 1938)
		triggers.replace_state(169, 2)
		session.request_armalion_move(Movement.cell_center(pad), 1)
		for _i in 120: session.tick_armalion_move(1.0 / 60.0)
		if not expect(hero.native_runtime["occupancy_cell"] == pad and hero.support_ref == 0,
				"portal gate state2 admits standing on the pad without transporting"):
			finish(); return
		session.request_armalion_move(Movement.cell_center(start), 1)
		for _i in 120: session.tick_armalion_move(1.0 / 60.0)
		triggers.replace_state(169, 3)
	elif mode == "doorway":
		var before: int = triggers.state(1159)
		triggers.replace_state(1159, before & ~1)
		if not expect(not session.request_armalion_move(Movement.cell_center(doorway), 1)
				and hero.support_ref == 0 and triggers.state(1158) == 1,
				"a blocked real doorway never admits a route or changes occupancy and the roof"):
			finish(); return
		triggers.replace_state(1159, before | 1)
	var opening := Checkpoint.capture(session)
	var route := STAIR_ROUTE if mode == "stairs" else (PORTAL_ROUTE if mode == "portal" else (SEPTEMBER_DOOR_ROUTE if mode == "inn" else DOOR_ROUTE))
	for row in route:
		var cell: Vector2i = row[0]
		if not expect(session.request_armalion_move(Movement.cell_center(cell), 1), "plan the native threshold leg to %s" % cell):
			finish(); return
		for _i in 120: session.tick_armalion_move(1.0 / 60.0)
		if not expect(_on_threshold(hero, triggers.state(selector), row),
				"commit the threshold leg to %s (at %s on %d)" % [cell, hero.native_runtime["occupancy_cell"], hero.support_ref]):
			finish(); return
		if row.size() == 4:
			var loaded := Checkpoint.restore(session._armalion_source,
				JSON.parse_string(JSON.stringify(Checkpoint.capture(session), "", true, true)))
			if not expect(loaded.has("session"), str(loaded.get("error", "restore the original landing"))):
				finish(); return
			var cold: GameSession = loaded["session"]
			expect(_on_threshold(cold.registry.get_actor(cold.player_id), cold._armalion_triggers.state(selector), row)
				and cold._armalion_route.is_empty(), "restore the exact native landing without resuming the discarded route")
	var path := "user://armalion-%s-checkpoint.json" % mode
	var problem := SaveStore.save(path, opening)
	if not expect(problem.is_empty(), problem): finish(); return
	allow_frames(28000)
	_threshold_view.call_deferred(image, path, picture, route, selector)


func _threshold_view(image: String, snapshot: String, picture: String, route: Array, selector: int) -> void:
	var play := Play.new()
	var problem := play.start(image, 3, snapshot)
	if not expect(problem.is_empty(), problem):
		play.free(); finish(); return
	root.add_child(play)
	var floor: FloorView = play.get("_floor")
	var hero: ActorState = play.get("_hero")
	var session: GameSession = play.get("_session")
	var triggers := session._armalion_triggers
	for row in route:
		while not floor.is_settled(): await process_frame
		var cell: Vector2i = row[0]
		var current := hero.native_movement.world_position
		var body: Node3D = play.get("_body")
		var offset := body.position.y + (current.x + current.y) * (12.0 / Movement.CELL_TO_WORLD) \
			if hero.support_layer > 0 else 0.0
		var mark := Vector3((cell.x - cell.y) * 24, -(cell.x + cell.y + 1) * 12 + offset, 0)
		var click := InputEventMouseButton.new()
		click.position = root.get_camera_3d().unproject_position(mark)
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		Input.parse_input_event(click)
		click = click.duplicate() as InputEventMouseButton
		click.pressed = false
		Input.parse_input_event(click)
		for _i in 120:
			await physics_frame
			if _on_threshold(hero, triggers.state(selector), row) and hero.native_motion.action_name() == "IDLE": break
		if not expect(_on_threshold(hero, triggers.state(selector), row),
				"ordinary click reaches %s on original support %d (at %s on %d)" % [
					cell, row[1], hero.native_runtime["occupancy_cell"], hero.support_ref]):
			finish(); return
		if selector == 1202:
			var residents: Dictionary = play.get("_actors")
			await process_frame
			expect(residents.has(17) == (hero.support_layer == 1),
				"the original inn resident appears on entry and retires from the view on exit")
			var art: Dictionary = floor._object_sectors.get(96 * 100 + 62, {})
			var spans: Array = art.get("spans", [])
			expect(spans.any(func(span: Dictionary) -> bool:
					return span.get("static") == 342001 and span.get("trigger") == 1202 \
						and span.get("armalion_state") == 2),
				"the actual inn interior wall art is resident on its original selector")
		if cell in [Vector2i(3254, 2252), Vector2i(3249, 2249), Vector2i(2504, 1938), Vector2i(4012, 6192)]:
			while not floor.is_settled(): await process_frame
			await RenderingServer.frame_post_draw
			expect(root.get_texture().get_image().save_png(picture) == OK, "capture the floor reached through normal input")
	finish()


func _on_threshold(hero: ActorState, selector: int, row: Array) -> bool:
	var cell: Vector2i = row[-1] if row.size() == 4 else row[0]
	return hero.native_runtime["occupancy_cell"] == cell and hero.native_runtime["occupancy_support"] == row[1] \
		and hero.support_layer == row[2] and selector == (1 << int(row[2]))
