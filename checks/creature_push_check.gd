extends "res://checks/check.gd"
## creature_push_check.gd -- F1 (row 1370): a walking actor whose next cell
## carries a standing creature displaces it along the walker's direction --
## the mechanism behind retail's opening hero displacement (the quest-1 nun
## walks south through the hero's column; the port's hero previously stood
## frozen while retail's was pushed).

func _init() -> void:
	super()
	var install := Sacred.find_install()
	assert(not install.is_empty(), "retail install is required")
	var world := Sacred.World.new(install.path_join("world"))
	var walk := Walkable.new(world)

	var reg := ActorRegistry.new()
	var sim := Sim.new(30)
	sim.walk = walk
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	sim.interior = Interior.new(world, statics, Interior.Triggers.new(install.path_join("world/triggers.pak")))

	# The hero stands; the walker starts NORTH of her, heading SOUTH
	# straight through her cell.
	var hero_id := reg.spawn(661, Vector2(3236.5, 2511.5), 119, 119)
	var hero := reg.get_actor(hero_id)
	var walker_id := reg.spawn(679, Vector2(3236.5, 2510.5), 40, 40)
	var walker := reg.get_actor(walker_id)
	for actor: ActorState in [hero, walker]:
		actor.support_ref = sim.interior.initial_support_ref(Vector2i(actor.cell), actor.record_id, 1)
		actor.support_layer = 1 if actor.support_ref != 0 else 0
		expect(preload("res://checks/movement_fixture.gd").configure(actor, install).is_empty(),
			"contact actors must have actual native rate and steering inputs")
	walker.heading = Vector2(0, 1)  # south
	# A real local command toward the occupied cell exposes contact without
	# assuming how many native world units one elapsed update can consume.
	walker.native_movement.local_target = Movement.world_to_cell(Movement.cell_center(Vector2i(hero.cell)))

	var start_cell := hero.cell
	var pushed := false
	for i in 200:
		sim.advance(sim.tick_dt(), reg, hero.cell)
		if hero.cell.distance_to(start_cell) >= 0.5:
			pushed = true
			break
	expect(pushed, "the standing hero must be displaced by the walker")
	if pushed:
		# The displacement is along the walker's direction (south): x stays.
		expect(absf(hero.cell.x - start_cell.x) < 1.0,
			"push must be along the walk direction (x drifted %f)"
				% absf(hero.cell.x - start_cell.x))
		expect(hero.cell.y > start_cell.y,
			"push must be southward (y %f -> %f)" % [start_cell.y, hero.cell.y])


	print("creature_push_check\tOK\tpushed=%s" % pushed)
	finish()
