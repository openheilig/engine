extends "res://checks/check.gd"

const Source := preload("res://formats/armalion_source.gd")


func _init() -> void:
	super()
	allow_frames(20000)
	_exercise.call_deferred()


func _exercise() -> void:
	var args := OS.get_cmdline_user_args()
	if not expect(args.size() in [3, 4] and DisplayServer.get_name() != "headless",
			"pass owned media and two capture paths, optionally a named scenery scenario"):
		finish(); return
	var source := Source.new(args[0])
	var mode := args[3] if args.size() == 4 else ""
	if not expect(source.error.is_empty() and mode in ["", "flag2048", "supported", "item4", "item23", "decal", "timed", "rotated", "shadow"]
			and (mode not in ["", "item23", "decal", "rotated"] or source.build == "2001-12-11"), source.error):
		finish(); return
	var cell := Vector2i(2473, 1910)
	var center := Vector2(13628, -52718)
	var selected := 132823
	var selector := -1
	var selector_word := 2
	var animated_atlas := mode in ["timed", "rotated"]
	var draw_pass := 3
	if mode == "flag2048":
		if source.build == "2001-09-20":
			cell = Vector2i(3969, 6145)
			center = Vector2(-52338, -121115)
			selected = 341290
		else:
			cell = Vector2i(4143, 6208)
			center = Vector2(-49661, -123951)
			selected = 372422
	elif mode == "supported":
		if source.build == "2001-09-20":
			cell = Vector2i(2835, 2716)
			center = Vector2(2824, -66486)
			selected = 188670
		else:
			cell = Vector2i(2452, 1893)
			center = Vector2(13397, -52157)
			selected = 132626
	elif mode == "item4":
		draw_pass = 2
		if source.build == "2001-09-20":
			cell = Vector2i(4011, 6182)
			center = Vector2(-52423, -122231)
			selected = 341825
			selector = 1202
		else:
			cell = Vector2i(3296, 2204)
			center = Vector2(26065, -66036)
			selected = 253155
	elif mode == "item23":
		cell = Vector2i(2468, 1871)
		center = Vector2(14275, -51817)
		selected = 132501
		selector = 1069
		selector_word = 1
		draw_pass = 4
	elif mode == "decal":
		cell = Vector2i(1440, 2690)
		center = Vector2(-29998, -49573)
		selected = 6
		draw_pass = 2
	elif mode == "timed":
		cell = Vector2i(2821, 2693)
		center = Vector2(3073, -66127)
		selected = 188383 if source.build == "2001-09-20" else 197668
		selector = 1162 if source.build == "2001-09-20" else 1113
	elif mode == "rotated":
		cell = Vector2i(1689, 2325)
		center = Vector2(-15262, -48201)
		selected = 19181
		draw_pass = 2
	elif mode == "shadow":
		cell = Vector2i(1454, 2703)
		center = Vector2(-29908, -49828)
		selected = 112
	var sector := Vector2i(38, 29) if mode.is_empty() else cell / 64
	var key := sector.y * 100 + sector.x
	var floor := ArmalionFloorView.new()
	var triggers := source.open_trigger_state()
	if selector >= 0: triggers.replace_state(selector, selector_word)
	var issue := floor.set_armalion_sector(source, sector, triggers)
	if not expect(issue.is_empty(), issue):
		floor.free(); finish(); return
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.position = Vector3(center.x, center.y, 512)
	camera.size = 90 if mode.is_empty() else 160
	root.add_child(camera)
	floor.configure(camera, null)
	floor.set_armalion_capture_clock_ms(126 if animated_atlas else 2100000000)
	floor.settle_mode = true
	root.add_child(floor)
	while floor._displayed == null:
		await process_frame
	var objects: Dictionary = floor._object_sectors[key]
	var keep: Array[Dictionary] = []
	var target: Dictionary = {}
	for span: Dictionary in objects["spans"]:
		if span["static"] == selected: target = span
		else: keep.append(span)
	if not expect(not target.is_empty() and target["trigger"] == selector,
			"original static %d must retain its source admission owner" % selected):
		finish(); return
	if not mode.is_empty() and not expect(target["order"].x == draw_pass
			and target["order"].y == (cell.x + cell.y) * 6400 + cell.x,
			"original static %d keeps the source phase and cell draw order" % selected):
		finish(); return
	if mode == "flag2048" and not expect(target["shadow"].is_empty(),
			"original placement flag0x800 keeps the tree but suppresses its attached shadow"):
		finish(); return
	var index: int = objects["idx"][target["start"]]
	if mode.is_empty() and not expect(target["end"] - target["start"] == 6
			and objects["pos"][index] == Vector3(13617, -52702, 0)
			and objects["pos"][index + 2] == Vector3(13639, -52735, 0),
			"the software sprite retains one quad with original independently halved edges"):
		finish(); return
	if mode == "decal" and not expect(target["end"] - target["start"] == 6
			and objects["pos"][index] == Vector3(-30006, -49565, 0)
			and objects["pos"][index + 2] == Vector3(-29990, -49581, 0)
			and objects["uv"][index] == Vector2(0.5, 0)
			and objects["uv"][index + 2] == Vector2(0.625, 0.125)
			and objects["uv2"][index].x == 681,
			"the original 32px atlas fragment projects at half-size through texture681"):
		finish(); return
	if mode == "timed" and not expect(target["end"] - target["start"] == 6
			and objects["pos"][index] == Vector3(3057, -66111, 0)
			and objects["pos"][index + 2] == Vector3(3089, -66143, 0)
			and objects["uv"][index + 2] == Vector2(0.25, 0.25)
			and objects["uv2"][index].x == (666 if source.build == "2001-09-20" else 672),
			"the original four-by-four timed projection retains its first atlas rectangle and destination"):
		finish(); return
	if mode == "rotated":
		var expected := [Vector3(-15275.0, -48183.0, 0), Vector3(-15243.4711, -48188.4708, 0),
			Vector3(-15248.9419, -48219.9997, 0), Vector3(-15280.4708, -48214.5289, 0)]
		if not expect(target["end"] - target["start"] == 6 and objects["uv2"][index].x == 693,
				"the original nonzero angle uses its authored atlas and one quad"):
			finish(); return
		for corner in 4:
			if not expect(objects["pos"][index + corner].distance_to(expected[corner]) < 0.009,
					"angle byte249 keeps original anchor, orientation and size at corner %d" % corner):
				finish(); return
	var area := Rect2i()
	if mode == "shadow":
		var shadow: Dictionary = target["shadow"]
		if not expect(not shadow.is_empty() and shadow["points"] == PackedVector3Array([
				Vector3(-29944, -49768, 0), Vector3(-29752, -49768, 0),
				Vector3(-30064, -49888, 0), Vector3(-29872, -49888, 0)])
				and shadow["uv"][0] == Vector2(0.875, 0) and shadow["uv"][3] == Vector2(1, 0.125),
				"the original tile7 shadow uses the native skewed ground anchor, not the tree rect"):
			finish(); return
		area = Rect2i(Vector2i(camera.unproject_position(shadow["points"][0]).floor()), Vector2i.ONE)
		for point: Vector3 in shadow["points"]:
			area = area.expand(Vector2i(camera.unproject_position(point).ceil()))
		var same_tree := target.duplicate()
		same_tree["shadow"] = {}
		keep.append(same_tree)
	else:
		area = Rect2i(Vector2i(camera.unproject_position(objects["pos"][index]).floor()), Vector2i.ONE)
		for i in range(target["start"], target["end"]):
			area = area.expand(Vector2i(camera.unproject_position(objects["pos"][objects["idx"][i]]).ceil()))
	area = area.intersection(Rect2i(Vector2i.ZERO, Vector2i(root.get_visible_rect().size)))
	if not expect(area.has_area(), "the original authored placement projects inside the viewport"):
		finish(); return
	await RenderingServer.frame_post_draw
	var before := root.get_texture().get_image()
	var without := objects.duplicate()
	without["spans"] = keep
	var old: FloorView.Generation = floor._displayed
	floor.set_objects(key, without)
	while floor._displayed == old:
		await process_frame
	await RenderingServer.frame_post_draw
	var after := root.get_texture().get_image()
	expect(before.get_region(area).get_data() != after.get_region(area).get_data(),
		"the genuine original placement %d changes visible pixels" % selected)
	if mode == "shadow":
		var darkened := false
		for y in range(area.position.y, area.end.y):
			for x in range(area.position.x, area.end.x):
				if before.get_pixel(x, y).get_luminance() < after.get_pixel(x, y).get_luminance():
					darkened = true
					break
			if darkened: break
		expect(darkened, "the original shadow darkens the loaded ground while the tree is unchanged")
		await _solar_shadow(source, floor, key, objects, area, before, args[1].get_basename())
	if selector >= 0:
		triggers.replace_state(selector, 2 if selector_word == 1 else 1)
		await process_frame
		while not floor.is_settled(): await process_frame
		await RenderingServer.frame_post_draw
		var hidden := root.get_texture().get_image()
		old = floor._displayed
		floor.set_objects(key, objects)
		while floor._displayed == old: await process_frame
		await RenderingServer.frame_post_draw
		expect(root.get_texture().get_image().get_region(area).get_data() == hidden.get_region(area).get_data(),
			"the same placement contributes no pixels when the exact storey selector mismatches")
	expect(before.save_png(args[1]) == OK and after.save_png(args[2]) == OK,
		"retain the real viewport and the one-placement control")
	if animated_atlas:
		var isolated := objects.duplicate()
		var chosen: Array[Dictionary] = [target]
		isolated["spans"] = chosen
		if selector >= 0: triggers.replace_state(selector, selector_word)
		old = floor._displayed
		floor.set_objects(key, isolated)
		while floor._displayed == old: await process_frame
		var initial := PackedByteArray()
		for tick: int in [0, 125, 126, 2000]:
			floor.set_armalion_capture_clock_ms(tick)
			await process_frame
			await RenderingServer.frame_post_draw
			var image := root.get_texture().get_image()
			var sample := image.get_region(area).get_data()
			if tick == 0: initial = sample
			else:
				expect((sample != initial) == (tick == 126),
					"original atlas phase at native millisecond %d" % tick)
			if tick == 126:
				expect(image.save_png(args[1].get_basename() + "-frame1.png") == OK, "retain the isolated original second atlas frame")
	finish()


