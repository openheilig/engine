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
	var remaining := float(art["remaining"])
	session.game_active = false
	session.sim.advance(0.1, session.registry, hero.cell)
	expect(float(art["remaining"]) == remaining, "paused gameplay never advances art recovery")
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
	var cast := session.cast_selected_art(foe_id)
	if not expect(cast["ok"], "selected art starts its real actor control: %s" % cast.get("error", "")):
		finish()
		return
	expect(hero.native_runtime.has("art_action"), "an accepted cast owns its animation before impact")
	expect(not session.cast_selected_art(foe_id)["ok"], "a second cast is refused during recovery")
	var hit := false
	for tick in 180:
		session.sim.advance(1.0 / 60.0, session.registry, hero.cell)
		session.after_tick()
		for event: Dictionary in session.native_transitions:
			if event.get("kind") == "hit" and int(event.get("source", 0)) == hero.id:
				hit = int(event["loss"]) > 0
		if hit: break
	expect(hit, "selected art's control delivers actual damage, not only an accepted request")
	expect(float(hero.native_runtime["combat_arts"][0]["remaining"]) > 0.01, "actual impact charges recovery")
	expect(int(hero.native_runtime["art_action"]["strike"]) > 0, "consumed impact survives current runtime profile publication")
	session.cancel_attack(hero.id)
	expect(session.select_art(18).is_empty(), "Irritation can be selected")
	var hp_before := foe.hp
	cast = session.cast_selected_art(foe_id)
	expect(cast["ok"], "Irritation starts its specific cast control: %s" % cast.get("error", ""))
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
	for tick in 1200:
		session.sim.advance(1.0 / 60.0, session.registry, hero.cell)
		session.after_tick()
		if not foe.native_runtime.has("confusion"): break
	expect(not foe.native_runtime.has("confusion"), "confusion expires on the simulation clock")
	print("hud_gameplay_check: inventory, health, selection, recovery, Save/Continue and actual hit checked")
	finish()
