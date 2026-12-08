extends "res://checks/check.gd"

const Source := preload("res://formats/armalion_source.gd")


func _init() -> void:
	super()
	allow_frames(10000)
	_exercise.call_deferred()


func _exercise() -> void:
	var args := OS.get_cmdline_user_args()
	if not expect(args.size() == 3 and DisplayServer.get_name() != "headless", "pass December media and two visual output paths"):
		finish(); return
	var source := Source.new(args[0])
	if not expect(source.build == "2001-12-11", source.error):
		finish(); return
	var floor := ArmalionFloorView.new()
	var issue := floor.set_armalion_sector(source, Vector2i(51, 35))
	if not expect(issue.is_empty(), issue):
		floor.free(); finish(); return
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.position = Vector3(24877, -66464, 512)
	camera.size = 160
	root.add_child(camera)
	floor.configure(camera, null)
	floor.settle_mode = true
	root.add_child(floor)
	while floor._displayed == null:
		await process_frame
	var props: Dictionary = floor._object_sectors[3551]
	var placed := {}
	for span: Dictionary in props["spans"]:
		if span["static"] == 253758: placed = span; break
	if not expect(not placed.is_empty() and floor._displayed.animated, "the genuine prop presents a continuous frame sequence"):
		finish(); return
	var points: PackedVector3Array = props["pos"]
	var indices: PackedInt32Array = props["idx"]
	var colors: PackedColorArray = props["animation"]
	var bounds := Rect2(camera.unproject_position(points[indices[placed["start"]]]), Vector2.ZERO)
	var ordinals := {}
	for index in range(placed["start"], placed["end"]):
		var vertex := indices[index]
		bounds = bounds.expand(camera.unproject_position(points[vertex]))
		ordinals[roundi(colors[vertex].g * 255.0)] = roundi(colors[vertex].b * 255.0)
	if not expect(ordinals == {1: 30, 2: 30, 3: 30, 4: 30, 5: 30, 6: 30, 7: 30, 8: 30},
			"all eight placed source frames use their authored 300 ms interval"):
		finish(); return
	var crop := Rect2i(Vector2i(bounds.position.floor()), Vector2i(bounds.size.ceil()) + Vector2i.ONE)
	await RenderingServer.frame_post_draw
	var before := root.get_texture().get_image()
	var initial := before.get_region(crop).get_data()
	var changed := false
	for i in 3:
		await create_timer(0.35).timeout
		await RenderingServer.frame_post_draw
		if initial != root.get_texture().get_image().get_region(crop).get_data():
			changed = true
			break
	if not expect(changed, "the live clock advances the authored scenery"):
		finish(); return
	var left := await _at(floor, 2100000299)
	var right := await _at(floor, 2100000300)
	var looped := await _at(floor, 2100002400)
	expect(not floor.set_armalion_capture_clock_ms(0x80000000), "the invalid signed-counter range refuses")
	await process_frame
	await RenderingServer.frame_post_draw
	var held := root.get_texture().get_image()
	expect(left.get_region(crop).get_data() != right.get_region(crop).get_data()
		and left.get_region(crop).get_data() == looped.get_region(crop).get_data()
		and held.get_region(crop).get_data() == looped.get_region(crop).get_data(),
		"the 300 ms boundary and 2400 ms wrap use exact source clock integers")
	expect(left.save_png(args[1]) == OK and right.save_png(args[2]) == OK,
		"retain both actual fixed-counter frames")
	finish()


func _at(floor: FloorView, milliseconds: int) -> Image:
	expect(floor.set_armalion_capture_clock_ms(milliseconds), "install the exact native capture clock")
	await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()
