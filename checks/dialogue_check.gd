extends "res://checks/check.gd"
## Real Dwarf bootstrap, installed prose, callback hooks and durable state.
## godot --headless --path godot-port --script checks/dialogue_check.gd
const VM := preload("res://world/script.gd")
const Cast := preload("res://world/quest_cast.gd")
const Dialogue := preload("res://world/dialogue.gd")
const Session := preload("res://world/game_session.gd")
const Start := preload("res://formats/startcode.gd")
const Resources := preload("res://formats/resources.gd")
const Registry := preload("res://world/actor_registry.gd")

class GridAdmission extends Walkable:
	func _init() -> void:
		super(null)
	func is_open(_x: int, _y: int) -> bool:
		return true

func _init() -> void:
	super()
	var install := Sacred.find_install()
	assert(install != "", "requires retail install")
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish(1)
		return
	var dir := install.path_join("bin/type_npc_zwerg")
	var host := Cast.new()
	var session := Session.new()
	session.quest_log = host
	session.registry = Registry.new()
	session.install = install
	session.player_id = session.registry.spawn(8, Vector2(3349.5, 2534.5), 100, 100)
	session.registry.get_actor(session.player_id).native_type = 8
	host.bind_runtime(session)
	var res := Resources.new(install.path_join("scripts/us/global.res"))
	var runtime := Dialogue.new(dir, host, res)
	var start := Start.new(dir)
	expect(runtime.bootstrap(start), "bootstrap refused: %s" % runtime.last_error)
	expect(host.named_variable("03") == {"found": true, "value": 1}, "03 bit zero not seeded")
	expect(host.entry("RES:17085").get("cell") == Vector2i(3349, 2534), "Romata identity/cell lost")
	expect(runtime.start_quest(1), "Dwarf OnEnter1 refused: %s" % runtime.last_error)
	var romata := host.entry("res:17085")
	var actor := session.registry.spawn(297, Vector2(romata["cell"]), 100, 100)
	expect(host.bind_actor("res:17085", actor), "Romata registry binding failed")
	var weston := host.entry("res:17437")
	var weston_actor := session.registry.spawn(297, Vector2(weston["cell"]), 100, 100)
	host.bind_actor("res:17437", weston_actor)
	var opened := runtime.open("RES:17085")
	expect(opened.get("ok", false), "Romata open refused: %s" % opened)
	expect(opened.get("texts", []).size() == 1 and opened.get("choices", []).size() == 1, "missing prose/choice")
	var unknown := ""
	for probe in 256:
		var candidate := "dialogue_negative_control_%d" % probe
		if res.by_name(candidate).is_empty():
			unknown = candidate
			break
	var retained_texts: Array = runtime.texts.duplicate(true)
	expect(not unknown.is_empty() and not runtime.append_text([[0x1e, "res:" + unknown]])
		and runtime.texts == retained_texts, "unresolved named resources never become placeholder prose")
	if not opened.get("choices", []).is_empty():
		expect(opened["choices"][0]["procedure"] == "trigger03", "wrong initial branch")
		expect(opened["texts"][0]["key"] == "HQ_3_1_4_DWA_NPC_AUFTRAG_QSTART", "wrong installed prose key")
		expect(not str(opened["texts"][0]["text"]).is_empty(), "installed prose unresolved")
		var chosen := runtime.choose(0, int(opened["revision"]))
		expect(chosen.get("ok", false), "trigger03 refused: %s" % chosen)
		expect(session.hero_gold == 2300, "GiveGold did not change real session purse")
		expect(int(host.named_variable("03")["value"]) == 3, "Q3 callback did not set bit one")
		expect(host.is_done(1) and host.is_running(3), "native quest lifecycle not durable")
		expect(session.registry.get_actor(weston_actor) == null, "DelNPC did not retire Weston actor")
		expect(host.quest_targets.get(3, {}).get("cell") == Vector2i(3217, 2771), "compass position missing")
		var again := runtime.open("res:17085")
		expect(again.get("ok", false) and again.get("choices", [])[0]["procedure"] == "btn_HQNEW_OK", "Q3 flag did not select open-quest branch")
		session.registry.get_actor(actor).hp = 0
		var refused_state := runtime.snapshot()
		expect(not runtime.choose(0, int(again["revision"])).get("ok", false)
			and runtime.snapshot() == refused_state and session.hero_gold == 2300,
			"retired presentation owner cannot execute a retained installed callback")
		session.registry.get_actor(actor).hp = 100
		expect(runtime.choose(0, int(again["revision"])).get("ok", false), "verified NOP callback refused")
		expect(session.hero_gold == 2300, "OK replayed reward")
		var fragment := runtime.snapshot()
		expect(runtime.validate_bindings(fragment, host.cast, session.registry.ids()) == "", "valid native shared-definition bindings rejected")
		_json_roundtrip(runtime, host, session, fragment)
		var bad := fragment.duplicate(true)
		bad["cast_bindings"]["Res:17085"]["actor_id"] = 999999
		expect(not runtime.validate_bindings(bad, host.cast, session.registry.ids()).is_empty(), "missing registry actor accepted")
		var untouched := runtime.snapshot()
		bad = fragment.duplicate(true)
		var bound: int = host.entry("res:17085")["dialogue"]
		bad["definitions"][bound]["procedure"] = int(bad["definitions"][bound]["procedure"]) + 1
		expect(not runtime.restore(bad).is_empty() and runtime.snapshot() == untouched, "foreign definition mutated live dialogue state")
		host.completed.clear()
		expect(runtime.restore(fragment) == "", "dialogue durable fragment failed restore")
		expect(host.is_done(1) and runtime.open("res:17085").get("choices", [])[0]["procedure"] == "btn_HQNEW_OK", "restore changed causal branch")
	_conditions()
	_callback_definition_context(runtime)
	_seraphim_acknowledgement(install)
	host.mark_entered(5001)
	var before_fanfare := host.effects.size()
	expect(runtime.end_quest(5001) and host.is_done(5001) and runtime.end_quest(5001),
		"the authored side quest transitions to completed once")
	expect(host.effects.size() == before_fanfare + 1 and host.effects.back().get("kind") == "QuestFanfare",
		"successful side-quest completion queues one native fanfare, not one per repeated EndQuest")
	print("dialogue_check OK Romata installed text, trigger03, purse, registry, flags and restore")
	finish()

