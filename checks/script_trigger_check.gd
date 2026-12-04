extends "res://checks/check.gd"
## Synthetic operands qualify the real VM/store/navigation boundary, not labels.
const Triggers := preload("res://formats/triggers.gd")

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish(1)
		return
	var table := Triggers.new(install.path_join("world/triggers.pak"))
	var initial := table.snapshot_script_triggers()
	var id := table.create_script_trigger("Gate", 0x81, 0)
	expect(id == table.count(), "script trigger starts after authored raw identities")
	expect(table.record(id)["flags"] == 0x81 and table.state(id) == 0, "creation retains native type and closed state")
	expect(table.patch_script_trigger("gATE", [Vector3i(10, 20, 0), Vector3i(11, 20, 1)]), "patch resolves case-insensitive declaration")
	expect(table.script_trigger_at(Vector2i(10, 20), 0) == id and table.script_trigger_at(Vector2i(11, 20), 0) == id, "native layers zero/one alias coordinate keys")
	expect(table.script_trigger_at(Vector2i(10, 20), 2) == -1, "higher layer does not alias ground")
	expect(table.set_bits(id, 1) and table.state(id) == 1, "existing raw state setters consume dynamic triggers")
	var duplicate := table.create_script_trigger("GATE", 0x81, 0)
	expect(duplicate == id + 1 and table.script_trigger_names()["gate"] == id, "duplicate declaration consumes a fresh identity but preserves the first native name binding")
	expect(table.patch_script_trigger("Gate", [Vector3i(10, 20, 0), Vector3i(12, 20, 0)]) and table.script_trigger_at(Vector2i(12, 20), 0) == -1, "already-associated first cell terminates native patch before later cells")
	var saved := table.snapshot_script_triggers()
	var fresh := Triggers.new(install.path_join("world/triggers.pak"))
	expect(fresh.restore_script_triggers(saved) and fresh.snapshot_script_triggers() == saved, "declarations, state, coordinate bindings survive fresh-store restore")
	var disk: Variant = JSON.parse_string(JSON.stringify(saved))
	expect(fresh.restore_script_triggers(disk) and fresh.snapshot_script_triggers() == saved, "JSON numeric representation preserves exact dynamic identities")
	var before := fresh.snapshot_script_triggers()
	var malformed := saved.duplicate(true)
	malformed["patches"].append([10, 20, 0, id + 100])
	expect(not fresh.restore_script_triggers(malformed) and fresh.snapshot_script_triggers() == before, "invalid patch identity refuses before mutation")
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	session.sim.interior = Interior.new(world, statics, table)
	var cast := QuestCast.new()
	cast.bind_runtime(session)
	var vm := ScriptVM.new()
	var create := _record(48, [1] + Array("SyntheticGate".to_ascii_buffer()) + [0, 40, 0, 39])
	var patch := PackedByteArray([1])
	patch.append_array("SyntheticGate".to_ascii_buffer())
	patch.append(0)
	patch.append(42)
	var triple := PackedByteArray()
	triple.resize(12)
	triple.encode_s32(0, 3256)
	triple.encode_s32(4, 2578)
	patch.append_array(triple)
	var code := create + _record(50, Array(patch))
	expect(vm.run(code, 0, code.size(), cast), "whole-hook preflight admits create followed by patch")
	var bound := table.script_trigger_at(Vector2i(3256, 2578), 0)
	var walk := Walkable.new(world)
	walk.interior = session.sim.interior
	expect(bound >= table.count() and not walk.is_open_at_support(3256, 2578, 0, 0), "closed source trigger overrides actual cell admission")
	expect(table.set_bits(bound, 1) and walk.is_open_at_support(3256, 2578, 0, 0), "opening raw state admits the same patched actual world cell")
	before = table.snapshot_script_triggers()
	var empty_patch := _record(50, [1, 120, 0])
	expect(vm.run(empty_patch, 0, empty_patch.size(), cast) and table.snapshot_script_triggers() == before,
		"native zero-coordinate TriggerPatch does not resolve or mutate a trigger")
	var bad := code + _record(50, [1, 120, 0, 42, 0])
	expect(not vm.run(bad, 0, bad.size(), cast) and table.snapshot_script_triggers() == before, "malformed executed patch refuses before any declaration mutation")
	expect(not vm.run(code + _record(141, []), 0, code.size() + 4, cast) and table.snapshot_script_triggers() == before, "later unsupported opcode refuses before trigger mutations")
	expect(table.restore_script_triggers(initial), "empty dynamic state resets without touching authored states")
	_actual_init(session, install)
	_underworld_quest11_gate(install)
	finish()

