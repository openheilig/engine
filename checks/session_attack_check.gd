extends "res://checks/check.gd"
## session_attack_check.gd -- an attack order reaches the per-actor dispatch.
##
##   godot --headless --path . --script res://checks/session_attack_check.gd
##
## THE BUG THIS GATES. Sim.primary_actor_tick (and actor_committed,
## destination_command, destination_result, pursuit_draw, pursuit_admission)
## were assigned only inside GameSession._talk_command(), which runs on the first
## TALK. A session that attacked before talking therefore accepted the order --
## request_attack returned {"ok": true} -- and nothing ever dispatched it: no
## swing, no defence, no retaliation. Measured live: five clicks on a foe two
## cells away, five ok:true, zero swings. _bind_sim_hooks() now runs from both
## entrances; this check fails if that wiring is narrowed back to the talk path,
## because a passing request_attack means nothing on its own.
##
## WHY A MOUNTED SESSION. The hostile bodies are the quest cast, so the session
## needs the same three owners the opening uses (sim.interior, sim.walk and
## dialogue_runtime) before `materialize_source_actors` yields a foe. This is
## opening_journey_check's mount on purpose: it is the population the bug was
## found in.
##
## WHAT THIS DOES NOT PROVE. That the swing lands. `combat_check` gates the
## arithmetic and the plan's Phase 2 note records an actual kill in the windowed
## port.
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
	if not expect(runtime.start_quest(1), "quest 1 OnEnter refuses: %s" % runtime.last_error):
		finish()
		return
	if not expect(session.materialize_source_actors(9) == "", "source cast does not materialize"):
		finish()
		return

	# No talk has happened, so nothing has bound the dispatch hooks yet.
	if not expect(not session.sim.primary_actor_tick.is_valid(),
			"a session that never talked already has a per-actor dispatch owner"):
		pass
	var hero: ActorState = session.registry.get_actor(session.player_id)
	var foe := 0
	for actor_id: int in session.registry.ids():
		if actor_id != session.player_id and session.is_hostile(actor_id):
			foe = actor_id
			break
	if not expect(foe > 0, "the mounted opening carries no hostile body to order an attack on"):
		finish()
		return
	var ordered: Dictionary = session.request_attack(foe)
	if not expect(bool(ordered.get("ok", false)),
			"attack order refused: %s" % str(ordered.get("error", ""))):
		finish()
		return
	if not expect(session.sim.primary_actor_tick.is_valid(),
			"request_attack accepted the order but left primary_actor_tick unbound -- "
			+ "the order could never be dispatched"):
		finish()
		return
	if not expect(session.sim.actor_committed.is_valid() and session.sim.destination_command.is_valid() \
			and session.sim.destination_result.is_valid() and session.sim.pursuit_draw.is_valid() \
			and session.sim.pursuit_admission.is_valid(),
			"the attack bound the primary tick but left a sibling dispatch hook unbound"):
		finish()
		return
	if not expect(hero.native_target_id == foe, "the accepted order did not retain its target"):
		finish()
		return
	finish(0)
