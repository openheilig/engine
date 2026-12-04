extends "res://checks/check.gd"

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile).is_empty(), profile.error_text()):
		finish()
		return
	var s := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	var dir := install.path_join("bin/type_npc_seraphim")
	var cast := s.quest_log
	cast.bind_runtime(s)
	s.dialogue_runtime = preload("res://world/dialogue.gd").new(dir, cast,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	if not expect(s.dialogue_runtime.bootstrap(Sacred.Startcode.new(dir)), "load retail rectangles and callbacks"):
		finish()
		return
	var world := Sacred.World.new(install.path_join("world"))
	s.sim.walk = Walkable.new(world)
	s.sim.interior = Interior.new(world,
		Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak"))),
		Interior.Triggers.new(install.path_join("world/triggers.pak")), s.native_items(),
		Sacred.Creatures.new(install.path_join("pak")))
	s.sim.walk.interior = s.sim.interior
	var hero := s.registry.get_actor(s.player_id)
	var facing := Vector2.LEFT
	for route: Array in [[Vector2i(3246, 2636), "rg1_gate_2ziel"], [Vector2i(3358, 2484), "rg1_gate_1ziel"]]:
		var pad: Vector2i = route[0]
		var target := cast.script_position(route[1])
		var adjacent := pad + Vector2i(0, 1)
		expect(s.sim.walk.is_open_at_support(pad.x, pad.y, 0, 0), "the authored activation cell is walkable")
		hero.facing = facing
		hero.support_layer = 0
		hero.native_movement.bind_native_position(Movement.cell_center(adjacent), facing)
		hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
		s._after_native_actor_step(hero.id)
		expect(Movement.native_cell(hero.native_movement.world_position) == adjacent, "proximity is not portal contact")
		hero.native_movement.bind_native_position(Movement.cell_center(pad), facing)
		hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
		s._after_native_actor_step(hero.id)
		expect(s.error.is_empty() and target != pad and Movement.native_cell(hero.native_movement.world_position) == target,
			"stepping onto %s goes to installed destination %s: %s" % [pad, target, s.error])
		expect(hero.facing == facing and hero.support_layer == 0, "angle-less portal preserves facing")
	finish()
