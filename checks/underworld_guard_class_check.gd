extends "res://checks/check.gd"
## Mounted Dwarf guard and ghost factions. Optional read-only fixtures:
## --uw-guard-arrival, --uw-valor-arrival, --uw-valor-post-fight (each =<absolute file>).
const Dialogue := preload("res://world/dialogue.gd")
const ItemFixture := preload("res://checks/native_item_fixture.gd")
const ARRIVAL_DIGEST := "82b4e302a52818e53d6f289f40d1d361a619e72975777ea6a748ff0bbfd5a5b1"
const GUARD_OFFSETS := [59333, 59381]
const VALOR := "res:17793"
const POST_FIGHT_DIGEST := "1dba643b16950bebddbc434622b7f3736befa4026c4fa3ecb009035f5c559c18"

func _init() -> void:
	super()
	_run.call_deferred()

func _run() -> void:
	_exercise()
	finish()

func _exercise() -> void:
	var install := Sacred.find_install()
	var manifest := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(not install.is_empty() and Sacred.Pak.configure_profile(manifest).is_empty(), "mount Gold"): return
	var fresh := _setup(install, 0)
	if fresh == null: return
	var cast := fresh.quest_log
	var dialogue: Dialogue = fresh.dialogue_runtime
	_friendly_valor(fresh, "fresh")
	if not _guards(fresh, "fresh", true): return
	var born := fresh.snapshot()
	expect(fresh.native_encounter_quest == 9 and fresh.native_callbacks == [
		_guard_callback(fresh._actor_by_source_reference(fresh.native_source_context["groups29968"][1101][0])),
		_guard_callback(fresh._actor_by_source_reference(fresh.native_source_context["groups29968"][1101][1]))],
		"both mounted births register gd_1101 without selecting Quest 11")
	var cold := _mount(install, true)
	if cold == null: return
	var reason := cold.restore(JSON.parse_string(JSON.stringify(born, "", true, true)))
	_friendly_valor(cold, "fresh reload")
	if not expect(reason.is_empty() and cold.snapshot() == born, "existing class14 roundtrips exactly: " + reason): return
	var refs: Array = fresh.native_source_context["groups29968"][1101]
	var rng: int = fresh.ambient.rng_state
	var hero := fresh.registry.get_actor(fresh.player_id)
	var seen := fresh._tick_authored_sight(fresh._actor_by_source_reference(refs[1]), hero)
	if not expect(seen.is_empty() and cast.is_running(11) and fresh.ambient.rng_state == rng,
			"real sight starts Quest 11 and reaches command256 without drawing RNG: " + seen): return
	for reference: int in refs:
		var actor := fresh._actor_by_source_reference(reference)
		expect(actor.native_target_id == hero.id and actor.native_movement.state252 in [4, 8]
				and actor.native_runtime["class"] == 14, "OnEnter keeps faction and targets HERO")
	expect(fresh._actor_by_source_reference(refs[0]).native_runtime["flags500"] == 0x400001
			and fresh._actor_by_source_reference(refs[1]).native_runtime["flags500"] == 1,
			"sight consumes only its own flag, not tag18's low word")
	var before_attack := fresh.snapshot()
	var attack := fresh.request_attack(fresh._actor_by_source_reference(refs[0]).id)
	expect(hero.native_motion.weapon_mode == 13 and not attack["ok"] and fresh.snapshot() == before_attack,
		"targeted pistol attack refuses before installing an impossible melee command")
	print("underworld-guard-class\tOnEnter_command256=2")
	var control := dialogue.vm.decode(dialogue.code, 87983, 44)
	var plan := dialogue.vm.prepare_records(control, cast)
	if not expect(control.size() == 1 and control[0]["args"].has([8, 0]) and control[0]["args"].has([18, 0])
			and plan["ok"] and dialogue.vm.run_prepared(plan["records"], cast),
			"execute the real same-type group5402 control: %s %s" % [plan.get("error", ""), cast.fill_error]): return
	reason = fresh.materialize_source_actors(9)
	if not expect(reason.is_empty(), "mount the real group5402 control: " + reason): return
	var other: Array = fresh.native_source_context["groups29968"].get(5402, [])
	if not expect(other.size() == 1, "unrelated group owns one authored control"): return
	var ordinary := fresh._actor_by_source_reference(other[0])
	expect(ordinary.native_type == 197 and ordinary.native_runtime["source_offset"] == 87983
			and ordinary.native_runtime["class"] == 14 and ordinary.native_profile["class"] == 14
			and fresh.is_hostile(ordinary.id), "ordinary tag8 makes the guard hostile without admitting a Valor callback")
	expect(dialogue.table.procedure("od_garde").get("quest") != 9 and fresh.native_encounter_quest == 9 \
			and not fresh.native_callbacks.any(func(row: Dictionary) -> bool: return row["actor_id"] == ordinary.id),
			"the real unrelated tag5 od_garde still requires its selected encounter")
	_check_callback_order_with_other_births(fresh, cold, born, int(dialogue.table.procedure("od_garde")["quest"]))
	_deferred_guard(install, cold)
	_high_difficulty(install)
	_other_valor_birth(install)
	for difficulty: int in [3, 4]:
		_valor_difficulty(install, difficulty)
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--uw-guard-arrival="):
			_legacy(cold, arg.trim_prefix("--uw-guard-arrival="))
		elif arg.begins_with("--uw-valor-arrival="):
			_restore_valor_fixture(cold, arg.trim_prefix("--uw-valor-arrival="), false)
		elif arg.begins_with("--uw-valor-post-fight="):
			_restore_valor_fixture(cold, arg.trim_prefix("--uw-valor-post-fight="), true)

