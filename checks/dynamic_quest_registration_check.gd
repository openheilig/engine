extends "res://checks/check.gd"

const Dialogue := preload("res://world/dialogue.gd")
const Fixture := preload("res://checks/native_item_fixture.gd")
const GIVERS := "dynamic_quest_givers"
const HANDLE := "res:DQ1_AUFTRAGGEBER"


func _init() -> void:
	super()
	finish(0 if _check_registration() else 1)


func _check_registration() -> bool:
	var install := ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--install="): install = arg.trim_prefix("--install=")
	if not expect(not install.is_empty(), "pass --install=/path/to/install"): return false
	var manifest := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(manifest).is_empty(), manifest.error_text()): return false
	var session := _session(install)
	if session == null: return false
	var runtime := session.dialogue_runtime
	var cast := session.quest_log
	var trigger: Dictionary = runtime.table.procedure("DQTrgRegion1")
	if not expect(trigger.get("offset") == 587351 and trigger.get("length") == 1108,
			"mounted Region1 declaration owner"): return false
	var declarations: Array = runtime.vm.decode(runtime.code, 587851, 68 + 71 + 70 + 69)
	if not expect(declarations.size() == 4 and runtime.table.dynamic_region(1).get("name") == "Region1",
			"four consecutive authentic Region1 giver records"): return false
	# Use one mounted position from each pool as a fixed fixture. This does not
	# run the Region1 pool draw, its named initializer, or quest generation.
	var positions := {}
	for row: Array in [[537015, 30, "BAUER"], [537408, 33, "ADELIGER"], [537694, 32, "BUERGER"], [537917, 31, "SOLDAT"]]:
		var pool: Array = runtime.vm.decode(runtime.code, row[0], row[1])
		if not expect(pool.size() == 1 and pool[0]["op"] == 108
				and pool[0]["args"][0] == [1, "POOL_RG1_" + row[2]], "mounted pool position fixture"): return false
		var args: Array = pool[0]["args"]
		positions["loc_rg1_" + row[2].to_lower()] = Vector2i(args[1][1], args[2][1])
	session.native_source_context[QuestCast.DEFINED_POSITIONS] = positions
	var before := session.snapshot()
	if not expect(not before.is_empty(), session.error): return false
	for i in declarations.size():
		var record: Dictionary = declarations[i]
		if not expect(record["op"] == ScriptVM.OP_CREATE_NPC and record["args"][0] == [1, HANDLE + str(i + 1)]
				and record["args"][-1] == [21, Vector4i(1, 2, 6, 25)], "original giver handle and tag21"): return false
	if not expect(runtime.vm.run_prepared([declarations[0].duplicate(true)], cast)
			and cast.entry(HANDLE + "1")["actor_id"] == 0
			and not session.native_source_context.has(GIVERS), "declaration alone does not register a giver"): return false
	if not expect(session.restore(before).is_empty(), "reset declaration-only fixture before live admission"): return false
	cast.source_live_births = true
	var truncated: PackedByteArray = runtime.code.slice(587851, 587851 + 67)
	truncated.encode_u16(2, truncated.size()) # Complete frame, only seven tag21 payload bytes.
	var decoded: Array = runtime.vm.decode(truncated, 0, truncated.size())
	var truncated_birth: Dictionary = runtime.vm.prepare(truncated, 0, truncated.size(), cast)
	expect(decoded.is_empty() and not truncated_birth["ok"] and session.snapshot() == before,
		"truncated tag21 fails byte decode and admission without publishing an actor")
	var malformed: Dictionary = declarations[0].duplicate(true)
	malformed["args"][-1][1] = Vector3i(1, 2, 6)
	if not expect(not runtime.vm.prepare_records([malformed], cast)["ok"] and session.snapshot() == before,
			"malformed tag21 refuses the birth without changing source state"): return false
	var sentinel: Dictionary = declarations[0].duplicate(true)
	# The native last tag21 wins. Keep the source position and actor owner.
	sentinel["args"].append([21, Vector4i(0xffff, 2, 6, 25)])
	var sentinel_birth: Dictionary = runtime.vm.prepare_records([sentinel], cast)
	if not expect(sentinel_birth["ok"] and runtime.vm.run_prepared(sentinel_birth["records"], cast)
			and cast.entry(HANDLE + "1")["actor_id"] != 0 and not session.native_source_context.has(GIVERS),
			"the sentinel suppresses registration, not actor publication"): return false
	if not expect(session.restore(before).is_empty(), "reset sentinel fixture before authored births"): return false
	var births: Dictionary = runtime.vm.prepare_records(declarations, cast)
	if not expect(births["ok"] and not session.native_source_context.has(GIVERS),
			"whole-hook birth admission does not register givers: " + cast.fill_error): return false
	if not expect(runtime.vm.run_prepared(births["records"], cast), "publish admitted source births: " + cast.fill_error): return false
	cast.source_live_births = false
	var rows: Array = []
	for i in declarations.size():
		var actor_id: int = cast.entry(HANDLE + str(i + 1))["actor_id"]
		var actor: ActorState = session.registry.get_actor(actor_id)
		if not expect(actor != null and actor.native_reference != actor_id, "registration is owned by the published source actor"): return false
		rows.append(Vector4i(actor.native_reference, 2, 6, 25))
	if not expect(session.native_source_context.get(GIVERS) == {1: rows},
			"publish tag21 tuples under authored region id 1 in birth order"): return false
	var after_births := session.snapshot()
	var named_call: Array = runtime.vm.decode(runtime.code, 587586, 19)
	var ordinary: Dictionary = runtime.vm.prepare_records(named_call, cast, PackedInt32Array(), runtime._resolve_named_call)
	var generation: Array = runtime.vm.decode(runtime.code, 588543, 9)
	if not expect(ordinary["ok"] and ordinary["records"].is_empty()
			and generation.size() == 1 and generation[0]["args"] == [[11, 1]]
			and not runtime.vm.prepare_records(generation, cast)["ok"]
			and runtime.vm.refused_op == 25 and session.snapshot() == after_births,
			"ordinary opcode22 ignores the guarded pool initializer; authored opcode25 remains refused"): return false
	var validation := _session(install)
	if validation == null: return false
	var good := validation.restore(after_births)
	if not expect(good.is_empty(), "cold restore accepts natural append order: " + good): return false
	var bad_offset := _changed_giver(after_births, HANDLE + "1", 587919, false)
	expect(validation.restore(bad_offset).contains("dynamic quest giver") and validation.snapshot() == after_births,
		"same-tuple Region1 constructor for a different handle cannot replace the original")
	var missing_tag := _changed_giver(after_births, HANDLE + "1", 587851, true)
	_set_givers(missing_tag, {1: rows.slice(1)})
	expect(validation.restore(missing_tag).contains("dynamic quest giver") and validation.snapshot() == after_births,
		"stripping the claimed tag and row cannot hide the mounted constructor's registration")
	var shuffled := after_births.duplicate()
	_set_givers(shuffled, {1: [rows[2], rows[1], rows[0], rows[3]]})
	expect(validation.restore(shuffled).contains("dynamic quest giver") and validation.snapshot() == after_births,
		"cold restore rejects shuffled native references with no recorded giver removal")
	if not expect(validation.quest_log.delete_npc(HANDLE + "2"), "remove the middle giver in a separate lifetime"): return false
	var after_middle_removal := validation.snapshot()
	var moved_prefix := after_middle_removal.duplicate()
	_set_givers(moved_prefix, {1: [rows[3], rows[2], rows[0]]})
	expect(validation.restore(moved_prefix).contains("dynamic quest giver") and validation.snapshot() == after_middle_removal,
		"a later qualified removal cannot move the surviving prefix ahead of its slot")
	var remaining := [rows[3], rows[1], rows[2]]
	if not expect(cast.delete_npc(HANDLE + "1") and session.native_source_context[GIVERS] == {1: remaining},
			"object deletion swaps the last giver into the removed slot"): return false
	var saved := session.snapshot()
	if not expect(not saved.is_empty(), session.error): return false
	var cold := _session(install)
	if cold == null: return false
	# Deleting A after B, C, or D produces BCD, CBD, or DBC respectively.
	for order: Array in [rows.slice(1), [rows[2], rows[1], rows[3]], remaining]:
		var candidate := saved.duplicate()
		_set_givers(candidate, {1: order})
		var reason := cold.restore(JSON.parse_string(JSON.stringify(candidate)))
		if not expect(reason.is_empty() and cold.native_source_context.get(GIVERS) == {1: order}
				and cold._actor_by_source_reference(rows[0].x) == null,
				"cold restore preserves each reachable one-deletion order: " + reason): return false
	var impossible := saved.duplicate()
	_set_givers(impossible, {1: [rows[2], rows[3], rows[1]]})
	if not expect(cold.restore(impossible).contains("dynamic quest giver") and cold.native_source_context[GIVERS] == {1: remaining},
			"cold restore rejects CDB after only A was removed without changing the admitted vector"): return false
	var world: Dictionary = ActorState.decode_source_data(saved["native_world"])
	for invalid: Dictionary in [{0: remaining}, {1: remaining.slice(1)}, {1: remaining + [rows[0]]},
			{1: [rows[3], rows[3], rows[2]]}, {1: [Vector4i(rows[3].x, 2, 6, 24), rows[1], rows[2]]}]:
		world["context"][GIVERS] = invalid
		var bad := saved.duplicate()
		bad["native_world"] = var_to_bytes(world).hex_encode()
		if not expect(cold.restore(bad).contains("dynamic quest giver")
				and cold.native_source_context[GIVERS] == {1: remaining},
				"cold restore refuses corrupt region/reference/operand without publishing it"): return false
	if not expect(cold.quest_log.delete_npc(HANDLE + "2") and cold.quest_log.delete_npc(HANDLE + "3")
			and cold.quest_log.delete_npc(HANDLE + "4")
			and cold.native_source_context[GIVERS] == {1: []}, "native object removal leaves an empty authored region vector"): return false
	var empty_result := validation.restore(cold.snapshot())
	if not expect(empty_result.is_empty() and validation.native_source_context.get(GIVERS) == {1: []},
			"cold restore retains the empty region only after its final native removal: " + empty_result): return false
	print("dynamic_quest_registration_check OK: authored append, all one-delete swap orders, impossible order refusal and cold restore")
	return true


