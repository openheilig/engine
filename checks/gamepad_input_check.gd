extends "res://checks/check.gd"
## Synthetic mapped controller events through the real opening scene.

func _init() -> void:
	super()
	allow_frames(120000)
	_run.call_deferred()

func _run() -> void:
	Engine.max_fps = 60
	var host = load("res://main.tscn").instantiate()
	root.add_child(host)
	current_scene = host
	var detached := false
	var prepared_type_count := 0
	var prepared_ids := PackedInt64Array()
	while not host._startup_ready:
		if host._main_menu != null and host._main_menu.visible:
			host._on_new_game_requested()
		if "_opening_rigs" in host and not host._opening_rigs.is_empty():
			prepared_type_count = host._opening_rigs.size()
			detached = host._session._sector_current == Vector2i(-1, -1)
			prepared_ids.clear()
			for rigs: Array in host._opening_rigs.values():
				for view: PlayerView in rigs:
					detached = detached and view.node.get_parent() == null
					prepared_ids.append(view.node.get_instance_id())
		await process_frame
	expect(detached and prepared_type_count >= 3,
		"opening sector rigs prepare detached before any sector entry")
	var session: GameSession = host._session
	var hero := session.registry.get_actor(session.player_id)
	while not host._dialogue_view.visible:
		await process_frame
	await _button(JOY_BUTTON_A)
	for i in 4: await process_frame
	if not expect(not session.game_active, "A confirms the installed opening and reaches paused tutorial help"):
		finish()
		return
	await _button(JOY_BUTTON_DPAD_RIGHT)
	await _button(JOY_BUTTON_A)
	if not expect(session.game_active and not host._dialogue_view.visible,
			"D-pad and A choose the real resume caption without falling through to combat"):
		finish()
		return
	var pointer := root.get_mouse_position()
	await _axis(0.15, JOY_AXIS_LEFT_X, 1)
	expect(hero.heading == Vector2.ZERO, "stick drift never acquires steering")
	await _axis(1.0)
	if not expect(hero.heading.dot(Vector2(2, -1).normalized()) > 0.999,
			"screen-right produces native isometric steering independently of mouse position"):
		finish()
		return
	var before := hero.cell
	for i in 12: await process_frame
	expect(hero.cell.distance_to(before) > 0.01, "stick steers the actual hero")
	expect(root.get_mouse_position() == pointer, "gamepad never moves the pointer")
	var mounted := PackedInt64Array()
	for view: PlayerView in host._scripted_views.values():
		mounted.append(view.node.get_instance_id())
	expect(prepared_ids.size() == 6 and Array(prepared_ids).all(func(id: int) -> bool: return mounted.has(id)),
		"each prepared rig renders one distinct admitted actor instead of being rebuilt")
	await _button(JOY_BUTTON_X)
	expect(hero.heading.dot(Vector2(2, -1).normalized()) > 0.999,
		"a refused art cast does not interrupt the held left stick")
	await _button(JOY_BUTTON_START)
	expect(host._persistence_panel.visible and hero.heading == Vector2.ZERO,
		"opening pause stops held steering")
	await _button(JOY_BUTTON_START)
	if host._persistence_panel.visible:
		expect(false, "Start resumes from the pause home page")
		await _button(JOY_BUTTON_B)
	await process_frame
	expect(not host._persistence_panel.visible and hero.heading == Vector2.ZERO,
		"dismissing pause cannot resume a held stick")
	await _axis(0.0)
	await _axis(-1.0)
	expect(hero.heading.x < 0.0, "recentering rearms left-stick steering")
	Input.joy_connection_changed.emit(0, false)
	await process_frame
	expect(hero.heading == Vector2.ZERO, "disconnect releases the active device's steering")
	await _joy(JOY_BUTTON_RIGHT_STICK, true)
	expect(host._area_map.visible, "R3 opens the local overview while held")
	await _joy(JOY_BUTTON_RIGHT_STICK, false)
	expect(not host._area_map.visible, "R3 release closes the local overview")
	await _button(JOY_BUTTON_LEFT_STICK)
	expect(host._hero_panel.book.visible and host._hero_panel.visible, "L3 opens the actual journal")
	if host._hero_panel.visible:
		var book = host._hero_panel.book
		var entries: Array[Dictionary] = [
			{"id": 1, "title": "First quest", "done": false, "pages": ["First page", "Second page"]},
			{"id": 2, "title": "Second quest", "done": false, "pages": ["Another page"]},
		]
		book.set_entries(entries)
		expect(root.gui_get_focus_owner() == book._index, "journal opens with quest list focus")
		await _button(JOY_BUTTON_RIGHT_SHOULDER)
		expect(book._body.text == "Second page", "RB turns the journal page")
		_key(KEY_HOME)
		expect(book._body.text == "First page", "Home jumps to the first journal page")
		_key(KEY_END)
		expect(book._body.text == "Second page", "End jumps to the last journal page")
		_key(KEY_PAGEUP)
		expect(book._body.text == "First page", "Page Up turns the journal back")
		_key(KEY_PAGEDOWN)
		expect(book._body.text == "Second page", "Page Down turns the journal forward")
		await _button(JOY_BUTTON_LEFT_SHOULDER)
		expect(book._body.text == "First page", "LB turns the journal page back")
		await _button(JOY_BUTTON_DPAD_DOWN)
		expect(book._title.text == "Second quest", "D-pad selects the next journal entry")
		await _button(JOY_BUTTON_B)
	await _button(JOY_BUTTON_START)
	var pause = host._persistence_panel
	pause._settings_button.grab_focus()
	await _button(JOY_BUTTON_A)
	expect(pause._settings.visible, "controller opens Settings from pause")
	if pause._settings.visible:
		await _button(JOY_BUTTON_RIGHT_SHOULDER)
		expect(pause._settings._tabs.current_tab == 1, "RB moves from Display to Audio")
		await _button(JOY_BUTTON_LEFT_SHOULDER)
		expect(pause._settings._tabs.current_tab == 0, "LB moves back to Display")
		await _button(JOY_BUTTON_B)
	await _button(JOY_BUTTON_B)
	await _button(JOY_BUTTON_RIGHT_SHOULDER)
	expect(host._inventory_panel.visible, "RB opens the real backpack")
	await _inventory_controls(host, session)
	await _button(JOY_BUTTON_B)
	expect(not host._inventory_panel.visible, "B closes the backpack")
	if host._inventory_panel.visible: host._inventory_panel.toggle()
	await _button(JOY_BUTTON_BACK)
	expect(host._world_map.visible, "View opens the world map")
	if host._world_map.visible:
		var scroll: Vector2 = host._world_map.scroll
		await _button(JOY_BUTTON_DPAD_RIGHT)
		expect(host._world_map.scroll.x > scroll.x, "D-pad pans the open world map")
		await _button(JOY_BUTTON_A)
		var center: Vector2 = host._world_map.CENTER + host._world_map.scroll
		expect(session.map_waypoint_world != Vector2i.ZERO \
			and host._world_map.world_to_map(Vector2(session.map_waypoint_world)).distance_to(center) < 1.0,
			"A places a saved waypoint at the map center")
		await _button(JOY_BUTTON_Y)
		expect(host._world_map.scroll.distance_to(scroll) < 1.0, "Y recenters the world map on the hero")
		await _button(JOY_BUTTON_X)
		expect(session.map_waypoint_world == Vector2i.ZERO, "X clears the saved waypoint")
		await _button(JOY_BUTTON_B)
		expect(not host._world_map.visible, "B closes the world map")
		if host._world_map.visible: host._world_map.close()
	await _button(JOY_BUTTON_Y)
	expect(host._hero_panel.visible and host._hero_panel.tabs.current_tab == 2,
		"Y opens the combat arts list")
	if host._hero_panel.visible:
		var art_before: int = session.hud_state()["selected_art"]
		await _button(JOY_BUTTON_DPAD_DOWN)
		await _button(JOY_BUTTON_A)
		expect(not host._hero_panel.visible and session.hud_state()["selected_art"] != art_before,
			"D-pad and A select a different learned art and return to play")
		if host._hero_panel.visible: host._hero_panel.close()
	var potion_count: int = session.hud_state()["potions"][0]["count"]
	hero.hp = 1 # Use an authored bottle against controlled damage.
	hero.native_runtime["hp_cache"] = 1
	await _button(JOY_BUTTON_DPAD_LEFT)
	expect(hero.hp > 1 and session.hud_state()["potions"][0]["count"] == potion_count - 1,
		"healing consumes exactly one real inventory bottle")
	var chest: PlayerView = host._container_views["chest_sera2"]["view"]
	var chest_at: Vector2 = host._screen_bounds(chest._mesh).get_center()
	expect(host._container_at(chest_at).get("trigger") == "chest_sera2", "closed chest has a mouse interaction target")
	await _axis(-0.6)
	await _button(JOY_BUTTON_LEFT_SHOULDER)
	await _axis(0.0)
	var deadline := Time.get_ticks_msec() + 8000
	while not session.opened_containers.has("chest_sera2") and Time.get_ticks_msec() < deadline:
		await process_frame
	if not expect(session.opened_containers.has("chest_sera2"),
			"LB approaches and opens the authored chest; stick release preserves the approach"):
		finish()
		return
	chest_at = host._screen_bounds(chest._mesh).get_center()
	expect(host._container_at(chest_at).get("trigger") != "chest_sera2", "opened chest stops advertising a mouse interaction")
	var chest_model := chest.node as ModelView
	expect(chest_model.anim_length > 0.0, "successful opening plays the chest's authored motion")
	var drops := PackedInt64Array()
	for item: ItemInstances.Instance in session.items.all_instances():
		if item.location == ItemInstances.Location.GROUND and item.definition_id in [2149, 5394]:
			drops.append(item.instance_id)
	expect(drops.size() == 2, "the actual chest drops its two authored items")
	await process_frame
	await _button(JOY_BUTTON_DPAD_UP)
	deadline = Time.get_ticks_msec() + 8000
	for id: int in drops:
		while session.items.instance(id).owner_id != session.player_id and Time.get_ticks_msec() < deadline:
			await process_frame
		expect(session.items.instance(id).owner_id == session.player_id, "D-pad Up acquires authored drop %d" % id)
	expect(host._pickup_text != null and not host._pickup_text._notices.is_empty(),
		"successful looting displays world-space pickup text")
	print("GAMEPAD: opening dialogue, movement, ownership, potion, chest and loot")
	await _axis(0.0)
	await _axis(1.0)
	await _axis(0.0)
	await _axis(0.6)
	host.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	await process_frame
	host.notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	await process_frame
	expect(hero.heading == Vector2.ZERO, "returning to the window does not resume held movement")
	await _axis(0.0)
	expect(hero.heading == Vector2.ZERO and session.sim.pending_goal == PathWindow.NO_GOAL,
		"stick release stops without issuing a path destination")
	_combat_setup(host, session, hero)
	await _axis(1.0, JOY_AXIS_RIGHT_X)
	expect(hero.heading == Vector2.ZERO, "right-stick aim never steers the hero")
	await _button(JOY_BUTTON_A)
	var target := hero.native_target_id
	expect(target != ActorRegistry.INVALID_ID and session.is_hostile(target),
		"A engages a real hostile through the ordinary attack command")
	expect(session.select_art(18).is_empty(), "Seraphim has the real test art")
	await _button(JOY_BUTTON_X)
	var cast: Dictionary = hero.native_runtime.get("art_action", {})
	expect(cast.get("id") == 18 and cast.get("target") == target,
		"X admits the selected art against the same aimed hostile")
	var selected := session.registry.get_actor(target)
	var player_level := session.hero_level
	session.hero_level = 1
	expect(host._enemy_health_tint(2, 0.25).to_argb32() == 0x80fe0000,
		"retail's near-red band truncates to 254 at half alpha")
	session.hero_level = 2
	expect(host._enemy_health_tint(1, 0.499).to_argb32() == 0xffa1e916,
		"retail truncates each green-band channel and keeps byte 255 just below the fade boundary")
	session.hero_level = 150
	expect(host._enemy_health_tint(140, 0.5).to_argb32() == 0xff65e31e,
		"retail's high-level green band truncates on the extended-precision side of the boundary")
	expect(host._enemy_health_tint(145, 0.25).to_argb32() == 0x80a0e916,
		"the second high-level boundary retains native green and half fade")
	expect(host._enemy_health_tint(150, 1.0).to_argb32() == 0xffdbef0f,
		"an equal high-level foe can land just below the yellow threshold")
	session.hero_level = player_level
	selected.native_profile["resistance"] = PackedByteArray([40, 0, 80, 0])
	host._update_enemy_hud()
	var health: Control = host._enemy_health
	expect(health.visible and selected.native_ring_time == 1.0,
		"held gamepad aim reveals the selected enemy")
	var title: String = health.get("_label").text
	expect(title.contains("[%d]" % selected.native_profile["level"]),
		"target information includes the enemy's actual level")
	expect(title.contains("Human") and title.contains(session.definition_label(selected.native_type)),
		"target information identifies the enemy's name and creature type")
	var badges: Variant = health.get("_resistance")
	expect(badges is PackedByteArray and badges == PackedByteArray([40, 0, 80, 0]),
		"information bar uses the target's real physical and magic resistances")
	var full_profile := selected.native_profile
	selected.native_profile = ActorStats.ambient_profile(session._native_creatures, selected.native_type,
		selected.native_profile_level, session._native_balance, session.ambient.difficulty)
	host._update_enemy_hud()
	expect(health.visible and health.get("_label").text.begins_with("[%d]" % selected.native_profile_level)
			and health.get("_resistance").is_empty(),
			"a newly visible ambient enemy keeps its owned level and does not invent resistance badges")
	selected.native_profile = full_profile
	host._update_enemy_hud()
	var selected_view: PlayerView = host._scripted_views.get(target)
	if health.visible and selected_view != null:
		var output := OS.get_environment("CHECK_OUTPUT_ROOT")
		if not output.is_empty():
			await RenderingServer.frame_post_draw
			var image := root.get_texture().get_image()
			var ring: Vector2 = host._cam.unproject_position(selected_view.node.global_position)
			var bar: Rect2 = health.get("_bar")
			var bounds := Rect2i(bar.merge(Rect2(ring - Vector2(64, 0), Vector2(128, 34))).grow(6))
			image.get_region(bounds.intersection(Rect2i(Vector2i.ZERO, image.get_size()))).save_png(
				output.path_join("enemy-information-bar.png"))
	await _axis(0.0, JOY_AXIS_RIGHT_X)
	selected.native_ring_time = 0.25
	host._update_enemy_hud()
	expect(selected.native_ring_time == 0.25, "releasing aim lets the enemy ring finish fading")
	await _dead_enemy_pose(host, session, hero)
	_well_mouse_target(host, session, hero)
	await _levelup_badge(host)
	await _mount_inputs(host, session, hero)
	print("GAMEPAD: aim, attack and combat art")
	finish()


