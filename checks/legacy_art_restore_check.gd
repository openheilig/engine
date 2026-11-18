extends "res://checks/check.gd"
## Schema-17 saves store hero art rows as {id, level, temp} only, without the
## recovery timers the per-frame tick reads. Loading one made every frame fail
## with "Invalid access to key 'remaining'". Restore must rebuild the timers.

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish(1)
		return
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var source := _mount(install, world, statics)
	if source == null:
		finish()
		return
	var saved: Dictionary = source.snapshot()
	var stripped := 0
	for actor: Dictionary in saved["actors"]:
		var state: Dictionary = actor.get("native_source", {})
		if int(state.get("reference", 0)) <= 0:
			continue
		var runtime: Dictionary = ActorState.decode_source_data(state["runtime"])
		var cached: Dictionary = ActorState.decode_source_data(state["profile"])
		if runtime.get("combat_arts", []).is_empty():
			continue
		var legacy: Array = []
		for art: Dictionary in runtime["combat_arts"]:
			legacy.append({"id": art["id"], "level": art["level"], "temp": art["temp"]})
		runtime["combat_arts"] = legacy
		cached.erase("combat_arts")
		state["runtime"] = var_to_bytes(runtime).hex_encode()
		state["profile"] = var_to_bytes(cached).hex_encode()
		stripped += 1
	if not expect(stripped > 0, "the hero has art rows to strip into the legacy shape"):
		finish()
		return
	var target := _mount(install, world, statics)
	var problem: String = target.restore(saved)
	if not expect(problem == "", "a legacy art save restores: " + problem):
		finish()
		return
	var hero := target.registry.get_actor(target.player_id)
	var ready := true
	for art: Dictionary in hero.native_runtime["combat_arts"]:
		ready = ready and art.has("remaining") and art.has("total") and art.has("multiplier") and art.has("kind")
	expect(ready, "restored legacy art rows carry recovery timers")
	target._tick_hero_recovery(0.1)
	var ticked := true
	for art: Dictionary in hero.native_runtime["combat_arts"]:
		ticked = ticked and art.get("remaining") is float and float(art["remaining"]) >= 0.0
	expect(ticked, "the recovery tick runs on restored legacy arts")
	finish()

func _mount(install: String, world: Sacred.World, statics: Sacred.Statics) -> GameSession:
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
	if not expect(runtime.bootstrap(Sacred.Startcode.new(dir)), "dialogue bootstrap: %s" % runtime.last_error):
		return null
	session.dialogue_runtime = runtime
	return session
