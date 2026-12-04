extends "res://checks/check.gd"
## Run on Forward+ under Xvfb with Dummy audio and a private HOME/XDG, with --load=<owned Dwarf arrival>.
const Store := preload("res://world/save_store.gd")
const NEARBY_ACTOR := 8 # Authored type-197 actor in the read-only arrival.
const LATE_LOOT := -991 # View-only control, not a source instance or allocation.
var host: FixtureMain


class FixtureMain extends "res://main.gd":
	# Force one restore batch to defer the selected actor regardless of machine speed.
	var _deferred_restore_actor := ActorRegistry.INVALID_ID

	func defer_actor_once(id: int) -> void:
		_deferred_restore_actor = id

	func _spawn_sector_views(ids: Array[int], models: Sacred.Models,
			items: Sacred.Items, tex_pak: Sacred.Pak, staged := false) -> void:
		if _deferred_restore_actor != ActorRegistry.INVALID_ID:
			ids = ids.duplicate()
			ids.erase(_deferred_restore_actor)
			_deferred_restore_actor = ActorRegistry.INVALID_ID
		super(ids, models, items, tex_pak, staged)


func _init() -> void:
	super()
	var inputs := PackedStringArray()
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--load="):
			inputs.append(argument.trim_prefix("--load="))
	if not expect(inputs.size() == 1 and inputs[0].is_absolute_path()
			and FileAccess.open(inputs[0], FileAccess.READ) != null,
			"dwarf_ground_fire_check requires one readable absolute --load=<owned Dwarf arrival>"):
		finish(); return
	allow_frames(110000)
	_run.call_deferred()

