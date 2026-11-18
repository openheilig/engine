extends "res://checks/check.gd"
## Navigation is consumer-visible: the selected quest wins over a newer
## target write, completion hides it, and a map click creates the exact
## corresponding compass waypoint. Discovery crosses a sector edge and saves.
func _init() -> void:
	super()
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "",profile.error_text()):
		finish(1)
		return
	var s := GameSession.new_game(install,Vector2(3236.5,2511.5))
	if not expect(preload("res://checks/native_item_fixture.gd").bind(s) == "","opening owners bind"):
		finish(1)
		return
	var actor := s.registry.get_actor(s.player_id)
	# Authored modifier fixture: combine two worn Strength bonuses, while a
	# class2-only Dexterity bonus must not leak into the Seraphim summary.
	var first_bonus := PackedByteArray()
	first_bonus.resize(130)
	first_bonus.encode_u32(74,815)
	first_bonus.encode_s16(106,3)
	first_bonus.encode_u16(60,2<<8)
	first_bonus.encode_u32(78,816)
	first_bonus.encode_s16(108,7)
	var second_bonus := PackedByteArray()
	second_bonus.resize(130)
	second_bonus.encode_u32(74,815)
	second_bonus.encode_s16(106,2)
	var bonuses := preload("res://world/bonus_summary.gd").collect([
		{"native_inline":first_bonus,"native_modifiers":[]},
		{"native_inline":second_bonus,"native_modifiers":[]}],
		actor,Sacred.Resources.new(install.path_join("scripts/us/global.res")),null)
	expect(bonuses == "Strength +5","mini bonus summary must aggregate worn values and respect class qualifiers: "+bonuses)
	var first := Vector2i(3240,2511)
	var latest := Vector2i(3236,2518)
	s.quest_log.quest_compass_pos(first,1)
	s.quest_log.quest_compass_pos(latest,9)
	s.quest_log.activate_quest(1)
	var expected := Vector2(Movement.cell_center(first)-actor.native_movement.world_position)
	expect(s.compass_slots()["main"] == expected,"compass must follow selected quest1, not newer quest9's target")
	s.quest_log.activate_quest(9)
	expected = Vector2(Movement.cell_center(latest)-actor.native_movement.world_position)
	expect(s.compass_slots()["main"] == expected,"ActivateQuest changes the retained main target")
	s.quest_log.mark_finished(9)
	expect(s.compass_slots()["main"] == null,"completed main quest must not retain its needle")
	var map := preload("res://view/world_map.gd").new()
	root.add_child(map)
	var pak := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	map.configure(s,pak,UiElements.new(install,pak),install,null)
	map.open()
	map.begin_waypoint()
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = map.hero_map()-map.scroll+Vector2(80,40)
	map._on_input(release)
	var dropped: Vector2 = map.world_to_map(Vector2(s.map_waypoint_world))
	expect(not map.placing and dropped.distance_to(map.hero_map()+Vector2(80,40)) < 1.0,
		"world-map pin must land under the pointer: %s" % dropped)
	expect(s.compass_slots()["waypoint"] == Vector2(s.map_waypoint_world-actor.native_movement.world_position),
		"placed map pin must feed the waypoint compass slot")
	s.map_visibility().reveal(Vector2i(3263,2559),0)
	expect(not s.map_visibility().bits_for(Vector2i(50,39)).is_empty() \
		and not s.map_visibility().bits_for(Vector2i(51,40)).is_empty(),
		"native day brush must reveal both sides of the sector corner")
	var snap := s.snapshot()
	var position := s.map_waypoint_world
	var bits := s.map_visibility().bits_for(Vector2i(51,40))
	s.map_waypoint_world = Vector2i.ZERO
	var problem := s.restore(snap)
	expect(problem == "","HUD navigation restores: "+problem)
	expect(s.map_waypoint_world == position and s.map_visibility().bits_for(Vector2i(51,40)) == bits,
		"save/load must preserve the pin and fine-grained discovery across the sector edge")
	map.queue_free()
	finish()
