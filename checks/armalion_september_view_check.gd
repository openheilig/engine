extends "res://checks/check.gd"

const Play := preload("res://view/armalion_play.gd")
const ActorModel := preload("res://view/armalion_actor_model.gd")
const PlayerSettings := preload("res://view/player_settings.gd")


func _init() -> void:
	super()
	allow_frames(20000)
	_exercise.call_deferred()


func _exercise() -> void:
	var args := OS.get_cmdline_user_args()
	if not expect((args.size() == 2 or (args.size() == 3 and args[2] in [
			"speech", "effect", "notice", "talk", "guard", "encounter", "combat", "incoming", "arrow", "pursuit"]))
			and DisplayServer.get_name() != "headless", "pass an original executable and capture path, optionally a named scenario"):
		finish(); return
	var play := Play.new()
	var mode := args[2] if args.size() == 3 else ""
	# The original CRT seeded with 8 lands the first skeleton shot; seed 1 misses.
	var failure := play.start(args[0], 3 if mode in ["combat", "incoming", "arrow", "pursuit"] else 8, "", 8 if mode == "arrow" else 1)
	if not expect(failure.is_empty(), failure):
		play.free(); finish(); return
	if args.size() == 3:
		_cue_crossing(play, args[1], args[2])
		return
	root.add_child(play)
	var floor: FloorView = play.get("_floor")
	while not floor.is_settled(): await process_frame
	await RenderingServer.frame_post_draw
	var hero: ActorState = play.get("_hero")
	var body: ModelView = play.get("_body")
	var session: GameSession = play.get("_session")
	var camera := root.get_camera_3d()
	var point := camera.unproject_position(body.position + Vector3(0, 24, 0))
	expect(hero.native_type == 8 and session.registry.count() == 31
		and hero.native_movement.world_position == Vector2i(221558, 334900)
		and hero.native_motion.sample_active_entry() == 398 and hero.native_motion.elapsed > 0.0
		and root.get_visible_rect().has_point(point) and body.worn_attached == 1
		and session.items.instance(1).slot == 9,
		"the original September Druid idles in its actual world viewport with the original left-hand staff")
	expect(root.get_texture().get_image().save_png(args[1]) == OK, "capture September's selected starting world")
	var click := InputEventMouseButton.new()
	click.position = camera.unproject_position(Vector3(-50708.65625, -124438.078125, 0))
	if not expect(root.get_visible_rect().has_point(click.position), "ordinary target is on the original screen"):
		finish(); return
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	Input.parse_input_event(click)
	var release := click.duplicate() as InputEventMouseButton
	release.pressed = false
	Input.parse_input_event(release)
	var walked := false
	for _i in 110:
		await physics_frame
		walked = walked or hero.native_motion.sample_active_entry() == 403
		if walked and hero.native_motion.sample_active_entry() == 398: break
	expect(walked and hero.native_runtime["occupancy_cell"] == Vector2i(4128, 6241)
		and body.worn_attached == 1 and session.items.instance(1).slot == 9,
		"ordinary September input walks through the original clip and crosses exactly one actual ground cell")
	await RenderingServer.frame_post_draw
	expect(root.get_texture().get_image().save_png(args[1].get_basename() + "-walked.png") == OK,
		"capture the original September scene after the viewport crossing")
	finish()


