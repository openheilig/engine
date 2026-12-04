extends "res://checks/check.gd"

const NativeProjection := preload("res://view/native_actor_shadow.gd")

func _init() -> void:
	super()
	allow_frames(40000)
	_exercise.call_deferred()


func _exercise() -> void:
	var install := Sacred.find_install()
	if not expect(not install.is_empty(), "the owned Gold source must be mounted"):
		finish(); return
	var vm := ScriptVM.new()
	var ancaria := FileAccess.get_file_as_bytes(Sacred.Pak.resolve(install.path_join("bin/type_npc_seraphim/funkcode.bin")))
	var underworld := FileAccess.get_file_as_bytes(Sacred.Pak.resolve(install.path_join("bin/addon/type_npc_zwerg/funkcode.bin")))
	for fixture: Array in [
			[ancaria, 161588, "res:ENDGEGNER_10252_A", "pos_TrigArea_Eck1_10252", 26],
			[ancaria, 195079, "res:19554", "pos_Hoehle9521", 1],
			[underworld, 15177, "res:19554", "pos_Hoehle9521", 1],
			[underworld, 94376, "res:ENDGEGNER1", Vector3i(352, 1725, 0), 26]]:
		var code: PackedByteArray = fixture[0]
		var offset: int = fixture[1]
		if not expect(offset + 4 <= code.size(), "the actual positioned attack record must be mounted"): continue
		var result := vm.decode(code, offset, code.decode_u16(offset + 2))
		if not expect(result.size() == 1 and result[0]["op"] == ScriptVM.OP_ATTACK,
				"the original positioned record retains opcode92 at %d" % offset): continue
		var args: Array = result[0]["args"]
		expect(ScriptVM.positioned_attack(args) == {"handle": fixture[2], "point": fixture[3], "art": fixture[4]},
			"the actual caster, separate destination and native spell ID survive decoding at %d" % offset)
		var invalid := args.duplicate(true)
		invalid[1] = [1, "HERO"]
		expect(ScriptVM.positioned_attack(invalid).is_empty(), "a creature referent cannot be accepted as a point")
	await _mounted_caster_packets(install)
	finish()


