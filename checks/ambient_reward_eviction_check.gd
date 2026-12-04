extends "res://checks/check.gd"

func _init() -> void:
	super()
	_exercise()
	finish()

func _exercise() -> void:
	var install := Sacred.find_install()
	var manifest := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(manifest).is_empty(), manifest.error_text()): return
	var tree := install.path_join("bin/addon/type_npc_zwerg")
	var start := Sacred.Startcode.new(tree)
	var export_path := install.path_join("save/hero06.pax")
	if Sacred.Hero.new(export_path).class_dir() != "type_npc_zwerg":
		export_path = install.path_join("save/hero07.pax")
	var s := GameSession.new_game(install, Vector2(start.start_cell), export_path, "", 0, "underworld")
	if not expect(s.error.is_empty(), s.error): return
	s.quest_log.bind_runtime(s)
	var dialogue := preload("res://world/dialogue.gd").new(tree, s.quest_log,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	s._source_bootstrap = start
	s.dialogue_runtime = dialogue
	var bound: String = preload("res://checks/native_item_fixture.gd").bind(s)
	if not expect(bound.is_empty() and dialogue.bootstrap(start), bound + dialogue.last_error): return
	s.sim.interior._items = s._native_items
	s.sim.interior._creatures = s._native_creatures
	var adapters := s._bind_source_adapters(true)
	if not expect(adapters.is_empty(), "bind original reward and item readers: " + adapters): return
	s.ambient.rng_state = 1
	var sector := Vector2i(31, 19)
	var entered := s.enter_sector(sector, dialogue.table, dialogue.code)
	if not expect(entered.ok, "mount the authored Underworld hornet sector: " + str(entered.get("error", ""))): return
	var hero := s.registry.get_actor(s.player_id)
	var foe: ActorState
	for birth: Dictionary in s.ambient.actors:
		var actor := s.registry.get_actor(int(birth["actor_id"]))
		if actor.native_type == 190 and s.is_hostile(actor.id):
			foe = actor
			break
	if not expect(foe != null, "installed sector produces a hostile Hornet Drone"): return
	if not expect(s._refresh_actor_profile(foe).is_empty(), "the owned Hornet accepts its combat profile"): return
	s._exit_ambient_sector(sector)
	var cache: Dictionary = s.ambient.sectors[sector]
	if not expect(cache["retained"].has(foe.id), "the living Hornet is retained on departure"): return
	s._restore_ambient_sector(sector)
	var others: Array = cache["retained"].duplicate()
	others.erase(foe.id)
	var stamp: int = cache["timestamp_ms"]
	# Directed movement across a sector edge, as seen on the ordinary Porto route.
	var raw := Movement.cell_center(Movement.native_cell(foe.native_movement.world_position) + Vector2i(Sacred.SECT, 0))
	foe.native_movement.bind_native_position(raw, foe.facing)
	foe.cell = Movement.world_to_cell(raw)
	s._stamp_native_cell(foe)
	var xp_before := s.hero_xp
	foe.hp = 0
	foe.native_runtime["hp_cache"] = 0
	s._consume_native_death(foe, hero)
	var xp := s.hero_xp
	if not expect(s.error.is_empty() and foe.native_reward_consumed and foe.native_generation_consumed and xp >= xp_before,
		"the native death consumer commits the Hornet's reward and loot: " + s.error): return
	if not expect(cache["retained"] == others and cache["timestamp_ms"] == stamp,
			"only the dead roaming actor leaves its old sector's retained list"): return
	s._restore_ambient_sector(sector)
	if not expect(not s.ambient_actor_active(foe.id), "re-entering the old sector does not reactivate the corpse"): return
	var pending := s.snapshot()
	var error := s.restore(JSON.parse_string(JSON.stringify(pending)))
	if not expect(error.is_empty() and s.snapshot() == pending, "the roaming corpse and reward restore before eviction: " + error): return
	s._exit_ambient_sector(sector + Vector2i.RIGHT)
	if not expect(s.registry.get_actor(foe.id) == null, "ambient sector departure evicts the dead Hornet"): return
	var departed := s.snapshot()
	var refusal := s.restore(JSON.parse_string(JSON.stringify(departed)))
	expect(refusal.is_empty() and s.registry.get_actor(foe.id) == null and s.hero_xp == xp
		and s.snapshot() == departed,
		"cold load preserves the earned reward and ground state without resurrecting its evicted source: " + refusal)