func _cue_crossing(play: Node3D, picture: String, mode: String) -> void:
	var effect := mode == "effect"
	var notice := mode == "notice"
	var talking := mode == "talk"
	var guard := mode == "guard"
	var encounter := mode in ["encounter", "combat", "incoming", "arrow", "pursuit"]
	var actor_id := 17 if encounter else (2 if guard else 18)
	var session: GameSession = play.get("_session")
	var hero: ActorState = play.get("_hero")
	var body: ModelView = play.get("_body")
	var floor: FloorView = play.get("_floor")
	var camera: Camera3D = play.get("_camera")
	var tile := Vector2i(4011, 6178) if encounter else (Vector2i(2802, 2834) if guard else (
		Vector2i(4049, 6237) if talking else (Vector2i(4048, 6231) if notice
		else (Vector2i(4023, 6194) if effect else Vector2i(4045, 6226)))))
	var step := Vector2i(3, 0) if (talking or guard) else (Vector2i.DOWN if notice else Vector2i.RIGHT)
	var start := Movement.cell_center(tile + (Vector2i(2, 0) if mode in ["combat", "incoming", "arrow", "pursuit"] else step))
	if encounter:
		allow_frames(32000)
		hero.support_ref = 341830
		hero.support_layer = 1
		session._armalion_triggers.replace_state(1202, 2)
	if effect: session.native_source_context["armalion_quest_flags"] = {1: 7}
	hero.native_movement.bind_native_position(start, hero.facing)
	hero.cell = Movement.world_to_cell(start)
	session._stamp_native_cell(hero)
	body.transform = ActorModel.live_transform(play.get("_source"), hero)
	camera.position = body.position + (play.get("_camera_offset") as Vector3)
	root.add_child(play)
	await process_frame
	await process_frame
	while not floor.is_settled(): await process_frame
	var mark := Vector3((tile.x - tile.y) * 24, -(tile.x + tile.y + 1) * 12, 0.0)
	if talking or guard or encounter:
		var actors: Dictionary = play.get("_actors")
		var npc: ModelView = actors.get(actor_id)
		if not expect(npc != null and session.registry.get_actor(actor_id).native_runtime["dialogue"] == (43 if encounter else (53 if guard else 45)),
				"the selected original NPC is visible with its authored dialogue"):
			finish(); return
		var mesh := npc.get_node("Skeleton/Mesh") as MeshInstance3D
		mark = mesh.global_transform * mesh.get_aabb().get_center()
	var click := InputEventMouseButton.new()
	click.position = camera.unproject_position(mark)
	if talking or guard or encounter:
		var picked: int = play._pick_armalion_actor(click.position)
		if not expect(picked == actor_id, "the actual NPC rectangle at %s selected %d" % [click.position, picked]):
			finish(); return
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	Input.parse_input_event(click)
	var release := click.duplicate() as InputEventMouseButton
	release.pressed = false
	Input.parse_input_event(release)
	if notice:
		await _notice_crossing(play, picture, tile)
		return
	if guard:
		await _guard_dialogue(play, picture)
		return
	if encounter:
		await _inn_encounter(play, picture, mode)
		return
	var player: AudioStreamPlayer
	for _i in 120:
		await physics_frame
		for node: Node in play.get_children():
			if node is AudioStreamPlayer and node.playing: player = node; break
		if player != null: break
	var locale := "DE" if session._armalion_source.variant == "de" else "US"
	var bus := PlayerSettings.SFX_BUS if effect else PlayerSettings.VOICE_BUS
	var key := "SPEECH_YELL_AIIAAAH.MP3" if effect else "%s_INHABITANTS_%s.MP3" % [locale, "01_1" if talking else "11_2"]
	if talking:
		var npc := session.registry.get_actor(18)
		expect(hero.native_movement.world_position != start and hero.native_runtime["occupancy_cell"] != tile \
				and session._armalion_close_for_talk(hero, npc) and hero.native_target_id == 0
				and session._armalion_triggers.state(134) == 0,
				"farmer approach ended at %s, target %d, close=%s route=%s" % [
					hero.native_runtime["occupancy_cell"], hero.native_target_id,
					session._armalion_close_for_talk(hero, npc), session._armalion_route])
	else:
		expect(hero.native_runtime["occupancy_cell"] == tile and session._armalion_triggers.state(135 if effect else 134) == 1,
			"ordinary movement enters the original placed cue tile")
	expect(player != null and player.playing and player.bus == bus and player.stream.resource_name == key,
		"ordinary viewport input starts the original named cue on its correct bus")
	await RenderingServer.frame_post_draw
	expect(root.get_texture().get_image().save_png(picture) == OK, "capture arrival on the original cue tile")
	if player != null and player.playing: await player.finished
	play.queue_free()
	await process_frame
	await process_frame
	finish()


