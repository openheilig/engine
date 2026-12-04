extends "res://checks/check.gd"

const Play := preload("res://view/armalion_play.gd")


func _init() -> void:
	super()
	allow_frames(19000)
	_exercise.call_deferred()


func _exercise() -> void:
	var args := OS.get_cmdline_user_args()
	if not expect(args.size() == 3 and DisplayServer.get_name() != "headless", "pass original image, raised checkpoint and capture path"):
		finish(); return
	var play := Play.new()
	var problem := play.start(args[0], 3, args[1])
	if not expect(problem.is_empty(), problem):
		play.free(); finish(); return
	root.add_child(play)
	var camera: Camera3D = play.get("_camera")
	# Observe the authored sector without moving, spawning, or replacing an actor.
	camera.position = Vector3(24023.87, -65972.0, 512.0)
	var floor: FloorView = play.get("_floor")
	var session: GameSession = play.get("_session")
	var actors: Dictionary = play.get("_actors")
	var captures: Dictionary = play.get("_raised_actor_captures")
	var upstairs := session.registry.get_actor(5)
	while not floor._sectors.has(3550) or not floor.is_settled(): await process_frame
	if not expect(upstairs.support_ref == 243864 and upstairs.support_layer == 2 and not actors.has(upstairs.id),
			"the original exterior initially hides the owned upstairs actor"):
		finish(); return
	session._armalion_triggers.replace_state(1158, 4)
	await process_frame
	while not floor.is_settled(): await process_frame
	await RenderingServer.frame_post_draw
	if not expect(actors.has(upstairs.id) and captures.has(upstairs.id), "the selected original storey admits its actor"):
		finish(); return
	var body: ModelView = actors[upstairs.id]
	var model_id := body.get_instance_id()
	expect(floor.has_actor_phase(model_id) and captures[upstairs.id].texture().get_image().get_used_rect().has_area()
		and root.get_texture().get_image().save_png(args[2]) == OK,
		"the normal view composites the actual raised model with the native house art")
	session._armalion_triggers.replace_state(1158, 6)
	await process_frame
	await process_frame
	expect(not actors.has(upstairs.id) and not floor.has_actor_phase(model_id),
		"the lower set bit selects a nearer storey, not both actor layers")
	expect(session.registry.get_actor(upstairs.id) == upstairs and upstairs.support_ref == 243864,
		"storey visibility must not retire or relocate the source actor")
	finish()
