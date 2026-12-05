extends "res://checks/check.gd"
## Clicking a real dropped item approaches it and stops within retail pickup
## reach, not at the centre of its cell. Bounded ticks, no wall-clock waits.

func _init() -> void:
	super()
	var fails := 0
	var install := Sacred.find_install()
	assert(not install.is_empty(), "retail install is required")

	var s := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	if not expect(preload("res://checks/native_item_fixture.gd").bind(s).is_empty(),
			"real world/source LOS owners bind for arrival pickup"):
		finish()
		return
	var hero := s.registry.get_actor(s.player_id)
	var ground_cell := Movement.native_cell(hero.native_movement.world_position)
	var dropped := preload("res://checks/native_item_fixture.gd").drop_carried(s, ground_cell)
	if not expect(not dropped.has("error"), str(dropped.get("error", ""))):
		finish()
		return
	var iid := int(dropped["id"])
	for step in 90:
		s.sim.tick_once(s.registry, hero.cell, 1.0 / 60.0)
		s.after_tick()
		if not s.items.instance(iid).native_state["ground"]["placement"]["flight"]["airborne"]: break
	expect(not s.items.instance(iid).native_state["ground"]["placement"]["flight"]["airborne"],
		"walk control measures pickup reach from the settled drop, not its launch point")
	var raw: Vector3i = s.items.instance(iid).native_state["ground"]["position"]
	# Leave a real dropped source instance behind using the same public command,
	# then request its pickup from outside the native100-unit admission radius.
	s.move_command(Vector2i(3239, 2511))
	for step in 1200:
		s.sim.advance(s.sim.tick_dt(), s.registry, hero.cell)
		if Movement.native_cell(hero.native_movement.world_position) == Vector2i(3239, 2511) \
				and GameSession.HandMode.raw_distance(hero.native_movement.world_position, Vector2i(raw.x, raw.y)) > 100:
			break
	expect(Movement.native_cell(hero.native_movement.world_position) == Vector2i(3239, 2511),
		"pickup control physically leaves the genuine dropped item")
	expect(GameSession.HandMode.raw_distance(hero.native_movement.world_position, Vector2i(raw.x, raw.y)) > 100,
		"the settled item is out of pickup range before the click")
	expect(s.request_pickup(iid).is_empty(), "genuine source-ground request enters ordinary destination ownership")

	# Drive the sim until arrival or a generous tick bound.
	var arrived := false
	for i in 4000:
		s.tick += 1
		s.sim.advance(s.sim.tick_dt(), s.registry, s.registry.get_actor(s.player_id).cell)
		s.after_tick()
		if s.pending_pickup_id == 0 and GameSession.HandMode.raw_distance(
				hero.native_movement.world_position, Vector2i(raw.x, raw.y)) <= 100:
			arrived = true
			break
	expect(arrived, "hero must stop within retail's 100-unit pickup reach")
	var inst := s.items.instance(iid)
	if inst == null or inst.location != ItemInstances.Location.INVENTORY \
			or inst.owner_id != s.player_id:
		fails += 1
		printerr("arrival pickup failed: %s" % str(inst.to_dict() if inst else {}))

	# The request is consumed: a second after_tick must not re-trigger.
	var count_before: int = s.items.count()
	s.after_tick()
	expect(s.items.count() == count_before, "consumed pickup must not re-trigger")

	print("session_pickup_walk_check\tOK\tticks=%s" % ["bounded"])
	finish(1 if fails > 0 or not arrived else 0)
