extends "res://checks/check.gd"
## Consumer-visible inventory, selection, recovery and save ownership boundaries.
const Fixture := preload("res://checks/native_item_fixture.gd")
func _init() -> void:
	super()
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile).is_empty(), profile.error_text()):
		finish()
		return
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	if not expect(session.error.is_empty(), session.error):
		finish()
		return
	var hero := session.registry.get_actor(session.player_id)
	var state := session.hud_state()
	expect(state["hp"] == hero.hp and state["next_xp"] == 300, "HUD shows actual health and the next level's XP threshold")
	expect(state["potions"][0]["count"] == 3, "belt counts the three owned healing instances")
	expect(not str(state["arts"][0]["name"]).is_empty() and not str(state["arts"][1]["name"]).is_empty(), "learned art names resolve from owned resources")
	expect(not session.inventory_rows().any(func(row: Dictionary) -> bool: return row["definition_id"] == 4007),
		"the Seraphim's hair is not a backpack or paper-doll item")
	var before := session.items.count()
	expect(not session.use_potion(0).is_empty() and session.items.count() == before, "full-health refusal never spends an item")
	hero.hp = 1 # Authored injury; not a retail capture or an input-state claim.
	hero.native_runtime["hp_cache"] = 1
	expect(session.use_potion(0).is_empty(), "owned healing potion can be consumed")
	expect(hero.hp == hero.hp_max and session.player_hp == hero.hp, "healing commits health through the session owner")
	expect(int(hero.native_runtime["hp_cache"]) == 1, "healing preserves the independent pre-heal cache slot")
	expect(session.items.count() == before - 1 and session.hud_state()["potions"][0]["count"] == 2, "exactly one real instance is spent and reflected by the belt")
	expect(session.select_art(18).is_empty(), "a learned spell can be selected")
	expect(not session.select_art(65535).is_empty() and session.hud_state()["selected_art"] == 18, "unlearned selection preserves the selected art")
	var art: Dictionary = hero.native_runtime["combat_arts"][1]
	art["remaining"] = 7.75
	expect(not session.cast_selected_art(0)["ok"] and art["remaining"] == 7.75, "invalid cast cannot spend recovery or change its clock")
	if not expect(Fixture.bind(session).is_empty(), "real world owners bind for recovery and damage"):
		finish()
		return
	session._bind_sim_hooks()
	session.sim.advance(0.1, session.registry, hero.cell)
	expect(float(art["remaining"]) < 7.75 and float(art["remaining"]) >= 0, "ordinary simulation ticks advance the selected spell recovery")
	hero.hp = 80
	for i in 60:
		session.sim.tick_once(session.registry, hero.cell)
	expect(hero.hp > 80 and session.player_hp == hero.hp, "ordinary active ticks passively restore health")
	var healed := hero.hp
	var remaining := float(art["remaining"])
	session.game_active = false
	session.sim.advance(0.1, session.registry, hero.cell)
	expect(float(art["remaining"]) == remaining, "paused gameplay never advances art recovery")
	expect(hero.hp == healed, "paused gameplay does not recover health")
	session.game_active = true
	var snapshot := session.snapshot()
	if not expect(not snapshot.is_empty(), "consumed inventory and recovery have a valid snapshot: %s" % session.error):
		finish()
		return
	var restored := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	expect(Fixture.bind(restored).is_empty(), "Continue initializes the same raw world-trigger owner")
	var restore_error := restored.restore(JSON.parse_string(JSON.stringify(snapshot)))
	expect(restore_error.is_empty(), "JSON Save/Continue restores the selected art and cooldown: %s" % restore_error)
	var continued := restored.hud_state()
	expect(continued["selected_art"] == 18 and continued["potions"][0]["count"] == 2, "Continue does not resurrect a potion or change selected art")
	expect(is_equal_approx(float(continued["art"]["remaining"]), remaining), "Continue preserves the remaining recovery time")
	for tick in 2400:
		if float(hero.native_runtime["combat_arts"][1]["remaining"]) <= 0.01: break
		session.sim.advance(1.0 / 60.0, session.registry, hero.cell)
		session.after_tick()
	expect(float(hero.native_runtime["combat_arts"][1]["remaining"]) <= 0.01, "spell recovers before the next real cast")
	var foe_id := session.registry.spawn(0, hero.cell + Vector2(0.5, 0), 100, 100)
	var foe := session.registry.get_actor(foe_id)
	foe.native_reference = session._allocate_native_reference()
	foe.native_runtime = session._constructor_runtime(foe.native_reference, 313, 14, 0, 0, 0)
	foe.support_ref = hero.support_ref
	foe.support_layer = hero.support_layer
	if not expect(session.bind_native_actor(foe, 313).is_empty(), "authored hostile control binds actual native model metadata"):
		finish()
		return
	session._stamp_native_cell(foe, true)
	expect(session.select_art(1071).is_empty(), "owned weapon art can be selected")
	var before_hover := session.snapshot()
	for probe in 3:
		expect(session.selected_art_target(foe_id)["ok"], "supported ready art admits its actual enemy")
	expect(session.snapshot() == before_hover and not hero.native_runtime.has("art_action"),
		"cursor admission cannot start an action, consume RNG, spend recovery or change saved state")
	var original_mode := hero.native_motion.weapon_mode
	for ranged_mode in [7, 12]:
		hero.native_motion.weapon_mode = ranged_mode
		expect(not session.selected_art_target(foe_id)["ok"],
			"cursor cannot advertise the unsupported ranged Attack controller")
	hero.native_motion.weapon_mode = original_mode
	var cast := session.cast_selected_art(foe_id)
	if not expect(cast["ok"], "selected art starts its real actor control: %s" % cast.get("error", "")):
		finish()
		return
	expect(hero.native_runtime.has("art_action"), "an accepted cast owns its animation before impact")
	expect(not session.cast_selected_art(foe_id)["ok"], "a second cast is refused during recovery")
	expect(not session.selected_art_target(foe_id)["ok"], "busy/recovering art does not advertise a ready target")
	var initial_hp := foe.hp
	for tick in 180:
		session.sim.advance(1.0 / 60.0, session.registry, hero.cell)
		session.after_tick()
		if foe.hp < initial_hp: break
	expect(foe.hp < initial_hp, "selected art's control delivers actual damage, not only an accepted request")
	expect(float(hero.native_runtime["combat_arts"][0]["remaining"]) > 0.01, "actual impact charges recovery")
	expect(int(hero.native_runtime["art_action"]["strike"]) > 0, "consumed impact survives current runtime profile publication")
	var successor_id := session.registry.spawn(0, hero.cell + Vector2(0, 0.6), 100, 100)
	var successor := session.registry.get_actor(successor_id)
	successor.native_reference = session._allocate_native_reference()
	successor.native_runtime = session._constructor_runtime(successor.native_reference, 313, 14, 0, 0, 0)
	successor.support_ref = hero.support_ref
	successor.support_layer = hero.support_layer
	expect(session.bind_native_actor(successor, 313).is_empty(), "adjacent second hostile binds retail combat metadata")
	session._stamp_native_cell(successor, true)
	var saved_hp := foe.hp
	foe.hp = 0
	var control := int(hero.native_runtime["art_action"]["control"])
	expect(GameSession.AttackArt.tick(session, hero).is_empty(), "an interrupted Attack tick resolves without error")
	var continued_attack: Dictionary = hero.native_runtime.get("art_action", {})
	expect(continued_attack.get("target") == successor_id and continued_attack.get("control") == control
		and continued_attack.get("strike", 0) > 0,
		"Attack keeps its original animation and consumed strike when it turns to a nearby enemy")
	foe.hp = saved_hp
	session.registry.despawn(successor_id)
	session.cancel_attack(hero.id)
	expect(session.select_art(18).is_empty(), "Irritation can be selected")
	var hp_before := foe.hp
	session.move_command(Movement.native_cell(hero.native_movement.world_position) + Vector2i.LEFT * 4)
	cast = session.cast_selected_art(foe_id)
	expect(cast["ok"], "Irritation starts its specific cast control: %s" % cast.get("error", ""))
	expect(session.sim.pending_goal == PathWindow.NO_GOAL and not session.sim.path_window.has_goal(),
		"an admitted cast takes movement ownership from the earlier click")
	for tick in 180:
		session.sim.advance(1.0 / 60.0, session.registry, hero.cell)
		session.after_tick()
		if foe.native_runtime.has("confusion"): break
	expect(foe.hp == hp_before, "Irritation does not substitute weapon damage")
	if not expect(foe.native_runtime.has("confusion"), "Irritation applies a timed confusion status"):
		finish()
		return
	var confusion_remaining := float(foe.native_runtime["confusion"]["remaining"])
	expect(confusion_remaining > 0 and confusion_remaining <= 15.0, "owned level-one duration bounds confusion")
	var confused_save := session.snapshot()
	var continued_confusion := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	expect(Fixture.bind(continued_confusion).is_empty(), "confusion restore mounts real world owners")
	var confusion_restore := continued_confusion.restore(JSON.parse_string(JSON.stringify(confused_save)))
	expect(confusion_restore.is_empty(), "active art and confusion restore: %s" % confusion_restore)
	if confusion_restore.is_empty():
		expect(continued_confusion.registry.get_actor(foe_id).native_runtime.has("confusion"), "Continue preserves the actual confused target")
		var resumed_hero := continued_confusion.registry.get_actor(continued_confusion.player_id)
		var before_tick := float(resumed_hero.native_runtime["combat_arts"][1]["remaining"])
		for i in 12:
			continued_confusion.sim.advance(1.0 / 60.0, continued_confusion.registry, resumed_hero.cell)
			continued_confusion.after_tick()
		var resumed_remaining := float(resumed_hero.native_runtime["combat_arts"][1]["remaining"])
		if expect(resumed_remaining > 0.0 and resumed_remaining < before_tick, "the loaded spell cooldown advances on ordinary simulation"):
			var progressed := continued_confusion.snapshot()
			var second_restore := continued_confusion.restore(JSON.parse_string(JSON.stringify(progressed, "", true, true)))
			expect(second_restore.is_empty() and continued_confusion.snapshot() == progressed,
				"a second Continue preserves the exact advanced cooldown: " + second_restore)
	for tick in 1200:
		session.sim.advance(1.0 / 60.0, session.registry, hero.cell)
		session.after_tick()
		if not foe.native_runtime.has("confusion"): break
	expect(not foe.native_runtime.has("confusion"), "confusion expires on the simulation clock")
	_irritation_across_long_frame(install)
	_ordinary_enemy_attacks(restored)
	_attack_approach(install)
	print("hud_gameplay_check: inventory, health, selection, recovery, Save/Continue and actual hit checked")
	finish()