func _notice_crossing(play: Node3D, picture: String, tile: Vector2i) -> void:
	var session: GameSession = play.get("_session")
	var hero: ActorState = play.get("_hero")
	var slots: Array[Label] = play.get("_notice_slots")
	for _i in 120:
		await physics_frame
		if is_instance_valid(slots[0]): break
	var notice: Label = slots[0]
	if not expect(is_instance_valid(notice)
			and hero.native_runtime["occupancy_cell"] == tile and session._armalion_triggers.state(136) == 33
			and notice.text == "I wonder what these strange symbols stand for."
			and is_equal_approx(notice.get_global_rect().get_center().x, root.get_visible_rect().size.x * 0.5)
			and notice.position.y == 0 and notice.mouse_filter == Control.MOUSE_FILTER_IGNORE,
			"notice for %s: arrived %s, state %d, presentation %s" % [tile, hero.native_runtime["occupancy_cell"],
				session._armalion_triggers.state(136), [notice.text, notice.get_global_rect()] if is_instance_valid(notice) else "no message"]):
		finish(); return
	await RenderingServer.frame_post_draw
	expect(root.get_texture().get_image().save_png(picture) == OK, "capture the original narrative message")
	await create_timer(4.7).timeout
	expect(is_instance_valid(notice), "the native five-second message does not expire early")
	await create_timer(0.5).timeout
	expect(not is_instance_valid(notice), "the original message lifetime ends without another input")
	finish()


func _guard_dialogue(play: Node3D, picture: String) -> void:
	const Checkpoint := preload("res://world/armalion_checkpoint.gd")
	var session: GameSession = play.get("_session")
	var state: Dictionary
	for _i in 120:
		await physics_frame
		state = session.native_source_context.get("armalion_dialogue", {})
		if not state.is_empty(): break
	if not expect(state.get("rows") == [3074, 1025] and state.get("choices") == {1: 1026}
			and session.native_source_context["armalion_facing_rng_state"] == 1924036713,
			"the original guard pauses with the selected CRT line and its original Continue action (%s)" % state):
		finish(); return
	var pane: VBoxContainer = play.get("_dialogue_lines")
	var choice := pane.get_child(pane.get_child_count() - 1) as Button
	if not expect(choice != null and choice.text == "<Continue>" and choice.has_focus(),
			"the rendered original choice is keyboard focusable"): finish(); return
	expect(not session.choose_armalion_dialogue(2) and session.native_source_context["armalion_dialogue"] == state,
		"reject an answer absent from the original script without consuming state")
	var snap := JSON.parse_string(JSON.stringify(Checkpoint.capture(session), "", true, true)) as Dictionary
	var restored := Checkpoint.restore(session._armalion_source, snap)
	if not expect(restored.has("session"), str(restored.get("error", "cold original wait"))):
		finish(); return
	var cold: GameSession = restored["session"]
	expect(cold.choose_armalion_dialogue(1) and not cold.choose_armalion_dialogue(1)
		and cold.native_source_context["armalion_facing_rng_state"] == 1924036713,
		"cold Continue consumes the wait once without repeating the original draw")
	await RenderingServer.frame_post_draw
	expect(root.get_texture().get_image().save_png(picture) == OK, "capture the interactive guard dialogue")
	var click := InputEventMouseButton.new()
	click.position = choice.get_global_rect().get_center()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	Input.parse_input_event(click)
	var release := click.duplicate() as InputEventMouseButton
	release.pressed = false
	Input.parse_input_event(release)
	await process_frame
	var overlay: CanvasLayer = play.get("_dialogue_layer")
	expect(not overlay.visible and session.native_source_context == cold.native_source_context \
		and session.registry.get_actor(session.player_id).native_movement.world_position \
			== cold.registry.get_actor(cold.player_id).native_movement.world_position,
		"clicking Continue closes the original viewport dialogue and equals cold execution")
	finish()