func _json_roundtrip(runtime, host, session, fragment: Dictionary) -> void:
	var parsed: Variant = JSON.parse_string(JSON.stringify(fragment))
	if not expect(parsed is Dictionary, "real dialogue JSON roundtrip did not parse"):
		return
	expect(runtime.validate_bindings(parsed, host.cast, session.registry.ids()) == "", "integral JSON floats rejected")
	expect(runtime.restore(parsed) == "", "JSON dialogue restore failed")
	expect(runtime.snapshot() == fragment, "JSON roundtrip changed durable dialogue state")
	expect(host.entry("res:17085")["actor_id"] is int and host.entry("res:17085")["dialogue"] is int, "JSON binding numbers were not normalized")
	expect(host.lines.all(func(line: Dictionary) -> bool: return line["quest"] is int and line["kind"] is int), "JSON quest book numbers were not normalized")
	var before: Dictionary = runtime.snapshot()
	for invalid in [0.5, NAN, INF, "1", true]:
		var bad: Dictionary = parsed.duplicate(true)
		bad["definitions"][int(host.entry("res:17085")["dialogue"])]["state"] = invalid
		expect(not runtime.restore(bad).is_empty() and runtime.snapshot() == before, "invalid definition numeric state mutated session")
	var fractional: Dictionary = parsed.duplicate(true)
	fractional["cast_bindings"]["Res:17085"]["actor_id"] = 1.5
	expect(not runtime.validate_bindings(fractional, host.cast, session.registry.ids()).is_empty(), "fractional actor binding accepted")
	expect(not runtime.restore(fractional).is_empty() and runtime.snapshot() == before, "fractional binding mutated session")

func _conditions() -> void:
	var vm := VM.new()
	var host := Cast.new()
	# Installed procedure: absent variables must fail BOTH bit predicates.
	var a := [[0x49, 0], [0x49, "Absent"], [0x4a, 1], [0x4a, "Absent"]]
	expect(vm.condition(a, host.named_variables()) == 0, "missing variable accepted")
	expect(vm.condition([[0x4a, 0], [0x4a, "Absent"]], host.named_variables()) == 0, "missing variable satisfied IsNotVarBit")
	host.set_script_var("CaseSensitiveSpelling", 0)
	expect(vm.condition([[0x4a, 0], [0x4a, "casesensitivespelling"]], host.named_variables()) == 1, "case insensitive existing variable failed")
	host.set_script_var("SignedBits", -1)
	expect(host.reset_var_bit("signedbits", 31) and host.named_variable("SignedBits")["value"] == 2147483647,
		"ResetVarBit clears the x86 signed32 high bit")
	expect(host.reset_var_bit("SignedBits", 33) and host.named_variable("SignedBits")["value"] == 2147483645,
		"ResetVarBit uses the native low-five-bit shift count")
	var before := host.named_variables()
	expect(not host.reset_var_bit("Missing", 1) and host.named_variables() == before,
		"ResetVarBit cannot invent an absent variable")
	# IF false -> ELSE/NOP: unsupported unreachable opcode must not reject.
	var code := PackedByteArray([58, 0, 12, 0, 0x49, 0, 0, 0, 0, 65, 0, 0, 139, 0, 4, 0, 59, 0, 4, 0, 62, 0, 4, 0])
	expect(vm.run(code, 0, code.size(), host), "native unreachable opcode rejected")
	host.set_var("A", 0)
	expect(not vm.run(code, 0, code.size(), host) and vm.refused_op == 139, "executed unsupported opcode skipped")

