extends "res://checks/check.gd"
## opening_journey_check.gd -- the ordinary Seraphim opening actually runs.
##
##   godot --headless --path . --script res://checks/opening_journey_check.gd
##
## WHAT THIS GATES. The milestone's first four journey steps, which were
## recorded as unreachable until 2026-11-01 and are now measured: quest 1
## executes on New Game, the dream (`Pre_Tutorial`) opens with no click, its
## `OK` runs `Tutorial_Trigger` and clears it, and the Novice's `auftrag10`
## accepts into quest 9. If any of those stops happening the player never
## reaches gameplay, so each is asserted rather than eyeballed.
##
## WHY A SESSION IS ASSEMBLED HERE. `dialogue_check` mounts a Dwarf by hand and
## this follows that convention; there is no boot-the-game check harness. What
## is reproduced from main.gd is the minimum three owners the session needs to
## run scripts at all -- `sim.interior`, `sim.walk` and `dialogue_runtime`. If
## main.gd's own mount changes shape, this check can keep passing on its own
## wiring, so it proves the SESSION chain, not the boot sequence.
##
## THE HANDLE IS `res:17095`, NOT `novizin1`. main.gd prints `novizin1` for the
## same actor because it names the handle from the quest entry; QuestCast stores
## the source handle. Both were read from a real boot.
const Q1 := 1
const Q9 := 9
const NOVICE_HANDLE := "res:17095"
const NOVICE_CREATURE := 679
const DREAM := "Pre_Tutorial"
const ASK := "auftrag10"

