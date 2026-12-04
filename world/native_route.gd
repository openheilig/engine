class_name NativeRoute
extends RefCounted
## Ordinary footprint0, same-support8248B36/8246400/8247AEE requester.
## This is the native55x55 weighted countdown workspace, NOT PathWindow's AStar.
## Direction/cost/corner values are qualified Linux1002 tables86EC380/3E0,
## independently Gold4F8AF0. Raw final endpoint remains distinct from grid nodes.
const Talk := preload("res://world/talk_command.gd")
const DIRECTIONS := [Vector2i(0,-1), Vector2i(1,0), Vector2i(0,1), Vector2i(-1,0), Vector2i(-1,-1), Vector2i(1,-1), Vector2i(1,1), Vector2i(-1,1)]
const COSTS := [[1,3,6,3], [3,1,3,6], [6,3,1,3], [3,6,3,1]]
const CORNERS := [Vector2i.ZERO, Vector2i.ZERO, Vector2i.ZERO, Vector2i.ZERO, Vector2i(14,14), Vector2i(-14,14), Vector2i(-14,-14), Vector2i(14,-14)]
const EDGE := 55
const ORIGIN := 27
const OPEN_LIMIT := 1024
const ROUTE_LIMIT := 15

var admission: Callable = Callable()
var error := ""

static func request(actor: ActorState, requested: Vector2i, walk: Walkable, forced: bool,
		qualified_admission: Callable = Callable()) -> Dictionary:
	var solver := NativeRoute.new()
	solver.admission = qualified_admission
	var result := solver._request(actor, requested, walk, forced)
	#8244E3C consumes601 on both admission and refusal. The jitter retry
	# must not continue to exempt the first request's dynamic target.
	actor.native_pursuit.transient_reference = 0
	if solver.error != "": result["error"] = solver.error
	return result

func _request(actor: ActorState, requested: Vector2i, walk: Walkable, forced: bool) -> Dictionary:
	var refused := {"result": 0, "ray_result": 0, "endpoint": requested, "points": []}
	if walk == null or actor.native_movement.is_horse or actor.native_movement.linked_ref != 0:
		return refused
	# 8244E3C/824565C use the live actor's support and terrain admission, not corpse body IDs.
	if actor.native_type not in [1, 313, 308] and (not admission.is_valid() or actor.native_motion == null):
		return refused
	var start := actor.native_movement.world_position
	var from := Movement.native_cell(start)
	var goal := Movement.native_cell(requested)
	if from.x < 0 or from.y < 0 or goal.x < 0 or goal.y < 0 \
			or from.x > 6400 or from.y > 6400 or goal.x > 6400 or goal.y > 6400: return refused
	if actor.native_pursuit.substate == 0 and actor.native_reference > 16 \
			and not _open(from, actor, walk): return refused
	var leader := int(actor.native_runtime.get("owner_ref", 0))
	if Talk.raw_distance(start, requested) > 1300 and actor.native_reference > 16 \
			and leader not in range(1,17) and (int(actor.native_runtime.get("flags500",0)) & 0x408) != 0:
		return refused
	if from == goal:
		return {"result": 1, "ray_result": 2, "endpoint": requested, "points": [start,requested]}
	var ray_goal := goal
	var delta := goal - from
	if absi(delta.x) > 25 or absi(delta.y) > 25:
		var divisor := Talk.raw_distance(from, goal) + 1
		ray_goal = from + Vector2i(27 * delta.x / divisor, 27 * delta.y / divisor)
		for length in range(26,0,-1):
			if _open(ray_goal, actor, walk) or length <= 1: break
			ray_goal = from + Vector2i(length * delta.x / divisor, length * delta.y / divisor)
	var ray := _ray(from, ray_goal, actor, walk, forced)
	if ray["direct"]:
		return {"result": 1, "ray_result": 2, "endpoint": requested, "points": [start,requested]}
	var search_goal := ray_goal
	var search := _search(from, search_goal, actor, walk)
	if int(search["result"]) == 0:
		# Native rescue retries only the admitted prefix, capped at14 cells.
		var prefix := _ray(from, goal, actor, walk, false, 14, false)
		search_goal = prefix["last"]
		search = _search(from, search_goal, actor, walk)
	if int(search["result"]) == 0: return refused
	var final_cell: Vector2i = search["endpoint"]
	var adjusted := Movement.cell_center(final_cell)
	# Grid routing always returns its mutable cell-centre endpoint. Primary4's
	# retained344/348 are not overwritten by this requester-local adjustment.
	var nodes: Array = search["nodes"]
	var points: Array[Vector2i] = [start]
	for index in range(nodes.size()-2,-1,-1):
		var cell: Vector2i = nodes[index]["cell"]
		if cell == final_cell:
			points.append(adjusted)
			break
		var direction := int(nodes[index]["direction"])
		points.append(Movement.cell_center(cell) + CORNERS[direction])
		if points.size() + 3 > ROUTE_LIMIT: break
	return {"result": 1 if adjusted == requested else -1, "ray_result": int(search["result"]),
		"endpoint": adjusted, "points": points}