## The real zero-operand EndQuest must end callback quest1, not newly started9.
func _seraphim_acknowledgement(install: String) -> void:
	var session := Session.new_game(install, Vector2(3236.5, 2511.5))
	if not expect(session.error == "", "actual Seraphim session initializes"):
		return
	var host := session.quest_log
	host.bind_runtime(session)
	var dir := install.path_join("bin/type_npc_seraphim")
	var runtime := Dialogue.new(dir, host, Resources.new(install.path_join("scripts/us/global.res")))
	session.dialogue_runtime = runtime
	if not expect(runtime.bootstrap(Start.new(dir)) and runtime.start_quest(1),
			"installed Seraphim opening executes: %s" % runtime.last_error):
		return
	var request: Dictionary = session.take_dialogue_request()
	if not expect(not request.is_empty() and request["owner_id"] == session.player_id
			and request["definition"] == "Pre_Tutorial" and request["handle"] == "",
			"installed startup requests active-hero self dialogue"):
		return
	var intro: Dictionary = runtime.open_definition(request["definition"], request["owner_id"])
	if not expect(intro.get("ok", false) and intro["choices"][0]["procedure"] == "Tutorial_Trigger"
			and intro["owner_id"] == session.player_id, "ordinary installed tutorial opens with hero owner"):
		return
	var intro_revision: int = intro["revision"]
	expect(runtime.choose(0, intro_revision).get("ok", false), "ordinary first acknowledgement runs Tutorial_Trigger")
	request = session.take_dialogue_request()
	if not expect(not request.is_empty() and request["definition"] == "Hilfetext",
			"first acknowledgement sources Hilfetext request"):
		return
	var help: Dictionary = runtime.open_definition(request["definition"], request["owner_id"])
	if not expect(help.get("ok", false) and help["choices"].size() == 2 and not session.game_active,
			"installed help pauses the clock and supplies both native choices"):
		return
	expect(runtime.definitions[runtime.definition_index("Hilfetext")]["state"] == 1035,
		"numeric SetIcon writes the current hero definition")
	expect(host.hero_definition == ""
		and runtime.definitions[runtime.definition_index("Pre_Tutorial")]["actor_id"] == session.player_id
		and runtime.definitions[runtime.definition_index("Hilfetext")]["actor_id"] == session.player_id,
		"producer clears hero dialogue while retaining both real definition back-references")
	var paused := session.snapshot()
	var invalid := paused.duplicate(true)
	for actor: Dictionary in invalid["actors"]:
		if int(actor["id"]) == session.player_id:
			actor["native_movement"]["state252"] = 0
	expect(session.restore(invalid).contains("deferred native idle") and session.snapshot() == paused,
"an absent control outside the startup dialogue is rejected transactionally")
	var paused_error := session.restore(JSON.parse_string(JSON.stringify(paused)))
	var resumed := runtime.result()
	if not expect(paused_error == "" and not session.game_active \
			and resumed["definition"] == "Hilfetext" and resumed["owner_id"] == session.player_id \
			and resumed["choices"] == help["choices"] and resumed["texts"] == help["texts"],
			"paused help restore retains its real resume acknowledgement: %s" % paused_error):
		return
	expect(session.registry.get_actor(session.player_id).native_motion.active == 0,
"paused Help restores the absence of an animation control")
	expect(not runtime.choose(1, help["revision"]).get("ok", false),
		"restore invalidates the old presentation callback revision")
	help = runtime.result()
	var triggers_before: int = host.base_triggers.size()
	expect(runtime.choose(1, help["revision"]).get("ok", false) and session.game_active,
		"second acknowledgement runs TT_KEINEMEHR and resumes the clock")
	session.after_tick()
	expect(host.base_triggers.size() < triggers_before,
		"real installed base-trigger records are deleted, not acknowledged by a no-op")
	var after_help: Dictionary = session.snapshot()
	expect(not runtime.choose(1, help["revision"]).get("ok", false) and session.snapshot() == after_help,
		"duplicate tutorial acknowledgement is transactional")
	var novice := host.entry("res:17095")
	var cell: Vector2 = Movement.world_to_cell(novice["spawn_world"])
	var id := session.registry.spawn(679, cell, 20, 20)
	var actor := session.registry.get_actor(id)
	if not expect(session.bind_native_actor(actor, 679) == ""
			and host.bind_actor("res:17095", id), "real novice profile and handle bind"):
		return
	var opened := runtime.open("res:17095")
	if not expect(opened.get("ok", false) and opened["choices"].size() == 1,
			"installed ordinary Seraphim conversation opens: %s" % opened.get("error", "")):
		return
	var revision: int = opened["revision"]
	var chosen := runtime.choose(0, revision)
	if not expect(chosen.get("ok", false),
			"installed ordinary acknowledgement executes: %s" % chosen.get("error", "")):
		return
	expect(host.is_done(1) and host.is_running(9) and not host.is_done(9),
		"callback association ends tutorial1 without ending newly started quest9")
	expect(host.named_variable("09") == {"found": true, "value": 3},
		"actual quest9 OnEnter produces the native acknowledgement bit transition")
	expect(host.entry("res:17095")["actor_id"] == id
		and host.entry("res:17095")["dialogue"] == runtime.definition_index("auftrag09"),
		"acknowledgement rebinds the same live novice, not a replacement actor")
	expect(host.quest_targets.get(9, {}).get("cell") == Vector2i(3201, 2473),
		"two-operand compass belongs to its procedure quest9")
	var retained := session.snapshot()
	var stale := runtime.choose(0, revision)
	expect(not stale.get("ok", false) and session.snapshot() == retained,
		"stale acknowledgement cannot repeat effects or alter durable state")
	expect(session.source_commands.map(func(command: Dictionary) -> int: return int(command["kind"])) == [1, 9, 1],
		"actual quest9 preserves Goto, queued source Teleport, Goto order")
	expect(session.source_commands[0]["cell"] == Vector2i(3237, 2519)
		and session.source_commands[1]["cell"] == Vector2i(3237, 2520)
		and session.source_commands[2]["cell"] == Vector2i(3237, 2524),
		"source destinations retain installed ordering without immediate relocation")
	var restore_problem := session.restore(JSON.parse_string(JSON.stringify(retained)))
	expect(restore_problem == "" and session.snapshot() == retained,
		"pending source FIFO and hero definition binding survive real JSON restore: %s" % restore_problem)
	_malformed_presentations(session, retained, id)
	expect(session.request_talk(id).get("ok", false) and session.take_dialogue_request().is_empty(),
		"talk click queues an approach rather than remotely opening the NPC")
	var pending := session.snapshot()
	session.cancel_talk()
	expect(session.snapshot()["script_lifetime"]["talk"].get("primary", -1) == 0
		and session.snapshot()["script_lifetime"]["talk"]["target_id"] == 0,
		"ordinary cancellation retires the retained talk command")
	restore_problem = session.restore(JSON.parse_string(JSON.stringify(pending)))
	expect(restore_problem == "" and session.snapshot() == pending,
		"pending talk survives save/restore: %s" % restore_problem)
	_before_movement_handoff(session, id)
	session.move_command(Vector2i(3238, 2512))
	expect(session.snapshot()["script_lifetime"]["talk"]["target_id"] == 0,
		"ordinary ground movement supersedes pending talk")
	var before_refusal := session.snapshot()
	var refused := before_refusal.duplicate(true)
	refused["dialogue"]["source_state"]["commands"][1]["kind"] = 99
	expect(session.restore(refused) != "" and session.snapshot() == before_refusal,
		"unsupported saved actor task refuses before any live mutation")

