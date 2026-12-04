extends "res://checks/check.gd"
## The real Wood Elf Init's tag32 raw XY takes precedence over tag4's cell centre.
const START := Vector2i(3440, 2703)
const SECTOR := Vector2i(53, 42)
const TEMPLATE := "hero04.ptx"
const BIRTHS := {
	2959009: [567, Vector2i(185309, 144770), Vector2i(3453, 2697)],
	2959058: [567, Vector2i(185291, 145035), Vector2i(3452, 2702)],
	2959107: [567, Vector2i(185287, 145252), Vector2i(3452, 2706)],
	2959156: [327, Vector2i(185021, 146967), Vector2i(3447, 2738)],
}
const Dialogue := preload("res://world/dialogue.gd")

func _init() -> void:
	super()
	var install := Sacred.find_install()
	if not expect(not install.is_empty(), "the owned Gold install is required"):
		finish()
		return
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile).is_empty(), profile.error_text()):
		finish()
		return
	var session := _mount(install, false)
	if session == null:
		finish()
		return
	session.ambient.rng_state = 1
	var runtime := session.dialogue_runtime
	var entered := session.enter_sector(SECTOR, runtime.table, runtime.code)
	if not expect(entered.get("ok", false) and entered.get("first", false) and entered.get("ran", false),
			"first Init/Enter must commit: %s" % entered.get("error", "")):
		finish()
		return
	_check_births(session, "live")
	var saved := session.snapshot()
	if not expect(not saved.is_empty(), "the complete live session is saveable: " + session.error):
		finish()
		return
	var cold := _mount(install, true)
	if cold != null:
		var problem := cold.restore(JSON.parse_string(JSON.stringify(saved)))
		if expect(problem.is_empty(), "fresh session restores the complete snapshot: " + problem):
			_check_births(cold, "cold")
			expect(cold.snapshot() == saved, "cold roundtrip retains full session state")
	finish()

func _mount(install: String, cold: bool) -> GameSession:
	var dir := install.path_join("bin/type_npc_elve")
	var start := Sacred.Startcode.new(dir)
	if not expect(start.start_cell == START and start.start_layer == 0, "mounted Wood Elf OP45 matches"):
		return null
	var session := GameSession.restore_candidate(install, TEMPLATE, "", 0) if cold \
		else GameSession.new_game(install, Vector2(START) + Vector2(0.5, 0.5), "", TEMPLATE)
	if not expect(session.error.is_empty(), session.error): return null
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var interior := Interior.new(world, statics, Interior.Triggers.new(install.path_join("world/triggers.pak")),
		session._native_items, session._native_creatures)
	var walk := Walkable.new(world)
	walk.interior = interior
	session.sim.interior = interior
	session.sim.walk = walk
	session.sim.path_window = PathWindow.new(walk)
	session.sim.focus_actor_id = session.player_id
	if not cold:
		var hero := session.registry.get_actor(session.player_id)
		interior.place_focus(hero.cell, hero.native_type, start.start_layer)
		hero.support_ref = interior.support_ref()
		hero.support_layer = interior.support_layer()
	var cast := session.quest_log
	cast.bind_runtime(session)
	cast.quest_origin = START
	session.dialogue_runtime = Dialogue.new(dir, cast, Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	if not expect(session.dialogue_runtime.bootstrap(start), session.dialogue_runtime.last_error): return null
	return session

func _check_births(session: GameSession, phase: String) -> void:
	var seen: Array[int] = []
	for id: int in session.registry.ids():
		var actor := session.registry.get_actor(id)
		var offset: int = actor.native_runtime.get("source_offset", -1)
		if not BIRTHS.has(offset): continue
		seen.append(offset)
		var expected: Array = BIRTHS[offset]
		var entry := session.quest_log.entry(actor.native_runtime["handle"])
		var raw := actor.native_movement.world_position
		var message := "%s OP1 @%d" % [phase, offset]
		expect(actor.native_type == expected[0] and raw == expected[1] and entry.get("spawn_world") == expected[1],
			"%s preserves authored raw XY (got %s, expected %s)" % [message, raw, expected[1]])
		expect(Movement.native_cell(raw) == expected[2] and entry.get("cell") == expected[2]
			and entry.get("layer") == 0 and actor.support_layer == 0 and actor.support_ref == 0
			and actor.native_runtime.get("occupancy_cell") == expected[2]
			and actor.native_runtime.get("occupancy_layer") == 0 and actor.native_runtime.get("occupancy_support") == 0,
			"%s binds the expected cell and ground support" % message)
	expect(seen == BIRTHS.keys(), "%s commits all four OP1s in source order: %s" % [phase, seen])
	print("npc-raw-birth\tphase=%s\trows=%d" % [phase, seen.size()])
