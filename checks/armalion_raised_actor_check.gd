extends "res://checks/check.gd"

const Source := preload("res://formats/armalion_source.gd")
const Checkpoint := preload("res://world/armalion_checkpoint.gd")
const ActorModel := preload("res://view/armalion_actor_model.gd")
const ModelCanvas := preload("res://view/model_canvas.gd")


func _init() -> void:
	super()
	allow_frames(17000)
	_exercise.call_deferred()


func _exercise() -> void:
	var args := OS.get_cmdline_user_args()
	if not expect(args.size() == 3 and args[0] in ["write", "draw"], "pass mode, original image and private capture directory"):
		finish(); return
	var source := Source.new(args[1])
	var path := args[2].path_join("raised-checkpoint.json")
	if args[0] == "write":
		var session := GameSession.new()
		session.registry = ActorRegistry.new()
		session.items = ItemInstances.new()
		if not expect(session.run_armalion_december_character(source, 3)["ok"], "mount original selected world"):
			finish(); return
		session.native_source_context["armalion_quest_flags"] = {3: 2}
		session.native_source_context["armalion_lookup"] = {70: -1, 71: -1}
		var upper := session.run_armalion_sector_hook(source, Vector2i(50, 35))
		var equipped := session.run_armalion_sector_hook(source, Vector2i(51, 35))
		if expect(upper["ok"] and equipped["ok"], "execute both real cohorts before writing"):
			var issue := SaveStore.save(path, Checkpoint.capture(session))
			expect(issue.is_empty(), "atomically write real source actors and their original supports: " + issue)
		finish(); return
	var loaded := Checkpoint.restore(source, SaveStore.load(path, Checkpoint.SCHEMA))
	if not expect(loaded.has("session"), str(loaded.get("error", "cold load source cohorts"))):
		finish(); return
	var session: GameSession = loaded["session"]
	var upstairs := session.registry.get_actor(5)
	var gandhrak: int = session.native_source_context["armalion_lookup"][64]
	if not expect(upstairs.native_type == 657 and upstairs.support_layer == 2 and upstairs.support_ref == 243864,
			"the original type657 retains the exact layer-two support after process restart"):
		finish(); return
	var elevated := ActorModel.build_live(source, session, upstairs.id)
	var armed := ActorModel.build_live(source, session, gandhrak)
	if not expect(elevated != null and armed != null, "both original raised rigs are renderable"):
		if elevated != null: elevated.free()
		if armed != null: armed.free()
		finish(); return
	expect(Vector2(elevated.position.x, elevated.position.y).distance_to(Vector2(24023.8676, -65999.7749)) < 0.03
		and armed.worn_attached == 1 and session.items.equipped_by(gandhrak)[0].definition_id == 1724,
		"native storey byte4 lifts the actor by 112 source height units and the other restored rig keeps its sword")
	upstairs.support_ref += 1
	expect(not ActorModel.live_transform(source, upstairs).is_finite(), "another static child cannot supply the actor height")
	upstairs.support_ref -= 1
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 216.0
	var environment := Environment.new()
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color.WHITE
	environment.ambient_light_energy = 0.75
	camera.environment = environment
	root.add_child(camera)
	for row: Array in [[elevated, Vector2i(50, 35), "raised-l2.png", upstairs],
			[armed, Vector2i(51, 35), "raised-sword.png", session.registry.get_actor(gandhrak)]]:
		var body: ModelView = row[0]
		camera.position = Vector3(body.position.x, body.position.y + 28.0, 512.0)
		var floor := ArmalionFloorView.new()
		var issue := floor.set_armalion_sector(source, row[1], session._armalion_triggers)
		if not expect(issue.is_empty(), issue):
			floor.free(); body.free(); finish(); return
		floor.configure(camera, null)
		floor.settle_mode = true
		root.add_child(floor)
		root.add_child(body)
		var capture := ModelCanvas.new()
		root.add_child(capture)
		capture.capture(body)
		var actor: ActorState = row[3]
		var cell: Vector2i = actor.native_runtime["occupancy_cell"]
		floor.set_actor(body, capture, (cell.x + cell.y) * 6400 + cell.x,
			actor.native_runtime["cell_entry_order"], [Vector3i(3, -1, 0)])
		while not floor.is_settled(): await process_frame
		await RenderingServer.frame_post_draw
		var exterior := root.get_texture().get_image()
		var previous := floor._displayed
		var trigger := source.building_visibility(cell).x
		var wanted := 1 << actor.support_layer
		var art: Dictionary = floor._object_sectors[row[1].y * 100 + row[1].x]
		var exterior_id := 243611 if actor.support_layer == 2 else 253454
		var interior_id := 243764 if actor.support_layer == 2 else 253458
		if not expect(art["spans"].any(func(span: Dictionary) -> bool:
				return span["static"] == exterior_id and span["trigger"] == trigger and span["armalion_state"] == 1) \
				and art["spans"].any(func(span: Dictionary) -> bool:
					return span["static"] == interior_id and span["trigger"] == trigger and span["armalion_state"] == wanted),
				"the original exterior and interior pieces carry distinct storey equality predicates"):
			finish(); return
		if not expect(session._armalion_triggers.state(trigger) == 1 \
				and session._armalion_triggers.replace_state(trigger, wanted),
				"switch the real roof selector to the restored actor's storey"):
			finish(); return
		while not floor.is_settled(): await process_frame
		await RenderingServer.frame_post_draw
		expect(floor._displayed == previous and root.get_texture().get_image().get_data() != exterior.get_data(),
			"the real floor view reveals its native cutaway without rebuilding the geometry")
		expect(capture.texture().get_image().get_used_rect().has_area()
			and root.get_texture().get_image().save_png(args[2].path_join(row[2])) == OK,
			"capture actual raster output from the restored actor on original sector art")
		floor.queue_free()
		capture.queue_free()
		body.queue_free()
		await process_frame
	finish()