func _inn_encounter(play: Node3D, picture: String, mode: String) -> void:
	var session: GameSession = play.get("_session")
	for _i in 120:
		await physics_frame
		if session.native_source_context.has("armalion_dialogue"): break
	var panel: VBoxContainer = play.get("_dialogue_lines")
	if not expect(panel != null, "clicking the inn landlord opens his original question"):
		finish(); return
	for page in 5:
		var choice := root.gui_get_focus_owner() as Button
		if not expect(choice != null and choice.get_parent() == panel, "the original authored choice is focused"):
			finish(); return
		var point := choice.get_global_rect().get_center()
		if not expect(root.get_visible_rect().has_point(point), "response %d is outside the viewport at %s" % [page, point]):
			finish(); return
		var accept := InputEventAction.new()
		accept.action = &"ui_accept"
		accept.pressed = true
		Input.parse_input_event(accept)
		await process_frame
		var release := accept.duplicate() as InputEventAction
		release.pressed = false
		Input.parse_input_event(release)
		await process_frame
		await process_frame
	var models: Dictionary = play.get("_actors")
	var effect_layer: CanvasLayer = play.get("_placement_layer")
	var music: AudioStreamPlayer = play.get("_music")
	if not expect(models.has(32) and models.has(33) and models.has(34) and effect_layer != null \
			and effect_layer.get_child_count() == 3 and music != null and music.playing \
			and music.bus == PlayerSettings.MUSIC_BUS and music.stream.resource_name == "MUSIC_ARMADIEVERWANDLUNG.MP3",
			"last choice: actors %d, models %s, effects %d, music %s, wait %s" % [session.registry.count(), models.keys(),
				effect_layer.get_child_count() if effect_layer != null else -1,
				[music.playing, music.stream.resource_name] if music != null else [],
				session.native_source_context.get("armalion_dialogue", {}).get("suspended", {})]):
		finish(); return
	var texture: Texture2D = play.get("_placement_texture")
	expect(texture.get_image().get_pixel(0, 0).a == 0.0, "the original spark transmits the background outside the visible particle")
	await RenderingServer.frame_post_draw
	expect(root.get_texture().get_image().save_png(picture) == OK, "capture the original inn encounter and particle burst")
	if mode == "arrow":
		await _inn_arrows(play, picture.get_basename() + "-flight.png")
	elif mode == "pursuit":
		await _inn_pursuit(play, picture.get_basename() + "-pursuit.png")
	else:
		await create_timer(3.2).timeout
		expect(effect_layer.get_child_count() == 0 and models.has(32), "transient placement effects retire without removing the live cohort")
		if mode == "combat":
			await _inn_ordinary_melee(play, picture.get_basename() + "-strike.png")
		elif mode == "incoming":
			await _inn_incoming(play, picture.get_basename() + "-parry.png")
		else:
			await _inn_transform(play, picture)
	music.stop()
	for node: Node in play.get_children():
		if node is AudioStreamPlayer: node.stop()
	await create_timer(0.25).timeout
	play.queue_free()
	await process_frame
	await process_frame
	finish()


