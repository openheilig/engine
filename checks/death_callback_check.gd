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
	_condition_arithmetic(host, runtime)
	finish()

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