func _irritation_across_long_frame(install: String) -> void:
	var s := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	if not expect(Fixture.bind(s).is_empty() and s.select_art(18).is_empty(),
			"mount a ready native Irritation caster"): return
	var hero := s.registry.get_actor(s.player_id)
	var target_id := s.registry.spawn(0, hero.cell + Vector2(0.5, 0), 100, 100)
	var enemy := s.registry.get_actor(target_id)
	enemy.native_reference = s._allocate_native_reference()
	enemy.native_runtime = s._constructor_runtime(enemy.native_reference,313,14,0,0,0)
	enemy.support_ref = hero.support_ref
	enemy.support_layer = hero.support_layer
	if not expect(s.bind_native_actor(enemy,313).is_empty(), "mount the live native target"): return
	s._stamp_native_cell(enemy, true)
	var cast := s.cast_selected_art(target_id)
	if not expect(cast.ok, "the mounted hero begins the original spell"): return
	var hp := enemy.hp
	var motion := hero.native_motion
	var rate := motion.queued_rate if motion.queued != 0 else motion.active_rate
	var clip_time: float = motion.descriptor(163)["duration"]
	s.sim.advance(maxf(motion.blend_left,clip_time/rate)+0.01,s.registry,hero.cell)
	s.after_tick()
	if not expect(s.error.is_empty() and enemy.hp == hp and enemy.native_runtime.has("confusion"),
			"one frame crossing the release and end still applies Irritation without damage or a fatal animation error: %s HP %d→%d status=%s" % [
				s.error,hp,enemy.hp,enemy.native_runtime.get("confusion")]):
		return
	var recovery: float = hero.native_runtime["combat_arts"][1]["remaining"]
	var status: float = enemy.native_runtime["confusion"]["remaining"]
	s.sim.advance(1.0/60.0,s.registry,hero.cell)
	s.after_tick()
	expect(recovery > 0.0 and float(hero.native_runtime["combat_arts"][1]["remaining"]) < recovery
			and float(enemy.native_runtime["confusion"]["remaining"]) < status and not hero.native_runtime.has("art_action"),
			"Irritation closes the original control and neither the spell nor its cooldown replay")