func _open(cell: Vector2i, actor: ActorState, walk: Walkable) -> bool:
	if cell.x < 0 or cell.y < 0 or cell.x > 6400 or cell.y > 6400: return false
	if admission.is_valid():
		var result: Dictionary = admission.call(actor, cell)
		if result.has("error"):
			error = str(result["error"])
			return false
		return bool(result["open"])
	return walk.is_open_at_support(cell.x, cell.y, actor.support_ref, actor.support_layer)

func _ray(from: Vector2i, goal: Vector2i, actor: ActorState, walk: Walkable,
		forced: bool, limit: int = 2147483647, optimistic: bool = true) -> Dictionary:
	var current := from
	var last := from
	var dx := absi(goal.x-from.x)
	var dy := absi(goal.y-from.y)
	var sx := 1 if goal.x >= from.x else -1
	var sy := 1 if goal.y >= from.y else -1
	var length := maxi(dx,dy)
	var error := length / 2
	var admitted := 0
	while current != goal:
		var next := current
		if error < dx:
			error += dy
			next.x += sx
		if error >= dx:
			error -= dx
			next.y += sy
		if next.x != current.x and next.y != current.y:
			if not _open(Vector2i(next.x,current.y),actor,walk) or not _open(Vector2i(current.x,next.y),actor,walk):
				return {"direct": false, "last": last}
		if forced or admitted >= limit or not _open(next,actor,walk): return {"direct": false, "last": last}
		current = next
		last = current
		admitted += 1
		if optimistic and (admitted > 5 and admitted >= 2 * length / 3 or admitted >= length):
			return {"direct": true, "last": last}
	return {"direct": optimistic, "last": last}

static func _direction(cell: Vector2i, goal: Vector2i) -> int:
	if cell.y == goal.y or absi(cell.y-goal.y) < absi(cell.x-goal.x): return 3 if cell.x >= goal.x else 1
	return 0 if cell.y > goal.y else 2

static func _index(cell: Vector2i) -> int:
	return cell.y * EDGE + cell.x

