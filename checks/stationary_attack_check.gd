extends "res://checks/check.gd"
## CTRL attacks own the real motion clock without requesting any movement or
## inventing a victim when aimed at empty ground; release ends continuation.
func _init() -> void:
	super()
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish(1)
		return
	var s := GameSession.new_game(install, Vector2(3236.5,2511.5))
	if not expect(preload("res://checks/native_item_fixture.gd").bind(s).is_empty(), "real opening navigation binds"):
		finish(1)
		return
	var hero := s.registry.get_actor(s.player_id)
	var origin := hero.native_movement.world_position
	var admitted := s.request_stationary_attack(0,hero.cell+Vector2(5,0))
	if not expect(admitted.get("ok",false), str(admitted)):
		finish(1)
		return
	var controls := {}
	for step in 180:
		s.sim.advance(s.sim.tick_dt(),s.registry,hero.cell)
		s.after_tick()
		if hero.native_runtime.has("stationary_attack"):
			var control := int(hero.native_runtime["stationary_attack"]["control"])
			if control != 0: controls[control] = true
		expect(hero.native_movement.world_position == origin, "CTRL must not walk toward the aim")
	expect(controls.size() >= 2, "held CTRL+LMB must complete and repeat real swing controls")
	expect(hero.facing.dot(Vector2.RIGHT) > 0.99, "ground swing faces the pointer")
	expect(s.native_pending_events.is_empty(), "a ground swing must not fabricate a damage recipient")
	s.release_stationary_attack()
	for step in 180:
		s.sim.advance(s.sim.tick_dt(),s.registry,hero.cell)
		s.after_tick()
	expect(not hero.native_runtime.has("stationary_attack"), "release must finish the current swing and return idle")
	expect(hero.native_movement.world_position == origin, "released stationary attack must remain in place")
	finish()
