extends "res://checks/check.gd"

const Play := preload("res://view/armalion_play.gd")


func _init() -> void:
	super()
	# Disc hashing and initial floor publication share the wall-clock deadline.
	allow_frames(45000)
	_exercise.call_deferred()


func _exercise() -> void:
	var args := OS.get_cmdline_user_args()
	if not expect(args.size() == 2 and DisplayServer.get_name() != "headless", "pass owned image and capture directory"):
		finish(); return
	var play := Play.new()
	var issue := play.start(args[0])
	if not expect(issue.is_empty(), issue):
		play.free(); finish(); return
	root.add_child(play)
	var floor: FloorView = play.get("_floor")
	var hero: ActorState = play.get("_hero")
	var camera := root.get_camera_3d()
	while not floor.is_settled(): await process_frame
	Engine.time_scale = 8.0
	# Independently decoded flat road and sector seam, not a fixture teleport.
	for cell: Vector2i in [Vector2i(4128, 6248), Vector2i(4128, 6254), Vector2i(4121, 6254),
			Vector2i(4114, 6254), Vector2i(4107, 6254), Vector2i(4100, 6254), Vector2i(4095, 6254)]:
		var port := Vector3((cell.x - cell.y) * 24, -(cell.x + cell.y + 1) * 12, 0)
		var point := camera.unproject_position(port)
		if not expect(root.get_visible_rect().has_point(point), "authored destination %s is inside the viewport" % cell):
			break
		var press := InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		press.pressed = true
		press.position = point
		Input.parse_input_event(press)
		var release := press.duplicate() as InputEventMouseButton
		release.pressed = false
		Input.parse_input_event(release)
		var reached := false
		for _i in 160:
			await physics_frame
			if hero.native_runtime["occupancy_cell"] == cell and hero.native_motion.action_name() == "IDLE":
				reached = true
				break
		if not expect(reached, "ordinary click reaches original cell %s from %s" % [cell, hero.native_runtime["occupancy_cell"]]):
			break
		while not floor.is_settled(): await process_frame
	Engine.time_scale = 1.0
	var target := Vector2i(4095, 6254)
	if expect(hero.native_runtime["occupancy_cell"] == target and floor.is_settled(),
			"original floor is displayed on the far side of the live seam"):
		await RenderingServer.frame_post_draw
		expect(root.get_texture().get_image().save_png(args[1].path_join("sector-west.png")) == OK,
			"capture the hero on the original west sector after ordinary movement")
	finish()