static func _inside(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < EDGE and cell.y < EDGE

func _search(from: Vector2i, goal: Vector2i, actor: ActorState, walk: Walkable) -> Dictionary:
	var refused := {"result": 0, "endpoint": goal, "nodes": []}
	var origin := from - Vector2i(ORIGIN,ORIGIN)
	var start := Vector2i(ORIGIN,ORIGIN)
	var target := goal-origin
	if not _inside(target): return refused
	var scores := PackedInt32Array()
	scores.resize(EDGE*EDGE)
	var adjusted := not _open(goal,actor,walk)
	if adjusted:
		var admitted_neighbor := false
		for direction: Vector2i in DIRECTIONS:
			var neighbor := target + direction
			if neighbor == start: return refused
			if not _inside(neighbor): continue
			var admitted := _open(origin+neighbor,actor,walk)
			scores[_index(neighbor)] = 1 if admitted else 2
			admitted_neighbor = admitted_neighbor or admitted
		if not admitted_neighbor: return refused
		scores[_index(target)] = 1
	scores[_index(start)] = 15000
	var opened: Array[Vector2i] = [start]
	var waits := PackedInt32Array([0])
	var found := start == target
	while not found and not opened.is_empty():
		var next_opened: Array[Vector2i] = []
		var next_waits := PackedInt32Array()
		for index in opened.size():
			var current := opened[index]
			if waits[index] != 0:
				if next_opened.size() < OPEN_LIMIT:
					next_opened.append(current)
					next_waits.append(waits[index]-1)
				continue
			var score := scores[_index(current)]
			var desired := _direction(current,target)
			for direction in 4:
				var neighbor: Vector2i = current+DIRECTIONS[direction]
				if not _inside(neighbor): continue
				var ni := _index(neighbor)
				if scores[ni] == 0: scores[ni] = 1 if _open(origin+neighbor,actor,walk) else 2
				var cost: int = COSTS[direction][desired]
				if scores[ni] != 1 and not (scores[ni] > 10 and score-cost > scores[ni]): continue
				scores[ni] = score-cost
				if next_opened.size() >= OPEN_LIMIT: return refused
				next_opened.append(neighbor)
				next_waits.append(cost)
				if neighbor == target or adjusted and absi(neighbor.x-target.x) <= 1 and absi(neighbor.y-target.y) <= 1:
					target = neighbor
					found = true
					break
			if found: break
		opened = next_opened
		waits = next_waits
	if not found: return refused
	# Reverse gradient backtrace, largest positive score difference; ties retain
	# native north/east/south/west iteration. Source buffer holds190 nodes.
	var nodes: Array = [{"cell": origin+target, "direction": 8}]
	var local := target
	while local != start:
		var chosen := -1
		var increase := 0
		for direction in 4:
			var neighbor: Vector2i = local+DIRECTIONS[direction]
			if not _inside(neighbor): continue
			var score := scores[_index(neighbor)]
			var difference := score-scores[_index(local)]
			if score > 10 and difference > increase:
				increase = difference
				chosen = direction
		if chosen < 0 or nodes.size() >= 190: return refused
		local += DIRECTIONS[chosen]
		nodes.append({"cell": origin+local, "direction": chosen})
	#8247AEE joins perpendicular edges only when the adjacent searched side is
	#visited (>10), and emits source14-unit corner offsets4..7.
	for index in range(nodes.size()-1,0,-1):
		var direction := int(nodes[index]["direction"])
		var previous := int(nodes[index-1]["direction"])
		var cell: Vector2i = nodes[index]["cell"]-origin
		var corner := -1
		if direction in [0,2] and previous in [1,3]:
			var side: Vector2i = cell+DIRECTIONS[3 if previous==1 else 1]
			if _inside(side) and scores[_index(side)] > 10: corner = (4 if direction==0 else 6) if previous==1 else (5 if direction==0 else 7)
		elif direction in [1,3] and previous in [0,2]:
			var side: Vector2i = cell+DIRECTIONS[2 if previous==0 else 0]
			if _inside(side) and scores[_index(side)] > 10: corner = (5 if direction==1 else 4) if previous==0 else (6 if direction==1 else 7)
		if corner >= 0:
			nodes.remove_at(index-1)
			nodes[index-1]["direction"] = corner
	var result := 1
	if nodes.size() <= 2 and target != goal-origin:
		var last_direction := int(nodes[-1]["direction"])
		var back: Vector2i = DIRECTIONS[(last_direction+2)%4] if last_direction < 4 else DIRECTIONS[1]
		var beyond := start+back*2
		if not _inside(beyond) or not _open(origin+beyond,actor,walk): result = 3 if nodes.size()==1 else 4
	return {"result": result, "endpoint": origin+target, "nodes": nodes}
