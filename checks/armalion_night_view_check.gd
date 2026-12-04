extends "res://checks/check.gd"

const Play := preload("res://view/armalion_play.gd")
const Night := preload("res://view/armalion_night.gd")


func _init() -> void:
	super()
	allow_frames(20000)
	_run.call_deferred()


func _run() -> void:
	var lights: Array[Vector3i] = [Vector3i(320, 320, 64)]
	var sep := Night.mask(false, lights)
	var dungeon_mask := Night.mask(false, lights, true)
	expect(dungeon_mask[3] == 204 and dungeon_mask[(20 * 64 + 20) * 4 + 3] == 0,
		"the dungeon uses original 12→0 alpha, not the exterior floor")
	var dec := Night.mask(true, lights)
	var center := (20 * 64 + 20) * 4
	var fringe := (24 * 64 + 20) * 4
	expect(sep[2] == 0 and sep[3] == 170 and sep[center + 3] == 68 and sep[fringe + 3] == 68,
		"September's ARGB4444 mask uses the original round halo and 10→4 alpha nibble limit")
	expect(dec[2] == 17 and dec[3] == 187 and dec[center + 3] == 34 and dec[fringe + 3] == 68,
		"December uses a blue nibble, a doubled vertical distance, and 11→2 alpha nibble limit")
	var dec_dungeon := Night.mask(true, lights, true)
	expect(dec_dungeon[(20 * 64 + 24) * 4 + 3] == 0 \
		and dec_dungeon[(24 * 64 + 20) * 4 + 3] > 0,
		"December dungeon lights have a narrower vertical footprint at the same radius")
	var args := OS.get_cmdline_user_args()
	if not expect(args.size() == 2 and DisplayServer.get_name() != "headless",
			"pass an owned Armalion executable or image and an output directory"): finish(); return
	await _capture(args[0], args[1])
	finish()


func _capture(path: String, output: String) -> void:
	var play := Play.new()
	var issue := play.start(path, 3, "", -1 if path.get_extension().to_lower() == "bin" else 1)
	if not expect(issue.is_empty(), "the original Armalion start must mount: " + issue):
		play.free()
		return
	root.add_child(play)
	play.set_physics_process(false)
	for _frame in 360:
		await process_frame
		if play._floor.is_settled() and play._floor.armalion_light_publication().x >= 0: break
	if not expect(play._floor.is_settled(), "night pass needs the actual settled foreground"): return
	var day := await _frame_at(play, 12.0)
	var dusk := await _frame_at(play, 18.0)
	var night := await _frame_at(play, 22.0)
	var restored_day := await _frame_at(play, 12.0)
	var darkened := 0
	var ordered := 0
	for y in range(8, day.get_height() - 8, 4):
		for x in range(8, day.get_width() - 8, 4):
			var noon := day.get_pixel(x, y).get_luminance()
			if noon < 0.2: continue
			var evening := dusk.get_pixel(x, y).get_luminance()
			var midnight := night.get_pixel(x, y).get_luminance()
			if noon - midnight > 0.10:
				darkened += 1
				if noon > evening and evening > midnight: ordered += 1
	expect(darkened > 1000 and ordered > darkened * 0.9,
		"the actual world darkens in native dusk order (%d of %d lit pixels)" % [ordered, darkened])
	expect(day.get_data() == restored_day.get_data(), "daytime restores the exact scene without leaving a tint")
	var publication := play._floor.armalion_light_publication()
	var origin := Vector2i(int(play._camera.global_position.x * 2.0), int(-play._camera.global_position.y * 2.0)) - Night.MID
	print("Armalion ", play._source.build, " foreground night pixels ", darkened, " static lights ",
		play._floor.armalion_lights(origin).size(), " publication ", publication)
	for pair: Array in [["day", day], ["dusk", dusk], ["night", night]]:
		expect(pair[1].save_png(output.path_join(pair[0] + ".png")) == OK, "retain the actual " + pair[0] + " frame")
	if play._source.build == "2001-09-20":
		_check_creature_light(play)
	await _capture_lamp(play, output, path)
	# Controlled placement on the original sector, not a script or flag injection.
	var sector := Vector2i(40, 98)
	if expect(play._source.dungeon_weather(sector), "the mounted key and WLD identify the authored dungeon"):
		var outside := play._hero.native_movement.world_position
		var point := Movement.cell_center(sector * 64 + Vector2i(32, 32))
		play._hero.native_movement.bind_native_position(point, play._hero.facing)
		var placement := Play.ActorModel.live_transform(play._source, play._hero)
		if not expect(placement.is_finite(), "the dungeon center has a finite original floor transform"): return
		play._body.transform = placement
		play._apply_script_camera({})
		var admitted := play._floor.set_armalion_sector(play._source, sector, play._session._armalion_triggers)
		if not expect(admitted.is_empty(), "mount the actual dungeon sector: " + admitted): return
		for _frame in 360:
			await process_frame
			if play._floor.is_settled(): break
		var frame := await _frame_at(play, 12.0)
		expect(play._night._screen.visible and play._night._dungeon \
			and play._night._screen.modulate.a8 == 175 and not frame.is_empty(),
			"the authored dungeon uses its separate mask even at noon")
		expect(frame.save_png(output.path_join("dungeon-noon.png")) == OK, "retain the authored dungeon frame")
		play._hero.native_movement.bind_native_position(outside, play._hero.facing)
		play._sync_night()
		expect(not play._night._screen.visible,
			"returning to the original exterior at noon removes the dungeon mask without a fade")
	play.queue_free()
	await process_frame