func _attack_approach(install: String) -> void:
	var s := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	if not expect(Fixture.bind(s).is_empty(), "queued art fixture mounts actual support"):
		return
	var hero := s.registry.get_actor(s.player_id)
	var home := Vector2i(3201, 2473)
	var enemy_cell := home + Vector2i(4, 0)
	s.sim.interior.restore_remembered()
	hero.support_ref = 0
	hero.support_layer = 0
	hero.native_movement.bind_native_position(Movement.cell_center(home))
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	s._stamp_native_cell(hero)
	var id := s.registry.spawn(313, Vector2(enemy_cell) + Vector2(0.5, 0.5), 100, 100)
	var enemy := s.registry.get_actor(id)
	enemy.native_reference = s._allocate_native_reference()
	enemy.native_runtime = s._constructor_runtime(enemy.native_reference, 313, 14, 0, 0, 0)
	if not expect(s.bind_native_actor(enemy, 313).is_empty(), "approach target binds"):
		return
	s._stamp_native_cell(enemy, true)
	expect(s.select_art(1071).is_empty(), "Attack can be selected before approach")
	if not expect(not GameSession.AttackArt._within_melee_reach(hero, enemy), "target begins outside melee reach"):
		return
	var cast := s.cast_selected_art(id)
	if not expect(cast["ok"] and not hero.native_runtime.has("art_action"), "ready Attack accepts a visible enemy before reaching it: " + str(cast)):
		return
	enemy.hp_max = int(enemy.native_profile["hp_max"])
	enemy.hp = enemy.hp_max
	enemy.native_runtime["hp_cache"] = enemy.hp
	var saved := s.snapshot()
	var problem := s.restore(JSON.parse_string(JSON.stringify(saved)))
	if not expect(problem.is_empty(), "Save/Continue preserves a queued combat art approach: " + problem):
		return
	hero = s.registry.get_actor(s.player_id)
	for tick in 240:
		s.sim.tick_once(s.registry, hero.cell)
		s.after_tick()
		if hero.native_runtime.has("art_action") or not s.error.is_empty(): break
	expect(hero.native_runtime.get("art_action", {}).get("target") == id and not hero.native_melee.active(),
		"approach starts the selected combat art, not a regular swing: " + s.error)