func _inn_ordinary_melee(play: Node3D, picture: String) -> void:
	var session: GameSession = play.get("_session")
	var hero: ActorState = play.get("_hero")
	var camera: Camera3D = play.get("_camera")
	var models: Dictionary = play.get("_actors")
	var enemy := session.registry.get_actor(34)
	var initial := enemy.hp
	var admitted := false
	var guarded := false
	for _try in 8:
		var model: Node3D = models.get(34)
		if model == null: break
		var mesh := model.get_node("Skeleton/Mesh") as MeshInstance3D
		var point := camera.unproject_position(mesh.global_transform * mesh.get_aabb().get_center())
		if not expect(root.get_visible_rect().has_point(point) and play._pick_armalion_actor(point) == 34,
				"the original visible enemy can be selected by its rendered rectangle"):
			return
		var click := InputEventMouseButton.new()
		click.position = point
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		Input.parse_input_event(click)
		var release := click.duplicate() as InputEventMouseButton
		release.pressed = false
		Input.parse_input_event(release)
		for _frame in 340:
			await physics_frame
			admitted = admitted or session.native_source_context.has("armalion_melee")
			if admitted and not guarded and session.native_source_context.has("armalion_melee"):
				var floor: FloorView = play.get("_floor")
				while not floor.is_settled(): await process_frame
				var defense := InputEventMouseButton.new()
				defense.position = camera.unproject_position(mesh.global_transform * mesh.get_aabb().get_center())
				defense.button_index = MOUSE_BUTTON_RIGHT
				defense.pressed = true
				Input.parse_input_event(defense)
				var end := defense.duplicate() as InputEventMouseButton
				end.pressed = false
				Input.parse_input_event(end)
				await physics_frame
				if not expect(hero.native_motion.active == 193 and enemy.hp == initial \
						and session.native_source_context.has("armalion_defense"),
						"real right-click selects the original staff defense pose without damaging the target"):
					return
				await RenderingServer.frame_post_draw
				expect(root.get_texture().get_image().save_png(picture.get_basename() + "-guard.png") == OK,
					"capture the original staff guard in the actual viewport")
				while session.native_source_context.has("armalion_defense"): await physics_frame
				guarded = true
				break
			if enemy.hp < initial and hero.native_motion.active == 138:
				await RenderingServer.frame_post_draw
				expect(root.get_texture().get_image().save_png(picture) == OK,
					"the ordinary click produces a visible original staff attack and damage")
				return
			if _frame > 5 and not session.native_source_context.has("armalion_melee") \
					and session._armalion_route.is_empty(): break
	expect(false, "ordinary viewport strike: admitted=%s active_motion=%d hp=%d→%d weapon=%s rolls=%d cells=%s→%s" % [
		admitted, hero.native_motion.active, initial, enemy.hp, session._armalion_melee_weapon(hero),
		session.native_source_context.get("armalion_weapon_roll_index", 0),
		hero.native_runtime["occupancy_cell"], enemy.native_runtime["occupancy_cell"]])


func _inn_incoming(play: Node3D, picture: String) -> void:
	var session: GameSession = play.get("_session")
	var hero := session._armalion_hero()
	var actors: Dictionary = play.get("_actors")
	var camera: Camera3D = play.get("_camera")
	var mesh := (actors[33] as ModelView).get_node("Skeleton/Mesh") as MeshInstance3D
	var point := camera.unproject_position(mesh.global_transform * mesh.get_aabb().get_center())
	if not expect(play._pick_armalion_actor(point) == 33, "the visible sword wielder is the selected hostile target"):
		return
	_click_target(point, MOUSE_BUTTON_LEFT)
	for _frame in 600:
		await physics_frame
		var active: Array = session.native_source_context.get("armalion_npc_melee", {}).get(33, [])
		if not active.is_empty() and active[3] >= 760.0 and not active[4]:
			var before := hero.hp
			var parries: Array[int] = []
			session.armalion_attack_parried.connect(func(id: int, _defender: int) -> void: parries.append(id))
			point = camera.unproject_position(mesh.global_transform * mesh.get_aabb().get_center())
			_click_target(point, MOUSE_BUTTON_RIGHT)
			for _wait in 12:
				await physics_frame
				if not parries.is_empty(): break
			if not expect(parries.has(33) and hero.hp == before and hero.native_motion.active == 193,
					"real right-click parries the original visible NPC sword contact"):
				return
			await RenderingServer.frame_post_draw
			expect(root.get_texture().get_image().save_png(picture) == OK, "capture the NPC sword parry")
			return
	expect(false, "a recently rendered original sword actor must approach its contact marker")


