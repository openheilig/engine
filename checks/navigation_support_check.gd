extends "res://checks/check.gd"
## Real chapel support/exit boundaries, held retargets, origin/support invalidation.

class CustomAdmission extends Walkable:
	func is_open(x: int, y: int) -> bool:
		return (x + y) % 2 == 0

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var interior := Interior.new(world, statics, Interior.Triggers.new(install.path_join("world/triggers.pak")))
	var start := Vector2i(3236, 2511)
	interior.place_focus(Vector2(start) + Vector2(0.5, 0.5), 1, 1)
	var support := interior.support_ref()
	var layer := interior.support_layer()
	var parent := interior.parent_for_cell(start)
	if not expect(support != 0 and layer == 1 and not parent.is_empty(), "authored start support must resolve"):
		finish()
		return
	var walk := Walkable.new(world)
	walk.interior = interior
	walk.support_ref = support
	walk.support_layer = layer
	expect((interior.cell_data(start)[31] & 15) == 1 and walk.is_open(start.x, start.y), "actual support admits chapel above base wall")
	for wall: Vector2i in [Vector2i(3242, 2509), Vector2i(3243, 2508)]:
		expect(not walk.is_open(wall.x, wall.y), "actual support wall must remain forbidden: %s" % wall)
	expect(walk.is_open(3226, 2520) and walk.is_open(3226, 2521), "zero-filled overlap cannot block authored exit/base ground")
	expect(not walk.is_open(-1, -1), "missing world cell fails closed")
	var region := interior.support_region(support)
	var outside_child: Vector2i = region["cell"] + region["size"]
	expect(interior.cell_data(outside_child, support).is_empty(), "outside nonzero child grid cannot become a fabricated support cell")
	walk.support_ref = 0
	walk.support_layer = 0
	expect(not walk.is_open(start.x, start.y), "unseeded base actor cannot inherit focus child support")
	walk.support_ref = support
	walk.support_layer = layer
	var trigger: int = parent["trigger"]
	for raw in [0, 3, 6]:
		interior.replace_state(trigger, raw)
		expect(interior.bind_focus_support(support, layer), "valid authored persisted support binds")
		expect(interior.state(trigger) == raw, "support rebinding must preserve restored raw trigger bits")
	interior.replace_state(trigger, 2)
	expect(not interior.bind_focus_support(support, 0) and interior.support_ref() == support, "invalid child ordinal must refuse without replacing valid binding")
	var window := PathWindow.new(walk)
	window.track(start, Vector2i(3237, 2516), Vector2i.ZERO)
	walk.support_ref = 0
	walk.support_layer = 0
	var changed := window.track(start, PathWindow.NO_GOAL, Vector2i.ZERO)
	expect(bool(changed.get("filled", false)) and window.current_path().is_empty(), "same-origin support change must refill/replan and refuse base wall start")
	walk.support_ref = support
	walk.support_layer = layer
	changed = window.track(start, PathWindow.NO_GOAL, Vector2i.ZERO)
	expect(bool(changed.get("filled", false)) and not window.current_path().is_empty(), "same-origin support restoration must rebuild the supported path")
	changed = window.track(start, PathWindow.NO_GOAL, Vector2i(1, 0))
	expect(bool(changed.get("filled", false)) and not window.current_path().is_empty(), "origin perturbation replans from current supported cell")
	_check_route(world, statics)
	_check_mask(walk, support, layer, start)
	finish()

