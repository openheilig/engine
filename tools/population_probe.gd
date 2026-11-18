extends SceneTree
## Enter every Sector*Enter procedure once in a fresh session and tally
## populate-sector (op51) outcomes: births by creature class, and refusal reasons.
## Usage: godot --headless --path . --script res://tools/population_probe.gd -- [--limit=N]

func _init() -> void:
	var limit := 1 << 30
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--limit="):
			limit = arg.trim_prefix("--limit=").to_int()
	var install := Sacred.find_install()
	Sacred.Pak.configure_profile(preload("res://formats/mod_manifest.gd").new(install))
	var dir := install.path_join("bin/type_npc_seraphim")
	var vec := Sacred.Vectoren.new(dir)
	var code := FileAccess.get_file_as_bytes(dir.path_join("funkcode.bin"))
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var triggers := preload("res://formats/triggers.gd").new(install.path_join("world/triggers.pak"))
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	session.quest_log.bind_runtime(session)
	session.dialogue_runtime = preload("res://world/dialogue.gd").new(dir, session.quest_log,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	session.dialogue_runtime.bootstrap(Sacred.Startcode.new(dir))
	session.sim.interior = Interior.new(world, statics, triggers, session._native_items, session._native_creatures)
	var vm := ScriptVM.new()
	var regex := RegEx.create_from_string("^Sector(\\d\\d)(\\d\\d\\d)Enter$")
	var sectors := 0
	var births_by_class: Dictionary = {}
	var refusals: Dictionary = {}
	var fills_ok := 0
	var fills_bad := 0
	for index: int in vec.procs:
		var name := str(vec.proc_at(index).get("name", ""))
		var m := regex.search(name)
		if m == null:
			continue
		if sectors >= limit:
			break
		sectors += 1
		var sector := Vector2i(m.get_string(1).to_int(), m.get_string(2).to_int())
		var proc: Dictionary = vec.procedure(name)
		for record: Dictionary in vm.decode(code, int(proc["offset"]), int(proc["length"])):
			if int(record["op"]) != ScriptVM.OP_FILL_SECTOR:
				continue
			session.ambient.rng_state = 1
			var staged: RefCounted = session.ambient.copy()
			var result := session.prepare_ambient(record["args"], sector, Vector3i.ZERO, {}, staged)
			if result.get("ok", false):
				fills_ok += 1
				for birth: Dictionary in result["births"]:
					var c := session._ambient_class_of(int(birth["type"]))
					births_by_class[c] = int(births_by_class.get(c, 0)) + 1
			else:
				fills_bad += 1
				var reason := str(result.get("error", "?"))
				reason = RegEx.create_from_string("\\d+").sub(reason, "N", true)
				refusals[reason] = int(refusals.get(reason, 0)) + 1
	print("SECTORS ", sectors, " FILLS_OK ", fills_ok, " FILLS_REFUSED ", fills_bad)
	print("BIRTHS_BY_CLASS ", births_by_class)
	var keys := refusals.keys()
	keys.sort_custom(func(a: String, b: String) -> bool: return refusals[a] > refusals[b])
	for key: String in keys:
		print("REFUSED ", refusals[key], " ", key)
	quit()