func _run() -> void:
	var scene: Node = load("res://main.tscn").instantiate()
	scene.set_script(FixtureMain)
	host = scene as FixtureMain
	root.add_child(host)
	current_scene = host
	while not host._startup_ready:
		await process_frame
	if not expect(await host._await_settled(), "the loaded Dwarf scene settles"):
		finish(); return
	host.set_process(false)
	host._live_elapsed = false
	var s: GameSession = host._session
	var hero := s.registry.get_actor(s.player_id)
	if not expect(hero.native_type == 8 and hero.native_motion.weapon_mode == 13
			and host._player_view.equipped() == 2 and not host._world_input_blocked(),
			"an unblocked loaded Dwarf has the main-hand pistol and off-hand shield"):
		finish(); return
	if not expect(host._retail_settings.wants_sound(), "use the owned install template under a private HOME for real Dummy audio"):
		finish(); return
	var pointer: Vector2 = root.get_visible_rect().get_center() + Vector2(83, 27)
	var raw := Movement.cell_to_world(host._cam._viewport_cell_position(pointer))
	if not expect(host._primary_actor_at(pointer) == ActorRegistry.INVALID_ID
			and raw != Movement.cell_center(host._cam.viewport_to_cell(pointer)),
			"pointer is ordinary empty ground at a non-cell-center raw coordinate"):
		finish(); return
	var origin := hero.native_movement.world_position
	var ref := s.native_next_reference
	var hp := hero.hp
	_control(true)
	_click(pointer, true)
	if not expect(hero.native_movement.state252 == 8 and hero.native_movement.substate254 == 0
			and hero.native_runtime.get("stationary_attack", {}).get("aim") == raw,
			"the real mouse-down must capture exact raw coordinates in primary 8/0"):
		_control(false)
		finish(); return
	var pre := s.snapshot()
	_click(pointer + Vector2(30, 0), true)
	expect(hero.native_runtime["stationary_attack"]["aim"] == raw, "duplicate hardware down cannot retarget the press")
	# Other resident actors can draw between the two Dwarf updates.
	var draws: Array[Vector2i] = []
	var primary := s.sim.primary_actor_tick
	s.sim.primary_actor_tick = func(id: int) -> void:
		var before: int = s.ambient.rng_state
		primary.call(id)
		if id == s.player_id:
			draws.append(Vector2i(before, s.ambient.rng_state))
	host._process(0.016)
	expect(hero.native_movement.state252 == 8 and hero.native_movement.substate254 == 1
			and int(hero.native_runtime["secondary"]) == 0 and s.native_next_reference == ref
			and draws.size() == 1 and draws[0].x == draws[0].y, "first actor update only advances primary to 8/1")
	var consumed := Vector2i(hero.native_motion.active, hero.native_motion.queued)
	host._process(0.016)
	s.sim.primary_actor_tick = primary
	if not expect(draws.size() == 2, "record the two real Dwarf primary updates"):
		finish(); return
	var action: Dictionary = hero.native_runtime.get("stationary_attack", {})
	var motion := hero.native_motion
	var selected := motion.queued if motion.queued != 0 else motion.active
	if not expect(hero.native_movement.state252 == 0 and int(hero.native_runtime["secondary"]) == 5
			and int(hero.native_runtime["state338"]) == 1 and selected in [241, 242]
			and Vector2i(motion.sample_active, motion.sample_queued) == consumed,
			"second update enters 5/1 and installs 241/242 after the consumed pose: primary=%d secondary=%d/%d selected=%d sample=%s" %
			[hero.native_movement.state252, hero.native_runtime["secondary"], hero.native_runtime["state338"],
				selected, Vector2i(motion.sample_active, motion.sample_queued)]):
		finish(); return
	var flashes: Array = s.native_source_context.get("pistol_gunfire", [])
	if not expect(flashes.size() == 1, "exactly one live event175 flash"):
		finish(); return
	var shot: Dictionary = flashes[0]
	var expected := host._player_view.native_muzzle_anchor(s.native_models(), hero, s.native_items(),
		1856, host._native_corpse_height(origin, hero.support_ref)) as Dictionary
	var light_point: Vector3 = shot.position + 5.0 * (shot.direction as Vector3).normalized()
	var nearby: PlayerView = host._scripted_views.get(NEARBY_ACTOR)
	if not expect(nearby != null and nearby.actor_type == 197, "use the nearby mounted nonhero actor"):
		finish(); return
	_expect_light(host._player_view, light_point, "ordinary Ctrl ground shot lights the world Dwarf")
	_expect_light(nearby, light_point, "the same authoritative point reaches the nearby nonhero")
	var selector := (int(draws[1].x) * 16807) % 2147483647
	var alternate := selector <= 429496729
	var variant := (selector * 16807) % 2147483647 if alternate else selector
	var texture := (variant * 16807) % 2147483647
	var volume := (texture * 16807) % 2147483647
	expect(selected == (242 if alternate else 241) and shot.texture_index == texture % 4
			and draws[1].y == volume, "selector, optional variant, texture, volume draw in source order")
	expect(motion.active_repetitions == 1 and is_equal_approx(motion.active_rate,
		float(hero.native_profile["attack"]) * 0.009 * motion.multiplier * motion.game_speed),
		"1856 runs one repetition at the attack percentage times 0.9 and game multipliers")
	expect(shot.raw_position == origin and shot.position == expected.position and shot.direction == expected.direction
			and shot.effect_reference == ref and action.scratch_ref == ref + 1 and s.native_next_reference == ref + 2,
			"event175 uses actual docked muzzle, authoritative raw/support, then scratch reference")
	expect(hero.hp == hp and hero.native_target_id == 0 and hero.native_movement.world_position == origin
			and s.native_pending_events.is_empty(), "ground fire does not walk, invent a recipient, or deal damage")
	var player: Node = host._native_corpse_audio.get_node_or_null("NativeFxSfx_%d" % ref)
	var retained := flashes.duplicate(true)
	expect(player is AudioStreamPlayer3D and player.playing
		and host._native_corpse_audio._active[ref]["sound"] == 2127,
		"the live 2127 positional player started")
	var floor_view: FloorView = host._view._floor_view
	expect(floor_view._native_corpse_fx.get(shot.id, {}).get("phases") == [Vector3i(3, -1, 1)],
		"the live flash is admitted to exactly one pass-3 floor slot")
	floor_view._target.render_target_update_mode = SubViewport.UPDATE_ONCE
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	expect(image != null and not image.is_empty() and image.save_png("user://dwarf-ground-fire.png") == OK,
		"capture the actual Main frame with the live flash")
	var lit := floor_view._target.get_texture().get_image()
	var center := floor_view._project_native_corpse_fx(shot.position, host._native_corpse_to_port)
	center += floor_view._canvas.position
	host._view.remove_native_corpse_fx(shot.id)
	floor_view._target.render_target_update_mode = SubViewport.UPDATE_ONCE
	await process_frame
	await RenderingServer.frame_post_draw
	var unlit := floor_view._target.get_texture().get_image()
	var changed := 0
	for y in range(maxi(0, int(center.y) - 16), mini(lit.get_height(), int(center.y) + 17)):
		for x in range(maxi(0, int(center.x) - 16), mini(lit.get_width(), int(center.x) + 17)):
			if lit.get_pixel(x, y) != unlit.get_pixel(x, y):
				changed += 1
	expect(changed > 0, "the admitted flash changes real floor pixels at the projected muzzle")
	var extra_audio: Array[Node] = []
	var settled_rng: int = s.ambient.rng_state
	host._native_corpse_audio.child_entered_tree.connect(func(node: Node) -> void: extra_audio.append(node))
	var hero_pixels := await _light_pixels(host._player_view, light_point)
	var nearby_pixels := await _light_pixels(nearby, light_point)
	expect(hero_pixels > 0 and nearby_pixels > 0,
		"the live shot brightens actual cropped Dwarf and nearby nonhero pixels")
	expect(s.ambient.rng_state == settled_rng and s.native_next_reference == ref + 2
			and extra_audio.is_empty(),
		"repeated draws of the point consume no RNG, references or additional audio")
	var warm := s.snapshot()
	var before_refusal := await _capture_actor(nearby)
	_reject_secondary_mismatch(pre, 6)
	_reject_secondary_mismatch(warm, 0)
	var after_refusal := await _capture_actor(nearby)
	expect(before_refusal != null and after_refusal != null
			and before_refusal.get_data() == after_refusal.get_data(),
		"both refused loads preserve the same lit nonhero framebuffer")
	for i in 6:
		host._process(0.1)
	expect(s.native_next_reference == ref + 2 and s.native_source_context.get("pistol_gunfire", []).is_empty()
			and not hero.native_runtime.has("stationary_attack"), "held polling cannot re-fire or extend the flash")
	_click(pointer, false)
	var before_disabled: int = s.ambient.rng_state
	var flags := int(hero.native_runtime["flags512"])
	hero.native_runtime["flags512"] = flags | 0x10
	_click(pointer, true)
	expect(not hero.native_runtime.has("stationary_attack") and s.native_next_reference == ref + 2
		and s.ambient.rng_state == before_disabled, "disabled primary refuses without control, allocation or RNG")
	_click(pointer, false)
	hero.native_runtime["flags512"] = flags
	_control(false)
	for actor: Dictionary in warm["actors"]:
		if actor["id"] != 6: continue # Authored Demon in the arrival save.
		var runtime: Dictionary = ActorState.decode_source_data(actor["native_source"]["runtime"])
		runtime["stationary_attack"] = 1
		actor["native_source"]["runtime"] = var_to_bytes(runtime).hex_encode()
		break
	host.defer_actor_once(NEARBY_ACTOR)
	if not _reload(warm):
		finish(); return
	s = host._session
	expect(s.native_source_context.get("pistol_gunfire", []) == retained and s.ambient.rng_state == settled_rng
			and s.native_next_reference == ref + 2 and host._native_corpse_audio.get_child_count() == 0,
		"cold active flash is retained without replay, extra allocator claims or RNG draws")
	expect(floor_view._native_corpse_fx.has(shot.id), "cold load re-admits the saved flash immediately")
	_expect_light(host._player_view, light_point, "cold load immediately rebuilds the Dwarf light")
	expect(await _light_pixels(host._player_view, light_point) > 0, "the cold light brightens the mounted Dwarf silently")
	if not expect(not host._scripted_views.has(NEARBY_ACTOR) and s.registry.get_actor(NEARBY_ACTOR) != null,
			"the live saved actor is still unmounted when the restored point is already bound"):
		finish(); return
	var ids: Array[int] = [NEARBY_ACTOR]
	host._spawn_sector_views(ids, host._scripted_models, host._shadow_items, host._tex_pak_ref)
	var late: PlayerView = host._scripted_views.get(NEARBY_ACTOR)
	if not expect(late != null and late.actor_type == 197, "the real spawn path admits the deferred actor"):
		finish(); return
	_expect_light(late, light_point, "late actor inherits the unchanged live point before the next sync")
	var demon := s.registry.get_actor(6)
	if not expect(demon != null and demon.native_runtime.get("stationary_attack") == 1,
			"the real cold nonhero retained its scalar extension") \
			or not _kill_with_mounted_damage(s, s.registry.get_actor(s.player_id), demon):
		finish(); return
	expect(not s.hero_dead and demon.native_runtime.get("stationary_attack") == 1,
		"nonhero lethal handling does not inspect or cancel an unrelated actor's pistol field")
	var next_after_death := s.native_next_reference
	# Check the numeric boundary, not the wall time spent loading and drawing.
	var age: float = s.native_source_context["pistol_gunfire"][0]["age"]
	host._process(GameSession.NativePistolGround.CUTOFF - age)
	expect(floor_view._native_corpse_fx.has(shot.id), "the exact f32 0.1 endpoint still draws")
	_expect_light(late, light_point, "the exact f32 0.1 endpoint still lights")
	host._place_ground_view(LATE_LOOT, 1856, Movement.native_cell(origin),
		{"position": Vector3i(origin.x, origin.y, 0), "support": 0, "layer": 0}, 0, 0)
	var loot: PlayerView = host._loot_views.get(LATE_LOOT)
	if not expect(loot != null, "rendered ground loot uses the mounted pistol mesh"):
		finish(); return
	_expect_light(loot, light_point, "late rendered ground loot inherits the live point")
	host._process(0.001)
	expect(s.native_source_context.get("pistol_gunfire", []).is_empty() and not floor_view._native_corpse_fx.has(shot.id)
			and s.native_next_reference == next_after_death and host._native_corpse_audio.get_child_count() == 0,
			"cold flash expires beyond 0.1s without an extra shot")
	_expect_light(host._player_view, Vector3.INF, "strict cutoff clears the Dwarf light")
	_expect_light(late, Vector3.INF, "strict cutoff clears the late nonhero light")
	_expect_light(loot, Vector3.INF, "strict cutoff clears the ground loot light")
	var expired := await _capture_actor(late)
	late.update_native_pistol_light()
	var cleared := await _capture_actor(late)
	expect(expired != null and cleared != null and expired.get_data() == cleared.get_data(),
		"the naturally retired actor capture equals explicit clear")
	if not _reload(pre):
		finish(); return
	s = host._session
	hero = s.registry.get_actor(s.player_id)
	_expect_light(host._player_view, Vector3.INF, "cold pending press has no light")
	expect(hero.native_movement.state252 == 8 and not hero.native_runtime["stationary_attack"]["held"],
		"cold pending command retains the press, not the physical button")
	s.cancel_attack(s.player_id)
	host._process(0.017)
	host._process(0.017)
	expect(s.native_next_reference == ref and s.native_source_context.get("pistol_gunfire", []).is_empty(),
		"cancelling the pending primary cannot discharge")
	s.ambient.rng_state = 1 if not alternate else 100000
	_control(true)
	_click(pointer, true)
	_click(pointer, false)
	_control(false)
	host._process(0.016)
	host._process(0.016)
	expect(hero.native_motion.active == (241 if alternate else 242) and s.native_next_reference == ref + 2,
		"the other RNG arm fires on a distinct press even if released before update one")
	var live_flash: Array = s.native_source_context.get("pistol_gunfire", []).duplicate(true)
	if not expect(live_flash.size() == 1, "the other control arm retains exactly one point source"):
		finish(); return
	var second_point: Vector3 = live_flash[0].position + 5.0 * (live_flash[0].direction as Vector3).normalized()
	_expect_light(host._player_view, second_point, "the other control arm lights its actual muzzle")
	if not _kill_with_mounted_damage(s, s.registry.get_actor(6), hero):
		finish(); return
	expect(not hero.native_runtime.has("stationary_attack")
			and s.native_source_context.get("pistol_gunfire", []) == live_flash,
		"lethal damage retires the acquired command but not its emitted flash")
	host._open_persistence("pause")
	var paused_save := "user://dwarf-ground-fire-dead.json"
	await host._on_save_requested(paused_save)
	var dead := Store.load(paused_save, GameSession.SCHEMA)
	if not expect(not dead.is_empty() and dead.get("actors", [])[0].get("hp", -1) == 0,
			"the ordinary paused save writes the actual dead Dwarf"):
		finish(); return
	if not _load_path(paused_save):
		finish(); return
	s = host._session
	hero = s.registry.get_actor(s.player_id)
	expect(s.hero_dead and hero.hp == 0 and not hero.native_runtime.has("stationary_attack")
			and s.native_source_context.get("pistol_gunfire", []) == live_flash
			and host._native_corpse_audio.get_child_count() == 0,
		"cold paused death save preserves the flash silently without a live command")
	_expect_light(host._player_view, second_point, "cold paused death save rebuilds the point silently")
	host._on_continue_requested()
	host._process(0.101)
	expect(s.native_source_context.get("pistol_gunfire", []).is_empty(),
		"the dead Dwarf's admitted flash still expires normally")
	_expect_light(host._player_view, Vector3.INF, "a dead shooter does not extend the flash light")
	if not _reload(pre):
		finish(); return
	s = host._session
	hero = s.registry.get_actor(s.player_id)
	if not _kill_with_mounted_damage(s, s.registry.get_actor(6), hero):
		finish(); return
	expect(s.hero_dead, "the Dwarf lethal recipient installs the session death flag")
	expect(not hero.native_runtime.has("stationary_attack") and s.native_next_reference == ref
		and s.native_source_context.get("pistol_gunfire", []).is_empty(),
		"lethal damage before the muzzle retires the pending primary without firing")
	print("dwarf-ground-fire-check controls=241/242 flash_pixels=%d hero_light_pixels=%d nonhero_light_pixels=%d first_texture=%d ref=%d lethal=2 nonhero_lethal=1 active_refusals=2" %
		[changed, hero_pixels, nearby_pixels, texture % 4, ref])
	finish()

