extends "res://checks/check.gd"

const Source := preload("res://formats/armalion_source.gd")
const ActorModel := preload("res://view/armalion_actor_model.gd")


func _init() -> void:
	super()
	allow_frames(16000)
	_exercise.call_deferred()


func _exercise() -> void:
	var args := OS.get_cmdline_user_args()
	if not expect(args.size() == 2 and DisplayServer.get_name() != "headless",
			"pass the owned December image and a capture directory"):
		finish(); return
	var source := Source.new(args[0])
	var session := GameSession.new()
	session.registry = ActorRegistry.new()
	session.items = ItemInstances.new()
	if not expect(session.run_armalion_december_character(source, 3)["ok"], "publish the actual selected Magician"):
		finish(); return
	var hero := session.registry.get_actor(session.player_id)
	var body := ActorModel.build_live(source, session, hero.id)
	if not expect(body != null and body.worn_attached == 1, "build the original textured rig and attached staff"):
		if body != null: body.free()
		finish(); return
	var floor := ArmalionFloorView.new()
	var issue := floor.set_armalion_sector(source, Vector2i(64, 97))
	if not expect(issue.is_empty(), issue):
		body.free(); floor.free(); finish(); return
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.position = body.position + Vector3(0, 12, 512)
	camera.size = 108
	root.add_child(camera)
	floor.configure(camera, null)
	floor.settle_mode = true
	root.add_child(floor)
	root.add_child(body)
	while floor._displayed == null:
		await process_frame
	await RenderingServer.frame_post_draw
	var prior := root.get_texture().get_image()
	expect(prior.save_png(args[1].path_join("idle.png")) == OK, "retain the original idle pose")
	var motion := hero.native_motion
	for row: Array in [[1, "WALK", 381, 1.02], [2, "RUN", 382, 0.82]]:
		if not expect(motion.begin_armalion_pose(row[0], 1.0), "start the original movement pose"):
			finish(); return
		motion.advance(0.125)
		motion.advance(0.125)
		motion.advance(0.06)
		if not expect(motion.action_name() == row[1] and motion.sample_active_entry() == row[2]
				and body.apply_native_motion(source.models, motion) and body.worn_attached == 1
				and body.anim_bound == 54 and is_equal_approx(body.anim_length, float(row[3])),
				"the committed staff follows the shared sampler on the original rig"):
			finish(); return
		await process_frame
		await RenderingServer.frame_post_draw
		var current := root.get_texture().get_image()
		expect(current.get_data() != prior.get_data(), "the source pose changes the actual displayed pixels")
		expect(current.save_png(args[1].path_join(str(row[1]).to_lower() + ".png")) == OK,
			"retain the measured original movement pose")
		prior = current
	finish()
