extends "res://checks/check.gd"
## save_restore_check.gd -- a snapshot restored into a fresh session is the SAME
## snapshot. This is the R5 equality property, on the real restore path.
##
##   godot --headless --path . --script res://checks/save_restore_check.gd
##
## WHY THIS IS NOT THE SAME AS save_state_check. That one gates SaveStore's file
## and schema handling. This gates `GameSession.restore()` -- the code that
## rebuilds actors, items, cast bindings and quest state from a snapshot -- by
## round-tripping one and comparing the whole document field for field.
##
## THE BUG THAT MADE THIS NECESSARY. `restore()` built `npc_hands` from the
## dialogue cast bindings (each scripted NPC's hand mode derived from its main/off
## equipment) and never read it, so any snapshot holding an armed scripted NPC
## was refused with "saved hand mode has no durable equipment to derive it from".
## The robbers are in the world from the opening, so no save could load at all.
##
## THE MOUNT IS main.gd's `_load_session`: fresh candidate session, the mounted
## world/support owner, a fresh Walkable and PathWindow, the dialogue runtime,
## then `restore()`. Change that sequence there and this check must follow.
##
## WHAT THIS DOES NOT PROVE. That the restored session renders or plays
## identically: it compares snapshots. A field the snapshot does not carry is
## outside it by construction.
func _init() -> void:
	super()
	var install := Sacred.find_install()
	assert(not install.is_empty(), "retail install is required")
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish(1)
		return
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var source := _mount(install, world, statics, true)
	if source == null:
		finish()
		return
	# Garrison CreateNPC lists shield then sword, but the constructor slots the
	# sword as main hand. Restore the durable slots rather than bytecode order.
	var runtime: RefCounted = source.dialogue_runtime
	if not expect(runtime.vm.run(runtime.code, 2832983, 58, source.quest_log) \
			and source.materialize_source_actors(9).is_empty(), "create the authored shield-first guard"):
		finish(1)
		return
	var saved: Dictionary = source.snapshot()
	if not expect(not saved.is_empty(), "the played session refuses to snapshot"):
		finish()
		return
	if not expect(not saved["actors"].is_empty() and saved["items"].size() > 0,
			"the saved snapshot carries no actors or items to round-trip"):
		finish()
		return

	var target := _mount(install, world, statics, false)
	if target == null:
		finish()
		return
	var problem: String = target.restore(saved)
	if not expect(problem == "", "restore refuses the played snapshot: %s" % problem):
		finish()
		return
	# Old schema-17 combat diagnostics are readable but need not survive another save.
	var legacy := saved.duplicate()
	var native: Dictionary = ActorState.decode_source_data(saved["native_world"])
	for serial in range(1, 1025):
		native.transitions.append({"kind":"miss", "source":1, "target":2, "serial":serial})
	legacy["native_world"] = var_to_bytes(native).hex_encode()
	if not expect(target.restore(legacy).is_empty(), "load previous combat history without replaying it"):
		finish(1)
		return
	var restored: Dictionary = target.snapshot()
	if not expect(not restored.is_empty(), "the restored session refuses to snapshot"):
		finish()
		return

	var differing := _differences(saved, restored, "")
	if not expect(differing.is_empty(),
			"restored snapshot differs from the saved one at %s" % ", ".join(differing.slice(0, 8))):
		finish()
		return
	_check_corpse_flags(source)
	_check_romata_handoff(source, target)
	_check_type_boss_life(install, world, statics)
	finish(0)

func _check_type_boss_life(install: String, world: Sacred.World, statics: Sacred.Statics) -> void:
	var source := _mount(install, world, statics, false, 1)
	var target := _mount(install, world, statics, false, 1)
	if source == null or target == null: return
	_check_boss_life_save(source, target, 137, 531, 1593)
	_check_boss_life_save(source, target, 35, 257, 720)


