extends "res://checks/check.gd"
## Direct Forward+/Vulkan gate. Uses the owned Quest 11 setup and GroupDead VM
## with a directed guard position/clock, not a playthrough or injected marker.
const WorldMap := preload("res://view/world_map.gd")
const ModManifest := preload("res://formats/mod_manifest.gd")
const Dialogue := preload("res://world/dialogue.gd")
const ItemFixture := preload("res://checks/native_item_fixture.gd")
const MANUAL_AT := Vector2(406, 284)

var viewport: SubViewport
var map: WorldMap


func _init() -> void:
	super()
	allow_frames(15000)
	_run.call_deferred()


func _run() -> void:
	if not expect(RenderingServer.get_rendering_device() != null, "requires a real graphical renderer"):
		finish()
		return
	var install := Sacred.find_install()
	if not expect(not install.is_empty() and Sacred.Pak.configure_profile(ModManifest.new(install)).is_empty(), "mount owned Gold"):
		finish()
		return
	var session := _mount_group(install)
	if session == null:
		finish(1)
		return
	var refs: Array = session.native_source_context.get("groups29968", {}).get(1101, [])
	if not expect(refs.size() == 2, "two authored Quest 11 guards"):
		finish()
		return
	var hero := session.registry.get_actor(session.player_id)
	var guard := session._actor_by_source_reference(refs.back())
	var hero_raw := hero.native_movement.world_position
	var pak := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	var pin_id := Sacred.TextureFormat.find_model_texture(pak, "MOUSE_PUSHPIN.TGA")
	var art := Sacred.decode_texture(pak, pin_id) if pin_id >= 0 else null
	if not expect(art != null and art.get_size() == Vector2i(64, 64), "real 64x64 MOUSE_PUSHPIN art"):
		finish()
		return
	viewport = SubViewport.new()
	viewport.size = Vector2i(1024, 768)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	map = WorldMap.new()
	viewport.add_child(map)
	map.configure(session, pak, UiElements.new(install, pak), install)
	map.open()
	map.set_process(false) # hold the camera while directed source inputs change

	guard.native_movement.world_position = hero_raw + Vector2i(15000, 0)
	if not _group_marker(session, null):
		finish()
		return
	var baseline := await _capture()
	guard.native_movement.world_position -= Vector2i(1, 0)
	if not _group_marker(session, Vector2(14999, 0)):
		finish()
		return
	var pending := await _capture()
	# Native selector caches the integer projected point; its quad begins at -32,-32.
	var at := Vector2i(WorldMap.world_to_map(Vector2(guard.native_movement.world_position))) \
		- Vector2i(map.scroll) - Vector2i(32, 32)
	var region := Rect2i(at, Vector2i(64, 64))
	var pixels := _opaque_match(art, pending, baseline, at)
	expect(pixels.x > 40 and pixels.x == pixels.y, "fallback draws owned art on the centred native quad: %s" % pixels)
	expect(session.snapshot().get("map_waypoint") == [0, 0], "temporary fallback does not persist a manual pin")

	map.begin_waypoint()
	_click(MANUAL_AT, MOUSE_BUTTON_LEFT)
	var manual := session.map_waypoint_world
	_click(Vector2(region.get_center()), MOUSE_BUTTON_RIGHT)
	var manual_frame := await _capture()
	var manual_region := Rect2i(map._pin_rect())
	expect(manual != Vector2i.ZERO and session.snapshot().get("map_waypoint") == [manual.x, manual.y],
		"real map click stores the manual pin; right-click at the fallback does not clear it from the save")
	expect(_same_crop(manual_frame, baseline, region) and not _same_crop(manual_frame, baseline, manual_region),
		"manual pin draws at its original anchor and suppresses the fallback")

	var marker: Dictionary = session.native_source_context[GameSession.VALOR_GROUP_COMPASS]
	session.ambient.clock_ms = int(marker["start_ms"]) + 60000
	_click(MANUAL_AT, MOUSE_BUTTON_RIGHT)
	var deadline := await _capture()
	expect(session.snapshot().get("map_waypoint") == [0, 0] and _same_crop(deadline, pending, region),
		"ordinary right-click clears the manual pin, revealing the fallback at the exact deadline")
	session.ambient.clock_ms += 1
	var expired := await _capture()
	expect(session.compass_slots()["temporary"] == null and _same_crop(expired, baseline, region),
		"the first expired millisecond leaves no fallback art")

	var out := OS.get_environment("CHECK_OUTPUT_ROOT")
	if not out.is_empty():
		var frames := {"pending": pending, "manual": manual_frame, "deadline": deadline, "expired": expired}
		for key: String in frames:
			expect((frames[key] as Image).save_png(out.path_join("map-%s.png" % key)) == OK, "save private map frame")
	print("underworld_map_pin_graphical\towned_pixels=%d/%d\tworld=%s" % [pixels.x, pixels.y, guard.native_movement.world_position])
	finish()


func _mount_group(install: String) -> GameSession:
	var export_path := ""
	for name: String in ["hero06.pax", "hero07.pax"]:
		var candidate := install.path_join("save").path_join(name)
		if FileAccess.file_exists(candidate) and Sacred.Hero.new(candidate).class_dir() == "type_npc_zwerg":
			export_path = candidate
			break
	if not expect(not export_path.is_empty(), "owned Dwarf export required"): return null
	var tree := install.path_join("bin/addon/type_npc_zwerg")
	var start := Sacred.Startcode.new(tree)
	var session := GameSession.new_game(install, Vector2(2330, 1245), export_path, "", 0, "underworld")
	if not expect(session.error.is_empty(), session.error): return null
	var cast := session.quest_log
	cast.bind_runtime(session)
	var dialogue := Dialogue.new(tree, cast, Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	session._source_bootstrap = start
	session.dialogue_runtime = dialogue
	var error := ItemFixture.bind(session)
	if not expect(error.is_empty() and dialogue.bootstrap(start), error + dialogue.last_error): return null
	# At the real gate the ritual has already retired these two opening handles.
	for handle: String in ["res:17790", "res:17801"]:
		if not cast.entry(handle).is_empty() and not expect(cast.delete_npc(handle), "retire " + handle): return null
	if not expect(dialogue.setup_quest(11, true), "directed authored Quest 11 setup: " + dialogue.last_error): return null
	error = session.materialize_source_actors(11)
	return session if expect(error.is_empty(), "materialize authored Quest 11 group: " + error) else null


func _group_marker(session: GameSession, delta: Variant) -> bool:
	var error := session.quest_log.invoke_death_callback("gd_1101", 0)
	return expect(error.is_empty() and session.compass_slots()["temporary"] == delta,
		"GroupDead target at the 15000-unit cutoff: " + error)


func _click(at: Vector2, button: MouseButton) -> void:
	for pressed: bool in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = button
		click.position = at
		click.global_position = at
		click.pressed = pressed
		viewport.push_input(click, true)


func _capture() -> Image:
	map._map.queue_redraw()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()


func _same_crop(first: Image, second: Image, rect: Rect2i) -> bool:
	return first.get_region(rect).get_data() == second.get_region(rect).get_data()


func _opaque_match(art: Image, frame: Image, baseline: Image, at: Vector2i) -> Vector2i:
	var matched := 0
	var candidates := 0
	for y in art.get_height():
		for x in art.get_width():
			var p := Vector2i(x, y)
			var source := art.get_pixelv(p)
			if source.a != 1.0 or source == baseline.get_pixelv(at + p): continue
			candidates += 1
			matched += int(source == frame.get_pixelv(at + p))
	return Vector2i(matched, candidates)
