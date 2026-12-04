extends "res://checks/check.gd"

const PlayPath := "res://view/armalion_play.gd"


func _init() -> void:
	super()
	allow_frames(13000)
	_exercise.call_deferred()


func _exercise() -> void:
	var args := OS.get_cmdline_user_args()
	if not expect(args.size() in [2, 3] and ResourceLoader.exists(PlayPath),
			"the original December play view can receive pointer events"):
		finish(); return
	var view: Node3D = load(PlayPath).new()
	var type := args[2].to_int() if args.size() == 3 else 3
	var problem: String = view.call("start", args[0], type)
	if not expect(problem.is_empty(), problem):
		view.free(); finish(); return
	root.add_child(view)
	var camera := root.get_camera_3d()
	var floor: FloorView = view.get("_floor")
	while not floor.is_settled(): await process_frame
	await RenderingServer.frame_post_draw
	var actor: ActorState = view.get("_hero")
	var body: ModelView = view.get("_body")
	var start := body.position
	var before := root.get_texture().get_image()
	expect(before.save_png(args[1].path_join("before.png")) == OK, "save the actual view before input")
	_click(camera.unproject_position(Vector3(-50708.65625, -124438.078125, 0)))
	var saw_walk := false
	for _i in 110:
		await physics_frame
		saw_walk = saw_walk or actor.native_motion.action_name() == "WALK"
		if saw_walk and actor.native_motion.action_name() == "IDLE": break
	expect(saw_walk and actor.native_runtime["occupancy_cell"] == Vector2i(4128, 6241)
		and start.distance_to(body.position) > 10.0 and body.worn_attached == (2 if type == 1 else 1),
		"a viewport mouse click moves the worn original rig into the adjacent authored cell")
	await RenderingServer.frame_post_draw
	expect(root.get_texture().get_image().save_png(args[1].path_join("after.png")) == OK,
		"save the actual view after input")
	var world := actor.native_movement.world_position
	_click(camera.unproject_position(Vector3(-50736.0, -124380.0, 0))) # real surface1 at (4125,6239)
	for _i in 24: await physics_frame
	expect(actor.native_movement.world_position == world, "clicking the visible water keeps the actor in place")
	finish()


func _click(at: Vector2) -> void:
	if not expect(root.get_visible_rect().has_point(at), "the click lands inside the gameplay viewport"):
		return
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = at
	Input.parse_input_event(click)
	var release := click.duplicate() as InputEventMouseButton
	release.pressed = false
	Input.parse_input_event(release)
