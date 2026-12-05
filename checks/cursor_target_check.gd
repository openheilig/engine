extends "res://checks/check.gd"
## Authored overlapping pick rectangles substitute only the renderer boundary;
## actual Main hover/click targeting and a source-bound art cast must agree.
class Host extends "res://main.gd":
	func _ready() -> void: set_process(false)
class Picks extends SectorView:
	var boxes: Array[Dictionary] = []
	func actor_pick_boxes() -> Array[Dictionary]: return boxes

func _init() -> void:
	super()
	allow_frames(20000)
	call_deferred("exercise")

func exercise() -> void:
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	expect(Sacred.Pak.configure_profile(profile).is_empty(), "owned profile mounts")
	var s := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	expect(s.error.is_empty(), "actual hero initializes")
	expect(preload("res://checks/native_item_fixture.gd").bind(s).is_empty(), "source owners bind")
	var hero := s.registry.get_actor(s.player_id)
	var near := _enemy(s, hero.cell + Vector2(0.5, 0))
	var far := _enemy(s, hero.cell + Vector2(10, 0))
	var host := Host.new()
	host._session = s
	host._registry = s.registry
	host._player_id = s.player_id
	host._ui_paused = false
	var picks := Picks.new()
	host._view = picks
	host.add_child(host._view)
	root.add_child(host)
	var pak := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	var near_model := PlayerView.new(s.native_models(), "SERAPHIM.GRN", pak)
	var far_model := PlayerView.new(s.native_models(), "SERAPHIM.GRN", pak)
	host.add_child(near_model.node)
	host.add_child(far_model.node)
	near_model.node.set_meta(&"scripted_actor_id", near)
	far_model.node.set_meta(&"scripted_actor_id", far)
	host._scripted_views[near] = near_model
	host._scripted_views[far] = far_model
	var pointer := root.get_mouse_position()
	picks.boxes = [
		{"model_id": far_model.node.get_instance_id(), "rect": Rect2i(Vector2i(pointer) - Vector2i(10, 10), Vector2i(100, 100))},
		{"model_id": near_model.node.get_instance_id(), "rect": Rect2i(Vector2i(pointer) - Vector2i(10, 10), Vector2i(20, 20))}]
	expect(host._primary_actor_at(pointer) == near, "closest rectangle centre owns the visible action")
	expect(host._hovered_enemy() == near, "art hover cannot choose the first, farther overlapping box")
	host._on_primary_interaction(pointer)
	expect(host._mouse_attack_target == near, "the mouse press owns tracking only for its accepted enemy")
	var released := InputEventMouseButton.new()
	released.button_index = MOUSE_BUTTON_LEFT
	host._input(released)
	expect(host._mouse_attack_target == ActorRegistry.INVALID_ID and host._tracked_enemy == near,
		"releasing the attack stops cursor warping without discarding the action-slot target")
	s.cancel_attack(hero.id)
	expect(s.select_art(1071).is_empty(), "actual weapon art is selected")
	host._cast_hud_art()
	expect(hero.native_runtime.get("art_action", {}).get("target") == near,
		"right-click art casts at the same nearest target the cursor advertises")
	s.cancel_attack(hero.id)
	picks.boxes.clear()
	host._tracked_enemy = near
	host._cast_hud_art()
	expect(hero.native_runtime.get("art_action", {}).get("target") == near,
		"the existing tracked-target fallback still works away from a pick rectangle")
	print("cursor_target_check: overlap and actual art-target ownership agree")
	if DisplayServer.get_name() != "headless":
		await _check_stash(host, picks, s, pak, install)
		await _check_hover_ring(host, picks, s, pak, near)
		await _check_hero_chest(host, picks, s)
		_check_civilian_reply(host, picks, s, pak, install)
	finish()