func _mount_inputs(host: Node, session: GameSession, hero: ActorState) -> void:
	var dialogue := session.dialogue_runtime
	if not expect(dialogue.vm.run(dialogue.code, 374599, 46, session.quest_log), "the real Region7Init horse declaration"):
		return
	var entry := session.quest_log.entry("Res:17028")
	var problem := session._materialize_source_entry(entry, false)
	if not expect(problem.is_empty(), "owned horse materializes for the rendered input gate: " + problem): return
	var horse := session.registry.get_actor(int(entry["actor_id"]))
	var start := Vector2i(3230, 2546)
	_place_mount_pair(session, horse, hero, start)
	host._cam.look_at_cell(hero.cell)
	var horse_ids: Array[int] = [horse.id]
	host._spawn_sector_views(horse_ids, session.native_models(), session.native_items(), host._tex_pak_ref)
	var view: PlayerView = host._scripted_views.get(horse.id)
	if not expect(view != null, "the authored horse has a rendered model"): return
	var approach := session.prepare_mount_approach(horse.id)
	if not expect(approach.has("position"), "mounted scene resolves the parked horse's authored anchor: %s" % [approach]): return
	hero.native_movement.bind_native_position(approach["position"], Vector2.RIGHT)
	hero.cell = Movement.world_to_cell(approach["position"])
	session._stamp_native_cell(hero)
	await RenderingServer.frame_post_draw
	var point := _mount_pick_point(host, view)
	if not expect(point.is_finite() and host._primary_actor_at(point) == horse.id, "rendered horse publishes a clickable actor crop"):
		return
	await _button(JOY_BUTTON_LEFT_SHOULDER)
	if not expect(session.local_move_actor() == horse and hero.is_attached_rider(), "LB mounts the visible authored horse"): return
	host._process(0.0)
	await RenderingServer.frame_post_draw
	var rider_view: PlayerView = host._player_view
	var rider_frame := rider_view.node.global_transform * (rider_view.node as ModelView).native_bone_transform("Bip01")
	var horse_frame := view.node.global_transform * (view.node as ModelView).native_bone_transform("horse_bone")
	expect(rider_frame.is_equal_approx(horse_frame), "the normal gameplay draw places the rider on horse_bone")
	var output := OS.get_environment("CHECK_OUTPUT_ROOT")
	if not output.is_empty():
		root.get_texture().get_image().save_png(output.path_join("mounted-gameplay.png"))
	point = _mount_pick_point(host, view)
	if not expect(point.is_finite() and host._primary_actor_at(point) == horse.id, "mounted horse retains a visible input target"): return
	if not session.prepare_dismount_release(false).get("open", false):
		_mount_click(point)
		expect(hero.is_attached_rider() and session.local_move_actor() == horse,
			"clicking the horse over a blocked landing cannot detach the rider")
	# Find the next base-ground spot whose actual animated anchor permits release.
	var release := false
	for offset in [Vector2i.ZERO, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN,
			Vector2i(-3, 0), Vector2i(-7, 0), Vector2i(2, 0)]:
		_place_mount_pair(session, horse, hero, start + offset)
		if session.prepare_dismount_release(false).get("open", false):
			release = true
			break
	if not expect(release, "the rendered horse has a legal landing on the owned bridge run"): return
	host._cam.look_at_cell(hero.cell)
	host._process(0.0)
	await RenderingServer.frame_post_draw
	point = _mount_pick_point(host, view)
	if not expect(point.is_finite() and host._primary_actor_at(point) == horse.id, "qualified mounted landing retains the visible input target"): return
	_mount_click(point)
	expect(not hero.is_attached_rider() and session.local_move_actor() == hero,
		"pressing the rendered horse dismounts and returns movement to the hero")