func _before_movement_handoff(session: GameSession, target_id: int) -> void:
	var saved := session.snapshot()
	var original_walk := session.sim.walk
	var original_path := session.sim.path_window
	var original_focus := session.sim.focus_actor_id
	session.sim.walk = GridAdmission.new()
	session.sim.path_window = PathWindow.new(session.sim.walk)
	session.sim.focus_actor_id = session.player_id
	var hero := session.registry.get_actor(session.player_id)
	var target := session.registry.get_actor(target_id)
	var target_world := target.native_movement.world_position
	hero.native_movement.bind_native_position(target_world + Vector2i(0, -113), hero.facing)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	var before := hero.native_movement.world_position
	expect(session.request_talk(target_id).get("ok", false), "ordinary primary talk request admits real bound novice")
	# A pre-existing secondary destination must be stopped by KiTalk before it
	# can spend this update's budget. after_tick polling moves first and fails.
	session.sim.pending_goal_actor_id = hero.id
	session.sim.pending_goal = Vector2i(floori(target.cell.x), floori(target.cell.y))
	session.sim.tick_once(session.registry, hero.cell, 0.125)
	var request := session.take_dialogue_request()
	expect(not request.is_empty() and int(request["owner_id"]) == target_id
		and hero.native_movement.world_position == before,
		"before-movement handoff queues actual NPC dialogue without spending secondary travel")
	expect(session.snapshot()["script_lifetime"]["talk"]["target_id"] == target_id,
		"dialogue enqueue cannot prematurely complete primary/secondary talk ownership")
	expect(hero.native_motion.queued == 177 and hero.native_motion.queued_repetitions == 10000,
"ordinary novice handoff installs the hero's long-running native TALK control")
	var opened: Dictionary = session.dialogue_runtime.open(request["handle"])
	if expect(opened.get("ok", false), "real novice owns the handed-off conversation"):
		session._after_talk_tick()
		session.sim.tick_once(session.registry, hero.cell, 0.25)
		session.sim.tick_once(session.registry, hero.cell, 0.016)
		expect(hero.native_motion.action_name() == "TALK" and hero.native_motion.sample_active == 177 \
				and hero.native_movement.world_position == before,
			"visible conversation samples TALK after its blend without moving the hero")
		session.dialogue_runtime.close()
		session._after_talk_tick()
		expect(hero.native_motion.queued == 2 and hero.native_runtime["secondary"] == 0,
			"retiring the actual presentation releases TALK and requests ordinary idle")
	session.sim.walk = original_walk
	session.sim.path_window = original_path
	session.sim.focus_actor_id = original_focus
	var restore_reason := session.restore(JSON.parse_string(JSON.stringify(saved)))
	expect(restore_reason == "" and session.snapshot() == saved,
		"chronology consumer restores all prior seams/tick/state: %s" % restore_reason)

