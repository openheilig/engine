extends "res://checks/check.gd"

const Dialogue := preload("res://world/dialogue.gd")
const Fixture := preload("res://checks/native_item_fixture.gd")


func _init() -> void:
	super()
	finish(0 if _check_dispatch() else 1)


func _check_dispatch() -> bool:
	var install := ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--install="): install = arg.trim_prefix("--install=")
	if not expect(not install.is_empty(), "pass --install=/path/to/install"): return false
	var manifest := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(manifest).is_empty(), manifest.error_text()): return false
	var session := _session(install)
	if session == null: return false
	var runtime := session.dialogue_runtime
	var startup25: Variant = _generation_offsets(session._source_bootstrap.code)
	var functions25: Variant = _generation_offsets(runtime.code)
	if not expect(startup25 == PackedInt32Array() and functions25 is PackedInt32Array
			and functions25.size() == 22 and functions25[0] == 588543,
			"mounted StartCode has no opcode25; FunkCode has 22 Region DQ dispatches"): return false
	var owned := {}
	for region in range(1, 24):
		if region == 14: continue # The mounted table has no Region14 generator.
		var owner: Dictionary = runtime.table.procedure("DQStartRegion%d" % region)
		if not expect(not owner.is_empty(), "find region generation owner"): return false
		var body: Array = runtime.vm.decode(runtime.code, owner["offset"], owner["length"])
		var dispatches := body.filter(func(frame: Dictionary) -> bool: return frame["op"] == 25)
		if not expect(dispatches.size() == 1 and functions25.has(dispatches[0]["offset"]),
				"each generation frame belongs to a distinct ordinary-disallowed procedure"): return false
		owned[dispatches[0]["offset"]] = true
	if not expect(owned.size() == functions25.size(), "every opcode25 is covered by the gated owners"): return false
	var before := session.snapshot()
	if not expect(not before.is_empty() and _check_gate(session), "live Region1 ordinary call boundary"): return false
	var cold := _session(install)
	if cold == null: return false
	var problem := cold.restore(JSON.parse_string(JSON.stringify(before)))
	if not expect(problem.is_empty() and cold.snapshot() == before, "cold checkpoint: " + problem): return false
	if not expect(_check_gate(cold) and cold.snapshot() == before,
			"cold boundary stays closed without duplicating actors, quest state or draws"): return false
	print("dynamic_quest_dispatch_check OK startup_op25=0 ordinary_gated_op25=22 cold_unchanged=true")
	return true


func _check_gate(session: GameSession) -> bool:
	var runtime := session.dialogue_runtime
	var cast := session.quest_log
	var before := session.snapshot()
	# A distinct declaration-only value makes even a write of the source's
	# default coordinates observable. Restore the test's local input afterward.
	var positions: Dictionary = cast.positions
	cast.positions = positions.duplicate()
	cast.positions["LOC_RG1_DUNGEONZIEL1"] = Vector2i(1, 1)
	var unchanged_positions: Dictionary = cast.positions.duplicate()
	# Real call frames from Region1Init, Region1Enter and befriedet_rg1.
	for row: Array in [[588608, 19, "InitRg01Pools"], [588647, 18, "DQTrgRegion1"],
			[588763, 20, "DQStartRegion1"], [588798, 20, "DQStartRegion1"], [319561, 20, "DQStartRegion1"]]:
		var call: Array = runtime.vm.decode(runtime.code, row[0], row[1])
		if not expect(call.size() == 1 and call[0]["op"] == 22 and call[0]["args"] == [[1, row[2]]],
				"the mounted script reaches %s via ordinary CallFunktion" % row[2]): return false
		var path: Dictionary = runtime.vm.prepare_records(call, cast, PackedInt32Array(), runtime._resolve_named_call)
		expect(path["ok"] and path["records"].is_empty() and runtime.vm.run_prepared(path["records"], cast),
			"opcode22 ignores the refused call without entering its body")
		var scanned: bool = cast._import_declarations(call, {})
		expect(scanned and cast.positions == unchanged_positions and session.snapshot() == before,
			"bootstrap declaration scanning cannot enter refused %s" % row[2])
	cast.positions = positions
	for name: String in ["InitRg01Pools", "DQTrgRegion1", "DQStartRegion1"]:
		var procedure: Dictionary = runtime.table.procedure(name)
		var executed: bool = runtime._run_named_event(procedure, session.player_id)
		expect(not executed and runtime.last_error.contains("ordinary WorkFunktion") and session.snapshot() == before,
			"direct ordinary owner refuses %s before its body; executed=%s" % [name, executed])
	if not expect(not runtime._resolve_named_call("holerg01suchrichtung").is_empty(),
			"ordinary resolution does not hide the adjacent direction procedure"): return false
	var generation: Array = runtime.vm.decode(runtime.code, 588543, 9)
	return expect(not runtime.vm.prepare_records(generation, cast)["ok"] and runtime.vm.refused_op == 25
		and session.snapshot() == before, "an isolated generation frame remains unsupported and inert")


func _generation_offsets(bytes: PackedByteArray) -> Variant:
	var offsets := PackedInt32Array()
	var p := 0
	while p + 4 <= bytes.size():
		var width := bytes.decode_u16(p + 2)
		if width < 4 or p + width > bytes.size(): return null
		if bytes.decode_u16(p) == 25: offsets.append(p)
		p += width
	return offsets if p == bytes.size() else null


func _session(install: String) -> GameSession:
	var session := GameSession.new_game(install, Vector2(3394.5, 2608.5))
	if not expect(session.error.is_empty(), session.error): return null
	var problem := Fixture.bind(session)
	if not expect(problem.is_empty(), problem): return null
	var directory := install.path_join("bin/type_npc_seraphim")
	var runtime := Dialogue.new(directory, session.quest_log, Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	session.quest_log.bind_runtime(session)
	if not expect(runtime.bootstrap(session._source_bootstrap), runtime.last_error): return null
	session.dialogue_runtime = runtime
	return session