func _place_mount_pair(session: GameSession, horse: ActorState, hero: ActorState, cell: Vector2i) -> void:
	var raw := Movement.cell_center(cell)
	for actor: ActorState in [horse, hero]:
		actor.native_movement.bind_native_position(raw, Vector2.RIGHT)
		actor.cell = Movement.world_to_cell(raw)
		actor.facing = Vector2.RIGHT
		actor.support_ref = 0
		actor.support_layer = 0
		session._stamp_native_cell(actor)


func _mount_click(point: Vector2) -> void:
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = point
	click.pressed = true
	root.push_input(click, true)
	click.pressed = false
	root.push_input(click, true)


func _mount_pick_point(host: Node, view: PlayerView) -> Vector2:
	for box: Dictionary in host._view.actor_pick_boxes():
		if box["model_id"] == view.node.get_instance_id():
			return Vector2((box["rect"] as Rect2i).get_center())
	return Vector2.INF


func _levelup_badge(host: Node) -> void:
	var hud: Hud = host._hud
	hud.set_levelup(true)
	for setting in [[Vector2i(1024, 768), 1.0], [Vector2i(1152, 648), 1.5]]:
		root.size = setting[0]
		root.content_scale_factor = setting[1]
		await process_frame
		await RenderingServer.frame_post_draw
		var portrait := hud._hero_button.get_global_rect()
		var badge := hud._levelup_art.get_global_rect()
		var gap := portrait.position.x - badge.end.x
		expect(gap >= 0.0 and gap < badge.size.x / 4.0 and absf(badge.position.y - portrait.position.y) < badge.size.y / 2.0,
			"level-up art is next to the hero portrait at %s: %s vs %s" % [setting, badge, portrait])
		expect(Rect2(root.get_visible_rect()).encloses(badge),
			"portrait badge stays inside the window at %s" % [setting])
		var output := OS.get_environment("CHECK_OUTPUT_ROOT")
		if not output.is_empty():
			var image := root.get_texture().get_image()
			var pixels := Vector2(image.get_size()) / root.get_visible_rect().size
			var region := badge.merge(portrait).grow(8)
			var crop := Rect2i(Rect2(region.position * pixels, region.size * pixels)).intersection(
				Rect2i(Vector2i.ZERO, image.get_size()))
			image.get_region(crop).save_png(output.path_join("levelup-portrait-%s.png" % setting[1]))
		var motion := InputEventMouseMotion.new()
		motion.position = badge.get_center()
		motion.global_position = motion.position
		root.push_input(motion, true)
		expect(root.gui_get_hovered_control() == hud._levelup_button, "the visible badge owns its hit target")
		var click := InputEventMouseButton.new()
		click.position = badge.get_center()
		click.global_position = click.position
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		root.push_input(click, true)
		expect(hud._levelup_art.get_global_rect() == badge, "pressed artwork remains beside the portrait")
		click.pressed = false
		root.push_input(click, true)
		expect(host._hero_panel.visible and host._hero_panel.tabs.current_tab == 0,
			"clicking the visible badge opens the Character panel")
		if host._hero_panel.visible: host._hero_panel.close()
	hud.set_levelup(false)
	_click_inventory(hud._levelup_art.get_global_rect().get_center())
	expect(not host._hero_panel.visible, "the hidden badge does not intercept clicks")