func _set_givers(snapshot: Dictionary, regions: Dictionary) -> void:
	var world: Dictionary = ActorState.decode_source_data(snapshot["native_world"])
	world["context"][GIVERS] = regions
	snapshot["native_world"] = var_to_bytes(world).hex_encode()


func _changed_giver(snapshot: Dictionary, handle: String, offset: int, strip_tag: bool) -> Dictionary:
	var bad := snapshot.duplicate(true)
	for entry: Dictionary in bad["cast"]:
		if entry["handle"] != handle: continue
		var declaration: Dictionary = ActorState.decode_source_data(entry["creation"])
		declaration["source_offset"] = offset
		if strip_tag: declaration["tags"].pop_back()
		entry["creation"] = var_to_bytes(declaration).hex_encode()
		for actor: Dictionary in bad["actors"]:
			if actor["id"] != entry["actor_id"]: continue
			var runtime: Dictionary = ActorState.decode_source_data(actor["native_source"]["runtime"])
			runtime["source_offset"] = offset
			runtime["creation_tags"] = declaration["tags"].duplicate(true)
			actor["native_source"]["runtime"] = var_to_bytes(runtime).hex_encode()
	return bad

func _session(install: String) -> GameSession:
	var session := GameSession.new_game(install, Vector2(3394.5, 2608.5))
	if not expect(session.error.is_empty(), session.error): return null
	var setup := Fixture.bind(session)
	if not expect(setup.is_empty(), setup): return null
	var directory := install.path_join("bin/type_npc_seraphim")
	var runtime := Dialogue.new(directory, session.quest_log, Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	session.quest_log.bind_runtime(session)
	if not expect(runtime.bootstrap(session._source_bootstrap), runtime.last_error): return null
	session.dialogue_runtime = runtime
	return session
