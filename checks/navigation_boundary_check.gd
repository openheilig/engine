extends "res://checks/check.gd"
## Behavioral regression against owned runtime data and production Sim/PathWindow.

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var world := Sacred.World.new(install.path_join("world"))
	var walk := Walkable.new(world)
	var start := Vector2i(3236, 2511)
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	walk.interior = Interior.new(world, statics, Interior.Triggers.new(install.path_join("world/triggers.pak")))
	walk.interior.place_focus(Vector2(start) + Vector2(0.5, 0.5), 1, 1)
	walk.support_ref = walk.interior.support_ref()
	walk.support_layer = walk.interior.support_layer()
	if not expect(walk.is_open(start.x, start.y), "actual start must be admitted for leaf waypoint controls"):
		finish()
		return
	_check_same_cell(walk, start)
	_check_terminal_step(walk, start)
	_check_native_terminal_points(walk, start)
	_check_quantized_arrival_contact(walk, start)
	_check_heading_intent(walk, start)
	_check_resolved_facing(walk, start)
	_check_invalid_goal(walk, start)
	_check_tick_entry_equivalence(walk, start)
	_check_saved_near_ray(world, statics, install)
	finish()

func _check_saved_near_ray(world: Sacred.World, statics: Sacred.Statics, install: String) -> void:
	var walk := Walkable.new(world)
	walk.interior = Interior.new(world, statics, Interior.Triggers.new(install.path_join("world/triggers.pak")))
	var path := PathWindow.new(walk)
	var start := Vector2i(3199, 2490)
	var goal := Vector2i(3199, 2485)
	path.track(start, goal, Vector2i.ZERO)
	var snapshot := path.snapshot()
	if not expect(snapshot["path"] == [[start.x, start.y], [goal.x, goal.y]],
			"installed riverbank route produces the two-endpoint near ray: " + str(snapshot["path"])): return
	var state: Dictionary = JSON.parse_string(JSON.stringify(snapshot))
	if expect(PathWindow.validate_snapshot(state).is_empty(), "a valid sparse ray must load"):
		var loaded := PathWindow.new(walk)
		loaded.restore_validated(state)
		expect(loaded.current_path() == path.current_path(), "restore retains both endpoints for the next step")
	var forged := state.duplicate(true)
	forged["goal"] = [start.x + 26, start.y]
	forged["path"][1] = forged["goal"]
	expect(not PathWindow.validate_snapshot(forged).is_empty(), "two distant points are not a supported near ray")
	forged = state.duplicate(true)
	forged["path"].insert(1, [start.x + 2, start.y + 2])
	expect(not PathWindow.validate_snapshot(forged).is_empty(), "a longer route still requires contiguous grid steps")

func _new_sim(walk: Walkable, reg: ActorRegistry, position: Vector2) -> Sim:
	var sim := Sim.new()
	sim.walk = walk
	sim.interior = walk.interior
	sim.path_window = PathWindow.new(walk)
	sim.focus_actor_id = reg.spawn(1, position, 119, 119)
	var actor := reg.get_actor(sim.focus_actor_id)
	actor.support_ref = walk.interior.initial_support_ref(
		Vector2i(floori(position.x), floori(position.y)), 1, 1)
	actor.support_layer = 1 if actor.support_ref != 0 else 0
	expect(preload("res://checks/movement_fixture.gd").configure(actor, Sacred.find_install()).is_empty(), "actual ordinary leaf movement inputs configure")
	return sim

func _request(sim: Sim, goal: Vector2i) -> void:
	sim.pending_goal_actor_id = sim.focus_actor_id
	sim.pending_goal = goal

