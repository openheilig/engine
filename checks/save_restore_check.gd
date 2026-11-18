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
	var restored: Dictionary = target.snapshot()
	if not expect(not restored.is_empty(), "the restored session refuses to snapshot"):
		finish()
		return

	var differing := _differences(saved, restored, "")
	if not expect(differing.is_empty(),
			"restored snapshot differs from the saved one at %s" % ", ".join(differing.slice(0, 8))):
		finish()
		return
	finish(0)


## One session with the three owners restore() needs. `played` runs the opening so
## the cast, the robbers and their equipped weapons are in the snapshot; the
## restore target mounts the same owners WITHOUT running quest 1 again.
func _mount(install: String, world: Sacred.World, statics: Sacred.Statics, played: bool) -> GameSession:
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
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