func _check_callback_order_with_other_births(fresh: GameSession, cold: GameSession, born: Dictionary, quest: int) -> void:
	var reason := fresh.restore(born)
	if not expect(reason.is_empty(), "reset mounted creation controls: " + reason): return
	reason = fresh.materialize_source_actors(quest)
	if not expect(reason.is_empty(), "select the real od_garde encounter: " + reason): return
	var dialogue: Dialogue = fresh.dialogue_runtime
	for _i in 2:
		var plan := dialogue.vm.prepare_records(dialogue.vm.decode(dialogue.code, 87983, 44), fresh.quest_log)
		if not expect(plan["ok"] and dialogue.vm.run_prepared(plan["records"], fresh.quest_log),
				"birth a mounted od_garde control under its own encounter"): return
	reason = fresh.materialize_source_actors(quest)
	if not expect(reason.is_empty(), "materialize the two od_garde controls: " + reason): return
	var unrelated := fresh.native_callbacks.filter(func(row: Dictionary) -> bool: return row["procedure"] == "od_garde")
	var guards := fresh.native_callbacks.filter(func(row: Dictionary) -> bool: return row["procedure"] == "gd_1101")
	if not expect(unrelated.size() == 2 and guards.size() == 2, "both pairs have genuine pending rows"): return
	var partial := fresh.snapshot()
	var world: Dictionary = ActorState.decode_source_data(partial["native_world"])
	world["callbacks"] = [unrelated[1], guards[1], unrelated[0]]
	partial["native_world"] = var_to_bytes(world).hex_encode()
	reason = cold.restore(partial)
	if not expect(reason.is_empty(), "repair with unrelated mounted registrations: " + reason): return
	expect(cold.native_callbacks.filter(func(row: Dictionary) -> bool: return row["procedure"] == "gd_1101") == guards \
			and cold.native_callbacks.filter(func(row: Dictionary) -> bool: return row["procedure"] == "od_garde") \
				== [unrelated[1], unrelated[0]],
			"insert the missing earlier guard without sorting existing unrelated registrations")


func _setup(install: String, difficulty: int, materialize: bool = true) -> GameSession:
	var session := _mount(install, false, difficulty)
	if session == null: return null
	var cast := session.quest_log
	var dialogue: Dialogue = session.dialogue_runtime
	# The real ritual has retired these two opening handles before Quest 11 is set up.
	for handle: String in ["res:17790", "res:17801"]:
		if not cast.entry(handle).is_empty() and not expect(cast.delete_npc(handle), "retire " + handle): return null
	if not expect(dialogue.setup_quest(11, true), "run mounted Quest 11 setup: " + dialogue.last_error): return null
	if not materialize: return session
	var reason := session.materialize_source_actors(9)
	return session if expect(reason.is_empty(), "mount both real guard births: " + reason) else null

func _deferred_guard(install: String, cold: GameSession) -> void:
	var partial := _setup(install, 0, false)
	if partial == null: return
	# In declaration-only setup, an unmaterialized guard owns no native reference yet.
	var declarations := partial.quest_log.cast.filter(func(row: Dictionary) -> bool:
		return row["creation"]["source_offset"] in GUARD_OFFSETS)
	if not expect(declarations.size() == 2 and declarations[0]["actor_id"] == 0
			and declarations[1]["actor_id"] == 0, "mounted setup has two deferred guard declarations"): return
	partial.native_encounter_quest = 9
	var reason := partial._materialize_source_entry(declarations[0], false)
	if not expect(reason.is_empty(), "first guard commits while second stays deferred: " + reason): return
	var saved := partial.snapshot()
	reason = cold.restore(JSON.parse_string(JSON.stringify(saved, "", true, true)))
	expect(reason.is_empty() and cold.snapshot() == saved,
			"cold load accepts the lone authenticated birth with its other declaration still deferred: " + reason)