## Reuse a dirty grid: neither a support change nor a flipped script gate may
## leave bits from the previous fill. Compare the complete rectangle to movement.
func _check_mask(walk: Walkable, support: int, layer: int, start: Vector2i) -> void:
	var grid := AStarGrid2D.new()
	var region := Rect2i(PathWindow.origin_for(start), Vector2i.ONE * PathWindow.WINDOW_EDGE)
	for cell: Vector2i in [start, Vector2i(3236, 2512), Vector2i(3231, 2513)]:
		grid.region = Rect2i(PathWindow.origin_for(cell), region.size)
		grid.update()
		_compare_mask(walk, grid)
	grid.region = region
	grid.update()
	var table := walk.interior.triggers
	var gate := table.create_script_trigger("mask-fixture", 0x81, 0)
	expect(table.patch_script_trigger("mask-fixture", [Vector3i(start.x, start.y, 0),
		Vector3i(3242, 2509, 1), Vector3i(0, 0, 2)]), "gate patches include a supported wall and a missing cell")
	for state: Array in [[support, layer, 0], [support, layer, 1], [0, 0, 1], [0, 2, 0]]:
		walk.support_ref = state[0]
		walk.support_layer = state[1]
		table.replace_state(gate, state[2])
		grid.fill_solid_region(region, true)
		_compare_mask(walk, grid)
	grid.region = Rect2i(-9, -3, 80, 75)
	grid.update()
	table.replace_state(gate, 1)
	_compare_mask(walk, grid)
	grid.region = Rect2i(2147483400, 2500, 192, 192)
	grid.update()
	_compare_mask(walk, grid)
	var custom := CustomAdmission.new(null)
	custom.interior = walk.interior
	grid.region = Rect2i(start, Vector2i(3, 2))
	grid.update()
	_compare_mask(custom, grid)

func _compare_mask(walk: Walkable, grid: AStarGrid2D) -> void:
	walk.fill_navigation_grid(grid)
	for y in range(grid.region.position.y, grid.region.end.y):
		for x in range(grid.region.position.x, grid.region.end.x):
			if grid.is_point_solid(Vector2i(x, y)) == walk.is_open(x, y):
				expect(false, "bulk mask differs at (%d,%d), support=%d layer=%d" % [x, y, walk.support_ref, walk.support_layer])
				return

func _check_route(world: Sacred.World, statics: Sacred.Statics) -> void:
	var install := Sacred.find_install()
	var interior := Interior.new(world, statics, Interior.Triggers.new(install.path_join("world/triggers.pak")))
	var start := Vector2i(3236, 2511)
	var goal := Vector2i(3226, 2521)
	interior.place_focus(Vector2(start) + Vector2(0.5, 0.5), 1, 1)
	var reg := ActorRegistry.new()
	var id := reg.spawn(1, Vector2(start) + Vector2(0.5, 0.5), 119, 119)
	var actor := reg.get_actor(id)
	actor.support_ref = interior.support_ref()
	actor.support_layer = interior.support_layer()
	expect(preload("res://checks/movement_fixture.gd").configure(actor, install).is_empty(),
		"support route actor must have actual native rate and steering inputs")
	var sim := Sim.new()
	sim.interior = interior
	sim.walk = Walkable.new(world)
	sim.path_window = PathWindow.new(sim.walk)
	sim.focus_actor_id = id
	sim.pending_goal_actor_id = id
	sim.pending_goal = goal
	var moved := 0
	var previous := actor.cell
	for _tick_index in 800:
		sim.tick_once(reg, actor.cell)
		if actor.cell != previous:
			moved += 1
		previous = actor.cell
	var center := Movement.world_to_cell(Movement.cell_center(goal))
	expect(actor.cell == center, "ordinary destination must traverse admitted chapel cells to outdoor goal exactly")
	expect(actor.support_ref == 0 and actor.support_layer == 0, "authored STEP traversal must release child support")
	for _tick in 3:
		sim.tick_once(reg, actor.cell)
	expect(actor.cell == center and not sim.path_window.has_goal(), "released completed goal remains quiescent")
	var facing := actor.facing
	sim.pending_goal_actor_id = id
	sim.pending_goal = Vector2i(3243, 2508)
	for _tick in 3:
		sim.tick_once(reg, actor.cell)
	expect(actor.cell == center and actor.facing == facing and not sim.path_window.has_goal(), "wall target must reject without walking in place or rotating")
	print("navigation_support_check\tmoved=%d\tcell=%s\tsupport=%d\tlayer=%d" % [moved, actor.cell, actor.support_ref, actor.support_layer])