func _check_creature_light(play: Play) -> void:
	# The starting camera does not stream the authored town cohort.
	var placed := play._session.registry.get_actor(2)
	if not expect(placed != null, "the mounted September world owns actor two"): return
	if not play._actors.has(placed.id): play._show_sector_actor(placed)
	if not expect(not play._actors.is_empty(), "the authored September viewport owns an NPC model"): return
	var id: int = play._actors.keys()[0]
	var actor := play._session.registry.get_actor(id)
	var model: ModelView = play._actors[id]
	var camera := play._camera.position
	var native := actor.native_movement.world_position
	var projected := Vector2i(int(float(native.x - native.y) * (48.0 / Movement.CELL_TO_WORLD)),
		int(float(native.x + native.y) * (24.0 / Movement.CELL_TO_WORLD)))
	play._camera.position = Vector3(projected.x * 0.5, -projected.y * 0.5, camera.z)
	play._session.armalion_clock_seconds = 22.0 * 3600.0
	play._sync_night()
	var before := play._night._image.get_image()
	play._actors.erase(id)
	play._sync_night()
	var after := play._night._image.get_image()
	play._actors[id] = model
	play._camera.position = camera
	expect(before.get_pixel(32, 24).a < after.get_pixel(32, 24).a,
		"the authored visible NPC clears the mask at its projected center")
	var torch: int = play._source.item_definition("TYPE_WEAPON_TORCH_SMALL").get("type", -1)
	if not expect(torch >= 0 and play._session.items.spawn_equipped_definition(torch, id, 9) > 0,
		"equip the authored September torch in the fixture's free hand"): return
	play._camera.position = Vector3(projected.x * 0.5, -projected.y * 0.5, camera.z)
	play._sync_night()
	var carried := play._night._image.get_image()
	expect(carried.get_pixel(38, 24).a == before.get_pixel(38, 24).a,
		"an authored torch outside the native light slot does not expand the mask")
	for item: ItemInstances.Instance in play._session.items.equipped_by(id):
		if item.slot == 10:
			if not expect(play._session.items.transfer(item.instance_id, ItemInstances.Location.GROUND, 0, 0).is_empty(),
				"free the actor's native carried-light slot"): return
	if not expect(play._session.items.spawn_equipped_definition(torch, id, 10) > 0,
		"equip the original torch in native slot ten"): return
	play._sync_night()
	carried = play._night._image.get_image()
	play._camera.position = camera
	expect(carried.get_pixel(38, 24).a < before.get_pixel(38, 24).a,
		"the equipped torch expands the visible actor's light mask")


