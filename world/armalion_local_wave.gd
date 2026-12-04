extends RefCounted
## December 444730/4440C0 search the same weighted window with different clearance.

const EDGE := 51
const HALF := 25
const CENTER := HALF * (EDGE + 1)
const FRONTIER_CAP := 1024
const DIRECTIONS := [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT,
	Vector2i(-1, -1), Vector2i(1, -1), Vector2i(1, 1), Vector2i(-1, 1)]
const OFFSETS := [-51, 1, 51, -1, -52, -50, 52, 50]
const WINDOW := Rect2i(0, 0, EDGE, EDGE)
const INNER := Rect2i(1, 1, EDGE - 2, EDGE - 2)


static func strict(origin: Vector2i, goal: Vector2i, enter: Callable) -> PackedByteArray:
	return _wave(origin, goal, enter, true)


static func _wave(origin: Vector2i, goal: Vector2i, enter: Callable, clearance: bool,
		nearest: Array[Vector2i] = []) -> PackedByteArray:
	var delta := goal - origin
	if delta == Vector2i.ZERO or absi(delta.x) >= HALF or absi(delta.y) >= HALF:
		return PackedByteArray()
	var goal_open: bool = enter.call(goal)
	if not goal_open and nearest.is_empty(): return PackedByteArray()
	var world_origin := origin - Vector2i(HALF, HALF)
	var local_goal := goal - world_origin
	var goal_index := CENTER + delta.x + delta.y * EDGE
	var bounds := INNER if clearance else WINDOW
	var grid := PackedByteArray()
	grid.resize(EDGE * EDGE)
	grid[goal_index] = 1 if goal_open else 2
	grid[CENTER] = 255
	var pending := PackedInt32Array()
	var following := PackedInt32Array()
	pending.resize(FRONTIER_CAP)
	following.resize(FRONTIER_CAP)
	pending[0] = CENTER
	var count := 1
	var best := roundi(Vector2(delta).length()) if not nearest.is_empty() else 0
	while count > 0:
		var next_count := 0
		for i in count:
			var entry := pending[i]
			var delay := entry >> 24
			if delay > 1:
				if next_count < FRONTIER_CAP:
					following[next_count] = entry - (1 << 24)
					next_count += 1
				continue
			var index := entry & 0xfff
			var cell := Vector2i(index % EDGE, index / EDGE)
			var toward := _bearing(local_goal - cell)
			for direction in 4:
				var next: Vector2i = cell + DIRECTIONS[direction]
				if not bounds.has_point(next):
					continue
				var destination: int = index + OFFSETS[direction]
				var world := next + world_origin
				var previous := _admit(grid, destination, world, enter)
				var cost := 1 + mini(absi(toward - direction), 4 - absi(toward - direction)) * 4
				var score := int(grid[index]) - cost
				if score <= 10 or (previous != 1 and (previous <= 10 or previous >= score)):
					continue
				if clearance and destination != goal_index and not _clear_sides(grid, destination, world, enter):
					continue
				if next_count >= FRONTIER_CAP: return PackedByteArray()
				grid[destination] = score
				if destination == goal_index:
					if not nearest.is_empty(): nearest[0] = goal
					return grid
				if not nearest.is_empty():
					var radius := roundi(Vector2(local_goal - next).length())
					if radius < best:
						best = radius
						nearest[0] = world
				following[next_count] = destination | (cost << 24)
				next_count += 1
		var previous_frontier := pending
		pending = following
		following = previous_frontier
		count = next_count
	return grid if not nearest.is_empty() and nearest[0] != origin else PackedByteArray()


## 4455D0 reads increasing scores from the goal and merges clear corners.
static func route(origin: Vector2i, goal: Vector2i, enter: Callable) -> PackedVector2Array:
	var grid := strict(origin, goal, enter)
	if grid.is_empty(): grid = _wave(origin, goal, enter, false)
	return _trace_route(origin, goal, enter, grid)


## September 437A30 admits the four-way wave without extra clearance and
## retains the nearest reached cell if the exact ground request is closed.
static func september_route(origin: Vector2i, goal: Vector2i, enter: Callable) -> PackedVector2Array:
	var nearest: Array[Vector2i] = [origin]
	var grid := _wave(origin, goal, enter, false, nearest)
	return _trace_route(origin, nearest[0], enter, grid)


static func _trace_route(origin: Vector2i, goal: Vector2i, enter: Callable,
		grid: PackedByteArray) -> PackedVector2Array:
	var route := PackedVector2Array()
	if grid.is_empty(): return route
	var world_origin := origin - Vector2i(HALF, HALF)
	var cell := goal - world_origin
	var index := cell.x + cell.y * EDGE
	var previous := -1
	route.append(Vector2(goal))
	while index != CENTER:
		var high := int(grid[index])
		var chosen := -1
		for direction in 4:
			if not WINDOW.has_point(cell + DIRECTIONS[direction]): continue
			var candidate: int = index + OFFSETS[direction]
			var score := int(grid[candidate])
			if score > high:
				high = score
				chosen = direction
		if chosen < 0: return PackedVector2Array()
		index += OFFSETS[chosen]
		cell += DIRECTIONS[chosen]
		if previous >= 0 and ((chosen ^ previous) & 1) != 0 \
				and WINDOW.has_point(cell + DIRECTIONS[(previous + 2) & 3]) \
				and _admit(grid, index + OFFSETS[(previous + 2) & 3], \
					cell + world_origin + DIRECTIONS[(previous + 2) & 3], enter) != 2:
			route.resize(route.size() - 1)
			previous = -1 # merged diagonal cannot merge with the next cardinal
		else:
			previous = chosen
		route.append(Vector2(cell + world_origin))
	route.reverse()
	return route


## 443FD0 breaks equal-axis ties vertically, not horizontally.
static func _bearing(delta: Vector2i) -> int:
	if delta.y != 0 and absi(delta.y) >= absi(delta.x): return 2 if delta.y > 0 else 0
	return 1 if delta.x > 0 else 3


static func _admit(grid: PackedByteArray, index: int, cell: Vector2i, enter: Callable) -> int:
	if grid[index] == 0:
		grid[index] = 1 if enter.call(cell) else 2
	return grid[index]


static func _clear_sides(grid: PackedByteArray, index: int, cell: Vector2i, enter: Callable) -> bool:
	for direction in 8:
		if _admit(grid, index + OFFSETS[direction], cell + DIRECTIONS[direction], enter) == 2:
			return false
	return true