func _mounted_caster_packets(install: String) -> void:
	var manifest := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(manifest).is_empty(), manifest.error_text()): return
	seed(823)
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	var tree := install.path_join("bin/type_npc_seraphim")
	var cast := session.quest_log
	cast.bind_runtime(session)
	session._source_bootstrap = Sacred.Startcode.new(tree)
	var dialogue := preload("res://world/dialogue.gd").new(tree, cast,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	session.dialogue_runtime = dialogue
	var issue: String = preload("res://checks/native_item_fixture.gd").bind(session)
	if not expect(issue.is_empty() and dialogue.bootstrap(session._source_bootstrap),
			"the packet test requires the original world and bootstrap: " + issue): return
	cast.source_live_births = true
	for fixture: Array in [[195960, 195079, "res:19554", 202, Vector2i(-1264, -632), 1],
			[161443, 161588, "res:ENDGEGNER_10252_A", 691, Vector2i(2074, 883), 26]]:
		var cast_offset: int = fixture[1]
		var caller := dialogue.vm.decode(dialogue.code, cast_offset, dialogue.code.decode_u16(cast_offset + 2))
		var args: Array = caller[0]["args"]
		expect(cast.positioned_source_packet(args).is_empty(), "an authored handle is not a live caster before birth")
		var spawn_offset: int = fixture[0]
		var births := dialogue.vm.decode(dialogue.code, spawn_offset, dialogue.code.decode_u16(spawn_offset + 2))
		var admission := dialogue.vm.prepare_records(births, cast)
		if not expect(admission["ok"] and dialogue.vm.run_prepared(admission["records"], cast),
				"the source actor declaration must publish: " + cast.fill_error): return
		var actor := session.registry.get_actor(cast.entry(fixture[2])["actor_id"])
		var before := actor.native_movement.world_position
		var target: Vector2i = fixture[4]
		var raw := Vector2i(int((target.x + 0.5) * 53.66563), int((target.y + 0.5) * 53.66563))
		expect(actor.native_type == fixture[3] and cast.positioned_source_packet(args) == {
				"caster_id": actor.id, "caster_ref": actor.native_reference, "art": fixture[5], "raw": raw, "layer": 0}
				and actor.native_movement.world_position == before,
				"the mounted packet keeps the real authored caster and signed native destination without teleporting")
		expect(session.positioned_source_rank(actor, fixture[5]) == (1 if fixture[5] == 1 else 9),
			"level41 uses rank9; linked level1 Mirko truncates the mounted 1.4 boss coefficient")
		var initial := session.snapshot()
		if fixture[5] == 1:
			await _active_teleport(session, dialogue.vm, caller, actor, raw.abs())
			var reset := session.restore(initial)
			if not expect(reset.is_empty(), "restore the attached caster before testing detached transport: " + reset): return
			actor = session.registry.get_actor(actor.id)
			_signed_talk_teleport(session, actor)
			reset = session.restore(initial)
			if not expect(reset.is_empty(), "restore original state after the throne transfer: " + reset): return
			actor = session.registry.get_actor(actor.id)
		else:
			await _active_meteor(session, dialogue.vm, caller, actor, raw)
			var reset_cast := session.restore(initial)
			if not expect(reset_cast.is_empty(), "restore the attached boss before testing the ray: " + reset_cast): return
			actor = session.registry.get_actor(actor.id)
			_positive_teleport(session, dialogue.vm, caller, actor)
			var reset := session.restore(initial)
			if not expect(reset.is_empty(), "restore the original boss before testing detached Meteor: " + reset): return
			actor = session.registry.get_actor(actor.id)
		var actor_sector := Movement.native_cell(before) / Sacred.SECT
		session._set_authored_sector_listeners(actor_sector, false)
		initial = session.snapshot()
		var prepared := dialogue.vm.prepare_records(caller, cast)
		if fixture[5] == 1:
			var destination := Movement.native_cell(raw.abs())
			expect(prepared["ok"] and session.snapshot() == initial \
					and dialogue.vm.run_prepared(prepared["records"], cast) \
					and actor.native_movement.world_position == Movement.cell_center(destination) \
					and actor.native_runtime["occupancy_cell"] == destination \
					and session.authored_listener8(actor) == 0,
				"detached Mirko takes original signed Teleport destination %s without changing reference" % destination)
		else:
			expect(not prepared["ok"] and session.snapshot() == initial,
				"detaching a Meteor caster never turns a spell into immediate transport")


func _active_meteor(session: GameSession, vm: ScriptVM, caller: Array, actor: ActorState, center: Vector2i) -> void:
	const Meteor := GameSession.PositionedMeteor
	var hero := session.registry.get_actor(session.player_id)
	# Opening dialogue otherwise leaves the hero in primary10/secondary7,
	# which is deliberately immune to native event5.
	session.take_dialogue_request()
	session._end_talk_control(hero)
	session._sync_talk_action()
	hero.native_movement.bind_native_position(center, hero.facing)
	hero.cell = Movement.world_to_cell(center)
	hero.support_ref = 0
	hero.support_layer = 0
	session._stamp_native_cell(hero)
	session.game_active = true
	var start_hp := hero.hp
	var actor_id := actor.id
	var initial := session.snapshot()
	var first := session.native_next_reference
	var prepared := vm.prepare_records(caller, session.quest_log)
	if not expect(prepared["ok"] and session.snapshot() == initial
			and vm.run_prepared(prepared["records"], session.quest_log)
			and actor.native_movement.state252 == 6 and actor.native_runtime["secondary"] == 4
			and session.native_next_reference == first + 20, "signed Meteor reserves its native cast references: " + session.quest_log.fill_error):
		return
	var casting := JSON.parse_string(JSON.stringify(session.snapshot())) as Dictionary
	var admitted := session.restore(casting)
	if not expect(admitted.is_empty(), "cold Meteor wind-up keeps the actual cast control: " + admitted): return
	actor = session.registry.get_actor(actor_id)
	hero = session.registry.get_actor(session.player_id)
	session.sim.tick_once(session.registry, hero.cell, 1.0 / 60.0)
	var flights: Array = session.native_source_context.get(Meteor.FLIGHTS, [])
	var sounds: Array[Dictionary] = []
	session.meteor_fall.connect(func(reference: int, sample: int, gain: float, raw: Vector2i) -> void:
		sounds.append({"reference": reference, "sample": sample, "gain": gain, "point": raw}))
	if not expect(flights.size() == 7 and not actor.native_runtime.has(Meteor.ACTION)
			and hero.hp == start_hp, "the long retained idle releases seven delayed Meteor drops without early damage"):
		return
	# The impact control observes only the drops, not ordinary boss pursuit
	# or weapon swings after Meteor released.
	session.sim.actor_admission = func(id: int) -> bool: return id != actor_id
	for i in flights.size():
		var drop: Dictionary = flights[i]
		expect(drop.id == first + i and drop.source_ref == actor.native_reference and drop.phase == 0 \
			and (drop.point - center).abs().x <= 120 and (drop.point - center).abs().y <= 120,
			"each original Meteor has independent scatter, activation, and identity")
	for i in 31:
		session.sim.tick_once(session.registry, hero.cell, 1.0 / 60.0)
	expect(hero.hp == start_hp and flights.any(func(drop: Dictionary) -> bool: return drop.phase == 1),
			"at least one rock is in flight, but no rock can hit before its native ground crossing")
	var fall := {}
	for drop: Dictionary in flights:
		if drop.phase == 1 and (fall.is_empty() or drop.offset.y < fall.offset.y):
			fall = drop.duplicate()
	var during := sounds.size()
	var airborne := JSON.parse_string(JSON.stringify(session.snapshot())) as Dictionary
	for i in 60:
		session.sim.tick_once(session.registry, hero.cell, 1.0 / 60.0)
	var warm_hp := hero.hp
	var warm_drops: Array = session.native_source_context[Meteor.FLIGHTS]
	var expected_sounds := sounds.slice(during)
	var first_cue: Dictionary = sounds.front() if not sounds.is_empty() else {}
	var cue_refs := {}
	for cue: Dictionary in sounds: cue_refs[cue.reference] = true
	expect(sounds.size() == 7 and cue_refs.size() == 7 and sounds.all(func(sound: Dictionary) -> bool:
		return sound.sample in [2024, 2025] and sound.gain >= 0.4 and sound.gain < 0.601),
		"each original activation emits a single owned positional cue")
	sounds.clear()
	var warm_draw: int = session.ambient.rng_state
	var cold := session.restore(airborne)
	if not expect(cold.is_empty(), "restore seven independent Meteor drops in flight: " + cold): return
	hero = session.registry.get_actor(session.player_id)
	session.sim.actor_admission = func(id: int) -> bool: return id != actor_id
	for i in 60:
		session.sim.tick_once(session.registry, hero.cell, 1.0 / 60.0)
	expect(sounds == expected_sounds, "cold restore does not replay the sounds of rocks already falling")
	expect(hero.hp == warm_hp and hero.hp < start_hp and session.ambient.rng_state == warm_draw \
		and session.native_source_context[Meteor.FLIGHTS] == warm_drops \
		and warm_drops.all(func(drop: Dictionary) -> bool: return drop.phase >= 2),
		"the authored boss's impact changes hero life only once per rock, with identical cold damage and draws (%d → %d → %d), %s" \
			% [start_hp, warm_hp, hero.hp, session.error])
	print("meteor impact HP ", start_hp, " → ", warm_hp, " → ", hero.hp)
	var output := OS.get_environment("CHECK_OUTPUT_ROOT")
	if DisplayServer.get_name() != "headless" and not output.is_empty():
		await _capture_meteor(session, fall, session.native_source_context[Meteor.FLIGHTS][0], first_cue, output)


func _capture_meteor(session: GameSession, falling: Dictionary, crater: Dictionary, cue: Dictionary, output: String) -> void:
	const Renderer := preload("res://view/native_meteor_view.gd")
	var pak := Sacred.Pak.new(session.install.path_join("pak/texture.pak"))
	var models := Sacred.Models.new(Sacred.Pak.new(session.install.path_join("pak/models.pak")))
	var tiles := Sacred.Tiles.new(session.install.path_join("pak/tiles.pak"))
	var world := Sacred.World.new(session.install.path_join("world"))
	var camera := IsoCamera.new()
	var view := SectorView.new()
	var interior := session.sim.interior
	view.setup(camera, pak, tiles, world, interior._statics, null, session.native_items(),
		{"objects": false, "interior": interior})
	view.set_settle_mode(true)
	root.add_child(camera)
	camera.set_zoom_index(1)
	root.add_child(view)
	var renderer := Renderer.new()
	var height := func(raw: Vector2i, support: int) -> float:
		return NativeProjection.support_height_native(raw, interior.cell_data(Movement.native_cell(raw), support), 0, 0)
	var projection := NativeProjection.model_to_port()
	var to_port := func(point: Vector3) -> Vector3: return projection * point
	if not cue.is_empty(): _play_meteor_cue(session, camera, cue)
	for drop: Dictionary in [falling, crater]:
		if not expect(not drop.is_empty(), "capture requires a real falling or landed drop"): break
		camera.follow_world(drop.point)
		for _frame in 180:
			view.stream(0.0)
			await process_frame
			if view.is_settled() and not view.native_corpse_fx_target().has("error"): break
		var issue := renderer.sync(view, [drop], models, pak, height, to_port)
		if not expect(issue.is_empty() and view.is_settled() and not view.native_corpse_fx_target().has("error"),
				"kind823 has a mounted GRN/crater and actual floor owner: " + issue): break
		var name := "rock" if drop.phase == 1 else "crater"
		var key := "meteor:%d" % drop.id
		var receipt: Dictionary = view._floor_view._native_corpse_fx.get(key, {})
		expect(not receipt.get("phases", []).is_empty(), "the real %s occupies an admitted native floor slot" % name)
		if drop.phase <= 2:
			expect(view._scene_native_corpse_fx.has(key + ":light") and drop.smoke.size() > GameSession.PositionedMeteor.Drop.Smoke.HEADER,
				"the %s retains its actual smoke lanes and native additive floor insertion" % name)
		await process_frame
		await RenderingServer.frame_post_draw
		var visible := root.get_texture().get_image()
		var removed := renderer.sync(view, [], models, pak, height, to_port)
		expect(removed.is_empty() and not view._scene_native_corpse_fx.has(key), "removing the world drop retires the %s" % name)
		await process_frame
		await RenderingServer.frame_post_draw
		var control := root.get_texture().get_image()
		var center := Vector2i(root.get_visible_rect().size * 0.5)
		var area := Rect2i(center - Vector2i(200, 250), Vector2i(400, 480))
		expect(visible.get_region(area).get_data() != control.get_region(area).get_data(),
			"the original %s geometry changes the rendered pixels" % name)
		expect(visible.save_png(output.path_join("meteor-" + name + ".png")) == OK
			and control.save_png(output.path_join("meteor-no-" + name + ".png")) == OK, "retain %s and control frames" % name)
	view.queue_free()
	camera.queue_free()
	await process_frame


func _play_meteor_cue(session: GameSession, camera: IsoCamera, cue: Dictionary) -> void:
	var audio := preload("res://view/native_corpse_audio.gd").new()
	root.add_child(audio)
	camera.follow_world(cue.point)
	camera.make_current()
	var cfg := Sacred.SettingsCfg.new(session.install.path_join("settings.cfg"))
	cfg.values["SOUND"] = "1"
	cfg.values["SOUNDQUALITY"] = "1"
	var listener := func() -> Dictionary:
		return {"ok": true, "camera_raw": cue.point, "source_zoom": camera.zoom_scale(), "camera": camera}
	var emitter := func(reference: int) -> Dictionary:
		for drop: Dictionary in session.native_source_context[GameSession.PositionedMeteor.FLIGHTS]:
			if drop.id == reference:
				return {"ok": true, "present": true, "reference": reference, "raw_position": drop.point}
		return {"ok": true, "present": false, "reference": reference}
	var bound := audio.configure(Sacred.Pak.new(session.install.path_join("pak/sound.pak")), cfg, listener, emitter)
	if expect(bound.get("ok", false), "native Meteor playback owner binds to the actual launch: " + str(bound)):
		var played := audio.play({"type": 823, "effect_reference": cue.reference, "raw_position": cue.point},
			{"sound": cue.sample, "volume": cue.gain, "parameter": 0.5})
		expect(played.get("playing", false) and played.get("sound") == cue.sample \
			and played.get("duration", 0.0) > 0.0, "one actual mounted Meteor sample starts with the Dummy device: " + str(played))
		print("meteor cue ", played.get("sound"), " ", played.get("duration"), "s")
	audio.dispose()
	audio.queue_free()


func _active_teleport(session: GameSession, vm: ScriptVM, caller: Array, actor: ActorState, goal: Vector2i) -> void:
	var cast := session.quest_log
	var initial := actor.native_movement.world_position
	var original := session.snapshot()
	var prepared := vm.prepare_records(caller, cast)
	if not expect(prepared["ok"] and session.snapshot() == original
			and vm.run_prepared(prepared["records"], cast)
			and actor.native_movement.state252 == 6 and actor.native_runtime["secondary"] == 4
			and actor.native_movement.world_position == initial,
			"attached Mirko enters the original cast action without taking the instant branch"): return
	var id := actor.id
	session.game_active = true
	var focus := actor.cell
	session.sim.tick_once(session.registry, focus, 1.0 / 60.0)
	var action: Dictionary = actor.native_runtime.get(GameSession.PositionedTeleport.ACTION, {})
	if not expect(action.get("control") == 0 and not action.get("phase", []).is_empty()
			and actor.native_movement.world_position == initial,
			"the original missing cast descriptor retains idle and starts the clocked source emitter"): return
	for _tick in 30:
		session.sim.tick_once(session.registry, focus, 1.0 / 60.0)
	if not expect(actor.native_movement.world_position == initial,
			"attached Teleport cannot relocate during the emitter expansion"): return
	var halfway := JSON.parse_string(JSON.stringify(session.snapshot())) as Dictionary
	var result := session.restore(halfway)
	if not expect(result.is_empty(), "restore the original live emitter before it transfers: " + result): return
	actor = session.registry.get_actor(id)
	for _tick in 240:
		session.sim.tick_once(session.registry, focus, 1.0 / 60.0)
		if actor.native_movement.world_position != initial: break
	expect(actor.native_movement.world_position == goal \
			and actor.native_runtime["occupancy_cell"] == Movement.native_cell(goal),
			"the restored original emitter, not script admission, commits the signed target")
	var output := OS.get_environment("CHECK_OUTPUT_ROOT")
	if DisplayServer.get_name() != "headless" and not output.is_empty():
		await _capture_teleport(session, actor, output)


func _signed_talk_teleport(session: GameSession, actor: ActorState) -> void:
	const Teleport := GameSession.PositionedTeleport
	const THRONE := Vector2i(2319, 1941)
	var focus := actor.cell
	var source := actor.native_movement.world_position
	session._begin_talk_control(actor)
	var refused := session.snapshot()
	expect(not Teleport.begin(session, actor, {"raw": Vector2i(-999999, -999999), "layer": 0}, false)
			and session.snapshot() == refused, "a signed destination with no mounted cell cannot interrupt talk")
	expect(not session.sim.walk.is_open_at_support(THRONE.x, THRONE.y, 0, 0),
			"the owned throne parent is not walkable from layer zero")
	var packet := {"raw": Vector2i(-124477, -104191), "layer": 0}
	if not expect(Teleport.begin(session, actor, packet, false) and session.snapshot() == refused,
			"signed event261 can preflight an actual throne insertion while the NPC is talking"): return
	if not expect(Teleport.begin(session, actor, packet, true)
			and actor.native_movement.world_position == source and actor.native_runtime["secondary"] == 4,
			"the accepted spell replaces talk but does not insert immediately"): return
	for _tick in 240:
		session.sim.tick_once(session.registry, focus, 1.0 / 60.0)
		if actor.native_movement.world_position != source: break
	expect(actor.native_movement.world_position == Vector2i(124477, 104191)
			and actor.native_runtime["occupancy_cell"] == THRONE
			and actor.support_ref == 519840 and actor.support_layer == 0,
			"the source emitter inserts exactly at the authored throne and retains the first child relation")
	var landed := session.snapshot()
	var id := actor.id
	var reason := session.restore(JSON.parse_string(JSON.stringify(landed)))
	if not expect(reason.is_empty() and session.registry.get_actor(id).support_ref == 519840,
			"the landed child relation survives cold restore without changing the layer byte: " + reason): return
	var valid := session.snapshot()
	var forged := landed.duplicate(true)
	for row: Dictionary in forged["actors"]:
		if row["id"] == id:
			row["support_ref"] = 519839 # A real parent, but not the owned child.
			var runtime: Dictionary = ActorState.decode_source_data(row["native_source"]["runtime"])
			runtime["occupancy_support"] = 519839
			row["native_source"]["runtime"] = var_to_bytes(runtime).hex_encode()
			break
	expect(not session.restore(JSON.parse_string(JSON.stringify(forged))).is_empty() and session.snapshot() == valid,
			"a forged relation refuses before replacing the admitted world")


func _capture_teleport(session: GameSession, actor: ActorState, output: String) -> void:
	const Renderer := preload("res://view/native_teleport_view.gd")
	var pak := Sacred.Pak.new(session.install.path_join("pak/texture.pak"))
	var tiles := Sacred.Tiles.new(session.install.path_join("pak/tiles.pak"))
	var world := Sacred.World.new(session.install.path_join("world"))
	var camera := IsoCamera.new()
	var view := SectorView.new()
	var interior := session.sim.interior
	view.setup(camera, pak, tiles, world, interior._statics, null, session.native_items(),
		{"objects": false, "interior": interior})
	view.set_settle_mode(true)
	root.add_child(camera)
	camera.set_zoom_index(1)
	root.add_child(view)
	var renderer := Renderer.new()
	var height := func(raw: Vector2i, support: int) -> float:
		return NativeProjection.support_height_native(raw, interior.cell_data(Movement.native_cell(raw), support), 0, 0)
	var projection := NativeProjection.model_to_port()
	var to_port := func(point: Vector3) -> Vector3: return projection * point
	var spell: Dictionary = actor.native_runtime[GameSession.PositionedTeleport.ACTION]
	for endpoint: String in ["source", "target"]:
		camera.follow_world(spell[endpoint])
		for _frame in 180:
			view.stream(0.0)
			await process_frame
			if view.is_settled() and not view.native_corpse_fx_target().has("error"): break
		var issue := renderer.sync(view, session.registry, pak, height, to_port)
		if not expect(issue.is_empty() and view.is_settled() and not view.native_corpse_fx_target().has("error"),
				"owned Teleport painter floor: " + issue): break
		await process_frame
		await RenderingServer.frame_post_draw
		var visible := root.get_texture().get_image()
		var key := "teleport:%d:%d" % [actor.native_reference, Renderer.ENDPOINTS[endpoint]]
		var receipt: Dictionary = view._floor_view._native_corpse_fx.get(key, {})
		print("teleport endpoint ", endpoint, " flags=", session.native_items().draw_flags(Renderer.ENDPOINTS[endpoint]),
			" phases=", receipt.get("phases"), " phase=", spell["phase"], " camera=", camera.position)
		view.remove_native_corpse_fx(key)
		await process_frame
		await RenderingServer.frame_post_draw
		var control := root.get_texture().get_image()
		var center := Vector2i(root.get_visible_rect().size * 0.5)
		var area := Rect2i(center - Vector2i(140, 140), Vector2i(280, 280))
		expect(visible.save_png(output.path_join("teleport-" + endpoint + ".png")) == OK, "retain Teleport " + endpoint)
		expect(control.save_png(output.path_join("control-" + endpoint + ".png")) == OK, "retain the no-endpoint control")
		expect(visible.get_region(area).get_data() != control.get_region(area).get_data(),
			"removing only the original %s endpoint removes its visible spark pixels" % endpoint)
	var refreshed := renderer.sync(view, session.registry, pak, height, to_port)
	var source_id := "teleport:%d:774" % actor.native_reference
	var target_id := "teleport:%d:775" % actor.native_reference
	if expect(refreshed.is_empty() and view._scene_native_corpse_fx.has(source_id)
			and view._scene_native_corpse_fx.has(target_id), "both world endpoint commands have live owners"):
		for _tick in 360:
			session.sim.tick_once(session.registry, actor.cell, 1.0 / 60.0)
			if not actor.native_runtime.has(GameSession.PositionedTeleport.ACTION): break
		var issue := renderer.sync(view, session.registry, pak, height, to_port)
		expect(issue.is_empty() and not view._scene_native_corpse_fx.has(source_id)
				and not view._scene_native_corpse_fx.has(target_id) and session.registry.get_actor(actor.id) == actor,
				"the source emitter retires both visuals without retiring the actual teleported actor")
	view.queue_free()
	camera.queue_free()
	await process_frame


func _positive_teleport(session: GameSession, vm: ScriptVM, caller: Array, actor: ActorState) -> void:
	var raw := Movement.cell_center(Vector2i(3202, 2510))
	actor.native_movement.bind_native_position(raw, actor.facing)
	actor.cell = Movement.world_to_cell(raw)
	session._stamp_native_cell(actor)
	# Controlled input to the same authored caster, across actual Gold water.
	var across := caller.duplicate(true)
	across[0]["args"][1] = [4, Vector3i(3202, 2511, 0)]
	across[0]["args"][2] = [0x67, "ECS_TELEPORT"]
	var prepared := vm.prepare_records(across, session.quest_log)
	if not expect(prepared["ok"] and vm.run_prepared(prepared["records"], session.quest_log),
			"the attached caster accepts an ordinary positive ray through the mounted shore"): return
	var spell: Dictionary = actor.native_runtime[GameSession.PositionedTeleport.ACTION]
	var landing: Vector2i = spell["target"]
	var point := Movement.native_cell(landing)
	var tile: PackedByteArray = session.sim.interior.cell_data(point)
	expect(landing.x == raw.x and point.y >= 2512 and landing.y <= raw.y + 1690 \
			and tile.size() == Sacred.CELL and (tile[31] & 15) == 0 \
			and actor.native_movement.world_position == raw,
			"the controlled original rank9 ray passes over water to legal ground within 170 samples; no instant transport")
