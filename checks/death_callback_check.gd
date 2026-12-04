extends "res://checks/check.gd"
## Installed callback consumer: source branches, refusal and JSON continuation.
const Dialogue := preload("res://world/dialogue.gd")

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish(1)
		return
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	var host := session.quest_log
	host.bind_runtime(session)
	var dir := install.path_join("bin/type_npc_seraphim")
	var runtime := Dialogue.new(dir, host, Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	session.dialogue_runtime = runtime
	if not expect(runtime.bootstrap(Sacred.Startcode.new(dir)) and runtime.start_quest(1),
			"actual installed opening initializes: " + runtime.last_error):
		finish(1)
		return
	var novice := host.entry("res:17095")
	var id := session.registry.spawn(679, Movement.world_to_cell(novice["spawn_world"]), 20, 20)
	if not expect(session.bind_native_actor(session.registry.get_actor(id), 679) == ""
			and host.bind_actor("res:17095", id), "actual source novice binds"):
		finish(1)
		return
	var opened: Dictionary = runtime.open("res:17095")
	if not expect(opened.get("ok", false) and runtime.choose(0, opened["revision"]).get("ok", false),
			"installed acknowledgement enters quest9: " + runtime.last_error):
		finish(1)
		return
	var callback: Dictionary = runtime.table.procedure("tot1")
	var records: Array = runtime.vm.decode(runtime.code, callback["offset"], callback["length"])
	var messages: Array = []
	for record: Dictionary in records:
		if int(record["op"]) == ScriptVM.OP_INFO_PLAYER:
			messages.append(record["args"])
	var tutorial: Dictionary = runtime.table.procedure("TT_Kompass")
	var tutorial_records: Array = runtime.vm.decode(runtime.code, tutorial["offset"], tutorial["length"])
	var tip: Dictionary = runtime.vm.reachable(tutorial_records, {"tutorial": 0}, host)
	var seen: Dictionary = runtime.vm.reachable(tutorial_records, {"tutorial": 1 << 18}, host)
	expect(tip["ok"] and tip["records"].any(func(r: Dictionary) -> bool: return r["op"] == ScriptVM.OP_DIALOG)
		and seen["ok"] and not seen["records"].any(func(r: Dictionary) -> bool: return r["op"] == ScriptVM.OP_DIALOG),
		"installed compass tutorial only presents help when Tutorial bit18 is clear")
	var boss_callback: Dictionary = runtime.table.procedure("tot1_1")
	var call_site: Dictionary = runtime.vm.decode(runtime.code, boss_callback["offset"], boss_callback["length"])[-1]
	var call_span := {"name": "tot1_1", "offset": call_site["offset"], "length": call_site["length"]}
	var initial: Dictionary = session.snapshot()
	expect(runtime._run(call_span) and host.named_variable("09gruppe")["value"] == 1
		and host.effects[-1].get("resource_key", "") == "res:17632",
		"the installed single-name call runs its callee synchronously: " + runtime.last_error)
	expect(session.restore(JSON.parse_string(JSON.stringify(initial))) == "", "restore before six direct deaths")
	expect(host.named_variable("09gruppe") == {"found": true, "value": 0},
		"installed bootstrap owns counter zero; do not pre-increment it")
	for death: int in 6:
		host.effects.clear()
		expect(host.invoke_death_callback("tot1", id) == "", "installed successive callback admits: " + runtime.last_error)
		expect(host.named_variable("09GRUPPE")["value"] == death + 1, "actual counter increments exactly once")
		expect(host.effects.size() == 1 and host.effects[0]["resource_key"] == str(messages[death][1][1])
			and host.effects[0]["mode"] == int(messages[death][0][1]), "pre-increment equality selects the installed message")
		expect(host.is_running(9) and not host.is_done(9) and (int(host.named_variable("09")["value"]) & 4) == 0,
			"six source-zero callbacks cannot invent equality6 or quest completion")
		if death == 2:
			var state: Dictionary = session.snapshot()
			var retained := runtime.vm.executed
			expect(session.restore(JSON.parse_string(JSON.stringify(state))) == ""
				and session.snapshot() == state and runtime.vm.executed == retained,
				"whole-session JSON restoration retains counter/effects without replaying callbacks")
	var completed_path_before: Dictionary = runtime.snapshot()
	expect(not runtime._preflight(callback) and runtime.snapshot() == completed_path_before,
		"unselected equality6 timer/trigger path remains an explicit pre-mutation refusal")
	var complete_state := session.snapshot()
	expect(not runtime._run(call_span) and runtime.vm.refused_op == 56
		and session.snapshot() == complete_state,
		"the call reaches the timer refusal without committing the callee's earlier effects")
	_condition_arithmetic(host, runtime)
	_calendar_timer(session, runtime, records)
	_runtime_base_trigger(session, runtime, call_span)
	_group_handoff(session, runtime)
	_quest_loss(install, dir)
	finish()

func _quest_loss(install: String, dir: String) -> void:
	var host := QuestCast.new()
	var runtime := Dialogue.new(dir, host, null)
	var quest := 6001
	var hook: Dictionary = runtime.table.hook(quest, Sacred.Vectoren.H_ON_LOSE)
	if not expect(not hook.is_empty() and int(hook["length"]) > 0, "mounted 6001 has a failure hook"):
		return
	host.mark_entered(quest)
	host.mark_entered(1)
	host.activate_quest(quest)
	runtime.current_quest = 1
	var explicit := "360009000b00000000".hex_decode()
	explicit.encode_s32(5, quest)
	var bad := "570009000b07000000360005000b".hex_decode()
	var bare: Dictionary = runtime.table.procedure("od_welfen6001")
	var before: Dictionary = runtime.snapshot()
	expect(not runtime.vm.run(bad, 0, bad.size(), host) and runtime.snapshot() == before,
		"a truncated loss record refuses before an earlier quest effect")
	expect(runtime.vm.run(explicit, 0, explicit.size(), host) and host.is_failed(quest) and not host.is_running(quest)
		and not host.is_done(quest) and host.is_running(1) and host.active_side_quest == -1,
		"explicit loss targets the authored side quest without completing it or touching the current quest")
	expect(host.lines.size() == 1 and host.lines[0]["quest"] == quest
		and str(host.lines[0]["key"]).nocasecmp_to("res:NQ_LOG_QFAIL") == 0,
		"installed 6001 OnLose adds its authored failure page")
	var journal := GameSession.new()
	journal.install = install
	journal.registry = ActorRegistry.new()
	journal.quest_log = host
	var book := preload("res://view/quest_book.gd").new()
	book.set_entries(journal.journal_entries())
	expect(book._index.item_count == 1 and book._index.get_item_text(0).ends_with(" (failed)"),
		"the journal control distinguishes failed quests from completed ones")
	book.free()
	var failed: Dictionary = runtime.snapshot()
	expect(runtime.vm.run(explicit, 0, explicit.size(), host) and runtime.snapshot() == failed,
		"repeated LoseQuest does not rerun OnLose")
	var conflicting: Dictionary = failed.duplicate(true)
	conflicting["completed"].append(quest)
	expect(runtime.restore(conflicting) != "" and runtime.snapshot() == failed,
		"save cannot mark the same quest failed and completed")
	expect(runtime.restore(before) == "" and not host.is_failed(quest)
		and runtime.restore(JSON.parse_string(JSON.stringify(failed))) == "" and runtime.snapshot() == failed,
		"legacy and JSON snapshots restore the distinct journal outcome without replay")
	var bare_records: Array = runtime.vm.decode(runtime.code, bare.get("offset", 0), bare.get("length", 0))
	var bare_loss := bare_records.filter(func(record: Dictionary) -> bool:
		return record["op"] == ScriptVM.OP_LOSE_QUEST and record["length"] == 4)
	expect(runtime.restore(before) == "" and bare_loss.size() == 1
		and runtime._run({"name": bare["name"], "offset": bare_loss[0]["offset"], "length": 4})
		and runtime.snapshot() == failed and runtime.current_quest == 1,
		"mounted bare LoseQuest resolves its calling quest and unwinds the execution context")


func _condition_arithmetic(host: QuestCast, runtime: RefCounted) -> void:
	var vm := ScriptVM.new()
	expect(vm.condition([[0x48, 0], [0x48, "absent"]], {}) == 0, "absent variable does not equal zero")
	expect(vm.condition([[0x48, 6], [0x48, "09GRUPPE"]], host.named_variables()) == 1,
		"equality uses full case-insensitive name")
	expect(vm.condition([[0x48, 6], [0x48, "09gruppeSuffix"]], host.named_variables()) == 0,
		"variable equality is not prefix matching")
	expect(vm.condition([[0x48, "6"], [0x48, "09gruppe"]], host.named_variables()) == -1,
		"unrecovered equality operand refuses instead of coercing")
	expect(vm.condition([[0x48, 0], [0x48, "LOC_RGExample"]], { "loc_rgexample": 0 }) == -1,
		"named-variable equality cannot substitute the unsupported local-region namespace")
	var before: Dictionary = runtime.snapshot()
	var malformed: Array = [
		{"op": ScriptVM.OP_INC_VAR, "args": [[1, "09gruppe"], [11, 1]]},
		{"op": ScriptVM.OP_INC_VAR, "args": [[1, "09gruppe"], [11, "bad"]]}]
	expect(not vm.prepare_records(malformed, host)["ok"] and runtime.snapshot() == before,
		"invalid later arithmetic refuses before the first mutation")
	expect(host.inc_script_var("newCounter", 3) and host.named_variable("NEWCOUNTER")["value"] == 3,
		"native absent-variable insertion retains the supplied amount")
	host.set_script_var("signedCounter", 2147483647)
	expect(host.inc_script_var("SIGNEDCOUNTER", 1) and host.named_variable("signedCounter")["value"] == 2147483647,
		"native signed overflow/decreasing result preserves the previous value")
	host.set_script_var("signedCounter", -1)
	expect(host.inc_script_var("signedCounter", 1) and host.named_variable("signedCounter")["value"] == 0,
		"native increment applies to signed variables")
	var path: Array = [
		{"op": ScriptVM.OP_INC_VAR, "args": [[1, "signedCounter"], [11, 1]]},
		{"op": ScriptVM.OP_IF, "args": [[0x48, 1], [0x48, "SIGNEDCOUNTER"]]},
		{"op": ScriptVM.OP_INC_VAR, "args": [[1, "signedCounter"], [11, 1]]},
		{"op": ScriptVM.OP_ELSE, "args": []}, {"op": ScriptVM.OP_NOP, "args": []}]
	expect(vm.prepare_records(path, host)["ok"] and vm.run_prepared(vm.prepare_records(path, host)["records"], host)
		and host.named_variable("signedCounter")["value"] == 2, "reachability shadows arithmetic before later equality")

	var decrement: Array = [
		{"op": ScriptVM.OP_DEC_VAR, "args": [[1, "SignedCounter"], [11, 3]]},
		{"op": ScriptVM.OP_IF, "args": [[0x48, 0], [0x48, "SIGNEDCOUNTER"]]},
		{"op": ScriptVM.OP_DEC_VAR, "args": [[1, "createdByDecrement"], [11, -2]]},
		{"op": ScriptVM.OP_ELSE, "args": []}, {"op": ScriptVM.OP_NOP, "args": []}]
	var prepared := vm.prepare_records(decrement, host)
	expect(prepared["ok"] and vm.run_prepared(prepared["records"], host)
		and host.named_variable("signedCounter")["value"] == 0
		and host.named_variable("createdByDecrement").get("value") == -2,
		"DecVar clamps existing counters, inserts the literal for absent names and shadows the following IF")
	host.set_script_var("OVERFLOWDEC", 2147483647)
	decrement = [
		{"op": ScriptVM.OP_DEC_VAR, "args": [[1, "overflowdec"], [11, -1]]},
		{"op": ScriptVM.OP_DEC_VAR, "args": [[1, "overflowdec"], [1, "unsupportedVariableOperand"]]}]
	before = runtime.snapshot()
	expect(not vm.prepare_records(decrement, host)["ok"] and runtime.snapshot() == before,
		"an unsupported DecVar operand refuses the entire path before committing a preceding write")
	prepared = vm.prepare_records(decrement.slice(0, 1), host)
	expect(prepared["ok"] and vm.run_prepared(prepared["records"], host)
		and host.named_variable("overflowdec")["value"] == 0,
		"DecVar wraps to signed 32-bit before clamping")

func _calendar_timer(session: GameSession, runtime: RefCounted, counter: Array) -> void:
	var calendar := preload("res://world/native_corpse_environment.gd")
	var initial: Dictionary = calendar.new_game(session.install)
	if not expect(initial.has("state"), "owned world clock binds"): return
	var late: Dictionary = calendar.advance(initial["state"], 57599.0 / 24.0)
	if not expect(late.has("state"), "advance the world clock to the minute before midnight"): return
	session.native_source_context["corpse_environment"] = late["state"]
	var stage: Array = [
		{"op": ScriptVM.OP_INC_VAR, "args": [[1, "09gruppe"], [11, 1]]},
		{"op": ScriptVM.OP_BASE_TRIGGER, "offset": 1701920,
			"args": [[1, "TT_Zeichen"], [12, Vector3i(3232,2520,0)], [13, Vector3i(6500,2527,0)]]}]
	var baseline := session.snapshot()
	expect(not runtime.vm.prepare_records(stage, session.quest_log)["ok"] and session.snapshot() == baseline,
		"an invalid destination in a later rectangular trigger refuses before the counter write")
	var timer: Dictionary = counter.filter(func(row: Dictionary) -> bool: return row["op"] == 56)[0]
	var span := {"name": "tot1", "offset": timer["offset"], "length": timer["length"]}
	if not expect(runtime._run(span), "the installed two-minute calendar timer arms: " + runtime.last_error): return
	var pending := session.snapshot()
	var restore_error := session.restore(JSON.parse_string(JSON.stringify(pending)))
	if not expect(restore_error.is_empty(), "restore a pending timer without executing it: " + restore_error): return
	var help: int = runtime.definition_index("Hilfetext")
	expect(runtime.definitions[help]["state"] != 1029, "loading a pending timer does not present compass help")
	session.sim.last_elapsed = 1.0
	session._advance_calendar()
	expect(runtime.definitions[help]["state"] != 1029, "one intervening minute at midnight is not enough")
	session.sim.last_elapsed = 2.0
	session._advance_calendar()
	expect(runtime.definitions[help]["state"] == 1029 and session.error.is_empty(),
		"the authored arm/CallFunktion chain presents compass help at the second minute: " + session.error)
	var fired: int = runtime.vm.executed
	var consumed := session.snapshot()
	expect(session.restore(JSON.parse_string(JSON.stringify(consumed))).is_empty(), "restore after one delivery")
	session.sim.last_elapsed = 2.5
	session._advance_calendar()
	expect(runtime.vm.executed == fired, "fired calendar timer does not replay on the next minute or after reload")

func _runtime_base_trigger(session: GameSession, runtime: RefCounted, call_span: Dictionary) -> void:
	var host := session.quest_log
	var timer_help := session.take_dialogue_request()
	if timer_help.get("definition") == "Hilfetext":
		var opened: Dictionary = runtime.open_definition("Hilfetext", session.player_id)
		if not expect(opened["ok"] and runtime.choose(0, opened["revision"])["ok"],
				"acknowledging the previously fired compass help releases its modal"): return
	# This source fixture did not play the earlier introduction pages; isolate
	# the exclamation-mark branch without letting an earlier tutorial bit win.
	host.set_script_var("Tutorial", 0)
	var hero := session.registry.get_actor(session.player_id)
	hero.native_movement.bind_position(Vector2(3231.5, 2520.5))
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	session._stamp_native_cell(hero)
	if not expect(runtime._run(call_span) and host.named_variable("09gruppe")["value"] == 7 \
			and (int(host.named_variable("09")["value"]) & 4) != 0,
			"the reached named counter branch arms its retail help rectangle: " + runtime.last_error): return
	var help: int = runtime.definition_index("Hilfetext")
	var pending := session.snapshot()
	if not expect(session.restore(JSON.parse_string(JSON.stringify(pending))).is_empty(), "the armed rectangle persists before crossing"): return
	hero = session.registry.get_actor(session.player_id)
	session._after_native_actor_step(hero.id)
	expect(runtime.definitions[help]["state"] != 1055, "restore and remaining outside the authored rectangle do not dispatch it")
	hero.native_movement.bind_position(Vector2(3232.5, 2520.5))
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	session._after_native_actor_step(hero.id)
	expect(runtime.definitions[help]["state"] == 1055 and session.error.is_empty(),
		"entering the inclusive boundary selects the authored Seraphim help: " + session.error)
	var help_panel: Dictionary = runtime.open_definition("Hilfetext", hero.id)
	if not expect(help_panel["ok"] and not help_panel["texts"].is_empty() \
			and help_panel["texts"][0]["key"] == "TUTORIAL_AUSRUFEZEICHEN" \
			and runtime.choose(0, help_panel["revision"])["ok"],
			"the actual exclamation-mark tutorial opens and retires its own trigger: "
			+ str(help_panel["texts"]) + " " + runtime.last_error): return
	var fired: int = runtime.vm.executed
	hero.native_movement.bind_position(Vector2(3233.5, 2520.5))
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	session._after_native_actor_step(hero.id)
	expect(runtime.vm.executed == fired, "deleted rectangle does not run again in its next cell")

func _group_handoff(session: GameSession, runtime: RefCounted) -> void:
	var host := session.quest_log
	var fixture := preload("res://checks/native_item_fixture.gd")
	var mounted: String = fixture.bind(session)
	if not expect(mounted.is_empty(), "owned combat scene mounts: " + mounted): return
	# Clear the presentation-only fixture binding, then let the source
	# constructors bind the actual novice and all seven authored group actors.
	var novice := host.entry("res:17095")
	session.registry.despawn(int(novice["actor_id"]))
	novice["actor_id"] = 0
	var births := session.materialize_source_actors(9)
	if not expect(births.is_empty(), "owned group10 actors materialize: " + births): return
	for offset: int in [551258, 551298]:
		var lookout := session.registry.get_actor(int(host.entry("startcode:%d" % offset)["actor_id"]))
		if not expect(lookout != null, "the installed Outlaw declaration materializes"): return
		expect(lookout.native_runtime["flags500"] == 1 \
			and lookout.native_runtime["primary_interval516"] == 2.5 \
			and lookout.native_movement.substate254 == 1,
			"the authored Outlaw starts awake before any attack: %d" % offset)
	var before_visibility := session.snapshot()
	var lookout := session.registry.get_actor(int(host.entry("startcode:551258")["actor_id"]))
	var hero := session.registry.get_actor(session.player_id)
	for checkpoint: Array in [[Vector2i(174607, 133591), false], [Vector2i(174509, 134062), true]]:
		hero.native_movement.bind_native_position(checkpoint[0])
		hero.cell = Movement.world_to_cell(checkpoint[0])
		hero.support_ref = lookout.support_ref
		hero.support_layer = lookout.support_layer
		session._stamp_native_cell(hero)
		var reason := session._tick_source_group_primary(lookout)
		expect(reason.is_empty() and (lookout.native_target_id == hero.id) == checkpoint[1],
			"the first Outlaw acquires through the clear approach, not across the wall at the final stop: " + reason)
		if not checkpoint[1]:
			session._advance_source_group_scheduler(lookout, 0.05)
	var formation: Array[ActorState] = [lookout,
		session.registry.get_actor(int(host.entry("startcode:551298")["actor_id"])),
		session.registry.get_actor(int(host.entry("startcode:551098")["actor_id"])), hero]
	for index in formation.size():
		var actor := formation[index]
		if not expect(actor != null, "the installed crowd fixture has all four actors"): return
		var raw := Movement.cell_center(Vector2i(3245 + index, 2489))
		actor.native_movement.bind_native_position(raw)
		actor.cell = Movement.world_to_cell(raw)
		actor.support_ref = 0
		actor.support_layer = 0
		session._stamp_native_cell(actor)
	expect(session._native_los(lookout, hero).get("los", false),
		"an Outlaw can notice the hero through its group's formation")
	var melee := session._melee_context(lookout, hero)
	var swing := lookout.native_melee.request(melee)
	expect(swing.get("outcome") == "refused" and lookout.native_melee.control_identity == 0,
		"the attack must not start through two adjacent creatures: " + str(swing))
	if not expect(session.restore(before_visibility).is_empty(),
		"the installed visibility fixture restores the original encounter"): return
	var authored: Array = session.native_callbacks.filter(func(row: Dictionary) -> bool: return row["procedure"] == "tot1_1")
	if not expect(authored.size() == 1, "the installed seventh actor owns the distinct tot1_1 callback"): return
	var boss := session.registry.get_actor(authored[0]["actor_id"])
	var before_wake := session.snapshot()
	_check_authored_group_wake(session, boss)
	# The separately played fight supplies the lethal receipt; isolate its very next dispatch here.
	boss.native_death_consumed = true
	boss.flags &= ~ActorState.FLAG_ALIVE
	boss.hp = 0
	session._before_actor_tick(boss.id)
	expect(session.error.is_empty() and not boss.native_corpse.requested,
		"a dead ordinary robber does not fail the campaign by requesting family-specific corpse FX: " + session.error)
	session.error = ""
	if not expect(not before_wake.is_empty() and session.restore(before_wake).is_empty(),
			"restore the isolated group-acquisition fixture before the handoff"): return
	boss = session.registry.get_actor(authored[0]["actor_id"])
	_missing_attack_clip(session, boss)
	host.set_script_var("09gruppe", 6)
	var hook := host.invoke_death_callback("tot1_1", boss.id)
	if not expect(hook.is_empty() and host.named_variable("09gruppe")["value"] == 7,
			"the real group owner submits its full installed callback: " + hook): return
	var destination := Vector2i(171864, 132849) # GroupGoto (3202.5,2475.5) * 53.66563, truncated.
	var tasks: Array = session.source_commands.filter(func(row: Dictionary) -> bool: return row.has("raw"))
	expect(not tasks.is_empty() and tasks[0]["raw"] == destination,
		"first live group member receives the authored raw target in registration order: " + str(tasks))
	var victory: Dictionary = runtime.open("res:17095")
	if not expect(victory["ok"] and not victory["choices"].is_empty() \
			and str(victory["choices"][0]["procedure"]).nocasecmp_to("extquest09") == 0,
			"the actual novice offers the installed victory choice: " + runtime.last_error): return
	var next: Dictionary = runtime.choose(0, victory["revision"])
	expect(next["ok"] and host.is_done(9) and host.is_running(11),
		"acknowledging victory ends quest9 and starts the authored quest11: " + runtime.last_error)
	var post := host.entry("res:17085")
	var reason := session.materialize_source_actors(9)
	var commander := session.registry.get_actor(int(post["actor_id"]))
	expect(reason.is_empty() and commander != null and host.active_main_quest == 11 \
			and session.compass_slots()["main"] == Vector2(commander.native_movement.world_position \
				- session.registry.get_actor(session.player_id).native_movement.world_position),
		"quest11 equips its authored command-post actor and compass: " + reason)
	var state := session.snapshot()
	var executed: int = runtime.vm.executed
	if not expect(not state.is_empty(), "the quest11 handoff continuation is serializable: " + session.error): return
	expect(session.restore(JSON.parse_string(JSON.stringify(state))).is_empty() \
			and session.snapshot() == state and runtime.vm.executed == executed and host.is_running(11),
		"quest11 and the pending formation survive reload without replaying their callbacks")

func _check_authored_group_wake(session: GameSession, boss: ActorState) -> void:
	var hero := session.registry.get_actor(session.player_id)
	var nearby := Movement.native_cell(boss.native_movement.world_position) + Vector2i(2, 0)
	hero.native_movement.bind_native_position(Movement.cell_center(nearby))
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	hero.support_ref = boss.support_ref
	hero.support_layer = boss.support_layer
	boss.facing = Vector2.RIGHT
	expect(boss.native_target_id == 0, "the encounter begins without a forced retaliation target")
	# The initial elapsed clock is randomized. Advance just beyond its actual first expiry.
	var wait_seconds := maxf(0.0, float(boss.native_runtime["primary_interval516"]) \
		- float(boss.native_runtime["primary_clock520"]))
	for _tick in ceili((wait_seconds + 0.1) * 60.0):
		session._advance_source_group_scheduler(boss, 1.0 / 60.0)
		if boss.native_movement.substate254 == 1: break
	var arrival := [boss.native_runtime["flags500"], boss.native_movement.state252, boss.native_movement.substate254]
	session._before_actor_tick(boss.id)
	expect(int(session.quest_log.named_variable("onseeall")["value"]) == 2
		and session.quest_log.effects.any(func(row: Dictionary) -> bool: return row.get("name") == "BOSSSERAMAGE"),
		"first direct sight plays the installed mage line and sets bit 1")
	expect(session.error.is_empty() and boss.native_target_id == hero.id \
		and boss.native_movement.state252 == 4 and boss.native_movement.substate254 == 0,
		"the real boss acquires the hero but does not advance pursuit in the same primary dispatch: "
		+ session.error + str([arrival, boss.native_target_id, boss.native_movement.state252,
			boss.native_movement.substate254, session.game_active, boss.hp, boss.native_death_consumed]))
	session._before_actor_tick(boss.id)
	expect(session.error.is_empty() and boss.native_target_id == hero.id \
		and boss.native_movement.state252 == 4 and boss.native_movement.substate254 in [1, 2],
		"pursuit starts on the next primary dispatch: " + session.error + str([boss.native_target_id,
			boss.native_movement.state252, boss.native_movement.substate254]))
	session._stamp_native_cell(hero)
	var origin := boss.native_movement.world_position
	# Use the live movement secondary and mounted occupancy reader, not a guessed path.
	boss.native_pursuit.approach(boss, hero, 0, false)
	var result := NativeRoute.request(boss, boss.native_pursuit.endpoint, session.sim.walk, false,
		session._native_navigation_admission)
	var neighbor := Movement.cell_center(Movement.native_cell(origin) + Vector2i(1, 0))
	expect(not result.has("error") and result["result"] != 0 and result["points"].size() >= 2 \
		and result["points"][0] == origin and result["endpoint"] in [neighbor, hero.native_movement.world_position],
		"authored boss can route over the open step toward the live hero: " + str(result))
	expect(NativeRoute.request(boss, neighbor, session.sim.walk, false)["result"] == 0,
		"newly admitted bodies cannot fall back to static routing without mounted actor admission")
	# After the first route consumes 601, a moving target changes the
	# endpoint without granting the next route another occupancy exemption.
	boss.native_movement.substate254 = 2
	boss.native_pursuit.substate = 1
	boss.native_pursuit.stop_mode = 0 # A close retreat installed no stop radius.
	var farther := origin + Vector2i(350, 0)
	hero.native_movement.bind_native_position(farther)
	hero.cell = Movement.world_to_cell(farther)
	session._stamp_native_cell(hero)
	var context := session._melee_context(boss, hero)
	if not expect(not context.has("error"), str(context)): return
	expect(not session._tick_native_pursuit(boss, hero, 120, context) \
		and boss.native_pursuit.endpoint == farther \
		and boss.native_pursuit.transient_reference == 0 \
		and not boss.native_pursuit.live_stop(farther - Vector2i(50, 0), farther),
		"retargeting the running route does not restore the consumed exemption or invent a stop radius")


func _missing_attack_clip(session: GameSession, boss: ActorState) -> void:
	var hero := session.registry.get_actor(session.player_id)
	var old_cell := hero.cell
	var old_support := hero.support_ref
	var old_layer := hero.support_layer
	var movement := hero.native_movement.snapshot()
	var nearby := Movement.native_cell(boss.native_movement.world_position) + Vector2i(2, 0)
	hero.native_movement.bind_native_position(Movement.cell_center(nearby))
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	hero.support_ref = boss.support_ref
	hero.support_layer = boss.support_layer
	var context := session._melee_context(boss, hero)
	hero.native_movement.restore(movement)
	hero.cell = old_cell
	hero.support_ref = old_support
	hero.support_layer = old_layer
	if not expect(not context.has("error") and context.get("los", false), "authored boss can see the nearby hero: " + str(context.get("error", ""))): return
	var motion := boss.native_motion
	var original := motion.snapshot()
	var action := MeleeAction.new()
	var started := action.request(context)
	if not expect(started.get("outcome") == "started" and motion.snapshot() == original,
			"mode4 requests absent motion99 without replacing the actual boss control: " + str(started)): return
	var saved: Dictionary = JSON.parse_string(JSON.stringify(action.snapshot()))
	var resumed := MeleeAction.new()
	var forged := saved.duplicate()
	forged["motion_id"] = 84 # Authored reference, not an empty attack slot.
	expect(not resumed.restore(forged, motion).is_empty(), "save cannot claim an authored clip was missing")
	if not expect(resumed.restore(saved, motion).is_empty(), "retained animation attack admits JSON continuation"): return
	var received: Array[Dictionary] = []
	for _frame in 180:
		motion.advance(1.0 / 60.0)
		var result := resumed.step(context)
		if result.get("outcome") != "waiting_marker":
			received.assign(result.get("events", []))
			break
	expect(received.size() == 1 and received[0]["target_id"] == hero.id and received[0]["motion"] == original["active"],
		"the retained control produces one impact against the real target")
	var serial := resumed.event_serial
	resumed.cancel()
	expect(resumed.step(context).get("events", []).is_empty() and resumed.event_serial == serial \
		and motion.active_identity == original["active_identity"], "cancel does not restart the borrowed animation or replay the hit")
	expect(motion.restore(original).is_empty(), "restore the placement fixture before continuing the separate handoff check")