func _inn_arrows(play: Node3D, picture: String) -> void:
	var session: GameSession = play.get("_session")
	var hero := session._armalion_hero()
	var archer := session.registry.get_actor(34)
	var camera: Camera3D = play.get("_camera")
	# The straight ray from (4013,6178) crosses the source's surface4 furniture at (4013,6179).
	var clear_cell := Vector2i(4014, 6178)
	var ground := Vector3((clear_cell.x - clear_cell.y) * 24, -(clear_cell.x + clear_cell.y + 1) * 12, 0)
	_click_target(camera.unproject_position(ground), MOUSE_BUTTON_LEFT)
	for _walk in 100:
		if hero.native_runtime["occupancy_cell"] == clear_cell: break
		await physics_frame
	if not expect(hero.native_runtime["occupancy_cell"] == clear_cell,
			"ordinary raised-floor movement exposes the original archer's clear ray"):
		return
	var witness := false
	var initial := hero.hp
	# Moving from the blocked ray may wait through the four-second source rescan.
	for _frame in 330:
		await physics_frame
		var held: Dictionary = play.get("_nocked_arrows")
		if held.has(archer.id):
			var shaft: ModelView = held[archer.id]
			witness = shaft.get_parent().bone_name == "Bip01 R Hand" and archer.native_motion.active == 140
		var shots: Dictionary = session.native_source_context.get("armalion_flights", {})
		for serial: int in shots:
			var shot: Array = shots[serial]
			if shot[0] != archer.id or shot[1] != hero.id or shot[9] or shot[6] > 9.9: continue
			var visible: Dictionary = play.get("_flying_arrows")
			if not expect(witness and visible.has(serial) and not held.has(archer.id) and hero.hp == initial,
					"the authored archer releases its attached shaft into flight before affecting player HP"):
				return
			play.set_physics_process(false)
			var flight: ModelView = visible[serial]
			var center := Vector2i(camera.unproject_position(flight.global_position))
			var crop := Rect2i(center - Vector2i(36, 36), Vector2i(72, 72)).intersection(Rect2i(root.get_visible_rect()))
			await process_frame
			await RenderingServer.frame_post_draw
			var image := root.get_texture().get_image()
			expect(image.save_png(picture) == OK, "capture the original arrow in flight")
			flight.hide()
			await process_frame
			await RenderingServer.frame_post_draw
			var control := root.get_texture().get_image()
			flight.show()
			expect(crop.has_area() and image.get_region(crop).get_data() != control.get_region(crop).get_data(),
				"removing only the released shaft changes gameplay pixels around its world placement")
			await _cold_arrow(play, serial)
			return
	expect(false, "the visible raised inn archer must release its source arrow: cells %s→%s, draws %s flights %s" % [
		archer.native_runtime["occupancy_cell"], hero.native_runtime["occupancy_cell"],
		session.native_source_context.get("armalion_draws", {}), session.native_source_context.get("armalion_flights", {})])


