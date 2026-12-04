extends "res://checks/check.gd"
const Dialogue := preload("res://world/dialogue.gd")
const Fixture := preload("res://checks/native_item_fixture.gd")

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile).is_empty(), "owned install mounts"):
		finish()
		return
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	var path := install.path_join("bin/type_npc_seraphim")
	var dialogue := Dialogue.new(path, session.quest_log, Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	session.dialogue_runtime = dialogue
	session.quest_log.bind_runtime(session)
	if not expect(Fixture.bind(session).is_empty() and dialogue.bootstrap(Sacred.Startcode.new(path)), "source world and dialogues bind"):
		finish()
		return
	var interior := session.sim.interior
	interior._items = session._native_items
	interior._creatures = session._native_creatures
	session.ambient.rng_state = 1
	var result := session.enter_sector(Vector2i(48, 39), dialogue.table, dialogue.code)
	if not expect(result["ok"], "installed monster sector admits: " + str(result.get("error", ""))):
		finish()
		return
	var hero := session.registry.get_actor(session.player_id)
	for row: Dictionary in result["placed"]:
		var id := int(row["actor_id"])
		if not session.is_hostile(id): continue
		var foe := session.registry.get_actor(id)
		if foe.native_type != 260: continue
		var clear := false
		for direction: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]:
			var cell := Movement.native_cell(foe.native_movement.world_position) + 2 * direction
			if not session.sim.walk.is_open_at_support(cell.x, cell.y, foe.support_ref, foe.support_layer): continue
			hero.native_movement.bind_native_position(Movement.cell_center(cell))
			hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
			interior.place_focus(hero.cell, hero.native_type, foe.support_layer)
			hero.support_ref = interior.support_ref()
			hero.support_layer = interior.support_layer()
			session._stamp_native_cell(hero, true)
			if hero.support_ref == foe.support_ref and hero.support_layer == foe.support_layer \
					and session._native_los(foe, hero, false).get("los", false) \
					and session._native_los(hero, foe, false).get("los", false):
				clear = true
				break
		if not clear: continue
		var context := session._melee_context(foe, hero)
		expect(not context.has("error") and bool(context.get("hostile", false))
			and context.get("profile", {}).has("attack"), "hostile authored birth can supply the ordinary melee context")
		var swing_modes: Array[int] = []
		if expect(session.has_signal("hero_weapon_swing"), "an ordinary weapon attack can emit its cosmetic cue"):
			session.connect("hero_weapon_swing", func(mode: int, _raw: Vector2i) -> void: swing_modes.append(mode))
		var hp := hero.hp
		expect(session.request_stationary_attack(id, foe.cell)["ok"], "the ordinary world attack command admits the authored foe")
		for _step in 180:
			session.sim.tick_once(session.registry, hero.cell, 1.0 / 60.0)
			if not session.error.is_empty() or (hero.hp < hp and hero.native_melee.event_serial > 0): break
		expect(hero.hp < hp and foe.native_target_id == hero.id and session.error.is_empty(),
			"the owned hostile acquires and damages the hero via ordinary melee: " + session.error)
		expect(not swing_modes.is_empty() and swing_modes.size() == hero.native_melee.event_serial \
			and swing_modes.all(func(mode: int) -> bool: return mode == 1),
			"each hero sword impact emits one cue; hostile impacts emit none")
		var saved := session.snapshot()
		var refusal := session.error if saved.is_empty() else session.restore(JSON.parse_string(JSON.stringify(saved)))
		expect(not saved.is_empty() and refusal.is_empty() and session.registry.get_actor(hero.id).hp < hp,
			"ambient combat and its damage survive JSON save/restore: " + refusal)
		if not refusal.is_empty(): break
		_check_sector_return(session, dialogue, id)
		finish()
		return
	expect(false, "the owned sector has a hostile body with a nearby open cell")
	finish()

func _check_sector_return(session: GameSession, dialogue: RefCounted, id: int) -> void:
	var sector := Vector2i(48, 39)
	var hero := session.registry.get_actor(session.player_id)
	expect(hero.native_target_id == id or hero.native_melee.target_id == id,
		"the hero still owns an action targeting the monster before eviction")
	var exit := session.enter_sector(Vector2i(49, 39), dialogue.table, dialogue.code)
	if not expect(exit["ok"], "leaving the monster sector runs the installed neighbor hook: " + str(exit.get("error", ""))):
		return
	expect(session.registry.get_actor(id) == null and hero.native_target_id == 0 \
		and hero.native_melee.target_id == 0 and not hero.native_runtime.has("stationary_attack"),
		"region-change eviction retires the target and cancels the hero's stale attack")
	var departed := session.snapshot()
	var entered := session.enter_sector(sector, dialogue.table, dialogue.code)
	if not expect(entered["ok"] and not entered["first"], "returning executes Enter without rerunning Init"): return
	expect(session.registry.get_actor(id) == null, "re-entry does not resurrect an evicted identity")
	var expected := session.snapshot()
	var refusal := session.restore(JSON.parse_string(JSON.stringify(departed))) if not departed.is_empty() else session.error
	if not expect(not departed.is_empty() and refusal.is_empty(), "departure save restores without orphaned targets: " + refusal): return
	var resumed := session.enter_sector(sector, dialogue.table, dialogue.code)
	expect(resumed["ok"] and session.snapshot() == expected,
		"re-entry after restore keeps identities, damage and the same next RNG state")