func _check_boss_life_save(source: GameSession, target: GameSession,
		type: int, old_max: int, new_max: int) -> void:
	var handle := "boss-life-fixture-%d" % type
	if not expect(source.quest_log.create_npc(handle, type, "", "", "", Vector2i(3236, 2511)) and \
			source.quest_log.configure_creation(handle, [[2, type], [31, 1000]], -1) and \
			source.materialize_source_actors(9).is_empty(), "construct type%d through literal level1000" % type):
		return
	var id := int(source.quest_log.entry(handle)["actor_id"])
	var boss := source.registry.get_actor(id)
	if not expect(boss != null and boss.hp_max == new_max and boss.hp == new_max,
			"new Bronze type%d boss starts at the source maximum %d" % [type, new_max]):
		return
	var old := source.snapshot()
	var record: Dictionary = old["actors"].filter(func(row: Dictionary) -> bool: return row["id"] == id)[0]
	var wounded := old_max / 2
	record["hp"] = wounded
	record["hp_max"] = old_max
	var profile: Dictionary = ActorState.decode_source_data(record["native_source"]["profile"])
	profile["hp_max"] = old_max
	record["native_source"]["profile"] = var_to_bytes(profile).hex_encode()
	var runtime: Dictionary = ActorState.decode_source_data(record["native_source"]["runtime"])
	runtime["hp_cache"] = wounded + 1
	record["native_source"]["runtime"] = var_to_bytes(runtime).hex_encode()
	var previous: Dictionary = JSON.parse_string(JSON.stringify(old))
	var reason := target.restore(previous)
	if not expect(reason.is_empty(), "admit an exact pre-correction schema-17 boss save: " + reason):
		return
	boss = target.registry.get_actor(id)
	expect(boss.hp == wounded and boss.hp_max == new_max and boss.native_runtime["hp_cache"] == wounded + 1,
		"upgrade the maximum without healing or overwriting the actor's cached current HP")
	var canonical := target.snapshot()
	record["hp_max"] = old_max + 1
	expect(not target.restore(old).is_empty() and target.snapshot() == canonical,
		"refuse a nonhistorical maximum without changing a live session")
	expect(target.restore(canonical).is_empty() and target.snapshot() == canonical,
		"the next save already carries corrected life and restores idempotently")


func _check_romata_handoff(source: GameSession, target: GameSession) -> void:
	var runtime: RefCounted = source.dialogue_runtime
	if not expect(runtime.start_quest(11) and source.materialize_source_actors(9).is_empty(),
			"mount the installed Call to Arms objective: %s" % runtime.last_error):
		return
	var hero := source.registry.get_actor(source.player_id)
	var before := hero.cell
	var gold := source.hero_gold
	var opened: Dictionary = runtime.open("Res:17085")
	if not expect(opened.get("ok", false) and opened.get("choices", []).size() == 1,
			"open Romata's installed orders: %s" % runtime.last_error):
		return
	var result: Dictionary = runtime.choose(0, int(opened["revision"]))
	if not expect(result.get("ok", false), "accept Romata's orders: %s" % runtime.last_error):
		return
	expect(source.quest_log.is_done(11) and source.quest_log.is_running(22) \
		and source.quest_log.active_main_quest == 22 and source.hero_gold == gold + 2300,
		"the authored handoff advances the compass and pays Romata's gold once")
	expect(hero.cell == before, "the recovery anchor must not teleport the live hero")
	var problem := target.restore(JSON.parse_string(JSON.stringify(source.snapshot())))
	if not expect(problem.is_empty(), "reload the completed Romata handoff: %s" % problem):
		return
	var restored := target.registry.get_actor(target.player_id)
	expect(restored.native_runtime.get("main_quest_items") == {6100: 17084},
		"reload preserves Treville's letter as a main quest item, not a ground drop")
	expect(Movement.native_cell(Vector2i(restored.native_runtime["recovery701"],
		restored.native_runtime["recovery705"])) == Vector2i(3355, 2534) \
		and restored.native_runtime["recovery709"] == 0, "reload preserves the new recovery anchor")