func _init() -> void:
	super()
	var install := Sacred.find_install()
	assert(not install.is_empty(), "retail install is required")
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish(1)
		return
	var world := Sacred.World.new(install.path_join("world"))
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	if not expect(session.error.is_empty(), "Seraphim session initializes: %s" % session.error):
		finish()
		return
	session.sim.interior = Interior.new(world,
		Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak"))),
		Interior.Triggers.new(install.path_join("world/triggers.pak")),
		session._native_items, session._native_creatures)
	session.sim.walk = Walkable.new(world)
	var dir := install.path_join("bin").path_join("type_npc_seraphim")
	session.quest_log.bind_runtime(session)
	session.quest_log.quest_origin = Vector2i(3236, 2511)
	var runtime := preload("res://world/dialogue.gd").new(dir, session.quest_log,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	if not expect(runtime.bootstrap(Sacred.Startcode.new(dir)),
			"Seraphim dialogue bootstrap: %s" % runtime.last_error):
		finish()
		return
	session.dialogue_runtime = runtime

	# --- quest 1 enters and its own records execute ---
	if not expect(runtime.start_quest(Q1), "quest 1 OnEnter refuses: %s" % runtime.last_error):
		finish()
		return
	if not expect(session.quest_log.is_running(Q1), "quest 1 is not running after OnEnter"):
		finish()
		return
	if not expect(runtime.vm.executed > 0, "quest 1 executed no records"):
		finish()
		return
	var materialized: String = session.materialize_source_actors(9)
	if not expect(materialized == "", "source cast materializes: %s" % materialized):
		finish()
		return
	var novice := 0
	for actor_id: int in session.registry.ids():
		if session.quest_log.handle_for_actor(actor_id) == NOVICE_HANDLE:
			novice = actor_id
	if not expect(novice > 0, "the Novice %s has no bound actor" % NOVICE_HANDLE):
		finish()
		return
	if not expect(int(session.registry.get_actor(novice).native_type) == NOVICE_CREATURE,
			"the bound Novice is not creature %d" % NOVICE_CREATURE):
		finish()
		return

	# --- the dream opens on its own, and OK clears it ---
	var dream: Dictionary = {}
	for _i: int in 600:
		session.sim.tick_once(session.registry, Vector2(3236.5, 2511.5))
		session.after_tick()
		var request: Dictionary = session.take_dialogue_request()
		if str(request.get("definition", "")) == DREAM:
			dream = runtime.open_definition(DREAM, int(request.get("owner_id", 0)))
			break
	if not expect(not dream.is_empty(), "%s never opened during the opening tick" % DREAM):
		finish()
		return
	if not expect(dream["ok"], "%s refuses: %s" % [DREAM, dream["error"]]):
		finish()
		return
	var hero := session.registry.get_actor(session.player_id)
	expect(hero.native_motion.active == 0 and hero.native_motion.sample_active == 0,
		"the authored opening self-dialogue has no constructed animation control")
	var cleared: Dictionary = runtime.choose(0, int(dream["revision"]))
	if not expect(cleared["ok"], "%s OK refuses: %s" % [DREAM, cleared["error"]]):
		finish()
		return
	if not expect(str(cleared["definition"]).is_empty() and cleared["choices"].is_empty()
			and cleared["texts"].is_empty(), "%s does not clear after OK" % DREAM):
		finish()
		return
	session.after_tick()
	expect(hero.native_motion.active == 0, "queued tutorial help keeps the startup control absent")
	var help_request := session.take_dialogue_request()
	var help := runtime.open_definition(help_request["definition"], help_request["owner_id"])
	if not expect(help["ok"] and not session.game_active, "installed Help owns the pause"):
		finish()
		return
	var resumed := runtime.choose(1, help["revision"])
	session.sim.tick_once(session.registry, hero.cell)
	session.after_tick()
	session.sim.tick_once(session.registry, hero.cell)
	expect(resumed["ok"] and hero.native_motion.sample_active == 2 \
		and hero.native_runtime["secondary"] == 0, "the actual resume choice releases startup and samples idle")
	# Exercise the authored chapel-to-outside route through the actual walk owner.
	var exit := Vector2i(3226, 2521)
	var interior := session.sim.interior
	interior.place_focus(hero.cell, hero.native_type, 1)
	hero.support_ref = interior.support_ref()
	hero.support_layer = interior.support_layer()
	session.sim.focus_actor_id = hero.id
	session.sim.path_window = PathWindow.new(session.sim.walk)
	session.move_command(exit)
	for step in 90:
		session.sim.tick_once(session.registry, hero.cell)
		session.after_tick()
	expect(hero.support_ref == 758530, "the running tutorial blocks the chapel exit")
	session.steer_command(Vector2(exit) - hero.cell, Vector2(exit) + Vector2(0.5, 0.5))
	for step in 90:
		session.sim.tick_once(session.registry, hero.cell)
		session.after_tick()
	expect(hero.support_ref == 758530, "held steering cannot bypass the chapel exit lock")
	session.end_steering()

	# --- the Novice's request accepts into quest 9 ---
	var book_before: int = session.quest_log.lines.size()
	var ask: Dictionary = runtime.open(NOVICE_HANDLE)
	if not expect(ask["ok"] and str(ask["definition"]) == ASK,
			"the Novice does not open %s: %s" % [ASK, ask["error"]]):
		finish()
		return
	if not expect(ask["choices"].size() == 1, "%s offers %d choices, expected 1"
			% [ASK, ask["choices"].size()]):
		finish()
		return
	var accepted: Dictionary = runtime.choose(0, int(ask["revision"]))
	if not expect(accepted["ok"], "%s acceptance refuses: %s" % [ASK, accepted["error"]]):
		finish()
		return
	if not expect(session.quest_log.is_running(Q9), "accepting %s did not start quest %d" % [ASK, Q9]):
		finish()
		return
	if not expect(session.quest_log.lines.size() > book_before,
			"accepting %s wrote no quest-book line" % ASK):
		finish()
		return
	session.move_command(exit)
	for step in 600:
		session.sim.tick_once(session.registry, hero.cell)
		session.after_tick()
		if Movement.native_cell(hero.native_movement.world_position) == exit: break
	expect(Movement.native_cell(hero.native_movement.world_position) == exit and hero.support_ref == 0,
		"the novice's actual acceptance opens ordinary travel to the exterior")
	finish(0)