func _ordinary_enemy_attacks(session: GameSession) -> void:
	session._bind_sim_hooks()
	var hero := session.registry.get_actor(session.player_id)
	var id := session.registry.spawn(307, hero.cell + Vector2(1, 0), 100, 100)
	var enemy := session.registry.get_actor(id)
	enemy.native_reference = session._allocate_native_reference()
	enemy.native_runtime = session._constructor_runtime(enemy.native_reference, 307, 14, 0, 0, 0)
	enemy.support_ref = hero.support_ref
	enemy.support_layer = hero.support_layer
	if not expect(session.bind_native_actor(enemy, 307).is_empty() and session.is_hostile(id),
			"alternate thief binds an actual hostile body and profile"):
		return
	if not expect(session._refresh_actor_profile(enemy).is_empty(), "alternate thief derives native combat stats"):
		return
	var reach := (GameSession.HandMode.body_radius(307, enemy.native_motion.weapon_mode)
		+ GameSession.HandMode.body_radius(hero.native_type, hero.native_motion.weapon_mode)) / 2
	enemy.native_movement.bind_native_position(hero.native_movement.world_position + Vector2i(reach, 0))
	enemy.cell = Movement.world_to_cell(enemy.native_movement.world_position)
	session._stamp_native_cell(enemy, true)
	# New Game seeds from randi(); the bounded attack must not depend on that seed.
	session.ambient.rng_state = 1
	var before := hero.hp
	for tick in 360:
		session.sim.advance(1.0 / 60.0, session.registry, hero.cell)
		session.after_tick()
		if hero.hp < before: break
	expect(hero.hp < before, "an ordinary hostile outside the original quest body IDs can attack: " + session.error)