func _well_mouse_target(host: Node, session: GameSession, hero: ActorState) -> void:
	var center := Vector2i(3252, 2524)
	var wells: Array = host._wells.filter(func(row: Dictionary) -> bool: return row["cell"] == center)
	if not expect(wells.size() == 1, "the actual opening mounts the village well region"):
		return
	var well: Dictionary = wells[0]
	hero.native_movement.rebind_position(Vector2(center) + Vector2(1.5, 0.5))
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	hero.support_layer = int(well["layer"])
	host._cam.look_at_cell(hero.cell)
	var pointer: Vector2 = host._well_bounds(well).get_center()
	expect(host._on_primary_interaction(pointer), "clicking the well's authored region admits an approach")
	session._complete_container_open()
	expect(session.opened_containers.has(well["trigger"]) and host._container_at(pointer).is_empty(),
		"using a single-use well removes its hit region")


func _dead_enemy_pose(host: Node, session: GameSession, hero: ActorState) -> void:
	var id := session.registry.spawn(307, hero.cell + Vector2(-1, 1), 100, 100)
	var foe := session.registry.get_actor(id)
	foe.native_reference = session._allocate_native_reference()
	foe.native_runtime = session._constructor_runtime(foe.native_reference, 307, 14, 0, 0, 0)
	foe.support_layer = hero.support_layer
	foe.support_ref = hero.support_ref
	if not expect(session.bind_native_actor(foe, 307).is_empty(), "alternate thief body binds"):
		return
	if not expect(session._refresh_actor_profile(foe).is_empty(), "alternate thief has its native stats before death"):
		return
	var ids: Array[int] = [id]
	host._spawn_sector_views(ids, session.native_models(), session.native_items(), host._tex_pak_ref)
	var model: PlayerView = host._scripted_views.get(id)
	if not expect(model != null, "alternate thief has an actual visible rig"):
		return
	await RenderingServer.frame_post_draw
	host._sim.native_ring_alt_latched = true
	host._update_enemy_hud()
	var previous_center: Vector2 = host._cam.unproject_position(model.node.global_position)
	host._cam.look_at_cell(hero.cell + Vector2(2, 2))
	host._hud_elapsed = 0.0
	host._process(0.0)
	var center: Vector2 = host._cam.unproject_position(model.node.global_position)
	await RenderingServer.frame_post_draw
	expect(previous_center.distance_to(center) > 10.0 and _ring_pixels(root.get_texture().get_image(),
		Rect2i(Vector2i(center) + Vector2i(-42, 0), Vector2i(84, 36))) > 20,
		"ground symbols follow the current camera even when the slow HUD has not ticked")
	host._cam.look_at_cell(hero.cell)
	await RenderingServer.frame_post_draw
	host._sim.native_ring_alt_latched = false
	host._pad_targeting = false
	root.warp_mouse(Vector2(8, 8))
	await process_frame
	host._update_enemy_hud()
	expect(not host._enemy_health._label.visible and foe.native_ring_time > 0.0,
		"releasing the highlight does not tie the ground ring to mouse hover")
	for box: Dictionary in host._view.actor_pick_boxes():
		if box["model_id"] != model.node.get_instance_id(): continue
		root.warp_mouse(Rect2(box["rect"]).get_center())
		await process_frame
		host._update_enemy_hud()
		expect(host._enemy_health._label.visible and host._enemy_health._label.text.contains(
			session.definition_label(foe.native_type)), "mouse hover shows the newly targeted enemy's information")
		break
	for other_id: int in session.registry.ids():
		session.registry.get_actor(other_id).native_ring_time = 0.0
	await _enemy_ring_surface(host, model, foe)
	foe.hp = 0
	session._consume_native_death(foe, hero)
	host._process(0.0)
	var rendered := model.node as ModelView
	var entry := session.native_models().native_motion_entry(model.model_index, 173)
	expect(rendered._anim_player != null
		and rendered._anim_player.assigned_animation == session.native_models().entry_name(entry),
		"a killed thief outside the original corpse families plays its authored fall")
	var floor_view: FloorView = host._view._floor_view
	expect(not floor_view.enemy_rings.has(model.node.get_instance_id()), "the killed enemy loses its ring")