func _record(op: int, body: Array) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(4)
	bytes.encode_u16(0, op)
	bytes.encode_u16(2, body.size() + 4)
	bytes.append_array(PackedByteArray(body))
	return bytes

func _actual_init(session: GameSession, install: String) -> void:
	var dir := install.path_join("bin/type_npc_seraphim")
	var vec := Sacred.Vectoren.new(dir)
	var code := FileAccess.get_file_as_bytes(dir.path_join("funkcode.bin"))
	var cast := QuestCast.new()
	cast.bind_runtime(session)
	var vm := ScriptVM.new()
	var result := Sacred.SectorScheduler.run_proc(vec, code, "Sector50040Init", cast, vm)
	expect(result["ok"], "actual selected sector50,40 Init executes recovered trigger forms")
	var store: RefCounted = session.sim.interior.triggers
	var first: int = store.script_trigger_at(Vector2i(3256, 2578), 0)
	var second: int = store.script_trigger_at(Vector2i(3222, 2589), 0)
	expect(first == store.count() and second == first + 1 and store.script_trigger_at(Vector2i(3222, 2590), 0) == second, "actual Init commits two durable declarations and all three authored coordinate bindings")
	expect(store.state(first) == 0 and store.state(second) == 0 and cast.placed().size() == 2, "actual closed trigger state and two Init actor requests are retained")
	var saved := session.snapshot()
	expect(session.restore(JSON.parse_string(JSON.stringify(saved))) == "" and session.snapshot() == saved, "session JSON restore retains actual source-trigger identities and coordinate consequences")
	var malformed := saved.duplicate(true)
	malformed["script_triggers"]["names"]["740"] = first + 10000
	var hero: ActorState = session.registry.get_actor(session.player_id)
	expect(session.restore(malformed) != "" and session.snapshot() == saved and session.registry.get_actor(session.player_id) == hero, "invalid source trigger restore refuses before actor or raw-world state mutation")


func _underworld_quest11_gate(install: String) -> void:
	var tree := install.path_join("bin/addon/type_npc_zwerg")
	var start := Sacred.Startcode.new(tree)
	var hero := install.path_join("save/hero06.pax")
	if Sacred.Hero.new(hero).class_dir() != "type_npc_zwerg":
		hero = install.path_join("save/hero07.pax")
	var session := GameSession.new_game(install, Vector2(start.start_cell), hero, "", 0, "underworld")
	if not expect(session.error.is_empty(), "mount actual Underworld trigger owner: " + session.error): return
	var bound: String = preload("res://checks/native_item_fixture.gd").bind(session)
	if not expect(bound.is_empty(), "bind the owned Underworld world: " + bound): return
	var cast := session.quest_log
	cast.bind_runtime(session)
	var vm := ScriptVM.new()
	var code := FileAccess.get_file_as_bytes(tree.path_join("funkcode.bin"))
	var exit_record := vm.decode(code, 58714, 18)
	if not expect(exit_record.size() == 1, "read the actual OnExit11 trigger record"): return
	var store := session.sim.interior.triggers
	var empty := store.snapshot_script_triggers()
	expect(not vm.prepare_records(exit_record, cast).ok and store.snapshot_script_triggers() == empty,
			"the authored release cannot synthesize a missing trigger")
	if not expect(vm.run(code, 58882, 135, cast), "declare and bind the actual Setup11 trigger"): return
	var id: int = store.script_trigger_at(Vector2i(2309, 1242), 0)
	if not expect(id >= store.count() and store.state(id) == 0x8000
			and not session.sim.walk.is_open_at_support(2309, 1242, 0, 0),
			"Setup11 leaves the real gate locked"): return
	var wrong := exit_record.duplicate(true)
	wrong[0]["offset"] += 1
	var before := store.snapshot_script_triggers()
	expect(not vm.prepare_records(wrong, cast).ok and store.snapshot_script_triggers() == before,
			"a lookalike frame outside the authored call site cannot open the gate")
	var admitted := vm.prepare_records(exit_record, cast)
	if not expect(admitted.ok and store.snapshot_script_triggers() == before,
			"the actual Quest 11 release preflights without opening any cell"): return
	if not expect(vm.run_prepared(admitted.records, cast) and store.state(id) == 0x7fff,
			"OnExit11 unlocks and writes the exact set mask before retiring its barriers"): return
	for y in range(1242, 1246):
		expect(store.script_trigger_at(Vector2i(2309, y), 0) == id
				and session.sim.walk.is_open_at_support(2309, y, 0, 0),
				"the unlocked authored cell %d admits walking without rebinding" % y)
	var saved := session.snapshot()
	expect(session.restore(JSON.parse_string(JSON.stringify(saved))) == ""
			and session.sim.interior.triggers.state(id) == 0x7fff,
			"the opened gate survives cold restoration")