func _cold_arrow(warm: Node3D, serial: int) -> void:
	const SLOT := "user://armalion-live-arrow.save"
	var issue: String = warm.save_to(SLOT)
	if not expect(issue.is_empty(), issue): return
	var cold := Play.new()
	issue = cold.start(OS.get_cmdline_user_args()[0], 3, SLOT)
	if not expect(issue.is_empty(), issue):
		cold.free()
		return
	root.add_child(cold)
	cold.set_physics_process(false)
	await process_frame
	var live: GameSession = warm.get("_session")
	var restored: GameSession = cold.get("_session")
	var before: Dictionary = live.native_source_context["armalion_flights"]
	if expect(restored.native_source_context.get("armalion_flights") == before,
			"cold restore keeps the exact released shaft: %s versus %s" % [restored.native_source_context.get("armalion_flights"), before]):
		var warm_hits: Array[Vector3i] = []
		var cold_hits: Array[Vector3i] = []
		var before_hp := live._armalion_hero().hp
		live.armalion_arrow_impact.connect(func(a: int, t: int, damage: int) -> void: warm_hits.append(Vector3i(a, t, damage)))
		restored.armalion_arrow_impact.connect(func(a: int, t: int, damage: int) -> void: cold_hits.append(Vector3i(a, t, damage)))
		for _frame in 90:
			warm._physics_process(1.0 / 60.0)
			cold._physics_process(1.0 / 60.0)
			if not live.native_source_context.get("armalion_flights", {}).has(serial): break
		expect(warm_hits.size() == 1 and warm_hits == cold_hits \
				and warm_hits[0].x == 34 and warm_hits[0].y == live.player_id \
				and warm_hits[0].z > 0 and before_hp - live._armalion_hero().hp == warm_hits[0].z \
				and live._armalion_hero().hp == restored._armalion_hero().hp,
				"the stored shot contacts the actual posed target once, with the same result after cold restore: %s versus %s" % [warm_hits, cold_hits])
		print("ARMALION_ARROW impact ", warm_hits, " cold ", cold_hits, " hero HP ", live._armalion_hero().hp)
	cold.queue_free()
	await process_frame


func _inn_pursuit(play: Node3D, picture: String) -> void:
	const Checkpoint := preload("res://world/armalion_checkpoint.gd")
	var session: GameSession = play.get("_session")
	var hero := session._armalion_hero()
	var enemy := session.registry.get_actor(33)
	var initial_cell: Vector2i = enemy.native_runtime["occupancy_cell"]
	var camera: Camera3D = play.get("_camera")
	var goal := Vector2i(4014, 6181)
	var ground := Vector3((goal.x - goal.y) * 24, -(goal.x + goal.y + 1) * 12, 0)
	_click_target(camera.unproject_position(ground), MOUSE_BUTTON_LEFT)
	var followed := false
	# Source walk speed is 50 native units/s; observation can wait for a rescan first.
	for _frame in 600:
		await physics_frame
		var chase: Array = session.native_source_context.get("armalion_pursuits", {}).get(enemy.id, [])
		var cell: Vector2i = enemy.native_runtime["occupancy_cell"]
		if not followed and cell != initial_cell and not chase.is_empty():
			if not expect(chase[0] == hero.id and enemy.native_motion.active == 65
					and not session._armalion_close_for_talk(enemy, hero, 1.5),
					"the authored sword wielder follows the actual hero on the original walk before weapon contact"):
				return
			play.set_physics_process(false)
			await RenderingServer.frame_post_draw
			expect(root.get_texture().get_image().save_png(picture) == OK, "capture the real moving raised enemy")
			var state := JSON.parse_string(JSON.stringify(Checkpoint.capture(session), "", true, true)) as Dictionary
			var recovered := Checkpoint.restore(session._armalion_source, state)
			if not expect(recovered.has("session"), str(recovered.get("error", "restore the mid-leg pursuit"))): return
			var cold: GameSession = recovered["session"]
			var cold_enemy := cold.registry.get_actor(enemy.id)
			for _tick in 12:
				session.tick_armalion_move(1.0 / 60.0)
				cold.tick_armalion_move(1.0 / 60.0)
			followed = expect(enemy.native_movement.world_position == cold_enemy.native_movement.world_position \
					and enemy.native_motion.snapshot() == cold_enemy.native_motion.snapshot(),
					"cold pursuit advances the same original occupant and walk pose")
			_pursuit_traffic(session._armalion_source, state, enemy.id)
			play.set_physics_process(true)
		var strike: Array = session.native_source_context.get("armalion_npc_melee", {}).get(enemy.id, [])
		if followed and not strike.is_empty() and strike[0] == hero.id and strike[4]:
			expect(cell != initial_cell and session._armalion_close_for_talk(enemy, hero, 1.5)
				and session.native_source_context.get("armalion_pursuits", {}).get(enemy.id, []).is_empty(),
				"the following sword reaches actual contact and consumes its weapon event once")
			return
	expect(false, "original melee pursuit did not reach contact: hero %s, enemy %s, route %s" % [
		hero.native_runtime["occupancy_cell"], enemy.native_runtime["occupancy_cell"],
		session.native_source_context.get("armalion_pursuits", {}).get(enemy.id, [])])