func _expect_light(view: PlayerView, point: Vector3, message: String) -> void:
	var expected := Vector4.ZERO
	if point.is_finite():
		var projected := PlayerView.NativeActorShadow.model_to_port() * point
		expected = Vector4(projected.x, projected.y, projected.z + 2.0, 1.0)
	expect((view._native_pistol_light - expected).length() < 0.04, message)


func _capture_actor(view: PlayerView) -> Image:
	await process_frame
	await RenderingServer.frame_post_draw
	var admission: Dictionary = host._view._scene_actors.get(view.node.get_instance_id(), {})
	if not expect(not admission.is_empty(), "the mounted actor owns a live SectorView capture"):
		return null
	var image: Image = admission["capture"].texture().get_image()
	return image if expect(image != null and image.get_used_rect().has_area(),
		"the admitted model has visible framebuffer coverage") else null


func _light_pixels(view: PlayerView, point: Vector3) -> int:
	var was_enabled := view._native_pistol_light.w > 0.0
	var lit := await _capture_actor(view)
	view.update_native_pistol_light()
	var clear := await _capture_actor(view)
	if was_enabled:
		view.update_native_pistol_light(point)
	if not expect(lit != null and clear != null and lit.get_size() == clear.get_size(),
			"the fixed-pose light control preserves the real model crop"):
		return 0
	var count := 0
	for y in lit.get_height():
		for x in lit.get_width():
			var a := lit.get_pixel(x, y)
			var b := clear.get_pixel(x, y)
			if a.r + a.g + a.b > b.r + b.g + b.b:
				count += 1
	return count