func _enemy_ring_surface(host: Node, model: PlayerView, foe: ActorState) -> void:
	var floor_view: FloorView = host._view._floor_view
	var center := Vector2i(host._cam.unproject_position(model.node.global_position))
	var left := Rect2i(center + Vector2i(-42, 0), Vector2i(42, 36))
	var right := Rect2i(center, left.size)
	root.warp_mouse(Vector2(8, 8))
	await process_frame
	host._update_enemy_hud()
	await RenderingServer.frame_post_draw
	var idle := root.get_texture().get_image()
	var idle_pixels := _ring_pixels(idle, left)
	expect(idle_pixels < 5, "an untouched enemy has no permanent proximity symbol (%d marked pixels)" % idle_pixels)
	host._sim.native_ring_alt_latched = true
	host._update_enemy_hud()
	await RenderingServer.frame_post_draw
	var full := root.get_texture().get_image()
	expect(_ring_pixels(full, left) > 20 and _ring_pixels(full, right) > 20
		and foe.native_ring_time == 1.0,
		"holding Alt reveals both sides and sets the one-second retail timer")
	# A flat opaque prop in front of the enemy covers exactly half the ring.
	var prop := RenderingServer.canvas_item_create()
	RenderingServer.canvas_item_set_parent(prop, floor_view._displayed.root)
	RenderingServer.canvas_item_set_draw_index(prop, (1 << 30) - 1)
	RenderingServer.canvas_item_set_transform(prop, Transform2D(0.0, -floor_view._canvas.position))
	var scale := Vector2(floor_view._target.size) / root.get_visible_rect().size
	RenderingServer.canvas_item_add_rect(prop,
		Rect2(Vector2(left.position) * scale, Vector2(left.size) * scale), Color.CYAN)
	await RenderingServer.frame_post_draw
	var covered := root.get_texture().get_image()
	expect(_ring_pixels(covered, left) == 0 and _ring_pixels(covered, right) > 20
		and covered.get_pixelv(left.get_center()).g > 0.85,
		"foreground world geometry occludes only its half of the enemy ring")
	var output := OS.get_environment("CHECK_OUTPUT_ROOT")
	if not output.is_empty():
		covered.get_region(left.merge(right).grow(16)).save_png(output.path_join("enemy-ring-occlusion.png"))
	RenderingServer.free_rid(prop)
	# Other Alt-highlighted bodies can overlap the sample. Fade just this one.
	for other_id: int in host._registry.ids():
		if other_id != foe.id:
			host._registry.get_actor(other_id).native_ring_time = 0.0
	host._sim.native_ring_alt_latched = false
	host._update_enemy_hud()
	await RenderingServer.frame_post_draw
	expect(_ring_pixels(root.get_texture().get_image(), left) > 20,
		"the ring stays visible on the first frame after releasing Alt")
	foe.native_ring_time = 0.5
	host._update_enemy_hud()
	await RenderingServer.frame_post_draw
	var hold := _ring_difference(idle, root.get_texture().get_image(), left)
	foe.native_ring_time = 0.25
	host._update_enemy_hud()
	await RenderingServer.frame_post_draw
	var half_image := root.get_texture().get_image()
	var fade := _ring_difference(idle, half_image, left)
	expect(hold > 30.0 and fade > hold * 0.2 and fade < hold * 0.85,
		"the final half-second fades the rendered symbol rather than cutting it off")
	if not output.is_empty():
		half_image.get_region(left.merge(right).grow(16)).save_png(output.path_join("enemy-ring-fading.png"))
	foe.native_ring_time = 0.0
	host._update_enemy_hud()
	await RenderingServer.frame_post_draw
	var expired := _ring_difference(idle, root.get_texture().get_image(), left)
	expect(expired < hold * 0.02, "the expired ring returns to the unhighlighted pixels (delta %.2f)" % expired)
	host._sim.native_ring_alt_latched = true
	host._update_enemy_hud()
	host._sim.native_ring_alt_latched = false