func _pursuit_traffic(source: RefCounted, snapshot: Dictionary, id: int) -> void:
	const Checkpoint := preload("res://world/armalion_checkpoint.gd")
	var restored := Checkpoint.restore(source, snapshot)
	if not expect(restored.has("session"), "restore a separate ordinary chase for occupied-cell control"): return
	var blocked: GameSession = restored["session"]
	var chase: Array = blocked.native_source_context["armalion_pursuits"][id]
	var enemy := blocked.registry.get_actor(id)
	var traffic := blocked.registry.get_actor(32)
	var route: PackedVector2Array = chase[2]
	var next: int = chase[3]
	if Vector2i(route[next]) == enemy.native_runtime["occupancy_cell"]: next += 1
	if not expect(next < route.size(), "the observed source chase still has an unvisited waypoint"): return
	var cell := Vector2i(route[next])
	var point := Movement.cell_center(cell)
	blocked.native_source_context["armalion_pursuits"].erase(traffic.id)
	blocked.native_source_context.get("armalion_npc_melee", {}).erase(traffic.id)
	traffic.native_movement.bind_native_position(point, traffic.facing)
	traffic.cell = Movement.world_to_cell(point)
	blocked._stamp_native_cell(traffic)
	for _tick in 160:
		blocked.tick_armalion_move(1.0 / 60.0)
		if not expect(enemy.native_runtime["occupancy_cell"] != cell,
				"the pursuer must not commit the waypoint while another live actor owns it"):
			return
		var active: Array = blocked.native_source_context.get("armalion_pursuits", {}).get(id, [])
		if active.is_empty() or active[2] != route: return
	expect(false, "the live occupant must force the original pursuit to change or drop its route")


func _click_target(point: Vector2, button: MouseButton) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.button_index = button
	event.pressed = true
	Input.parse_input_event(event)
	var release := event.duplicate() as InputEventMouseButton
	release.pressed = false
	Input.parse_input_event(release)


func _inn_transform(play: Node3D, picture: String) -> void:
	var session: GameSession = play.get("_session")
	var models: Dictionary = play.get("_actors")
	var before := (models[17] as Node).get_instance_id()
	var camera: Camera3D = play.get("_camera")
	var follow := camera.position
	# Feed resolved lethal states; this is not ordinary combat evidence.
	for id in [32, 33, 34]:
		session.registry.get_actor(id).hp = 0
		session.tick_armalion_move(1.0 / 60.0)
	expect(Vector2(camera.position.x, camera.position.y) == Vector2(-52010.5, -122347.5)
		and not models.has(32), "registered lethals switch to the authored camera and retire dead models")
	session.tick_armalion_move(10.01)
	var transformed: Node = models.get(17)
	expect(transformed != null and transformed.get_instance_id() != before \
		and session.registry.get_actor(17).native_type == 22
		and session.native_source_context["armalion_scene"]["locked"],
		"the viewport swaps the original actor model at the ten-second callback")
	await RenderingServer.frame_post_draw
	expect(root.get_texture().get_image().save_png(picture.get_basename() + "-transformed.png") == OK,
		"capture the timed transformation under its authored camera")
	session.tick_armalion_move(3.0)
	expect(camera.position.is_equal_approx(follow)
		and not session.native_source_context["armalion_scene"]["locked"],
		"the thirteen-second callback returns the camera and controls to the player")
