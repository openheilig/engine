extends "res://checks/check.gd"

const Fixture := preload("res://checks/native_item_fixture.gd")
const Dialogue := preload("res://world/dialogue.gd")
const Capture := preload("res://view/model_canvas.gd")
const ATTACK_OFFSET := 460931

func _init() -> void:
	super()
	allow_frames(30000)
	_run.call_deferred()


func _run() -> void:
	await _check_fight()
	await _check_queued_fight()
	finish()


func _check_fight() -> void:
	if not expect(DisplayServer.get_name() != "headless", "capture requires a graphical run"): return
	root.size = Vector2i(384, 384)
	var install := Sacred.find_install()
	var manifest := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(manifest).is_empty(), manifest.error_text()): return
	var session := GameSession.new_game(install, Vector2(3150.5, 2325.5))
	var dir := install.path_join("bin/type_npc_seraphim")
	var cast := session.quest_log
	var dialogue := Dialogue.new(dir, cast, Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	session.dialogue_runtime = dialogue
	cast.bind_runtime(session)
	if not expect(Fixture.bind(session).is_empty() and dialogue.bootstrap(Sacred.Startcode.new(dir)), "owned world and bootstrap load"): return
	var code := dialogue.code
	var region := Sacred.SectorScheduler.transition_records(dialogue.table, code, "Region17Init", dialogue.vm)
	if not expect(region["ok"] and region["spans"].size() == 2, "both real Region17Init vectors decode"): return
	var initial := session.snapshot()
	var actor_count := session.registry.count()
	var cast_count := cast.cast.size()
	cast.source_live_births = true
	var births := dialogue.vm.prepare_records(region["records"], cast, PackedInt32Array(), dialogue._resolve_named_call)
	if not expect(births["ok"] and session.snapshot() == initial, "whole Region17Init validates before it publishes any effects: " + cast.fill_error): return
	var applied := dialogue.vm.run_prepared(births["records"], cast)
	var setup: Dictionary = session.native_source_context.get(QuestCast.QUEST_SETUP, {})
	if not expect(applied and session.registry.count() == actor_count + 15 and cast.cast.size() == cast_count + 15
			and setup == {1701: true, 1702: true, 1703: true},
			"whole Region17Init publishes 15 new births and three setups: applied=%s actors=%d cast=%d setups=%s issue=%s" % [
				applied, session.registry.count() - actor_count, cast.cast.size() - cast_count, setup, cast.fill_error]): return
	var spawned := session.snapshot()
	var restored := session.restore(JSON.parse_string(JSON.stringify(spawned)))
	if not expect(not spawned.is_empty() and restored.is_empty() and session.snapshot() == spawned,
			"all real region owners survive save/load: " + restored): return
	# Isolate the authored duel from the five guards' live crowd admission.
	# This is a control/render fixture, not a claim of an ordinary quest route.
	if not expect(session.restore(initial).is_empty(), "restore the pre-region baseline for the duel"): return
	var duel: Array[Dictionary] = []
	for record: Dictionary in region["records"]:
		if int(record["offset"]) in [463416, 463476, 463585, 463682]:
			duel.append(record)
	var duel_births := dialogue.vm.prepare_records(duel, cast)
	if not expect(duel_births["ok"] and dialogue.vm.run_prepared(duel_births["records"], cast),
			"both authentic combatants load with no unrelated guard AI"): return
	cast.source_live_births = false
	var attacker := session.registry.get_actor(int(cast.entry("res:17219")["actor_id"]))
	var victim := session.registry.get_actor(int(cast.entry("res:17217")["actor_id"]))
	if not expect(attacker.native_type == 667 and victim.native_type == 660 and not session.is_hostile(victim.id)
			and attacker.native_runtime["class"] == 14 and victim.native_runtime["class"] == 3,
			"the authored noble and class3 NPC retain their distinct factions"): return
	var attack := dialogue.vm.decode(code, ATTACK_OFFSET, 26)
	if not expect(attack.size() == 1 and attack[0]["args"] == [[1, "res:17219"], [1, "res:17217"]], "owned named attack decodes"): return
	var before := session.snapshot()
	var rejected := attack.duplicate(true)
	rejected[0]["args"][1][1] = "res:17219"
	if not expect(not dialogue.vm.prepare_records(rejected, cast)["ok"] and session.snapshot() == before,
			"an authored actor cannot target itself or change state at validation time"): return
	var prepared := dialogue.vm.prepare_records(attack, cast)
	if not expect(prepared["ok"] and attacker.native_target_id == 0 and session.snapshot() == before,
			"validation accepts the hostile pair without writing either actor"): return
	var models := session.native_models()
	var items := session.native_items()
	var view := PlayerView.new(models, items.name_of(attacker.native_type),
		Sacred.Pak.new(install.path_join("pak/texture.pak")), items.texture_of(attacker.native_type))
	if not expect(view.node != null, "authored attacker uses a real model"): return
	root.add_child(view.node)
	view.configure_actor(attacker.native_type, items, session._native_creatures)
	var target := Capture.new()
	root.add_child(target)
	target.capture(view.node)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 1024.0
	camera.far = 4000.0
	root.add_child(camera)
	var idle: Image = await _render(view, target, camera, session, attacker)
	if not expect(idle != null, "the actual actor's idle skin is drawn without clipping"): return
	if not expect(dialogue.vm.run_prepared(prepared["records"], cast) and attacker.native_target_id == victim.id,
			"event 256 sets only the named target"): return
	var original_hp := victim.hp
	var hero := session.registry.get_actor(session.player_id)
	var hero_hp := hero.hp
	var motion: Image
	for step in 240:
		session.sim.tick_once(session.registry, hero.cell, 1.0 / 60.0)
		if motion == null and attacker.native_melee.active() \
				and attacker.native_motion.sample_active == attacker.native_melee.motion_id \
				and attacker.native_motion.action_name() == "ATTACK":
			motion = await _render(view, target, camera, session, attacker)
		if not session.error.is_empty() or (victim.hp < original_hp and motion != null): break
	print("npc-combat named=%d->%d hp=%d->%d action=%s error=%s" % [attacker.id, victim.id, original_hp, victim.hp, view.action, session.error])
	expect(session.error.is_empty() and victim.hp < original_hp and hero.hp == hero_hp and not session.is_hostile(victim.id),
		"ordinary impact changes only the authored recipient's life without making it hostile to the hero")
	if expect(motion != null and motion.get_data() != idle.get_data(), "the real attack control changes the rendered actor"):
		var output := OS.get_environment("CHECK_OUTPUT_ROOT")
		if not output.is_empty():
			expect(idle.save_png(output.path_join("npc-idle.png")) == OK and motion.save_png(output.path_join("npc-attack.png")) == OK,
				"retain the actual idle and attack frames")


func _check_queued_fight() -> void:
	var install := Sacred.find_install()
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	var dir := install.path_join("bin/type_npc_seraphim")
	var cast := session.quest_log
	cast.bind_runtime(session)
	session._source_bootstrap = Sacred.Startcode.new(dir)
	var runtime := Dialogue.new(dir, cast, Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	session.dialogue_runtime = runtime
	if not expect(Fixture.bind(session).is_empty() and runtime.bootstrap(session._source_bootstrap), "owned Region16 test world mounts"): return
	session.sim.interior._items = session._native_items
	session.sim.interior._creatures = session._native_creatures
	var arrival := session.enter_sector(Vector2i(4, 93), runtime.table, runtime.code)
	if not expect(arrival["ok"], "ordinary entry publishes both authored Region16 opponents: " + str(arrival.get("error", ""))): return
	var source_id := int(cast.entry("res:17201").get("actor_id", 0))
	var source := session.registry.get_actor(source_id)
	if not expect(session.authored_listener8(source) == 0x80,
			"the original Region16 actor owns a listener immediately after publication"): return
	var source_sector := Movement.native_cell(source.native_movement.world_position) / Sacred.SECT
	if source_sector != Vector2i(4, 93):
		var resident := session.enter_sector(source_sector, runtime.table, runtime.code)
		if not expect(resident["ok"] and session.authored_listener8(source) == 0x80,
				"entering the actor's original sector keeps its registration"): return
	var door_sector := session.enter_sector(Vector2i(59, 9), runtime.table, runtime.code)
	var door := session.region16_door()
	if not expect(door_sector["ok"] and not door.is_empty(),
			"ordinary sector entry births the original named door: " + str(door_sector.get("error", ""))): return
	var target_id := int(cast.entry("res:17205").get("actor_id", 0))
	var victim := session.registry.get_actor(target_id)
	var hero := session.registry.get_actor(session.player_id)
	if not expect(source != null and victim != null and source.native_runtime["class"] == 14 \
			and victim.native_runtime["class"] == 14 and not session.authored_npc_hostility(source, victim),
			"the authored opponents are neutral before the script task"): return
	# Region16 may first publish the actor remotely into the door sector.
	if source_sector == Vector2i(59, 9):
		var departure := session.enter_sector(Vector2i(4, 93), runtime.table, runtime.code)
		if not expect(departure["ok"], "leave the actor's sector: " + str(departure.get("error", ""))): return
	if not expect(session.authored_listener8(source) == 0,
			"departure detaches the authored actor from %s (current %s, bit %s)" %
			[source_sector, session._sector_current, session.authored_listener8(source)]): return
	var detached := session.snapshot()
	var restored := session.restore(JSON.parse_string(JSON.stringify(detached)))
	source = session.registry.get_actor(source_id)
	victim = session.registry.get_actor(target_id)
	hero = session.registry.get_actor(session.player_id)
	if not expect(restored.is_empty() and session.authored_listener8(source) == 0,
			"cold restore cannot turn a detached authored listener back on: " + restored): return
	var original := runtime.vm.decode(runtime.code, QuestCast.FORCED_DUEL_OFFSET, 26)
	var mode := runtime.vm.decode(runtime.code, 452941, 4)
	var before := session.snapshot()
	var wrong := original.duplicate(true)
	wrong[0]["args"][1][1] = "Hero"
	if not expect(not runtime.vm.prepare_records(mode + wrong, cast)["ok"] \
			and not runtime.vm.prepare_records(original, cast)["ok"] and session.snapshot() == before,
			"wrong victim and wrong animation mode both refuse without class change"): return
	var ready := runtime.vm.prepare_records(mode + original, cast)
	if not expect(ready["ok"] and runtime.vm.run_prepared(ready["records"], cast)
			and source.native_runtime["class"] == 14 and source.native_target_id == 0,
			"source opcode92 queues in AnimMode; it does not execute the immediate branch"): return
	var queued := session.snapshot()
	var reason := session.restore(JSON.parse_string(JSON.stringify(queued)))
	if not expect(reason.is_empty() and session.snapshot() == queued, "cold reload retains the pending animation-mode attack: " + reason): return
	session._after_source_tick()
	source = session.registry.get_actor(source_id)
	victim = session.registry.get_actor(target_id)
	hero = session.registry.get_actor(session.player_id)
	if not expect(source.native_runtime["class"] == 13 and source.native_target_id == target_id \
			and victim.native_runtime["class"] == 14 and hero.native_runtime["class"] == 1 \
			and not source.native_runtime.has("field1223") and session.authored_npc_hostility(source, victim),
			"kind4 converts the actual attacker only at consumption, without the immediate byte1223 write"): return
	var attacking := session.snapshot()
	reason = session.restore(JSON.parse_string(JSON.stringify(attacking)))
	if not expect(reason.is_empty() and session.snapshot() == attacking,
			"converted class and live command survive reload with the original target: " + reason): return
	source = session.registry.get_actor(source_id)
	victim = session.registry.get_actor(target_id)
	hero = session.registry.get_actor(session.player_id)
	if not expect(session.restore(before).is_empty(), "return to the real pre-command Region16 state"): return
	source = session.registry.get_actor(source_id)
	victim = session.registry.get_actor(target_id)
	hero = session.registry.get_actor(session.player_id)
	var parent: Dictionary = runtime.table.procedure("OMO1602killer1602")
	var bad: Array = runtime.vm.decode(runtime.code, parent["offset"], parent["length"])
	bad[2]["args"][1][1] = QuestCast.REGION22_DOOR_HANDLE
	if not expect(not runtime.vm.prepare_records(bad, cast)["ok"] and session.snapshot() == before,
			"the wrong named door refuses the entire source callback before queuing movement"): return
	var full := runtime._prepare_procedure(parent)
	if not expect(full["ok"] and runtime.vm.run_prepared(full["records"], cast),
			"the original caller enqueues both Gotos, door use and attack: " + runtime.last_error): return
	var kinds := PackedInt32Array()
	for command: Dictionary in session.source_commands:
		if command["handle"] == "res:17201": kinds.append(command["kind"])
	if not expect(kinds == PackedInt32Array([1, 6, 1, 4]),
			"the doorway opens in FIFO between approaches, before combat"): return
	var whole_queue := session.snapshot()
	reason = session.restore(JSON.parse_string(JSON.stringify(whole_queue)))
	if not expect(reason.is_empty() and session.snapshot() == whole_queue, "the complete authored FIFO survives cold restore: " + reason): return
	source = session.registry.get_actor(source_id)
	victim = session.registry.get_actor(target_id)
	hero = session.registry.get_actor(session.player_id)
	var original_hp := victim.hp
	var hero_hp := hero.hp
	session.sim.focus_actor_id = source.id
	for frame in 1200:
		session.sim.tick_once(session.registry, source.cell, 1.0 / 60.0)
		session.after_tick()
		if not session.error.is_empty() or victim.hp < original_hp: break
	print("npc-combat queued=%d->%d hp=%d->%d action=%s error=%s" % [
		source.id, victim.id, original_hp, victim.hp, source.native_motion.action_name(), session.error])
	if not session.source_commands.is_empty():
		print("npc-combat pending=", session.source_commands, " source=", source.cell,
			" heading=",source.heading," primary=",source.native_movement.state252," victim=",victim.cell)
	expect(session.error.is_empty() and victim.hp < original_hp and hero.hp == hero_hp \
		and (session.sim.interior.state(door["trigger_id"]) & 1) != 0,
		"the actual kind4 target receives the normal simulation hit, not the hero")


func _render(view: PlayerView, target: Node3D, camera: Camera3D, session: GameSession, actor: ActorState) -> Image:
	var data := session.sim.interior.cell_data(Vector2i(actor.cell), actor.support_ref)
	var height := PlayerView.NativeActorShadow.support_height(actor.cell, data, 0, 0.0)
	view.update_native_actor(actor.cell, actor.facing, height, actor.support_ref, false, 2, false, false)
	if not view.apply_native_motion(session.native_models(), actor.native_motion): return null
	camera.position = view.node.global_position + Vector3(0, 35, 500)
	for step in 8:
		await process_frame
		var box: Rect2i = target.sync(camera)
		await RenderingServer.frame_post_draw
		if not box.has_area(): continue
		var image: Image = target.texture().get_image()
		if image != null and image.get_used_rect().get_area() > 100 \
				and Rect2i(Vector2i.ONE, image.get_size() - Vector2i(2, 2)).encloses(image.get_used_rect()):
			return image
	return null