func _capture_lamp(play: Play, output: String, source_path: String) -> void:
	var sector := Vector2i(62, 96)
	var december := play._source.build == "2001-12-11"
	var static_id := 353978 if december else 341663
	var expected := Vector3i(-103807, 244439, 220) if december else Vector3i(-103502, 244589, 220)
	var admitted := play._floor.set_armalion_sector(play._source, sector, play._session._armalion_triggers)
	if not expect(admitted.is_empty(), "mount the actual inn sector for its projected lamp: " + admitted): return
	var objects: Dictionary = play._floor._object_sectors[9662]
	var lamp := {}
	for span: Dictionary in objects["spans"]:
		if span["static"] == static_id and span.has("armalion_light"):
			lamp = span
			break
	if not expect(lamp.get("armalion_light") == expected,
			"the linked lamp retains its authored centre and radius"): return
	var native: Vector3i = lamp["armalion_light"]
	if int(lamp["trigger"]) >= 0:
		play._session._armalion_triggers.replace_state(lamp["trigger"], lamp["armalion_state"])
	play._camera.position = Vector3(native.x * 0.5, -native.y * 0.5, play._camera.position.z)
	for _frame in 360:
		await process_frame
		if play._floor.is_settled(): break
	var night := await _frame_at(play, 22.0)
	var lights := play._floor.armalion_lights(Vector2i(native.x, native.y) - Night.MID)
	expect(Vector3i(512, 384, 220) in lights \
		and play._night._image.get_image().get_pixel(32, 24).a8 == (34 if december else 68),
		"the real published lamp cuts the native hole in the night overlay")
	expect(night.save_png(output.path_join("lamp-night.png")) == OK, "retain the original lamp viewport")
	if december:
		var key := InputEventKey.new()
		key.keycode = KEY_V
		key.pressed = true
		var previous := play._night._image.get_image().get_data()
		for scale: float in [0.5, 2.0, 1.0]:
			play._unhandled_input(key)
			if scale == 2.0:
				var saved := output.path_join("zoom-resume.json")
				if expect(play.save_to(saved).is_empty(), "save December while zoomed in"):
					var reopened := Play.new()
					var problem := reopened.start(source_path, 3, saved)
					expect(problem.is_empty() and reopened._camera.size == 192.0,
						"cold reload restores the active December view: " + problem)
					reopened.free()
			var zoomed := await _frame_at(play, 22.0)
			var world := Movement.cell_center(Vector2i(4015, 6176))
			var ground := Vector3(float(world.x - world.y) * (24.0 / Movement.CELL_TO_WORLD),
				-float(world.x + world.y) * (12.0 / Movement.CELL_TO_WORLD), 0.0)
			var pointer := play._camera.unproject_position(ground)
			expect(Movement.native_cell(play._ground_point(pointer)) == Vector2i(4015, 6176),
				"the projected pointer still picks the authored lamp cell at scale %s" % scale)
			expect(play._camera.size == 384.0 / scale \
				and Vector3i(512, 384, int(220 * scale)) in play._floor.armalion_lights(Vector2i(native.x, native.y) - Night.MID, scale) \
				and play._night._image.get_image().get_data() != previous,
				"the native view key changes the authored lamp footprint at scale %s" % scale)
			previous = play._night._image.get_image().get_data()
			expect(zoomed.save_png(output.path_join("lamp-scale-%s.png" % scale)) == OK,
				"retain the viewport at each original scale")
			await _check_zoom_boundary(play, scale)
	print(play._source.build, " placed lamp ", static_id, ": ", lights)


func _check_zoom_boundary(play: Play, scale: float) -> void:
	var saved := play._camera.position
	var edge := Vector2(4032.0, 6176.5)
	play._camera.position = Vector3((edge.x - edge.y) * 24.0, -(edge.x + edge.y) * 12.0, saved.z)
	for _frame in 360:
		await process_frame
		if play._ground.get(Vector2i(62, 96), false) and play._ground.get(Vector2i(63, 96), false) \
				and play._floor.is_settled(): break
	expect(play._ground.get(Vector2i(62, 96), false) and play._ground.get(Vector2i(63, 96), false) \
		and play._floor.is_settled(), "both authored sides of the boundary stream at scale %s" % scale)
	play._camera.position = saved
	await process_frame


func _frame_at(play: Play, hour: float) -> Image:
	play._session.armalion_clock_seconds = hour * 3600.0
	play._sync_night()
	await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()