func _check_same_cell(walk: Walkable, start: Vector2i) -> void:
	var reg := ActorRegistry.new()
	var center := Vector2(start) + Vector2(0.5, 0.5)
	var sim := _new_sim(walk, reg, center + Vector2(0.2, 0.0))
	var actor := reg.get_actor(sim.focus_actor_id)
	_request(sim, start)
	for _tick in 12:
		sim.tick_once(reg, actor.cell)
	expect(actor.cell == Movement.world_to_cell(Movement.cell_center(start)), "same-cell admitted click must reach its native cell center, not clear path[0] without movement")
	expect(not sim.path_window.has_goal(), "same-cell goal must finish")
	var arrival := actor.cell
	for _tick in 4:
		sim.tick_once(reg, actor.cell)
	expect(actor.cell == arrival, "completed click stays quiescent")

func _check_terminal_step(walk: Walkable, start: Vector2i) -> void:
	var target := start + Vector2i.RIGHT
	if not expect(walk.is_open(target.x, target.y), "chapel right-adjacent control cell must be admitted"):
		return
	var center := Vector2(target) + Vector2(0.5, 0.5)
	var reg := ActorRegistry.new()
	var sim := _new_sim(walk, reg, center - Vector2(0.01, 0.0))
	var actor := reg.get_actor(sim.focus_actor_id)
	_request(sim, target)
	sim.tick_once(reg, actor.cell)
	expect(actor.cell == Movement.world_to_cell(Movement.cell_center(target)), "final sub-tick travel must be swept to the native endpoint, never discarded")
	for _tick in 2:
		sim.tick_once(reg, actor.cell)
	expect(not sim.path_window.has_goal() and actor.cell == Movement.world_to_cell(Movement.cell_center(target)), "arrival clears the goal after resolved arrival")

func _check_native_terminal_points(walk: Walkable, start: Vector2i) -> void:
	var endpoint := Movement.cell_center(start)
	# Real native distances: a one-unit remainder and the nearest-integer
	# norm of (1,1). Neither is a float-cell epsilon or a speed multiplier.
	for remainder: Vector2i in [Vector2i(1, 0), Vector2i(1, 1)]:
		var reg := ActorRegistry.new()
		var sim := _new_sim(walk, reg, Movement.world_to_cell(endpoint - remainder))
		var actor := reg.get_actor(sim.focus_actor_id)
		_request(sim, start)
		sim.tick_once(reg, actor.cell)
		expect(actor.native_movement.world_position == endpoint
			and actor.cell == Movement.world_to_cell(endpoint) and not sim.path_window.has_goal(),
			"native terminal remainder must clamp to its endpoint without backward waypoint consumption")

func _check_quantized_arrival_contact(walk: Walkable, start: Vector2i) -> void:
	var reg := ActorRegistry.new()
	var endpoint := Movement.cell_center(start)
	var center := Movement.world_to_cell(endpoint)
	var sim := _new_sim(walk, reg, center + Vector2(0.001, 0.0))
	var standing_id := reg.spawn(679, center, 40, 40)
	var standing := reg.get_actor(standing_id)
	standing.support_ref = walk.interior.initial_support_ref(start, 679, 1)
	standing.support_layer = 1 if standing.support_ref != 0 else 0
	expect(preload("res://checks/movement_fixture.gd").configure(standing, Sacred.find_install()).is_empty(),
		"standing contact control has actual native metadata")
	_request(sim, start)
	sim.tick_once(reg, center)
	expect(reg.get_actor(sim.focus_actor_id).cell == center and not sim.path_window.has_goal(),
		"quantized arrival must commit the integer endpoint")
	expect(standing.cell == center,
		"adapter-only endpoint canonicalization must not manufacture physical creature contact")

func _check_heading_intent(walk: Walkable, start: Vector2i) -> void:
	var endpoint := Movement.cell_center(start)
	var results: Array[Vector2i] = []
	for magnitude: float in [0.05, 1.0, 8.0]:
		var reg := ActorRegistry.new()
		var sim := _new_sim(walk, reg, Movement.world_to_cell(endpoint))
		sim.path_window = null
		var actor := reg.get_actor(sim.focus_actor_id)
		actor.heading = Vector2.RIGHT * magnitude
		sim.tick_once(reg, actor.cell)
		results.append(actor.native_movement.world_position)
	expect(results[0] != endpoint and results[0] == results[1] and results[1] == results[2],
		"scripted heading magnitude is intent only; actual native rate must own travel")