func _ring_pixels(image: Image, rect: Rect2i) -> int:
	var count := 0
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var pixel := image.get_pixel(x, y)
			if pixel.r > 0.63 and pixel.r > pixel.b + 0.27 and (pixel.r > pixel.g + 0.22 or pixel.g > 0.63):
				count += 1
	return count


func _ring_difference(before: Image, after: Image, rect: Rect2i) -> float:
	var difference := 0.0
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var a := before.get_pixel(x, y)
			var b := after.get_pixel(x, y)
			difference += absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b)
	return difference


func _alt(pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_ALT
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _combat_setup(host: Node, session: GameSession, hero: ActorState) -> void:
	var enemy: ActorState
	for id: int in host._scripted_views:
		if session.is_hostile(id):
			enemy = session.registry.get_actor(id)
			break
	if not expect(enemy != null, "the mounted opening has an authored hostile"):
		return
	# Isolate dispatch from approach and the enemy's autonomous simulation.
	host.set_process(false)
	var adjacent := Movement.world_to_cell(enemy.native_movement.world_position + Vector2i(1, 0))
	hero.native_movement.rebind_position(adjacent)
	hero.cell = adjacent
	hero.support_layer = enemy.support_layer
	hero.support_ref = enemy.support_ref
	host._cam.look_at_cell(hero.cell)

func _inventory_controls(host: Node, session: GameSession) -> void:
	var weapon := 0
	for row: Dictionary in session.inventory_rows():
		if row["location"] == ItemInstances.Location.EQUIPPED and row["slot"] == 13:
			weapon = row["instance_id"]
			break
	if not expect(weapon != 0, "starting warrior inventory has a main-hand weapon"):
		return
	var before := session.items.snapshot()
	await _button(JOY_BUTTON_LEFT_SHOULDER)
	await _button(JOY_BUTTON_LEFT_SHOULDER)
	expect(host._inventory_panel._tooltip.visible, "focused HUD weapon exposes its details without the mouse")
	var output := OS.get_environment("CHECK_OUTPUT_ROOT")
	if not output.is_empty():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(output.path_join("inventory-pad-details.png"))
	await _button(JOY_BUTTON_A)
	await RenderingServer.frame_post_draw
	var bounds: Rect2 = host._hud.weapon_slot_bounds()
	var image := root.get_texture().get_image()
	var outline := image.get_pixelv(Vector2i(bounds.position + Vector2(1, 12)))
	expect(outline.r > 0.8 and outline.g > 0.55 and outline.b < 0.3,
		"focused HUD slot renders a visible held-item outline: %s" % outline)
	if not output.is_empty():
		image.get_region(Rect2i(bounds.grow(10.0))).save_png(output.path_join("inventory-pad-weapon.png"))
	await _button(JOY_BUTTON_B)
	expect(host._inventory_panel.visible and session.items.snapshot() == before,
		"B cancels the pad's held weapon without closing or changing ownership")
	if not host._inventory_panel.visible:
		await _button(JOY_BUTTON_RIGHT_SHOULDER)
		return
	await _button(JOY_BUTTON_A)
	await _button(JOY_BUTTON_LEFT_SHOULDER)
	for step in 5: await _button(JOY_BUTTON_DPAD_RIGHT)
	await _button(JOY_BUTTON_A)
	if not expect(session.items.instance(weapon).location == ItemInstances.Location.INVENTORY
			and session.items.instance(weapon).native_state.get("backpack_cell") == Vector2i(5, 0),
			"pad moves the exact worn weapon to the selected backpack cell"):
		return
	await _button(JOY_BUTTON_A)
	await _button(JOY_BUTTON_LEFT_SHOULDER)
	await _button(JOY_BUTTON_LEFT_SHOULDER)
	await _button(JOY_BUTTON_A)
	if not expect(session.items.instance(weapon).slot == 13, "pad places the weapon back in its admitted hand"):
		return
	var hud_root := host._hud.get_node("Taskbar") as Control
	var slot := hud_root.get_global_transform_with_canvas() * Vector2(Hud.SKILL_X0 + 25, Hud.SLOT_Y + 25)
	var grid: Control = host._inventory_panel._cells
	var cell := grid.get_global_transform_with_canvas() * Vector2(6 * 32 + 16, 16)
	_click_inventory(slot)
	_click_inventory(cell)
	expect(session.items.instance(weapon).native_state.get("backpack_cell") == Vector2i(6, 0),
		"mouse can pick up the exact weapon from its HUD slot")
	_click_inventory(cell)
	_click_inventory(slot)
	expect(session.items.instance(weapon).slot == 13 and host._inventory_panel.visible,
		"mouse places the weapon back on the HUD slot without falling through to a world drop")
	_click_inventory(slot, MOUSE_BUTTON_RIGHT)
	if expect(session.items.instance(weapon).location == ItemInstances.Location.INVENTORY,
			"right-click on the HUD weapon removes the exact instance into the backpack"):
		var anchor: Vector2i = session.items.instance(weapon).native_state["backpack_cell"]
		_click_inventory(grid.get_global_transform_with_canvas() * (Vector2(anchor * 32) + Vector2(16, 16)))
		_click_inventory(slot)
		expect(session.items.instance(weapon).slot == 13, "HUD right-click does not prevent later re-equipping")


func _click_inventory(point: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = button
	event.pressed = true
	root.push_input(event, true)
	event.pressed = false
	root.push_input(event, true)


func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	root.push_input(event)


func _button(index: JoyButton) -> void:
	await _joy(index, true)
	await _joy(index, false)

func _joy(index: JoyButton, down: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.device = 0
	event.button_index = index
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await process_frame

func _axis(value: float, axis: JoyAxis = JOY_AXIS_LEFT_X, device := 0) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = device
	event.axis = axis
	event.axis_value = value
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await process_frame
	await process_frame