func _check_stash(host: Host, picks: Picks, s: GameSession, pak: Sacred.Pak, install: String) -> void:
	var authored := Sacred.Startcode.new(install.path_join("bin/type_npc_seraphim"))
	var chest: Dictionary = {}
	for record: Dictionary in authored.objects:
		if record["trigger"] == "chest_sera2":
			chest = record
			break
	if not expect(not chest.is_empty(), "installed Seraphim stash exists"): return
	host._cam = IsoCamera.new()
	host.add_child(host._cam)
	host._cam.look_at_cell(Vector2(chest["cell"]))
	host._scripted_models = s.native_models()
	picks._items = s.native_items()
	picks._interior = s.sim.interior
	picks._statics = s.sim.interior._statics
	picks._tex_pak = pak
	if not expect(not host._build_scripted_object(chest, picks, picks).is_empty(), "real stash mesh builds"): return
	var mesh: MeshInstance3D = host._container_views["chest_sera2"]["view"]._mesh
	host._startup_ready = true
	host._cursor = RetailCursor.new()
	host.add_child(host._cursor)
	if not expect(host._cursor.configure(pak), "retail cursor mounts"): return
	await process_frame
	var crop := Rect2i(host._screen_bounds(mesh)).intersection(Rect2i(root.get_visible_rect()))
	if not expect(crop.has_area(), "the authored stash occupies visible pixels"): return
	root.warp_mouse(Vector2(2,2))
	await process_frame
	var baseline := await _stash_pixels(host, crop)
	root.warp_mouse(host._screen_bounds(mesh).get_center())
	await process_frame
	var ambient := 1.0
	var until := Time.get_ticks_msec() + 700
	while Time.get_ticks_msec() < until:
		host._update_cursor()
		var value: Variant = mesh.get_instance_shader_parameter(&"native_hover_ambient")
		if value is float and value >= 0.19 and value <= 0.35:
			ambient = value
			break
		await process_frame
	expect(host._cursor.current_name == "MOUSE_ACTION.TGA" and ambient <= 0.35,
		"hovering the real closed stash drives its native ambient pulse")
	var shaded := await _stash_pixels(host, crop)
	expect(shaded.get_data() != baseline.get_data(), "the ambient pulse changes the rendered stash")
	root.warp_mouse(Vector2(2,2))
	await process_frame
	host._update_cursor()
	expect(mesh.get_instance_shader_parameter(&"native_hover_ambient") == -1.0,
		"leaving the stash restores its original light")
	expect((await _stash_pixels(host, crop)).get_data() == baseline.get_data(),
		"hover exit restores the original stash pixels")
	var view: PlayerView = host._container_views["chest_sera2"]["view"]
	var rig := view.node as ModelView
	host._on_container_opened("chest_sera2")
	if not expect(rig.anim_length > 0.0, "stash opening resolves the installed motion 170"):
		return
	var frame_dir := OS.get_environment("CHECK_OUTPUT_ROOT")
	var count := ceili(rig.anim_length * 30.0)
	var changed := 0
	var prior := PackedByteArray()
	for index in count + 1:
		rig.freeze_anim(minf(index / 30.0, rig.anim_length))
		await process_frame
		var frame := await _stash_pixels(host, crop)
		var pixels := frame.get_data()
		if not prior.is_empty() and prior != pixels:
			changed += 1
		prior = pixels
		if not frame_dir.is_empty():
			frame.save_png(frame_dir.path_join("stash-open-%03d.png" % index))
	expect(changed >= 2, "the rendered stash produces multiple distinct opening frames")

func _check_hover_ring(host: Host, picks: Picks, s: GameSession, pak: Sacred.Pak, id: int) -> void:
	var actor := s.registry.get_actor(id)
	var model: PlayerView = host._scripted_views[id]
	host._sim = s.sim
	host._shadow_statics = s.sim.interior._statics
	picks._interior = s.sim.interior
	picks._items = s.native_items()
	picks._statics = host._shadow_statics
	host._cam.look_at_cell(actor.cell)
	model.configure_actor(actor.native_type, s.native_items(), s._native_creatures)
	host._update_native_actor(model, actor.native_movement.world_position, actor.facing,
		actor.support_ref, actor.support_layer)
	host._hud = Hud.new(pak)
	host.add_child(host._hud)
	host._enemy_health = preload("res://view/enemy_health.gd").new(ThemeDB.fallback_font, pak)
	host.add_child(host._enemy_health)
	var point := root.get_visible_rect().get_center()
	var model_id := model.node.get_instance_id()
	picks.boxes = [{"model_id": model_id, "rect": Rect2i(Vector2i(point) - Vector2i(16, 16), Vector2i(32, 32))}]
	root.warp_mouse(point)
	await process_frame
	host._update_enemy_hud()
	expect(picks._floor_view.enemy_rings.has(model_id) and host._enemy_health.visible,
		"mouse hover alone shows the selected enemy's ground ring and health")
	host._update_cursor()
	expect(not host._cursor.glowing, "an animation already casting suppresses the ready glow")
	s.cancel_attack(s.player_id)
	host._update_cursor()
	expect(host._cursor.glowing, "the mouse advertises ready Attack: %s %s" % [
		host._cursor.current_name, str(s.selected_art_target(id).get("error", ""))])
	host._hud.hide()
	picks.boxes.clear()

func _check_hero_chest(host: Host, picks: Picks, s: GameSession) -> void:
	var chests: Array = s._source_bootstrap.objects.filter(func(row: Dictionary) -> bool:
		return row["model"] == 5200 and row["cell"] == Vector2i(3435, 2580))
	if not expect(chests.size() == 1, "the local personal chest is an authored placement"): return
	var chest: Dictionary = chests[0]
	host._cam.look_at_cell(Vector2(chest["cell"]))
	if not expect(not host._build_scripted_object(chest, picks, picks).is_empty(), "real storage chest mesh builds"): return
	var hero := s.registry.get_actor(s.player_id)
	hero.native_movement.rebind_position(Vector2(chest["cell"]) + Vector2(0.5, 1.5))
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	hero.support_ref = 0
	hero.support_layer = 0
	host._bind_loot_events()
	await process_frame
	var box: Rect2 = host._screen_bounds(host._container_views[chest["trigger"]]["view"]._mesh)
	expect(host._on_primary_interaction(box.get_center()), "clicking the world chest owns the input")
	s._complete_container_open()
	var panel := host._merchant_panel
	if not expect(panel != null and panel.visible and panel._tabs.get_tab_title(0) == "Chest",
			"the world chest opens the storage UI, not a merchant or loot transfer"): return
	panel._tabs.current_tab = 3
	if not expect(panel._items.item_count > 0, "backpack contents are available to deposit"): return
	var id := int(panel._items.get_item_metadata(0)["id"])
	panel._items.select(0)
	panel._confirm.pressed.emit()
	expect(s.items.instance(id).location == ItemInstances.Location.HERO_CHEST, "Deposit stores the selected item")
	panel._tabs.current_tab = 0
	if not expect(panel._items.item_count == 1, "the deposited item appears in the chest"): return
	panel._items.select(0)
	panel._confirm.pressed.emit()
	expect(s.items.instance(id).location == ItemInstances.Location.INVENTORY, "Withdraw returns the selected item")
	await RenderingServer.frame_post_draw
	var out := OS.get_environment("CHECK_OUTPUT_ROOT")
	if not out.is_empty(): root.get_texture().get_image().save_png(out.path_join("hero-chest.png"))
	panel.close()
	expect(not panel.visible and not host._ui_paused, "closing the chest releases world input")