func _kill_with_mounted_damage(session: GameSession, attacker: ActorState, victim: ActorState) -> bool:
	if not expect(attacker != null and session._combat_hostility(attacker, victim), "mounted damage uses the authored hostile pair"):
		return false
	var context := session._melee_context(attacker, victim)
	if not expect(not context.has("error"), "mounted damage operands: " + str(context.get("error", ""))):
		return false
	var event := {"weapon_mode": context.weapon_mode, "payload_kind": 0, "skill_mode": 0,
		"source_operands": context.event_operands}
	event["attack_payload"] = session._build_native_attack_payload(event, attacker)
	# Stage a low-life but still living victim; recipient damage, not the test, commits zero life.
	victim.hp = 1
	for attempt in 20:
		event["serial"] = attempt + 1
		session._receive_attack(event, attacker, victim)
		if victim.native_death_consumed:
			break
	return expect(victim.hp == 0 and victim.native_death_consumed and (victim.flags & ActorState.FLAG_ALIVE) == 0
		and victim.native_target_id == attacker.id, "actual mounted recipient damage commits the lethal transition: " + session.error)


func _reject_secondary_mismatch(document: Dictionary, secondary: int) -> void:
	var corrupt := document.duplicate(true)
	for actor: Dictionary in corrupt["actors"]:
		if actor["id"] != corrupt["player_id"]: continue
		var runtime: Dictionary = ActorState.decode_source_data(actor["native_source"]["runtime"])
		runtime["secondary"] = secondary
		actor["native_source"]["runtime"] = var_to_bytes(runtime).hex_encode()
		break
	var path := "user://dwarf-ground-fire-invalid.json"
	if not expect(Store.save(path, corrupt).is_empty(), "write the private malformed control"):
		return
	var session: GameSession = host._session
	var before := session.snapshot()
	var hero_view: PlayerView = host._player_view
	var receiver: PlayerView = host._scripted_views.get(NEARBY_ACTOR)
	if not expect(receiver != null and hero_view._native_pistol_light.w > 0.0
			and receiver._native_pistol_light.w > 0.0, "test the refusal with both actual views lit"):
		return
	var hero_light := hero_view._native_pistol_light
	var receiver_light := receiver._native_pistol_light
	var point := host._native_pistol_light_position
	var problem: String = host._load_session(path)
	expect(problem == "Saved pistol command secondary/state336 disagree."
			and host._session == session and session.snapshot() == before,
		"malformed secondary/state336 refuses before replacing or mutating the live session: " + problem)
	expect(host._player_view == hero_view and host._scripted_views.get(NEARBY_ACTOR) == receiver
			and host._native_pistol_light_position == point and hero_view._native_pistol_light == hero_light
			and receiver._native_pistol_light == receiver_light,
		"a refused session load cannot alter either view's exact active shot point")


func _reload(document: Dictionary) -> bool:
	var path := "user://dwarf-ground-fire-check.json"
	if not expect(Store.save(path, document).is_empty(), "save private test document"):
		return false
	return _load_path(path)


func _load_path(path: String) -> bool:
	var previous: PlayerView = host._player_view
	var problem: String = host._load_session(path)
	if not expect(problem.is_empty(), "Main admits a fresh cold candidate: " + problem):
		return false
	_expect_light(previous, Vector3.INF, "session commit clears the replaced view before reconstruction")
	host._reconcile_restored_session()
	return true

func _control(pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_CTRL
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _click(pointer: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = pointer
	event.ctrl_pressed = Input.is_key_pressed(KEY_CTRL)
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()