func _check_resolved_facing(walk: Walkable, start: Vector2i) -> void:
	var edge := Vector2i(-1, -1)
	for y in range(start.y - 16, start.y + 17):
		for x in range(start.x - 16, start.x + 17):
			if walk.is_open(x, y) and not walk.is_open(x + 1, y):
				edge = Vector2i(x, y)
				break
		if edge.x >= 0:
			break
	if not expect(edge.x >= 0, "actual chapel wall boundary must exist"):
		return
	var reg := ActorRegistry.new()
	var sim := _new_sim(walk, reg, Vector2(edge) + Vector2(0.99, 0.5))
	sim.path_window = null
	var actor := reg.get_actor(sim.focus_actor_id)
	actor.heading = Vector2.RIGHT
	actor.facing = Vector2.DOWN
	var before := actor.cell
	sim.tick_once(reg, before)
	expect(floori(actor.cell.x) == edge.x and walk.is_open(floori(actor.cell.x), floori(actor.cell.y)), "local wall steering must remain in actual admitted cells")
	if actor.cell == before:
		expect(actor.facing == Vector2.DOWN, "rejected local placement must preserve facing")
	actor.heading = Vector2.ONE
	sim.tick_once(reg, actor.cell)
	expect(actor.cell.x <= before.x and floori(actor.cell.x) == edge.x, "local corner steering cannot admit the blocked wall cell")
	expect(actor.cell == before or actor.facing.y != 0.0, "local accepted steering retains facing; rejected intent cannot fake an axis slide")

func _check_invalid_goal(walk: Walkable, start: Vector2i) -> void:
	var reg := ActorRegistry.new()
	var sim := _new_sim(walk, reg, Vector2(start) + Vector2(0.5, 0.5))
	var actor := reg.get_actor(sim.focus_actor_id)
	var before := actor.cell
	_request(sim, Vector2i(-1, -1))
	for _tick in 4:
		sim.tick_once(reg, before)
	expect(actor.cell == before, "invalid outside-window goal must remain fail-closed")
	expect(not sim.path_window.has_goal(), "refused empty path must finish quiescent, not retain an impossible goal")

func _check_tick_entry_equivalence(walk: Walkable, start: Vector2i) -> void:
	var direct_reg := ActorRegistry.new()
	var burst_reg := ActorRegistry.new()
	var direct := Sim.new()
	var burst := Sim.new()
	direct.walk = walk
	burst.walk = walk
	direct.interior = walk.interior
	burst.interior = walk.interior
	var center := Vector2(start) + Vector2(0.5, 0.5)
	for reg: ActorRegistry in [direct_reg, burst_reg]:
		var mover := reg.spawn(1, center, 119, 119)
		reg.get_actor(mover).heading = Vector2.RIGHT
		reg.spawn(679, center, 40, 40)
		for id: int in reg.ids():
			var actor := reg.get_actor(id)
			actor.support_ref = walk.interior.initial_support_ref(start, actor.record_id, 1)
			actor.support_layer = 1 if actor.support_ref != 0 else 0
			expect(preload("res://checks/movement_fixture.gd").configure(actor, Sacred.find_install()).is_empty(), "contact controls have actual source movement inputs")
	direct.tick_once(direct_reg, center)
	burst.advance(burst.tick_dt(), burst_reg, center)
	expect(direct_reg.get_actor(2).cell == burst_reg.get_actor(2).cell,
		"direct replay ticks and elapsed live updates must resolve identical creature displacement")
	expect(direct_reg.get_actor(2).cell.x > center.x,
		"ordinary resolved creature contact must displace with either tick entry point")