func _solar_shadow(source: Source, floor: FloorView, key: int, objects: Dictionary,
		area: Rect2i, daylight: Image, capture_path: String) -> void:
	const Clock := GameSession.ArmalionClock
	const Checkpoint := preload("res://world/armalion_checkpoint.gd")
	var session := GameSession.new()
	session.registry = ActorRegistry.new()
	session.items = ItemInstances.new()
	var start := session.run_armalion_september_character(source, 3, 1) if source.build == "2001-09-20" \
		else session.run_armalion_december_character(source, 3)
	if not expect(start["ok"] and session.armalion_clock_seconds == 28800.0,
			"both original selected starts own an 08:00 calendar"): return
	if not expect(Clock.shadow_alpha(300.0 * 60.0) == 0 \
			and Clock.shadow_alpha(360.0 * 60.0) == 128 \
			and Clock.shadow_alpha(420.0 * 60.0) == 255 \
			and Clock.shadow_alpha(1020.0 * 60.0) == 255,
			"source dawn endpoints, half-alpha and the start of dusk use exact byte boundaries"): return
	session.armalion_clock_seconds = 18.0 * 3600.0 - 0.25
	var snapshot := JSON.parse_string(JSON.stringify(Checkpoint.capture(session), "", true, true)) as Dictionary
	var restored := Checkpoint.restore(source, snapshot)
	if not expect(restored.has("session"), str(restored.get("error", "restore the original local time"))): return
	var cold: GameSession = restored["session"]
	session.tick_armalion_move(0.25)
	cold.tick_armalion_move(0.25)
	if not expect(session.armalion_clock_seconds == cold.armalion_clock_seconds \
			and Clock.shadow_alpha(cold.armalion_clock_seconds) == 128,
			"the cold clock crosses 18:00 at the same tick and yields the original dusk alpha"): return
	var old: FloorView.Generation = floor._displayed
	floor.set_objects(key, objects)
	floor.set_armalion_shadow_alpha(Clock.shadow_alpha(cold.armalion_clock_seconds))
	while floor._displayed == old: await process_frame
	await RenderingServer.frame_post_draw
	var twilight := root.get_texture().get_image()
	cold.tick_armalion_move(3600.0)
	floor.set_armalion_shadow_alpha(Clock.shadow_alpha(cold.armalion_clock_seconds))
	await process_frame
	await RenderingServer.frame_post_draw
	var night := root.get_texture().get_image()
	var discreet := false
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var shine := twilight.get_pixel(x, y).get_luminance()
			if daylight.get_pixel(x, y).get_luminance() < shine and shine < night.get_pixel(x, y).get_luminance():
				discreet = true
				break
		if discreet: break
	expect(discreet and Clock.shadow_alpha(cold.armalion_clock_seconds) == 0,
		"the same ground pixels lighten at dusk and lose their original attached shadow by 19:00")
	var no_shadows := objects.duplicate()
	var bare: Array[Dictionary] = []
	for old_span: Dictionary in objects["spans"]:
		if old_span.get("shadow", {}).is_empty():
			bare.append(old_span)
			continue
		var span := old_span.duplicate()
		span["shadow"] = {}
		bare.append(span)
	no_shadows["spans"] = bare
	old = floor._displayed
	floor.set_objects(key, no_shadows)
	floor.set_armalion_shadow_alpha(255)
	while floor._displayed == old: await process_frame
	await RenderingServer.frame_post_draw
	expect(night.get_region(area).get_data() == root.get_texture().get_image().get_region(area).get_data(),
		"the original nighttime alpha removes every attached shadow without removing any trees")
	expect(twilight.save_png(capture_path + "-dusk.png") == OK and night.save_png(capture_path + "-night-shadow-control.png") == OK,
		"retain both measured shadow transition frames")
	cold.tick_armalion_move(5.0 * 3600.0)
	expect(is_zero_approx(cold.armalion_clock_seconds), "the original clock returns to 00:00 after 24 hours")
	snapshot["calendar_seconds"] = 86400.0
	expect(Checkpoint.restore(source, snapshot).has("error"), "a malformed checkpoint clock cannot publish a session")