func _stash_pixels(host: Host, rect: Rect2i) -> Image:
	host._cursor.hide() # Isolate mesh shading from the cursor quad.
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image().get_region(rect)

func _check_civilian_reply(host: Host, picks: Picks, s: GameSession, pak: Sacred.Pak, install: String) -> void:
	var hero := s.registry.get_actor(s.player_id)
	hero.native_movement.rebind_position(Vector2(3431.5, 2580.5))
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	hero.support_ref = 0
	hero.support_layer = 0
	var id := s.registry.spawn(671, hero.cell + Vector2(6, 0), 100, 100)
	var npc := s.registry.get_actor(id)
	npc.native_reference = s._allocate_native_reference()
	npc.native_runtime = s._constructor_runtime(npc.native_reference, 671, 14, 0, 0, 0)
	npc.native_runtime["class"] = 3
	if not expect(s.bind_native_actor(npc, 671).is_empty() and not s.is_hostile(id)
			and s.quest_log.handle_for_actor(id).is_empty(), "ordinary peaceful noble has no quest dialogue"):
		return
	var screen_pos := IsoCamera.cell_to_world(npc.cell)
	var model := PlayerView.new(s.native_models(), s.native_items().name_of(671), pak)
	host.add_child(model.node)
	model.node.set_meta(&"scripted_actor_id", id)
	host._scripted_views[id] = model
	host._cam.look_at_cell(hero.cell)
	model.node.global_position = Vector3(screen_pos.x, screen_pos.y, 0.0)
	host._install_ref = install
	host._retail_settings = Sacred.SettingsCfg.load_startup("", install)
	host._retail_settings.values["SOUND"] = "1"
	host._bind_loot_events()
	var pointer := root.get_mouse_position()
	picks.boxes = [{"model_id": model.node.get_instance_id(),
		"rect": Rect2i(Vector2i(pointer) - Vector2i(12, 12), Vector2i(24, 24))}]
	expect(host._primary_actor_at(pointer) == id and host._cursor_actor_image(id) == "MOUSE_DIALOG04.TGA",
		"hover identifies a peaceful non-quest noble as a talk target")
	var prior := host.get_child_count()
	s.sim.focus_actor_id = s.player_id
	host._on_primary_interaction(pointer)
	s._before_talk_tick(s.player_id)
	expect(host.get_child_count() == prior and s.sim.pending_goal == Movement.native_cell(npc.native_movement.world_position),
		"a distant click approaches the noble without speaking out of range")
	hero.native_movement.rebind_position(npc.cell + Vector2(0, -0.5))
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	s._before_talk_tick(s.player_id)
	var audio := host.get_child(-1) as AudioStreamPlayer3D
	expect(host.get_child_count() == prior + 1 and audio != null and audio.playing
		and audio.stream.get_length() > 0.0, "clicking the nearby non-quest noble plays a spoken reply")
	s._before_talk_tick(s.player_id)
	expect(host.get_child_count() == prior + 1, "one click produces only one reply")
	host._container_views.clear()
	host._cam.look_at_cell(npc.cell)
	if not expect(host._pad_world_visible(model.node, root.get_visible_rect()),
			"the controller fixture places the noble within the viewport"):
		return
	host._pad_interact()
	s._before_talk_tick(s.player_id)
	expect(host.get_child_count() == prior + 2, "controller interact also plays the nearby noble's reply")

func _enemy(s: GameSession, at: Vector2) -> int:
	var hero := s.registry.get_actor(s.player_id)
	var id := s.registry.spawn(0, at, 100, 100)
	var actor := s.registry.get_actor(id)
	actor.native_reference = s._allocate_native_reference()
	actor.native_runtime = s._constructor_runtime(actor.native_reference, 313, 14, 0, 0, 0)
	actor.support_ref = hero.support_ref
	actor.support_layer = hero.support_layer
	expect(s.bind_native_actor(actor, 313).is_empty(), "authored enemy binds actual native metadata")
	s._stamp_native_cell(actor, true)
	return id
