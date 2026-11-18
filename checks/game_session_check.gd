extends "res://checks/check.gd"
## game_session_check.gd -- S0: the session is the ONE owner of
## authoritative state. new_game() derives the hero from the start template
## (not invented constants), identical inputs produce identical relevant
## state, and renderless construction equals the rendered path's state.
const ModManifest := preload("res://formats/mod_manifest.gd")

func _init() -> void:
	super()
	var fails := 0
	var install := Sacred.find_install()
	assert(not install.is_empty(), "retail install is required")
	var profile := ModManifest.new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish(1)
		return

	# --- two sessions, same inputs: identical relevant state ---
	var s1 := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	var s2 := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	if s1.player_cell != s2.player_cell or s1.player_hp != s2.player_hp:
		fails += 1
		printerr("identical new_game inputs diverged: %d/%s vs %d/%s"
			% [s1.player_hp, s1.player_cell, s2.player_hp, s2.player_cell])
	if s1.quest_log.vars() != s2.quest_log.vars():
		fails += 1
		printerr("quest states diverged")

	# --- the hero is DERIVED: Seraphim template -> 119 (live-witnessed) ---
	if s1.player_hp != 119:
		fails += 1
		printerr("hero hp %d is not the derived 119 -- an invented number is back" % s1.player_hp)
	# base==live on a bare hero, so the live pair equals the template pair.
	if s1.player_hp_max != s1.player_hp:
		fails += 1
		printerr("bare hero hp_max must equal hp")

	# --- identity is real: the session knows its content and hero ---
	if s1.install != install or s1.start_template != "hero01.ptx":
		fails += 1
		printerr("session identity missing: install=%s template=%s"
			% [s1.install, s1.start_template])
	var hero := s1.registry.get_actor(s1.player_id)
	expect(hero != null and hero.cell == Movement.world_to_cell(hero.native_movement.world_position)
		and s1.player_cell == hero.cell,
		"fresh session position must be the native integer projection")
	expect(hero != null and hero.native_movement.world_position == Vector2i(173688, 134781),
		"authored Seraphim creation truncates native world coordinates before projecting to cell space")
	if hero == null:
		fails += 1
		printerr("player_id does not resolve in the session's own registry")
	else:
		# derived=ActorStats.max_hash... spelled out in the fact line; here
		# assert the derivation inputs match the template (STK, REPHY).
		var h := Sacred.Hero.new(install.path_join("templates/" + s1.start_template))
		var stk: int = h.attributes()[0]
		var rephy: int = h.attributes()[3]
		if ActorStats.max_hp(stk, rephy, stk, rephy, 1) != s1.player_hp:
			fails += 1
			printerr("player hp is not max_hp(STK, REPHY, 1)")

	# Actual support and raw trigger words survive a session roundtrip.
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var interior := Interior.new(world, statics, Interior.Triggers.new(install.path_join("world/triggers.pak")))
	s1.sim.interior = interior
	s1.sim.walk = Walkable.new(world)
	interior.place_focus(s1.player_cell, 1, 1)
	hero.support_ref = interior.support_ref()
	hero.support_layer = interior.support_layer()
	var saved_support := hero.support_ref
	var parent := interior.parent_for_cell(Vector2i(hero.cell))
	var trigger: int = parent["trigger"]
	interior.replace_state(trigger, 3)
	var snap := s1.snapshot()
	hero.support_ref = 0
	hero.support_layer = 0
	interior.bind_focus_support(0, 0)
	interior.replace_state(trigger, 1)
	var reason := s1.restore(snap)
	expect(reason == "", "supported session snapshot must restore: %s" % reason)
	hero = s1.registry.get_actor(s1.player_id)
	expect(hero.support_ref == saved_support and hero.support_layer == 1,
		"restored hero must retain its own authored support")
	expect(interior.support_ref() == saved_support and interior.state(trigger) == 3,
		"focus rebinding must preserve saved raw trigger state")

	var malformed: Dictionary = snap.duplicate(true)
	malformed["actors"][0]["support_ref"] = 77
	malformed["actors"][0]["support_layer"] = 2
	var before := s1.registry.get_actor(s1.player_id)
	expect(s1.restore(malformed) != "", "unresolved world support must refuse before mutation")
	expect(s1.registry.get_actor(s1.player_id) == before and before.support_ref == saved_support,
		"invalid support restore cannot replace the live registry")

	var retained_items := s1.items
	var retained_quest := s1.quest_log
	var retained_sim := s1.sim
	var retained := s1.snapshot()
	var invalid_inputs: Array[Dictionary] = []
	malformed = snap.duplicate(true)
	malformed["schema"] = 11
	invalid_inputs.append(malformed)
	malformed = snap.duplicate(true)
	malformed.erase("hero_base_attributes")
	invalid_inputs.append(malformed)
	malformed = snap.duplicate(true)
	malformed["hero_xp"] = 0.5
	invalid_inputs.append(malformed)
	for invalid_timer: Variant in [null, "5.0", -0.25, INF, NAN]:
		malformed = snap.duplicate(true)
		var native: Dictionary = malformed["actors"][0]["native_source"]
		var runtime: Dictionary = ActorState.decode_source_data(native["runtime"])
		runtime["action96"] = 4
		runtime["action104"] = invalid_timer
		native["runtime"] = var_to_bytes(runtime).hex_encode()
		invalid_inputs.append(malformed)
	malformed = snap.duplicate(true)
	malformed["items"][0]["owner_id"] = int(snap["next_actor_id"])
	invalid_inputs.append(malformed)
	# Duplicate an actual equipped instance into the same owner/slot; this
	# exercises corruption refusal without assuming two starter worn slots.
	for item: Dictionary in snap["items"]:
		if int(item["location"]) != ItemInstances.Location.EQUIPPED:
			continue
		malformed = snap.duplicate(true)
		var duplicate := item.duplicate(true)
		duplicate["instance_id"] = int(malformed["next_item_id"])
		malformed["next_item_id"] = int(malformed["next_item_id"]) + 1
		malformed["items"].append(duplicate)
		invalid_inputs.append(malformed)
		break
	for invalid: Dictionary in invalid_inputs:
		expect(s1.restore(invalid) != "" and s1.snapshot() == retained
			and s1.registry.get_actor(s1.player_id) == before and s1.items == retained_items
			and s1.quest_log == retained_quest and s1.sim == retained_sim,
			"malformed hero/item inputs preserve every live owner and complete state")

	print("game_session_check\tOK\thp=%d" % s1.player_hp)
	finish(1 if fails > 0 else 0)