func _check_corpse_flags(session: GameSession) -> void:
	for id: int in session.registry.ids():
		var body := session.registry.get_actor(id)
		if body.native_type != 308: continue
		# Exercise the session's consumer for the finished-animation latch.
		session._apply_native_corpse_operations(body, {"flags20_set": 0x02000000,
			"primary": 9, "primary_substate": 1, "secondary": 6, "secondary_substate": 2})
		var saved := session.snapshot()
		if not expect(not saved.is_empty(), "snapshot holds the authored corpse flags"): return
		var row: Dictionary = saved["actors"].filter(func(packet: Dictionary) -> bool: return packet["id"] == id)[0]
		expect(session._validate_native_actor_profile(row, saved, session.items, {}, {}, 0).is_empty(),
			"the saved corpse animation latch agrees with the regenerated stat profile")
		return
	expect(false, "the installed opening contains a type308 source actor")


## One session with the three owners restore() needs. `played` runs the opening so
## the cast, the robbers and their equipped weapons are in the snapshot; the
## restore target mounts the same owners WITHOUT running quest 1 again.
func _mount(install: String, world: Sacred.World, statics: Sacred.Statics, played: bool,
		difficulty: int = 0) -> GameSession:
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5), "", "", difficulty)
	if not expect(session.error.is_empty(), "session initializes: %s" % session.error):
		return null
	session.sim.interior = Interior.new(world, statics,
		Interior.Triggers.new(install.path_join("world/triggers.pak")),
		session._native_items, session._native_creatures)
	var walk := Walkable.new(world)
	walk.interior = session.sim.interior
	session.sim.walk = walk
	session.sim.path_window = PathWindow.new(walk)
	session.sim.focus_actor_id = session.player_id
	var dir := install.path_join("bin").path_join("type_npc_seraphim")
	session.quest_log.bind_runtime(session)
	session.quest_log.quest_origin = Vector2i(3236, 2511)
	var runtime := preload("res://world/dialogue.gd").new(dir, session.quest_log,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	if not expect(runtime.bootstrap(Sacred.Startcode.new(dir)),
			"dialogue bootstrap: %s" % runtime.last_error):
		return null
	session.dialogue_runtime = runtime
	if not played:
		return session
	if not expect(runtime.start_quest(1), "quest 1 OnEnter refuses: %s" % runtime.last_error):
		return null
	if not expect(session.materialize_source_actors(9) == "", "the cast does not materialize"):
		return null
	# One tick batch so the snapshot is a played state, not a fresh one.
	for _i: int in 120:
		session.refresh_hero_movement()
		session.sim.advance(1.0 / 60.0, session.registry, session.registry.get_actor(session.player_id).cell)
		session.after_tick()
	return session


## Every leaf path that differs, so a failure names the field instead of saying
## "not equal".
func _differences(left: Variant, right: Variant, path: String) -> Array[String]:
	var out: Array[String] = []
	if typeof(left) != typeof(right):
		out.append("%s (type %d vs %d)" % [path, typeof(left), typeof(right)])
		return out
	match typeof(left):
		TYPE_DICTIONARY:
			var a: Dictionary = left
			var b: Dictionary = right
			for key in a:
				if not b.has(key):
					out.append("%s.%s (missing)" % [path, key])
				else:
					out.append_array(_differences(a[key], b[key], "%s.%s" % [path, key]))
			for key in b:
				if not a.has(key):
					out.append("%s.%s (extra)" % [path, key])
		TYPE_ARRAY:
			var a: Array = left
			var b: Array = right
			if a.size() != b.size():
				out.append("%s (size %d vs %d)" % [path, a.size(), b.size()])
				return out
			for index in a.size():
				out.append_array(_differences(a[index], b[index], "%s[%d]" % [path, index]))
		_:
			if left != right:
				out.append("%s (%s vs %s)" % [path, str(left), str(right)])
	return out
