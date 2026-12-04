extends "res://checks/check.gd"

const Dialogue := preload("res://world/dialogue.gd")


func _init() -> void:
	super()
	_run.call_deferred()


func _run() -> void:
	_exercise()
	finish()


func _mounted_dwarf(install: String, tree: String, start: Sacred.Startcode, export_path: String) -> GameSession:
	var session := GameSession.new_game(install, Vector2(start.start_cell), export_path, "", 0, "underworld")
	if not expect(session.error.is_empty(), session.error): return null
	session.quest_log.bind_runtime(session)
	session._source_bootstrap = start
	var dialogue := Dialogue.new(tree, session.quest_log,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	session.dialogue_runtime = dialogue
	var bound: String = preload("res://checks/native_item_fixture.gd").bind(session)
	if not expect(bound.is_empty() and dialogue.bootstrap(start), bound + dialogue.last_error): return null
	return session


func _check_group_zero_controls(install: String, tree: String, start: Sacred.Startcode, export_path: String) -> void:
	var session := _mounted_dwarf(install, tree, start, export_path)
	if session == null: return
	var dialogue := session.dialogue_runtime as Dialogue
	if not expect(session.enter_sector(start.start_cell / Sacred.SECT, dialogue.table, dialogue.code).ok \
			and session.materialize_source_actors(9).is_empty(), "mount independent hostile control"): return
	var foe := session.registry.get_actor(int(session.quest_log.entry("res:17791")["actor_id"]))
	# This control exercises aggression independently of the magician's authored peaceful tag.
	foe.native_runtime["class"] = 2
	foe.native_profile["class"] = 2
	if not expect(session.is_hostile(foe.id), "the wake control requires a hostile faction"): return
	foe.native_runtime["flags500"] = 1
	var hero := session.registry.get_actor(session.player_id)
	session._bind_sim_hooks()
	var origin := foe.native_movement.world_position
	foe.native_movement.world_position = origin - Vector2i(1200, 0)
	session._wake_source_group_member(foe)
	session._before_actor_tick(foe.id)
	expect(session.error.is_empty() and foe.native_movement.state252 == 0 \
		and foe.native_movement.substate254 == 0 and foe.native_target_id == 0,
		"out-of-range admission consumes its one authored wake")
	foe.native_movement.world_position = origin
	session._before_actor_tick(foe.id)
	expect(foe.native_target_id == 0, "a missed wake does not retry when HERO comes in range before the next scheduler wake")
	session.cancel_attack(foe.id)
	session._wake_source_group_member(foe)
	session.sim.tick_once(session.registry, hero.cell, 0.05)
	if not expect(session.error.is_empty() and foe.native_movement.state252 == 4 and foe.native_target_id == session.player_id,
			"a woken group-zero actor with the aggression bit still acquires HERO"): return
	expect(foe.native_movement.substate254 == 0 and not foe.native_pursuit.moving(),
		"acquisition starts primary4 at substate zero without dispatching pursuit in the idle tick")
	session.sim.tick_once(session.registry, hero.cell, 0.05)
	expect(session.error.is_empty() and foe.native_movement.state252 == 4 \
		and foe.native_movement.substate254 in [1, 2] and not foe.native_pursuit.moving(),
		"the next primary4 tick runs its own zero-substate pursuit initialization")
	session.cancel_attack(foe.id)
	session._before_actor_tick(foe.id)
	if not expect(foe.native_movement.state252 == 0 and foe.native_movement.substate254 == 0 \
			and foe.native_target_id == 0, "cancellation returns the flagged hostile to idle, not an immediate reacquisition"): return
	for _tick in 120:
		session.sim.tick_once(session.registry, hero.cell, 0.05)
		if foe.native_target_id == session.player_id or not session.error.is_empty(): break
	if not expect(session.error.is_empty() and foe.native_runtime["flags500"] == 1 \
			and foe.native_movement.state252 == 4 and foe.native_target_id == session.player_id,
			"the actual post-actor scheduler reawakens a cancelled group-zero aggressor"): return
	session.cancel_attack(foe.id)
	foe.native_runtime["flags500"] = 0
	session._before_actor_tick(foe.id)
	expect(session.error.is_empty() and foe.native_movement.state252 == 4 and foe.native_target_id == session.player_id,
		"the ordinary zero-flag hostile still acquires HERO")


func _exercise() -> void:
	var install := Sacred.find_install()
	var manifest := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(not install.is_empty() and Sacred.Pak.configure_profile(manifest).is_empty(), "mount Gold"): return
	var export_path := ""
	for name: String in ["hero06.pax", "hero07.pax"]:
		var path := install.path_join("save").path_join(name)
		if Sacred.Hero.new(path).class_dir() == "type_npc_zwerg": export_path = path
	if not expect(not export_path.is_empty(), "owned Dwarf export"): return
	var tree := install.path_join("bin/addon/type_npc_zwerg")
	var start := Sacred.Startcode.new(tree)
	var session := _mounted_dwarf(install, tree, start, export_path)
	if session == null: return
	var cast := session.quest_log
	var dialogue := session.dialogue_runtime as Dialogue
	cast.quest_origin = start.start_cell
	if not expect(session.enter_sector(start.start_cell / Sacred.SECT, dialogue.table, dialogue.code).ok
			and session.materialize_source_actors(9).is_empty(), "publish opening cast"): return
	var magician := session.registry.get_actor(int(cast.entry("res:17791")["actor_id"]))
	var opening_hero := session.registry.get_actor(session.player_id)
	if not expect(magician != null and magician.native_runtime["flags500"] == 0x08002000 \
			and magician.native_runtime["creation_tags"].has([14, 0]) \
			and not session.is_hostile(magician.id) and session._native_los(magician, opening_hero).get("los", false),
			"the mounted ritual magician sees the Dwarf but authored tag 14 makes him friendly"): return
	session._before_actor_tick(magician.id)
	if not expect(session.error.is_empty() and magician.native_movement.state252 == 0 \
			and magician.native_target_id == 0 and not magician.native_melee.active(),
			"non-aggressive authored flags do not acquire HERO before the ritual prompt"): return
	_check_group_zero_controls(install, tree, start, export_path)
	var opened := dialogue.open("res:17790")
	if not expect(opened.ok and dialogue.choose(0, opened.revision).ok, "choose the original ritual"): return
	var calendar: Dictionary = session.native_source_context["corpse_environment"]
	var ritual_start := GameSession._script_calendar_minute(calendar)
	var scheduled := session.snapshot()
	if not expect(not cast.queue_actor_wait([[1, "res:17801"], [95, -250]], false)
			and session.snapshot() == scheduled, "the original wait refuses its unresolved demon without mutation"): return
	session._run_due_script_timers(ritual_start)
	if not expect(session.snapshot() == scheduled, "neither ritual timer fires at its scheduling boundary"): return
	calendar["minute34"] = 5
	session._run_due_script_timers(485)
	var sparks: Array = session.native_source_context.get("script_cast_effect791", [])
	var timers: Array = session.native_source_context.get("script_timers", [])
	if not expect(session.error.is_empty() and sparks.size() == 10
			and not timers.any(func(timer: Dictionary) -> bool: return timer["id"] == 8)
			and timers.any(func(timer: Dictionary) -> bool: return timer["id"] == 9),
			"timer 8 emits the ten bursts and retires without consuming timer 9"): return
	var cold := _mounted_dwarf(install, tree, start, export_path)
	if cold == null: return
	var between := session.snapshot()
	var timer_restore := cold.restore(JSON.parse_string(JSON.stringify(between)))
	if not expect(timer_restore.is_empty() and cold.snapshot() == between,
			"the original pending portal timer and its burst state survive reload: " + timer_restore): return
	for branch: GameSession in [session, cold]:
		branch.native_source_context["corpse_environment"]["minute34"] = 6
		branch._run_due_script_timers(486)
		if not expect(branch.error.is_empty(), branch.error): return
	if not expect(cold.snapshot() == session.snapshot(), "timer 9 publishes the same portal and demon after reload"): return
	var portals: Dictionary = session.native_source_context.get("script_ritual_barriers", {})
	var rects: Array = session.native_source_context.get("runtime_base_triggers", [])
	if not expect(portals.get(QuestCast.RITUAL_GATE, {}).get("raw") == Vector2i(335867, 207767)
			and rects.any(func(rect: Dictionary) -> bool:
				return rect["name"] == "gate_ahnenschmiede_beschworen" and rect["layer"] == 0 \
					and rect["cell"] == Vector2i(6257, 3870) and rect["end"] == Vector2i(6259, 3872)),
			"timer 9 publishes the original portal at its authored inclusive rectangle"): return
	var demon := session.registry.get_actor(int(cast.entry("res:17801").get("actor_id", 0)))
	if not expect(demon != null and demon.native_type == 185, "timer 9 materializes the authored demon"): return
	var wait: Dictionary = cast.source_commands.filter(func(task: Dictionary) -> bool:
		return task.get("handle") == "res:17801" and task.has("deadline"))[0]
	var active_wait := session.snapshot()
	timer_restore = cold.restore(JSON.parse_string(JSON.stringify(active_wait)))
	if not expect(timer_restore.is_empty() and cold.snapshot() == active_wait,
			"the pending actor wait survives reload: " + timer_restore): return
	if not expect(wait["deadline"] == session.sim.native_ring_dispatch_clock + 2.5,
			"the original negative tag95 wait is scheduled for 2.5 seconds"): return
	var hero := session.registry.get_actor(session.player_id)
	session._bind_sim_hooks()
	session.observe_authored_listener(demon)
	session.native_source_context["corpse_environment"]["minute34"] = 7
	session._run_due_script_timers(487)
	var meteor_seen := false
	for _tick in 720:
		session.sim.tick_once(session.registry, hero.cell)
		meteor_seen = meteor_seen or session.native_source_context.has(GameSession.PositionedMeteor.FLIGHTS)
		session._after_source_tick()
		if session.sim.native_ring_dispatch_clock <= wait["deadline"]:
			if not expect(not demon.native_runtime.has(GameSession.PositionedMeteor.ACTION),
					"pending tag95 wait keeps the following Meteor off the actor"): return
		if not expect(session.error.is_empty(), session.error): return
		if not cast.source_commands.any(func(task: Dictionary) -> bool: return task["handle"] == "res:17801"): break
	if not expect(meteor_seen and Movement.native_cell(demon.native_movement.world_position) == Vector2i(6262, 3864),
			"timer 11 casts Meteor and routes around the terrain to Vilya"): return
	var passenger := session.registry.get_actor(int(cast.entry("res:17790")["actor_id"]))
	if not expect(passenger.native_runtime.get("ritual_carrier") == demon.id
			and passenger.native_motion.active == 175
			and passenger.native_movement.world_position == demon.native_movement.world_position,
			"Vilya uses the carried pose and follows the demon's spatial owner"): return
	var attached := session.snapshot()
	var carry_restore := cold.restore(JSON.parse_string(JSON.stringify(attached)))
	if not expect(carry_restore.is_empty() and cold.snapshot() == attached,
			"attached Vilya survives a cold reload: " + carry_restore): return
	var before := session.snapshot()
	var gate := Vector2i(6258, 3871)
	if not expect(cast.enter_runtime_base_trigger(gate, 0, session.player_id).is_empty()
			and session.snapshot() == before, "early crossing changes nothing"): return
	var portal: Dictionary = session.native_source_context["script_ritual_barriers"][QuestCast.RITUAL_GATE]
	if not _portal_audio(install, portal): return
	var old_demon: int = cast.entry("res:17801")["actor_id"]
	var old_vilya: int = cast.entry("res:17790")["actor_id"]
	session.native_source_context["corpse_environment"]["minute34"] = 9
	session._run_due_script_timers(489)
	for _tick in 720:
		session.sim.tick_once(session.registry, hero.cell)
		session._after_source_tick()
		if not expect(session.error.is_empty(), session.error): return
		if not cast.source_commands.any(func(task: Dictionary) -> bool: return task["handle"] == "res:17801"): break
	if not expect(Movement.native_cell(demon.native_movement.world_position) == Vector2i(6258, 3872)
			and passenger.native_movement.world_position == demon.native_movement.world_position
			and not cast.source_commands.any(func(task: Dictionary) -> bool: return task["handle"] == "res:17801"),
			"timer 13 leads the carried pair to the gate and retires the motion FIFO"): return
	session.native_source_context["corpse_environment"]["minute34"] = 11
	session._run_due_script_timers(491)
	if not expect(session.error.is_empty(), session.error): return
	if not expect(session.registry.get_actor(old_demon) == null and session.registry.get_actor(old_vilya) == null,
			"the original release retires the opening actors"): return
	var emitted: Array = session.native_source_context.get("script_cast_effect791", [])
	if not expect(emitted.any(func(row: Dictionary) -> bool:
		return row["selector"] == 3 and row["raw"] == Movement.cell_center(gate)),
		"the original release emits the subtype-3 effect at the gate"): return
	var queued := session.take_dialogue_request()
	if not expect(queued.get("definition") == "hauptquest_starten", "hero start prompt is queued"): return
	var prompt: Dictionary = dialogue.open_definition(queued["definition"], queued["owner_id"])
	if not expect(prompt.ok and prompt["choices"][0]["procedure"] == "hq_starten"
			and dialogue.choose(0, prompt.revision).ok and cast.script_mode == 0,
			"the original start-prompt choice releases input: " + dialogue.last_error): return
	session.move_command(gate)
	for _tick in 420:
		session.sim.tick_once(session.registry, hero.cell)
		if not session.error.is_empty() or session.native_source_context.get(QuestCast.QUEST_SETUP, {}).has(11): break
	var failure := session.error
	if not expect(failure.is_empty() and session.native_source_context.get(QuestCast.QUEST_SETUP, {}).has(11),
			"gate callback sets up quest 11: " + failure): return
	if not expect(Movement.native_cell(hero.native_movement.world_position) == Vector2i(2330, 1245), "arrival cell"): return
	var barriers: Dictionary = session.native_source_context.get("script_ritual_barriers", {})
	if not expect(not barriers.has(QuestCast.RITUAL_GATE), "opening portal removed"): return
	for i in 4:
		var object: Dictionary = barriers.get("barriere_hq_11" + char(97 + i), {})
		if not expect(object.get("raw") == Movement.cell_center(Vector2i(2309, 1242 + i)), "quest 11 barrier %d" % i): return
	failure = session.materialize_source_actors(9)
	if not expect(failure.is_empty() and session.native_encounter_quest == 9 \
			and session.native_callbacks.filter(func(row: Dictionary) -> bool:
				return row["procedure"] == "gd_1101").size() == 2,
			"the real ritual's live births register both guards before Quest 11 is selected: " + failure): return
	for pair: Array in [["res:17801", old_demon], ["res:17790", old_vilya]]:
		var actor_id: int = cast.entry(pair[0])["actor_id"]
		if not expect(actor_id != pair[1] and session.registry.get_actor(actor_id) != null,
				"retired handle %s names a fresh quest 11 actor" % pair[0]): return
	var members: Array = session.native_source_context["groups29968"][1101]
	var guard := session._actor_by_source_reference(members[0])
	var handle: String = guard.native_runtime["handle"]
	var line: int = dialogue.definition_index("dlg_valor_hq_11")
	if not expect(line > 0 and dialogue.bind_dialogue(handle, line), "bind a real dialogue to the live guard"): return
	var group_state: Array[Dictionary] = dialogue.vm.decode(dialogue.code, 58425, 11)
	var group_plan := dialogue.vm.prepare_records(group_state, cast)
	if not expect(group_plan["ok"] and cast.entry(handle)["dialogue"] == line
			and dialogue.vm.run_prepared(group_plan["records"], cast)
			and cast.entry(handle)["dialogue"] == 0 and dialogue.definitions[line]["actor_id"] == 0,
			"authored bare GroupState detaches the guard and its dialogue back-reference"): return
	var saved := session.snapshot()
	failure = cold.restore(JSON.parse_string(JSON.stringify(saved)))
	if not expect(failure.is_empty() and cold.snapshot() == saved, "quest 11 arrival survives cold reload: " + failure): return
	var attack: Array[Dictionary] = dialogue.vm.decode(dialogue.code, 58538, 15)
	var before_rng: int = session.ambient.rng_state
	var attack_plan := dialogue.vm.prepare_records(attack, cast)
	if not expect(attack_plan["ok"] and guard.native_target_id == 0
			and dialogue.vm.run_prepared(attack_plan["records"], cast) and session.ambient.rng_state == before_rng,
			"Quest 11 group command sends no random draw and does not mutate during preparation"): return
	for reference: int in members:
		var member := session._actor_by_source_reference(reference)
		if not expect(member.native_target_id == hero.id and member.native_movement.state252 in [4, 8]
				and member.native_runtime["class"] == 14 and session.is_hostile(member.id),
				"command256 preserves constructor hostility and targets HERO without class13"): return
	var watched_hero := cold.registry.get_actor(cold.player_id)
	if not expect(not cold.quest_log.is_running(11), "gate setup alone does not start Quest 11"): return
	cold.sim.tick_once(cold.registry, watched_hero.cell)
	cold.after_tick()
	if not expect(cold.error.is_empty() and cold.quest_log.is_running(11)
			and cold.quest_log.lines.filter(func(row): return row["quest"] == 11).size() == 2,
			"the visible guard starts the mounted Quest 11 procedure: " + cold.error): return
	var outside := cold._actor_by_source_reference(members[0])
	var visible := cold._actor_by_source_reference(members[1])
	if not expect((outside.native_runtime["flags500"] & 0x400000) != 0
			and (visible.native_runtime["flags500"] & 0x400000) == 0,
			"OnSee fires once for the guard facing HERO, not its out-of-cone neighbor"): return
	for name: String in ["res:17790", "res:17801"]:
		var caster := cold.registry.get_actor(cold.quest_log.entry(name)["actor_id"])
		if not expect(caster.native_runtime.has("positioned_teleport"), "%s starts the authored Teleport" % name): return
	var started := cold.snapshot()
	failure = session.restore(JSON.parse_string(JSON.stringify(started, "", true, true)))
	var reloaded := session.snapshot()
	if not expect(failure.is_empty() and is_equal_approx(float(started["day_seconds"]), float(reloaded["day_seconds"]))
			and is_equal_approx(float(started["weather_seconds"]), float(reloaded["weather_seconds"])),
			"Quest 11 cold reload accepts native state and preserves calendar time: " + failure): return
	# Calendar values are decimal JSON; the native action state must match exactly.
	for key: String in ["day_seconds", "weather_seconds"]: reloaded[key] = started[key]
	if not expect(reloaded == started,
			"Quest 11 OnSee consumption and in-flight teleports survive cold reload: " + failure): return
	var restored_hero := session.registry.get_actor(session.player_id)
	var vilya := session.registry.get_actor(session.quest_log.entry("res:17790")["actor_id"])
	var relocated_demon := session.registry.get_actor(session.quest_log.entry("res:17801")["actor_id"])
	for tick in 340:
		session.sim.tick_once(session.registry, restored_hero.cell, 0.05)
		session.after_tick()
		if not session.error.is_empty() or (not vilya.native_runtime.has("positioned_teleport")
				and not relocated_demon.native_runtime.has("positioned_teleport")): break
	if not expect(session.error.is_empty() and vilya.native_movement.world_position == Vector2i(63298, 227730)
			and relocated_demon.native_movement.world_position == Vector2i(63244, 227891),
			"both restored Teleports land at the raw coordinates from the original markers: " + session.error): return
	print("Gold Underworld: timed demon carry/release, gate crossing, Quest 11 OnSee and cold restores verified")
	_check_valor_death_boundary(session, cold)


func _check_valor_death_boundary(session: GameSession, cold: GameSession) -> void:
	const MARKER := "valor_group_compass"
	const NOTICE := "res:HQ_1_1_INFO_TALK_TO_VALORGHOST"
	for branch: GameSession in [session, cold]:
		var adapter_error := branch._bind_source_adapters(true)
		if not expect(adapter_error.is_empty(), "bind mounted death metadata: " + adapter_error): return
	var dialogue = session.dialogue_runtime
	var cast := session.quest_log
	var group: Dictionary = dialogue.table.procedure("gd_1101")
	var valor := session.registry.get_actor(cast.entry("res:17793")["actor_id"])
	var refs: Array = session.native_source_context["groups29968"][1101].duplicate()
	if not expect(group.get("offset") == 58160 and group.get("length") == 169
			and valor != null and valor.native_type == 223 and refs.size() == 2
			and session.authored_listener8(valor) == 0
			and Movement.native_cell(valor.native_movement.world_position) == Vector2i(2320, 1942),
			"mounted GroupDead and exactly two authored guards are ready at the directed death boundary"): return
	var hero := session.registry.get_actor(session.player_id)
	var direction := Vector2i(300, -200)
	session.map_waypoint_world = hero.native_movement.world_position + direction
	var baseline := session.snapshot()
	var child_code: PackedByteArray = dialogue.code
	child_code.encode_u16(58174, 65535)
	var child: Array[Dictionary] = dialogue.vm.decode(child_code, group["offset"], group["length"])
	var hidden: Dictionary = dialogue.vm.prepare_records(child, cast)
	if not expect(hidden["ok"] and session.snapshot() == baseline,
			"an unsupported record after the stopped child instruction is unreachable"): return
	# This independent caller is deliberately not QIS_OnEnter11's alternate branch.
	var frame: PackedByteArray = dialogue.code.slice(58557, 58570)
	var name_bytes := "uw11_caller_suffix".to_ascii_buffer()
	var suffix := PackedByteArray([67, 0, 11 + name_bytes.size(), 0, 1])
	suffix.append_array(name_bytes)
	suffix.append_array(PackedByteArray([0, 11, 73, 0, 0, 0]))
	frame.append_array(suffix)
	var rejected_frame := frame.duplicate()
	rejected_frame.append_array(PackedByteArray([255, 255, 4, 0]))
	var caller: Array[Dictionary] = dialogue.vm.decode(frame, 0, frame.size())
	var blocked: Array[Dictionary] = dialogue.vm.decode(rejected_frame, 0, rejected_frame.size())
	var rejected: Dictionary = dialogue.vm.prepare_records(blocked, cast, PackedInt32Array(), dialogue._resolve_named_call)
	if not expect(not rejected["ok"] and dialogue.vm.refused_op == 65535
			and session.snapshot() == baseline, "unsupported reachable parent suffix refuses before marker or variable writes"): return
	var live: Dictionary = dialogue.vm.prepare_records(caller, cast, PackedInt32Array(), dialogue._resolve_named_call)
	var later_guard := session._actor_by_source_reference(refs[1])
	if not expect(live["ok"] and session.snapshot() == baseline
			and dialogue.vm.run_prepared(live["records"], cast)
			and cast.script_vars.get("uw11_caller_suffix") == 73
			and cast.entry("res:17793")["dialogue"] == 0
			and not valor.native_runtime.has("positioned_teleport")
			and session.native_source_context[MARKER]["reference"] == refs[1]
			and session.compass_slots()["temporary"] == Vector2(later_guard.native_movement.world_position
				- hero.native_movement.world_position)
			and session.compass_slots()["waypoint"] == Vector2(direction)
			and not cast.effects.any(func(row: Dictionary) -> bool: return row.get("resource_key") == NOTICE),
			"stopped child leaves both guards alive, selects the final qualifying suffix and runs the parent suffix"): return
	var hero_raw := hero.native_movement.world_position
	later_guard.native_movement.world_position = hero_raw + Vector2i(15000, 0)
	if not expect(cast.invoke_death_callback("gd_1101", 0).is_empty()
			and session.native_source_context[MARKER]["reference"] == 0
			and session.compass_slots()["temporary"] == null, "a guard exactly 15000 units away blocks but emits no target"): return
	var earlier_guard := session._actor_by_source_reference(refs[0])
	earlier_guard.native_movement.world_position = hero_raw + Vector2i(100, 1)
	later_guard.native_movement.world_position = hero_raw + Vector2i(100, 0)
	later_guard.native_runtime["flags500"] |= 0x02000000
	if not expect(cast.invoke_death_callback("gd_1101", 0).is_empty()
			and later_guard.native_runtime["group"] == 0
			and session.native_source_context["groups29968"].get(1101) == [refs[0]]
			and session.native_source_context[MARKER]["reference"] == refs[0],
			"excluded living guard is pruned; floor-distance tie retains the earlier reference"): return

	var legacy: Dictionary = JSON.parse_string(JSON.stringify(baseline, "", true, true))
	var legacy_written := false
	for row: Dictionary in legacy["actors"]:
		if row["id"] != valor.id: continue
		# Recreate the pre-GroupDead schema-17 writer's attached remote Valor bit.
		var runtime: Dictionary = ActorState.decode_source_data(row["native_source"]["runtime"])
		runtime["source_listener8"] = 0x80
		row["native_source"]["runtime"] = var_to_bytes(runtime).hex_encode()
		legacy_written = true
		break
	if not expect(legacy_written and legacy["schema"] == 17, "construct the actual old Valor listener wire"): return
	for index in 2:
		var failure := session.restore(legacy if index == 0 else baseline)
		if not expect(failure.is_empty() and session.snapshot() == baseline,
				"old schema-17 Valor listener normalizes before the actual death handoff: " + failure): return
		hero = session.registry.get_actor(session.player_id)
		var fallen := session._actor_by_source_reference(refs[index])
		var remaining := session._actor_by_source_reference(refs[1 - index])
		var valor_id: int = cast.entry("res:17793")["actor_id"]
		var valor_ref := session.registry.get_actor(valor_id).native_reference
		var birth: Dictionary = cast.entry(fallen.native_runtime["handle"])["creation"].duplicate(true)
		# Enter the real native death callback after the damage boundary; this is not an ordinary attack.
		fallen.hp = 0
		var before_callback := session.snapshot()
		rejected = dialogue.vm.prepare_records(blocked, cast, PackedInt32Array(), dialogue._resolve_named_call)
		if not expect(not rejected["ok"] and dialogue.vm.refused_op == 65535
				and session.snapshot() == before_callback and fallen.native_runtime["group"] == 1101,
				"unsupported reachable caller suffix refuses before pruning the first fallen guard"): return
		session._consume_native_death(fallen, hero)
		var marker: Dictionary = session.native_source_context.get(MARKER, {})
		if not expect(session.error.is_empty() and fallen.native_death_consumed
				and fallen.native_runtime["group"] == 0 and birth["group"] == 1101
				and cast.entry(fallen.native_runtime["handle"])["creation"] == birth
				and session.native_source_context["groups29968"].get(1101) == [remaining.native_reference]
				and marker.get("reference") == remaining.native_reference and marker.get("duration_ms") == 60000
				and cast.entry("res:17793")["dialogue"] == 0
				and not cast.effects.any(func(row: Dictionary) -> bool: return row.get("resource_key") == NOTICE),
				"first death order %d prunes runtime membership but preserves the original constructor: %s" \
					% [index, session.error]): return
		var between := session.snapshot()
		if index == 0:
			var life_bytes := str(remaining.native_runtime["handle"]).to_ascii_buffer()
			var life_record := PackedByteArray([52, 0, 11 + life_bytes.size(), 0, 1])
			life_record.append_array(life_bytes)
			life_record.append_array(PackedByteArray([0, 11, 0, 0, 0, 0]))
			session.cancel_attack(remaining.id) # Direct this control to the admitted idle branch.
			var prior := session.snapshot()
			var ready: Dictionary = dialogue.vm.prepare_records(dialogue.vm.decode(life_record, 0, life_record.size()), cast)
			life_record.append_array(frame)
			var harm: Array[Dictionary] = dialogue.vm.decode(life_record, 0, life_record.size())
			var refused: Dictionary = dialogue.vm.prepare_records(harm, cast, PackedInt32Array(), dialogue._resolve_named_call)
			expect(ready["ok"] and not refused["ok"] and dialogue.vm.refused_op == 24
					and session.snapshot() == prior and remaining.hp > 0,
					"reached GroupDead refuses a preceding, otherwise valid final-guard life write")
		failure = cold.restore(JSON.parse_string(JSON.stringify(between, "", true, true)))
		if not expect(failure.is_empty() and cold.snapshot() == between
				and cold.compass_slots()["temporary"] == session.compass_slots()["temporary"],
				"cold restore between deaths preserves marker, membership and callback consumption: " + failure): return
		if index == 0:
			var corrupt := between.duplicate()
			var world: Dictionary = ActorState.decode_source_data(corrupt["native_world"])
			world["context"][MARKER]["reference"] = hero.native_reference
			corrupt["native_world"] = var_to_bytes(world).hex_encode()
			if not expect(cold.restore(corrupt) == "saved GroupDead compass lost its authored guard reference"
					and cold.snapshot() == between, "foreign compass reference refuses without changing the cold state"): return
		cold.ambient.clock_ms = int(marker["start_ms"]) + 60000
		if not expect(cold.compass_slots()["temporary"] != null, "temporary marker remains at its exact deadline"): return
		if index == 0:
			cold.ambient.clock_ms += 1
			if not expect(cold.compass_slots()["temporary"] == null, "temporary marker expires strictly after 60 seconds"): return

		var second := cold._actor_by_source_reference(refs[1 - index])
		var cold_hero := cold.registry.get_actor(cold.player_id)
		second.hp = 0
		var no_survivors := cold.snapshot()
		rejected = cold.dialogue_runtime.vm.prepare_records(child, cold.quest_log)
		if not expect(not rejected["ok"] and cold.dialogue_runtime.vm.refused_op == 65535
				and cold.snapshot() == no_survivors and second.native_runtime["group"] == 1101,
				"the same child opcode becomes reachable with no survivors and refuses before any writes"): return
		cold._consume_native_death(second, cold_hero)
		var cold_cast := cold.quest_log
		var ghost := cold.registry.get_actor(valor_id)
		var definition: int = cold.dialogue_runtime.definition_index("dlg_valor_hq_11")
		if not expect(cold.error.is_empty() and second.native_runtime["group"] == 0
				and not cold.native_source_context["groups29968"].has(1101)
				and not cold.native_source_context.has(MARKER)
				and cold.compass_slots()["temporary"] == null
				and ghost != null and ghost.native_reference == valor_ref
				and not ghost.native_runtime.has("positioned_teleport") \
				and ghost.native_runtime["class"] == 3 and not cold.is_hostile(ghost.id)
				and Movement.native_cell(ghost.native_movement.world_position) == Vector2i(2320, 1246)
				and cold_cast.entry("res:17793")["dialogue"] == definition and definition > 0
				and cold_cast.quest_targets.get(11, {}).get("handle") == "res:17793"
				and cold_cast.effects.filter(func(row: Dictionary) -> bool:
					return row.get("kind") == "InfoPlayer" and row.get("mode") == 0 and row.get("resource_key") == NOTICE).size() == 1,
				"second death order %d runs exactly one mounted notice/Valor Teleport/dialogue/compass handoff: %s" \
					% [index, cold.error]): return
		var landed := cold.snapshot()
		failure = session.restore(JSON.parse_string(JSON.stringify(landed, "", true, true)))
		if not expect(failure.is_empty() and session.snapshot() == landed,
				"the original ghost and single pending notice survive a cold restore after direct transport: " + failure): return
		hero = session.registry.get_actor(session.player_id)
		valor = session.registry.get_actor(valor_id)
		if not expect(valor.native_reference == valor_ref
				and Movement.native_cell(valor.native_movement.world_position) == Vector2i(2320, 1246)
				and session.compass_slots()["main"] == Vector2(valor.native_movement.world_position - hero.native_movement.world_position)
				and session.quest_log.entry("res:17793")["dialogue"] == definition,
				"restored Valor's Quest 11 marker and dialogue retain the original reference"): return
	print("Gold Underworld: directed Quest 11 death orders, procedure-local stop, compass expiry and Valor cold restores verified")


func _portal_audio(install: String, portal: Dictionary) -> bool:
	var audio := preload("res://view/native_corpse_audio.gd").new()
	var camera := IsoCamera.new()
	root.add_child(audio)
	root.add_child(camera)
	camera.make_current()
	var cfg := Sacred.SettingsCfg.new(install.path_join("settings.cfg"))
	cfg.values["SOUND"] = "1"
	cfg.values["SOUNDQUALITY"] = "1"
	var listener_state := {"raw": portal.raw + Vector2i(0, 7)}
	var listener := func() -> Dictionary:
		return {"ok": true, "camera_raw": listener_state.raw, "source_zoom": 1.0, "camera": camera}
	var emitter := func(reference: int) -> Dictionary:
		return {"ok": true, "present": reference == portal.ref, "reference": reference, "raw_position": portal.raw}
	var mounted := audio.configure(Sacred.Pak.new(install.path_join("pak/sound.pak")), cfg, listener, emitter)
	var cue := audio.sync_hellgate(portal) if mounted.get("ok", false) else mounted
	var playing := expect(cue.get("playing", false) and cue.get("sound") == 2123,
		"the original Linux portal cue starts with Dummy audio: " + str(cue))
	if playing:
		var player: AudioStreamPlayer3D = audio.get_child(0)
		var stream := player.stream
		playing = expect((stream is AudioStreamWAV and stream.loop_mode == AudioStreamWAV.LOOP_FORWARD) \
			or (stream is AudioStreamOggVorbis and stream.loop), "the mounted portal cue loops")
		playing = expect(is_zero_approx(player.volume_linear), "coincident portal loop keeps time without invalid pan") and playing
		listener_state.raw += Vector2i(107, 53)
		playing = expect(audio.update(0.06).ok and player.volume_linear > 0.0,
			"the same loop becomes audible when the listener moves") and playing
		playing = expect(audio.sync_hellgate(portal).ok and audio.get_child_count() == 1,
			"the active portal keeps one channel") and playing
		playing = expect(audio.sync_hellgate({}).ok and not player.playing, "portal retirement stops the loop") and playing
	audio.dispose()
	audio.queue_free()
	camera.queue_free()
	return playing