func _mount(install: String, cold: bool, difficulty: int = 0) -> GameSession:
	var export_path := ""
	if not cold:
		for name: String in ["hero06.pax", "hero07.pax"]:
			var path := install.path_join("save").path_join(name)
			if Sacred.Hero.new(path).class_dir() == "type_npc_zwerg": export_path = path
		if not expect(not export_path.is_empty(), "owned Dwarf export"): return null
	var tree := install.path_join("bin/addon/type_npc_zwerg")
	var start := Sacred.Startcode.new(tree)
	var session := GameSession.restore_candidate(install, "hero03.ptx", "underworld", difficulty) if cold \
		else GameSession.new_game(install, Vector2(2330, 1245), export_path, "hero03.ptx", difficulty, "underworld")
	if not expect(session.error.is_empty(), session.error): return null
	if cold:
		var world := Sacred.World.new(install.path_join("world"))
		var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
		var walk := Walkable.new(world)
		walk.interior = Interior.new(world, statics, Interior.Triggers.new(install.path_join("world/triggers.pak")))
		session.sim.interior = walk.interior
		session.sim.walk = walk
		session.sim.path_window = PathWindow.new(walk)
	else:
		var reason := ItemFixture.bind(session)
		if not expect(reason.is_empty(), reason): return null
	session._source_bootstrap = start
	session.quest_log.bind_runtime(session)
	session.dialogue_runtime = Dialogue.new(tree, session.quest_log,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	if not expect(session.dialogue_runtime.bootstrap(start), session.dialogue_runtime.last_error): return null
	return session

func _guards(session: GameSession, phase: String, unsighted: bool) -> bool:
	var refs: Array = session.native_source_context["groups29968"].get(1101, [])
	var hero := session.registry.get_actor(session.player_id)
	if not expect(refs.size() == 2 and hero.native_type == 8 and session._ambient_class_of(197) == 7,
			phase + " mounted Dwarf, base class 7 and exact two-member roster"): return false
	var passed := true
	for i in refs.size():
		var guard := session._actor_by_source_reference(refs[i])
		var runtime := guard.native_runtime
		var tags: Array = [[2, 197], [4, Vector3i(2327, 1246, 0) if i == 0 else Vector3i(2326, 1244, 0)],
			[96, "tq_11"], [17, 1101], [5, "gd_1101"], [3, 45], [8, 0], [18, 0]]
		var label := "%s guard @%d" % [phase, GUARD_OFFSETS[i]]
		passed = expect(guard.native_type == 197 and runtime["source_offset"] == GUARD_OFFSETS[i]
				and runtime["creation_tags"] == tags and runtime["group"] == 1101,
				label + " retains exact mounted source operands") and passed
		passed = expect(runtime["class"] == 14 and guard.native_profile["class"] == 14
				and runtime["hostile_to_current_hero"] == true and session.is_hostile(guard.id)
				and session._source_event_adapter._hostility(hero, guard).get("hostile") == true
				and session._source_event_adapter._hostility(guard, hero).get("hostile") == true,
				label + " is runtime/profile class14 and ordinarily hostile in both directions (class=%s)" % runtime["class"]) and passed
		passed = expect((runtime["flags500"] & 0xffff) == 1 and (runtime["flags512"] & 0x40) == 0
				and (not unsighted or runtime["flags500"] == 0x400001),
				label + " keeps independent tag18 and sight flags, with flags512 bit64 cleared") and passed
	print("underworld-guard-class\tphase=%s\trefs=%s\tpass=%s" % [phase, refs, passed])
	return passed

func _legacy(cold: GameSession, path: String) -> void:
	var digest := FileAccess.get_sha256(path)
	if not expect(path.is_absolute_path() and digest == ARRIVAL_DIGEST, "explicit retained arrival has its original SHA-256"): return
	var old: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not expect(old is Dictionary and old["schema"] == 17, "actual schema-17 arrival envelope"): return
	var expected := {}
	for row: Dictionary in old["actors"]:
		if row["native_type"] != 197: continue
		var source: Dictionary = row["native_source"]
		var runtime: Dictionary = ActorState.decode_source_data(source["runtime"])
		var profile: Dictionary = ActorState.decode_source_data(source["profile"])
		if not expect(runtime["class"] == 7 and profile["class"] == 7
				and runtime["hostile_to_current_hero"] == false, "unchanged input has the pre-fix class7 packet"): return
		var migrated := row.duplicate(true)
		runtime["class"] = 14
		runtime["hostile_to_current_hero"] = true
		profile["class"] = 14
		migrated["native_source"]["runtime"] = var_to_bytes(runtime).hex_encode()
		migrated["native_source"]["profile"] = var_to_bytes(profile).hex_encode()
		expected[int(row["id"])] = migrated
	if not expect(expected.size() == 2, "legacy source contains both unmodified guard packets"): return
	var original: Dictionary = old.duplicate(true)
	var reason := cold.restore(old)
	if not expect(reason.is_empty() and old == original, "real old arrival cold-loads without altering its input: " + reason): return
	if not _guards(cold, "legacy", true): return
	var saved := cold.snapshot()
	# Both sides must use JSON's numeric/container types; source Variant packets stay byte-exact.
	var saved_json: Dictionary = JSON.parse_string(JSON.stringify(saved, "", true, true))
	var compared := 0
	for row: Dictionary in saved_json["actors"]:
		if not expected.has(int(row["id"])): continue
		expect(row == expected[int(row["id"])], "migration preserves all non-faction guard fields, HP and saved controls")
		compared += 1
	expect(compared == 2, "both exact legacy actor IDs survived the cold switch")
	var old_world: Dictionary = ActorState.decode_source_data(old["native_world"])
	var saved_world: Dictionary = ActorState.decode_source_data(saved["native_world"])
	var callbacks := [
		{"actor_id": 8, "source_ref": 135, "procedure": "gd_1101", "source_offset": 59333},
		{"actor_id": 9, "source_ref": 136, "procedure": "gd_1101", "source_offset": 59381}]
	expect(old_world["encounter_quest"] == 9 and old_world["callbacks"].is_empty()
			and old_world["transitions"].is_empty(), "actual pre-death arrival has no registration or receipt")
	expect(saved_json["ambient_source"] == old["ambient_source"] and saved_json["cast"] == old["cast"]
			and saved_world["encounter_quest"] == 9
			and saved_world["transitions"] == old_world["transitions"]
			and saved_world["pending_events"] == old_world["pending_events"]
			and saved_world["next_reference"] == old_world["next_reference"],
			"migration preserves encounter 9, allocator, RNG, cast, transition receipts and pending attack packets")
	if not expect(saved_world["callbacks"] == callbacks, "actual encounter-9 arrival stages both exact gd_1101 registrations"): return
	var forged: Dictionary = old.duplicate(true)
	var id: int = expected.keys()[0]
	for row: Dictionary in forged["actors"]:
		if row["id"] != id: continue
		var runtime: Dictionary = ActorState.decode_source_data(row["native_source"]["runtime"])
		runtime["creation_tags"][6] = [7, 0]
		row["native_source"]["runtime"] = var_to_bytes(runtime).hex_encode()
	for entry: Dictionary in forged["cast"]:
		if entry["actor_id"] != id: continue
		var creation: Dictionary = ActorState.decode_source_data(entry["creation"])
		creation["tags"][6] = [7, 0]
		entry["creation"] = var_to_bytes(creation).hex_encode()
	var before_registry := cold.registry
	reason = cold.restore(forged)
	expect(not reason.is_empty() and cold.registry == before_registry and cold.snapshot() == saved,
			"forged synchronized constructor tags are refused atomically: " + reason)
	var registered := saved
	var registration_reason := cold.restore(JSON.parse_string(JSON.stringify(registered, "", true, true)))
	if not expect(registration_reason.is_empty() and cold.snapshot() == saved,
			"existing exact Quest 11 registrations reload in encounter 9 without duplication: " + registration_reason): return
	var registered_snapshot := cold.snapshot()
	var incompatible: Array[int] = []
	var forged_type: Dictionary = old.duplicate()
	old_world["callbacks"] = incompatible
	forged_type["native_world"] = var_to_bytes(old_world).hex_encode()
	_reject_callback_snapshot(cold, registered_snapshot, forged_type, "empty Array[int] on the actual arrival")
	_reject_callback_world(cold, registered_snapshot, "callbacks", [callbacks[1], callbacks[0]],
		"already reversed exact guard registrations")
	for index in 2:
		var partial: Dictionary = old.duplicate()
		var plain := [callbacks[index]]
		var typed: Array[Dictionary] = [callbacks[index]]
		old_world["callbacks"] = plain if index == 0 else typed
		partial["native_world"] = var_to_bytes(old_world).hex_encode()
		var admitted := cold.restore(partial)
		expect(admitted.is_empty() and cold.native_callbacks == callbacks,
			"partial %s guard vector recovers exact birth order: %s" % ["plain" if index == 0 else "typed", admitted])
	expect(cold.snapshot() == registered_snapshot, "partial repair normalizes without unrelated save changes")
	var registry := cold.registry
	var swapped := registered.duplicate(true)
	var declarations := {}
	var origins := {}
	var other := {GUARD_OFFSETS[0]: GUARD_OFFSETS[1], GUARD_OFFSETS[1]: GUARD_OFFSETS[0]}
	for entry: Dictionary in old["cast"]:
		if not expected.has(int(entry["actor_id"])): continue
		var creation: Dictionary = ActorState.decode_source_data(entry["creation"])
		declarations[creation["source_offset"]] = entry["creation"]
		origins[creation["source_offset"]] = entry["spawn_world"]
	for entry: Dictionary in swapped["cast"]:
		if not expected.has(int(entry["actor_id"])): continue
		var creation: Dictionary = ActorState.decode_source_data(entry["creation"])
		entry["creation"] = declarations[other[creation["source_offset"]]]
	for row: Dictionary in swapped["actors"]:
		if not expected.has(int(row["id"])): continue
		var runtime: Dictionary = ActorState.decode_source_data(row["native_source"]["runtime"])
		var creation: Dictionary = ActorState.decode_source_data(declarations[other[runtime["source_offset"]]])
		runtime["source_offset"] = creation["source_offset"]
		runtime["creation_tags"] = creation["tags"]
		row["native_source"]["runtime"] = var_to_bytes(runtime).hex_encode()
	var world: Dictionary = ActorState.decode_source_data(swapped["native_world"])
	var swapped_callbacks := 0
	for callback: Dictionary in world["callbacks"]:
		if not expected.has(int(callback["actor_id"])): continue
		callback["source_offset"] = other[callback["source_offset"]]
		swapped_callbacks += 1
	if not expect(declarations.size() == 2 and swapped_callbacks == 2, "both genuine guard births and callbacks were exchanged"): return
	swapped["native_world"] = var_to_bytes(world).hex_encode()
	var swapped_reason := cold.restore(swapped)
	expect(not swapped_reason.is_empty() and cold.registry == registry and cold.snapshot() == registered_snapshot,
			"swapped genuine frames and callbacks must not reassign the two immutable birth positions: " + swapped_reason)
	print("underworld-guard-class\tswapped_constructor_refusal=%s" % swapped_reason)
	for entry: Dictionary in swapped["cast"]:
		if not expected.has(int(entry["actor_id"])): continue
		var creation: Dictionary = ActorState.decode_source_data(entry["creation"])
		entry["spawn_world"] = origins[creation["source_offset"]]
	world["callbacks"].clear() # Even staged repairs must not escape a later birth-order refusal.
	swapped["native_world"] = var_to_bytes(world).hex_encode()
	var wrong_order_input := swapped.duplicate(true)
	var order_reason := cold.restore(swapped)
	expect(order_reason == "saved Valor guards reverse their mounted constructor birth order" \
			and swapped == wrong_order_input and cold.registry == registry and cold.snapshot() == registered_snapshot,
			"swapping matching origins too must not reverse the guards' native birth order: " + order_reason)
	print("underworld-guard-class\tswapped_birth_order_refusal=%s" % order_reason)
	_check_legacy_callbacks(cold, registered, callbacks)
	expect(FileAccess.get_sha256(path) == digest, "the explicitly loaded arrival bytes are unchanged")
	print("underworld-guard-class\tlegacy_sha256=%s\tcorrupt_refusal=%s" % [digest, reason])

func _guard_callback(actor: ActorState) -> Dictionary:
	return {"actor_id": actor.id, "source_ref": actor.native_reference, "procedure": "gd_1101",
		"source_offset": actor.native_runtime["source_offset"]}

func _check_legacy_callbacks(cold: GameSession, registered: Dictionary, callbacks: Array) -> void:
	const NOTICE := "res:HQ_1_1_INFO_TALK_TO_VALORGHOST"
	for index in 2:
		var failure := cold.restore(registered)
		if not expect(failure.is_empty(), "reset the legacy arrival: " + failure): return
		var hero := cold.registry.get_actor(cold.player_id)
		var bound := cold._bind_source_adapters(true)
		if not expect(bound.is_empty(), "bind mounted LOS and event metadata: " + bound): return
		cold._bind_sim_hooks()
		cold.sim.tick_once(cold.registry, hero.cell)
		cold.after_tick()
		if not expect(cold.error.is_empty() and cold.quest_log.is_running(11) and cold.native_encounter_quest == 9,
				"the retained movement starts the mounted Quest 11 while encounter stays 9: " + cold.error): return
		var first := cold.registry.get_actor(callbacks[index]["actor_id"])
		var survivor := cold.registry.get_actor(callbacks[1 - index]["actor_id"])
		var before := cold.snapshot()
		if index == 0:
			_reject_callback_world(cold, before, "callbacks", [callbacks[0], callbacks[0]], "duplicate pending identity")
			for patch: Dictionary in [{"source_ref": 136}, {"source_offset": 59381}, {"procedure": "tq_11"},
					{"actor_id": 1, "source_ref": 1}]:
				var forged: Dictionary = callbacks[0].duplicate()
				forged.merge(patch, true)
				_reject_callback_world(cold, before, "callbacks", [forged, callbacks[1]], "forged pending %s" % patch)
			_reject_callback_world(cold, before, "transitions",
				[{"kind": "callback", "victim": 8, "source_ref": 135, "procedure": "gd_1101", "error": ""}],
				"receipt on a living guard")
			cold.native_callbacks.clear() # Reproduce the old writer's missing registrations, not a forged receipt.
			first.hp = 0
			cold._consume_native_death(first, hero)
			var old_dead := cold.snapshot()
			var old_transitions := cold.native_transitions.duplicate(true)
			var old_candidate := _mount(cold.install, true)
			if old_candidate == null: return
			failure = old_candidate.restore(old_dead)
			if not expect(failure.is_empty() and old_candidate.native_callbacks == [callbacks[1]] \
					and old_candidate.native_transitions == old_transitions \
					and old_candidate.registry.get_actor(first.id).native_death_consumed \
					and old_candidate.native_source_context["groups29968"][1101] == [135, 136] \
					and not old_candidate.native_source_context.has("valor_group_compass"),
					"legacy dead guard stays dead without synthesized receipt or GroupDead: " + failure): return
			var last := old_candidate.registry.get_actor(survivor.id)
			last.hp = 0
			old_candidate._consume_native_death(last, old_candidate.registry.get_actor(old_candidate.player_id))
			var receipts := _callback_receipts(old_candidate)
			var after_old_death := old_candidate.snapshot()
			failure = cold.restore(after_old_death)
			if not expect(failure.is_empty() and old_candidate.error.is_empty() and receipts.size() == 1 \
					and receipts[0]["source_ref"] == 136 and receipts[0]["error"] == "" \
					and cold.snapshot() == after_old_death and not cold.native_source_context["groups29968"].has(1101),
					"only the later live death dispatches; its genuine pruning survives another cold load: " + failure): return
			var forged_terminal := after_old_death.duplicate(true)
			for row: Dictionary in forged_terminal["actors"]:
				if row["id"] != last.id: continue
				var runtime: Dictionary = ActorState.decode_source_data(row["native_source"]["runtime"])
				runtime["group"] = 1101
				row["native_source"]["runtime"] = var_to_bytes(runtime).hex_encode()
			var world: Dictionary = ActorState.decode_source_data(forged_terminal["native_world"])
			world["context"]["groups29968"][1101] = [136]
			forged_terminal["native_world"] = var_to_bytes(world).hex_encode()
			_reject_callback_snapshot(cold, after_old_death, forged_terminal,
				"terminal ref136 receipt is not a pruning witness while its owner stays in group 1101")
			var shifted: Array = old_candidate.native_transitions.duplicate(true)
			for row: Dictionary in shifted:
				if row["kind"] == "reward" and row["event"]["source_ref"] == 135:
					row["event"]["word2"] = 136
			_reject_callback_world(cold, after_old_death, "transitions", shifted,
				"a generation receipt with a mismatched lethal reward reference is not a pruning witness")
			failure = cold.restore(before)
			if not expect(failure.is_empty(), "return to untouched pre-death continuation: " + failure): return
			hero = cold.registry.get_actor(cold.player_id)
			first = cold.registry.get_actor(callbacks[index]["actor_id"])
			survivor = cold.registry.get_actor(callbacks[1 - index]["actor_id"])
		# Enter the real lethal consumer after damage, not a substituted script executor.
		first.hp = 0
		cold._consume_native_death(first, hero)
		var receipt := {"kind": "callback", "victim": first.id, "source_ref": first.native_reference,
			"procedure": "gd_1101", "error": ""}
		if not expect(cold.error.is_empty() and cold.native_callbacks == [callbacks[1 - index]] \
				and _callback_receipts(cold) == [receipt] and first.native_runtime["group"] == 0 \
				and cold.native_source_context["groups29968"][1101] == [survivor.native_reference] \
				and cold.native_source_context["valor_group_compass"]["reference"] == survivor.native_reference \
				and cold.quest_log.entry("res:17793")["dialogue"] == 0,
				"first guard %d dispatches once; GroupDead advertises only the survivor: %s" % [first.native_reference, cold.error]): return
		var between := cold.snapshot()
		var cold_next := _mount(cold.install, true)
		if cold_next == null: return
		failure = cold_next.restore(JSON.parse_string(JSON.stringify(between, "", true, true)))
		if not expect(failure.is_empty() and cold_next.snapshot() == between and cold_next.native_encounter_quest == 9,
				"cold load between deaths in either order preserves pending and delivered identities: " + failure): return
		if index == 0:
			_reject_callback_world(cold_next, between, "callbacks", callbacks, "pending row on the consumed guard")
			for patch: Dictionary in [{"victim": 1}, {"source_ref": 136}, {"source_ref": "135"},
					{"procedure": "tq_11"}, {"error": 0}]:
				var transitions: Array = cold.native_transitions.duplicate(true)
				for row: Dictionary in transitions:
					if row["kind"] == "callback": row.merge(patch, true)
				_reject_callback_world(cold_next, between, "transitions", transitions, "forged delivered %s" % patch)
			var repeated: Array = cold.native_transitions.duplicate(true)
			repeated.append(receipt)
			_reject_callback_world(cold_next, between, "transitions", repeated, "duplicate delivered identity")
		hero = cold_next.registry.get_actor(cold_next.player_id)
		survivor = cold_next.registry.get_actor(survivor.id)
		var valor := cold_next.registry.get_actor(cold_next.quest_log.entry("res:17793")["actor_id"])
		survivor.hp = 0
		cold_next._consume_native_death(survivor, hero)
		cold_next._consume_native_death(survivor, hero)
		var final_receipt := {"kind": "callback", "victim": survivor.id, "source_ref": survivor.native_reference,
			"procedure": "gd_1101", "error": ""}
		if not expect(cold_next.error.is_empty() and cold_next.native_callbacks.is_empty() \
				and _callback_receipts(cold_next) == [receipt, final_receipt] \
				and not cold_next.native_source_context["groups29968"].has(1101) \
				and not cold_next.native_source_context.has("valor_group_compass") \
				and Movement.native_cell(valor.native_movement.world_position) == Vector2i(2320, 1246) \
				and cold_next.quest_log.entry("res:17793")["dialogue"] == cold_next.dialogue_runtime.definition_index("dlg_valor_hq_11") \
				and cold_next.quest_log.quest_targets.get(11, {}).get("handle") == "res:17793" \
				and cold_next.quest_log.effects.filter(func(row: Dictionary) -> bool:
					return row.get("kind") == "InfoPlayer" and row.get("mode") == 0 and row.get("resource_key") == NOTICE).size() == 1,
				"final guard %d dispatches the single exact mounted Valor handoff: error=%s receipts=%s raw=%s target=%s" \
					% [survivor.native_reference, cold_next.error, _callback_receipts(cold_next),
						valor.native_movement.world_position, cold_next.quest_log.quest_targets.get(11)]): return
		var landed := cold_next.snapshot()
		failure = cold.restore(JSON.parse_string(JSON.stringify(landed, "", true, true)))
		if not expect(failure.is_empty() and cold.snapshot() == landed, "cold load after the real handoff: " + failure): return
		if index == 0:
			var missing_final := cold_next.native_transitions.filter(func(row: Dictionary) -> bool: return row != final_receipt)
			_reject_callback_world(cold, landed, "transitions", missing_final,
				"ref135's earlier callback cannot explain ref136's later receipt-less prune")
		print("underworld-guard-callback\tencounter=9\tdelivery_order=%d,%d" % [first.native_reference, survivor.native_reference])

func _callback_receipts(session: GameSession) -> Array:
	return session.native_transitions.filter(func(row: Dictionary) -> bool: return row["kind"] == "callback")

func _reject_callback_world(cold: GameSession, before: Dictionary, key: String, rows: Array, label: String) -> void:
	var forged := before.duplicate()
	var world: Dictionary = ActorState.decode_source_data(forged["native_world"])
	world[key] = rows
	forged["native_world"] = var_to_bytes(world).hex_encode()
	_reject_callback_snapshot(cold, before, forged, label)

func _reject_callback_snapshot(cold: GameSession, before: Dictionary, forged: Dictionary, label: String) -> void:
	var input := forged.duplicate(true)
	var registry := cold.registry
	var reason := cold.restore(forged)
	expect(not reason.is_empty() and cold.registry == registry and cold.snapshot() == before and forged == input,
			label + " refuses without mutating input or admitted state: " + reason)

func _high_difficulty(install: String) -> void:
	var high := _setup(install, 3)
	if high == null or not _guards(high, "difficulty3 fresh", true): return
	var cold := _mount(install, true, 3)
	if cold == null: return
	var refs: Array = high.native_source_context["groups29968"][1101]
	var routed := high._actor_by_source_reference(refs[0])
	var target := high._actor_by_source_reference(refs[1])
	var repaired_profiles := {}
	# Generate the pre-fix class7 cache from these real births and their same mounted sources.
	for guard: ActorState in [routed, target]:
		repaired_profiles[guard.id] = guard.native_profile
		guard.native_runtime["class"] = 7
		guard.native_runtime["hostile_to_current_hero"] = false
		var old := ActorStats.native_profile(high._native_creatures, guard.native_type, guard.native_profile_level,
			high._native_balance, 3, [], guard.native_runtime)
		if not expect(not old.has("error") and old["hp_max"] < guard.hp_max
				and old["movement"] != guard.native_profile["movement"], "difficulty3 class7 owns different derived life/movement"): return
		guard.native_profile = old
		guard.hp_max = old["hp_max"]
		guard.hp = guard.hp_max - 37
		guard.native_runtime["hp_cache"] = guard.hp
		var move := guard.native_movement
		var why := move.configure(move.walk_speed, move.run_speed, old["movement"],
			move.actor_multiplier, move.game_speed, move.mode)
		if not expect(why.is_empty() and (move.creature_flags & 0x80) == 0,
				"old cache owns the prepared rate and uses ordinary nonpersistent steering: " + why): return
	routed.native_pursuit.approach(routed, target, 25, false)
	var route := NativeRoute.request(routed, target.native_movement.world_position, high.sim.walk,
		false, high._native_navigation_admission)
	if not expect(route.get("result") != 0 and route["points"].size() >= 2,
			"mounted route produces a resumable path: %s" % route): return
	routed.native_pursuit.install(route, high.sim.tick)
	routed.native_pursuit.substate = 1
	routed.native_runtime["state338"] = 1
	var origin := routed.native_movement.world_position
	high.sim._bind_walk(routed)
	routed.native_movement.begin_step(routed, 0.05, high.sim.tick)
	routed.native_movement.travel_segment(routed, route["points"][1], high.sim.walk)
	if not expect(routed.native_movement.world_position != origin
			and high.quest_log.entry(routed.native_runtime["handle"])["spawn_world"] == origin,
			"ordinary movement changes a real guard's live position, not its cast birth point"): return
	var pose := routed.native_motion.select_attack(routed.native_type, routed.native_flags,
		routed.native_runtime["flags500"], routed.native_runtime["flags512"], high.ambient.draw)
	var queued := routed.native_motion.queue_attack(pose, routed.native_profile["attack"], 1.0, 1.0, 1)
	if not expect(queued > 0 and routed.native_motion.pending_control(), "mounted motion owns a queued control"): return
	var old_save := high.snapshot()
	var reason := cold.restore(JSON.parse_string(JSON.stringify(old_save, "", true, true)))
	if not expect(reason.is_empty(), "difficulty3 old-cache continuation cold-loads: " + reason): return
	var corrected := cold.snapshot()
	var expected := {}
	for row: Dictionary in old_save["actors"]:
		if not repaired_profiles.has(row["id"]): continue
		var cache: Dictionary = repaired_profiles[row["id"]]
		row["hp_max"] = cache["hp_max"]
		row["native_movement"]["percentage"] = cache["movement"]
		var runtime: Dictionary = ActorState.decode_source_data(row["native_source"]["runtime"])
		runtime["class"] = 14
		runtime["hostile_to_current_hero"] = true
		row["native_source"]["runtime"] = var_to_bytes(runtime).hex_encode()
		row["native_source"]["profile"] = var_to_bytes(cache).hex_encode()
		expected[row["id"]] = row
	for row: Dictionary in corrected["actors"]:
		if not expected.has(row["id"]): continue
		expect(row == expected[row["id"]], "difficulty3 corrects derived cache but preserves HP, rate, route and queued control")
	expect(corrected["ambient_source"] == old_save["ambient_source"], "high-difficulty correction draws no RNG")
	reason = cold.restore(JSON.parse_string(JSON.stringify(corrected, "", true, true)))
	expect(reason.is_empty() and cold.snapshot() == corrected, "corrected high-difficulty continuation is stable on reload")
	print("underworld-guard-class\tdifficulty=3\told_queued_control=%d\told_path_points=%d" % [queued, route["points"].size()])


func _friendly_valor(session: GameSession, label: String) -> void:
	var ghost := session.registry.get_actor(int(session.quest_log.entry(VALOR).get("actor_id", 0)))
	expect(ghost != null and session._ambient_class_of(223) == 11 and ghost.native_type == 223
			and ghost.native_runtime["source_offset"] == 59173 and ghost.native_runtime["class"] == 3
			and ghost.native_profile["class"] == 3 and not ghost.native_runtime["hostile_to_current_hero"]
			and (int(ghost.native_runtime["flags512"]) & 0x40) == 0
			and not session.is_hostile(ghost.id) and not session._native_factions.hostile(1, 3),
			label + " exact mounted Valor has friendly runtime/profile class3")


func _other_valor_birth(install: String) -> void:
	var session := _mount(install, false)
	if session == null: return
	var dialogue: Dialogue = session.dialogue_runtime
	var frames := dialogue.vm.decode(dialogue.code, 95289, 45)
	var plan := dialogue.vm.prepare_records(frames, session.quest_log)
	if not expect(plan["ok"] and dialogue.vm.run_prepared(plan["records"], session.quest_log),
			"run other mounted same-handle type223 constructor: " + str(plan.get("error", session.quest_log.fill_error))): return
	var reason := session.materialize_source_actors(9)
	if not expect(reason.is_empty(), "materialize other mounted constructor: " + reason): return
	var ghost := session.registry.get_actor(int(session.quest_log.entry(VALOR).get("actor_id", 0)))
	if not expect(ghost != null and ghost.native_runtime["source_offset"] == 95289
			and ghost.native_type == 223 and ghost.native_runtime["class"] == 3
			and ghost.native_profile["class"] == 3 and not session.is_hostile(ghost.id),
			"ordinary tag14 makes the other birth friendly without admitting a Valor save migration"): return
	var old := session.snapshot()
	var cold := _mount(install, true)
	if cold == null: return
	reason = cold.restore(JSON.parse_string(JSON.stringify(old, "", true, true)))
	expect(reason.is_empty() and cold.snapshot() == old, "other mounted constructor reloads without migration: " + reason)


func _valor_row(snap: Dictionary) -> Dictionary:
	for row: Dictionary in snap["actors"]:
		if row["native_type"] == 223: return row
	return {}


func _restore_valor_fixture(cold: GameSession, path: String, landed: bool) -> void:
	var digest := POST_FIGHT_DIGEST if landed else ARRIVAL_DIGEST
	if not expect(path.is_absolute_path() and FileAccess.get_sha256(path) == digest, "original read-only Valor fixture " + path): return
	var old: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var original := old.duplicate(true)
	var ghost := _valor_row(old)
	if not expect(old["schema"] == 17 and ghost["id"] == 7 and ghost["native_source"]["reference"] == 134,
			"real schema17 Valor actor7/ref134"): return
	var expected := ghost.duplicate(true)
	var runtime: Dictionary = ActorState.decode_source_data(ghost["native_source"]["runtime"])
	var profile: Dictionary = ActorState.decode_source_data(ghost["native_source"]["profile"])
	var raw: Array = ghost["native_movement"]["world_position"]
	if not expect(runtime["class"] == 11 and runtime["hostile_to_current_hero"] == true and profile["class"] == 11
			and runtime["dialogue581"] == (143 if landed else 0) and runtime["source_listener8"] == (0 if landed else 0x80)
			and Vector2i(int(raw[0]), int(raw[1])) == Vector2i(124531, 66894 if landed else 104245),
			"actual retained class11 placement, listener and dialogue"): return
	runtime["class"] = 3
	runtime["hostile_to_current_hero"] = false
	profile["class"] = 3
	# Pre-death raw input predates the independent remote listener compatibility.
	if not landed: runtime["source_listener8"] = 0
	expected["native_source"]["runtime"] = var_to_bytes(runtime).hex_encode()
	expected["native_source"]["profile"] = var_to_bytes(profile).hex_encode()
	var reason := cold.restore(old)
	if not expect(reason.is_empty() and old == original, "candidate admits unmodified schema17 Valor: " + reason): return
	var before := cold.snapshot()
	var normalized: Dictionary = JSON.parse_string(JSON.stringify(before, "", true, true))
	expect(_valor_row(normalized) == expected, "only Valor faction changes; HP, raw/support, link, listener and dialogue stay exact")
	_friendly_valor(cold, "landed restore" if landed else "pre-death restore")
	if landed:
		var before_world: Dictionary = ActorState.decode_source_data(old["native_world"])
		var after_world: Dictionary = ActorState.decode_source_data(normalized["native_world"])
		expect(before_world["callbacks"].is_empty() and _callback_receipts(cold) == [
			{"kind": "callback", "victim": 8, "source_ref": 135, "procedure": "gd_1101", "error": ""},
			{"kind": "callback", "victim": 9, "source_ref": 136, "procedure": "gd_1101", "error": ""}],
			"actual terminal checkpoint retains both successful ordered deliveries and no registrations")
		_valor_row(old).assign(expected)
		expect(after_world == before_world, "no terminal world/history/pending event/RNG work reruns")
		old["native_world"] = normalized["native_world"]
		expect(normalized == old, "entire actual F9 stays exact outside the Valor faction packet, including both dead guards")
	else:
		var old_world: Dictionary = ActorState.decode_source_data(old["native_world"])
		var new_world: Dictionary = ActorState.decode_source_data(normalized["native_world"])
		expect(new_world["pending_events"] == old_world["pending_events"]
				and new_world["transitions"] == old_world["transitions"]
				and normalized["ambient_source"] == old["ambient_source"] and normalized["cast"] == old["cast"]
				and normalized["sim"] == old["sim"] and normalized["script_lifetime"] == old["script_lifetime"],
				"pre-death pending state, transitions, immutable cast, and RNG survive")
	var bad := original.duplicate(true)
	for entry: Dictionary in bad["cast"]:
		if entry["handle"] != VALOR: continue
		entry["spawn_world"][0] += 1
		break
	_reject_callback_snapshot(cold, before, bad, "forged Valor immutable source origin")
	bad = original.duplicate(true)
	var forged_row := _valor_row(bad)
	var forged_runtime: Dictionary = ActorState.decode_source_data(forged_row["native_source"]["runtime"])
	forged_runtime["creation_tags"][5] = [8, 0]
	forged_row["native_source"]["runtime"] = var_to_bytes(forged_runtime).hex_encode()
	for entry: Dictionary in bad["cast"]:
		if entry["handle"] != VALOR: continue
		var forged_creation: Dictionary = ActorState.decode_source_data(entry["creation"])
		forged_creation["tags"][5] = [8, 0]
		entry["creation"] = var_to_bytes(forged_creation).hex_encode()
		break
	_reject_callback_snapshot(cold, before, bad, "synchronized forged Valor tag14")
	if landed:
		bad = original.duplicate(true)
		bad["dialogue"]["definitions"][143]["actor_id"] = 0
		_reject_callback_snapshot(cold, before, bad, "landed Valor without its actual dialogue back-reference")
		bad = original.duplicate(true)
		var world: Dictionary = ActorState.decode_source_data(bad["native_world"])
		world["transitions"] = world["transitions"].filter(func(row: Dictionary) -> bool:
			return row.get("kind") != "callback")
		bad["native_world"] = var_to_bytes(world).hex_encode()
		_reject_callback_snapshot(cold, before, bad, "landed Valor without an authentic guard handoff")
	reason = cold.restore(normalized)
	expect(reason.is_empty() and cold.snapshot() == before and FileAccess.get_sha256(path) == digest,
			"corrected checkpoint reloads exactly, original fixture bytes remain unchanged: " + reason)
	print("underworld-valor-class\tfixture=%s\tref=134\tlanded=%s" % [path, landed])


func _valor_difficulty(install: String, difficulty: int) -> void:
	var fresh := _setup(install, difficulty)
	if fresh == null: return
	var ghost := fresh.registry.get_actor(int(fresh.quest_log.entry(VALOR)["actor_id"]))
	var native_inputs := ghost.native_runtime.duplicate()
	native_inputs["class"] = 3
	native_inputs["hostile_to_current_hero"] = false
	var native := ActorStats.native_profile(fresh._native_creatures, 223, ghost.native_profile_level,
			fresh._native_balance, difficulty, [], native_inputs)
	var cold := _mount(install, true, difficulty)
	if cold == null: return
	ghost.native_runtime["class"] = 11
	ghost.native_runtime["hostile_to_current_hero"] = true
	var old := ActorStats.native_profile(fresh._native_creatures, 223, ghost.native_profile_level,
			fresh._native_balance, difficulty, [], ghost.native_runtime)
	if not expect(not old.has("error") and old["hp_max"] > native["hp_max"]
			and old["movement"] > native["movement"], "difficulty%d hostile life and movement differ" % difficulty): return
	ghost.native_profile = old
	ghost.hp_max = old["hp_max"]
	ghost.hp = int(native["hp_max"]) - 37
	ghost.native_runtime["hp_cache"] = ghost.hp
	var move := ghost.native_movement
	var why := move.configure(move.walk_speed, move.run_speed, old["movement"], move.actor_multiplier, move.game_speed, move.mode)
	if not expect(why.is_empty(), "configure owned old hostile movement: " + why): return
	var pose := ghost.native_motion.select_attack(223, ghost.native_flags, ghost.native_runtime["flags500"],
			ghost.native_runtime["flags512"], fresh.ambient.draw)
	var queued := ghost.native_motion.queue_attack(pose, old["attack"], 1.0, 1.0, 1)
	if not expect(queued > 0 and ghost.native_motion.pending_control(), "legacy Valor owns a queued native control"): return
	var snapshot := fresh.snapshot()
	var reason := cold.restore(JSON.parse_string(JSON.stringify(snapshot, "", true, true)))
	if not expect(reason.is_empty(), "load old difficulty%d Valor: %s" % [difficulty, reason]): return
	var expected := _valor_row(snapshot).duplicate(true)
	ghost.native_runtime["class"] = 3
	ghost.native_runtime["hostile_to_current_hero"] = false
	expected["native_source"]["runtime"] = var_to_bytes(ghost.native_runtime).hex_encode()
	expected["native_source"]["profile"] = var_to_bytes(native).hex_encode()
	expected["hp_max"] = native["hp_max"]
	expected["native_movement"]["percentage"] = native["movement"]
	var corrected := cold.snapshot()
	expect(_valor_row(corrected) == expected and corrected["ambient_source"] == snapshot["ambient_source"],
			"difficulty%d sets exact friendly life/movement profile, preserving current HP, prepared rate, queued control and RNG" % difficulty)
	reason = cold.restore(corrected)
	expect(reason.is_empty() and corrected == cold.snapshot(), "corrected difficult Valor reloads: " + reason)
	var over := snapshot.duplicate(true)
	var over_row := _valor_row(over)
	var over_runtime: Dictionary = ActorState.decode_source_data(over_row["native_source"]["runtime"])
	over_row["hp"] = old["hp_max"]
	over_runtime["hp_cache"] = old["hp_max"]
	over_row["native_source"]["runtime"] = var_to_bytes(over_runtime).hex_encode()
	var forged := over.duplicate(true)
	_valor_row(forged)["hp"] += 1
	_reject_callback_snapshot(cold, corrected, forged, "old Valor HP above its authenticated hostile maximum")
	reason = cold.restore(over)
	expected["hp"] = native["hp_max"]
	var capped_runtime: Dictionary = ActorState.decode_source_data(expected["native_source"]["runtime"])
	capped_runtime["hp_cache"] = native["hp_max"]
	expected["native_source"]["runtime"] = var_to_bytes(capped_runtime).hex_encode()
	expect(reason.is_empty() and _valor_row(cold.snapshot()) == expected,
			"authentic old over-cap Valor reduces only HP above the new maximum, never heals or resets controls: " + reason)
	var capped := cold.snapshot()
	reason = cold.restore(capped)
	expect(reason.is_empty() and capped == cold.snapshot(), "over-cap migration roundtrips without further changes: " + reason)
	print("underworld-valor-class\tdifficulty=%d\thp_max=%d->%d\tmovement=%d->%d\tqueued=%d"
			% [difficulty, old["hp_max"], native["hp_max"], old["movement"], native["movement"], queued])