func _callback_definition_context(runtime) -> void:
	var opened: Dictionary = runtime.open("res:17085")
	if not expect(opened.get("ok", false), "context regression opens a live installed definition"):
		return
	# Authored bytecode exercises the admitted single-number state operation,
	# not a replacement retail route or a mock forwarding assertion.
	var bytes := PackedByteArray()
	bytes.resize(9)
	bytes.encode_u16(0, VM.OP_DIALOG_STATE)
	bytes.encode_u16(2, bytes.size())
	bytes[4] = 11
	bytes.encode_s32(5, 777)
	var name := "__authored_definition_state_callback__"
	runtime.table._by_name[name] = {"name": name, "offset": runtime.code.size(),
		"length": bytes.size(), "quest": -1}
	runtime.code.append_array(bytes)
	runtime.choices[0]["procedure"] = name
	var index: int = runtime.definition_index(opened["definition"])
	var previous: String = runtime.current_definition
	var result: Dictionary = runtime.choose(0, opened["revision"])
	expect(result.get("ok", false) and runtime.definitions[index]["state"] == 777 \
		and runtime.current_definition == previous,
		"button state operation uses and unwinds its active definition context")

func _malformed_presentations(session, valid: Dictionary, actor_id: int) -> void:
	var before: Dictionary = session.snapshot()
	var refused := valid.duplicate(true)
	refused["dialogue"]["source_state"]["commands"][0].erase("origin")
	refused["dialogue"]["source_state"]["commands"][0]["unknown_origin"] = null
	var why: String = session.restore(refused)
	expect(why != "" and session.snapshot() == before,
		"unknown field cannot substitute the nullable Goto origin or allow partial mutation")
	var reset: String = session.restore(JSON.parse_string(JSON.stringify(valid)))
	expect(reset == "", "valid source state remains restorable after refusal: %s" % reset)
	session.enqueue_dialogue("auftrag09", actor_id, "res:17095")
	var queued: Dictionary = session.snapshot()
	refused = queued.duplicate(true)
	refused["dialogue"]["cast_bindings"] = []
	why = session.restore(refused)
	expect(why != "" and session.snapshot() == queued,
		"queued NPC request validates its binding container before dereferencing or mutating")
	expect(session.restore(JSON.parse_string(JSON.stringify(valid))) == "",
		"valid dialogue remains loadable after malformed binding refusal")
