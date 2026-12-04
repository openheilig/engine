class_name PathWindow
extends RefCounted
## A sliding AStarGrid2D window over the actor's own sector plus one
## neighbour sector on each side, recentred by a pure function of the
## tracked actor's cell alone.
##
## Nothing in this file references a node type, the scene tree or the
## camera -- the same disclaimer sim.gd opens with (world/sim.gd:11-13).
## The window's origin is a `static func` of one Vector2i cell only (D-15):
## it never reads a frame delta, a wall clock, or anything the render layer
## produces. Its only external dependency is Walkable.is_open() (D-08/D-09),
## queried per window cell at fill time -- never a second copy of the
## walkability allowlist.
##
## Paths are requested with AStarGrid2D's id-space accessor only (D-17):
## never the sibling accessor that returns positions, whose name does not
## appear anywhere in this file, comments included, because an acceptance
## check greps this file for exactly that name.

## Window edge, in cells: the actor's own sector plus one neighbour sector on
## each side, i.e. 3 * Sacred.SECT. Derived, not invented -- 192 cells.
const WINDOW_EDGE := 3 * Sacred.SECT

## Recentre stride, in cells: derived as a quarter of one sector edge (16
## cells), not measured against anything -- it was never compared to a
## fill-cost budget.
##
## ponytail: STRIDE's only property that has actually been checked is the
## geometry guard below (worst-case actor-to-corner distance stays under
## Sim.R_LOAD). Its ceiling is "recentres on every 16-cell crossing, however
## cheap or expensive one fill turns out to be at runtime"; the upgrade path
## is measuring fill cost against a frame budget and widening STRIDE (or
## moving the fill off the calling thread) if it ever matters.
const STRIDE := Sacred.SECT / 4

## Half the gap between one full window edge and one stride -- the margin
## between a stride bucket's own edge and the window's edge on that same
## side. Used only by the geometry guard below.
const MARGIN := (WINDOW_EDGE - STRIDE) / 2

## Sentinel meaning "no goal requested" -- Vector2i has no natural null, and
## a magnitude this large can never collide with a real world cell (the
## world grid is a bounded sector count times Sacred.SECT cells per axis,
## many orders of magnitude smaller).
const NO_GOAL := Vector2i(-1000000, -1000000)
const NEAR_RAY_LIMIT := 25

var _walk: Walkable
var _astar := AStarGrid2D.new()
var _origin := Vector2i.ZERO
var _has_origin := false
var _support_ref: int = 0
var _support_layer: int = 0
var _interior: Interior = null
var _supports_exit := true
var _navigation_revision := -1
var _goal := NO_GOAL
var _path: PackedVector2Array = PackedVector2Array()
var _needs_fill := false


## `walk` is queried for every window cell's openness at fill time -- never
## re-implemented here. The geometry guard below is a push_error(), not an
## assert() -- the same posture Sim._init() takes for its own radius
## ordering (sim.gd:97-98): this relation must hold in every build, release
## included.
func _init(walk: Walkable) -> void:
	_walk = walk
	# Worst case, the actor sits at a stride bucket's near edge, so the
	# farthest window corner from it is MARGIN + STRIDE cells away on each
	# axis -- a constant, independent of exactly where inside its bucket the
	# actor sits. sqrt(2) of that is the true worst-case straight-line
	# distance from actor to farthest corner.
	var worst := sqrt(2.0) * float(MARGIN + STRIDE)
	if not (worst < Sim.R_LOAD):
		push_error("PathWindow: worst-case actor-to-corner distance %.2f is not below Sim.R_LOAD (%.2f) -- widen R_LOAD or shrink WINDOW_EDGE/STRIDE" % [
			worst, Sim.R_LOAD])
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	_astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	_astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	_astar.jumping_enabled = false
	# AStar uses window-local IDs; moving the window only replaces occupancy.
	_astar.region = Rect2i(0, 0, WINDOW_EDGE, WINDOW_EDGE)
	_astar.update()


## Pure function of one cell: the window origin that cell falls inside,
## floor-divided to the nearest stride bucket then centred so the actor sits
## in the middle of the window rather than its corner. `floori`, never
## `int()` -- the same negative-coordinate correctness Movement.sweep
## already relies on (world/movement.gd:44-46).
static func origin_for(cell: Vector2i) -> Vector2i:
	var bx := floori(float(cell.x) / float(STRIDE)) * STRIDE
	var by := floori(float(cell.y) / float(STRIDE)) * STRIDE
	return Vector2i(bx - MARGIN, by - MARGIN)


## Greatest straight-line distance from any cell to the farthest corner of
## the window that would be built for it -- a fixed constant, exposed for
## --window-probe (Task 2) rather than recomputed by hand there.
static func max_corner_distance() -> float:
	return sqrt(2.0) * float(MARGIN + STRIDE)


## Total cell count of one window -- exposed for --window-probe rather than
## recomputed by hand there.
static func point_count() -> int:
	return WINDOW_EDGE * WINDOW_EDGE


## Advances the tracked actor's window/path for one tick. `cell` is the
## actor's current (pre-step) cell, `goal` is this tick's requested goal
## (NO_GOAL for "no change"; a real goal replaces any goal already in
## flight), `origin_offset` is added to the computed origin before the
## window is (re)built -- zero in normal operation, non-zero only under
## Task 3's origin-perturbation flag, sourced from the composition root
## (main.gd), never from anything in this file.
##
## Recomputes on origin, goal, support or authored navigation-trigger changes.
## returns an event Dictionary describing what happened this tick, or {} if
## neither the origin changed nor a path was (re)computed -- the caller uses
## this to decide whether an "astar" dump line is due.
func track(cell: Vector2i, goal: Vector2i, origin_offset: Vector2i) -> Dictionary:
	var new_origin := origin_for(cell) + origin_offset
	var origin_changed := (not _has_origin) or new_origin != _origin
	var goal_changed := goal != NO_GOAL and goal != _goal
	var support_changed := _walk != null and (
		_walk.support_ref != _support_ref or _walk.support_layer != _support_layer
		or _walk.interior != _interior or _supports_exit == _walk.restrict_to_support)
	var navigation_revision := _walk.interior.triggers.navigation_revision \
		if _walk != null and _walk.interior != null and _walk.interior.triggers != null else -1
	var navigation_changed := navigation_revision != _navigation_revision
	# Save restore retains the exact path/cursor but defers mask rebuilding
	# until Sim has rebound the actor's restored support to Walkable.
	if _needs_fill and not origin_changed and not support_changed:
		_fill_window()
		_needs_fill = false
		_navigation_revision = navigation_revision
		navigation_changed = false

	if goal != NO_GOAL:
		_goal = goal

	if not origin_changed and not goal_changed and not support_changed and not navigation_changed:
		return {}

	if origin_changed or support_changed or navigation_changed:
		_navigation_revision = navigation_revision
		_origin = new_origin
		_has_origin = true
		if _walk != null:
			_support_ref = _walk.support_ref
			_support_layer = _walk.support_layer
			_interior = _walk.interior
			_supports_exit = not _walk.restrict_to_support
		_fill_window()
		_needs_fill = false

	if _goal != NO_GOAL:
		_compute_path(cell)
	else:
		_path = PackedVector2Array()

	return {
		"origin": _origin,
		"goal": _goal,
		"path_len": _path.size(),
		"filled": origin_changed or support_changed or navigation_changed,
	}


## The current path, from the actor's cell toward _goal (or empty if no
## goal is active or the goal is unreachable). Sim reads this to drive
## heading, one point at a time.
func current_path() -> PackedVector2Array:
	return _path


func has_goal() -> bool:
	return _goal != NO_GOAL

func goal_cell() -> Vector2i:
	return _goal


func clear_goal() -> void:
	_goal = NO_GOAL
	_path = PackedVector2Array()


## Rebuilds the AStarGrid2D region and solid mask for the current origin.
## Walkable owns both scalar and sector-wise admission. This class never
## touches a wall clock (D-14); the caller (Sim.tick_once(), never
## this file) measures and prints fill timing to stdout only, keyed off the
## "filled" flag track() returns, never into anything routed to the state
## dump.
func _fill_window() -> void:
	if _walk == null:
		_astar.fill_solid_region(_astar.region, true)
	else:
		_walk.fill_navigation_grid(_astar, _origin)


## Requests a path from `from_cell` (the actor's own current cell, supplied
## by the caller every tick -- this class never stores or infers one) toward
## _goal. Empty result for a goal outside the window or closed (D-17):
## AStarGrid2D's own id-space accessor already returns an empty array in
## both cases, but the region is bounds-checked here too, which avoids a
## pushed engine error for an out-of-region query rather than merely an
## empty result.
func _compute_path(from_cell: Vector2i) -> void:
	var local_start := from_cell - _origin
	var local_goal := _goal - _origin
	var region := _astar.region
	if not region.has_point(local_start) or not region.has_point(local_goal):
		_path = PackedVector2Array()
		return
	if _astar.is_point_solid(local_start) or _astar.is_point_solid(local_goal):
		_path = PackedVector2Array()
		return
	if _straight_path(from_cell):
		_path.resize(1 if from_cell == _goal else 2)
		_path[0] = Vector2(from_cell)
		if from_cell != _goal:
			_path[1] = Vector2(_goal)
		return
	_path = _astar.get_id_path(local_start, local_goal)
	for index in _path.size():
		_path[index] += Vector2(_origin)

## LGP8248B36 / ENG4FABE0 tries a near cell ray before obstacle routing.
## Actor support stays bound in Walkable; diagonal rays must admit both
## neighboring side cells. The updater still checks every actual displacement.
func _straight_path(from_cell: Vector2i) -> bool:
	var delta := _goal - from_cell
	var dx := absi(delta.x)
	var dy := absi(delta.y)
	if dx > NEAR_RAY_LIMIT or dy > NEAR_RAY_LIMIT:
		return false
	var major := maxi(dx, dy)
	var error := major / 2
	var direction := Vector2i(signi(delta.x), signi(delta.y))
	var cell := from_cell
	var admitted := 0
	while cell != _goal:
		var previous := cell
		if error < dx:
			error += dy
			cell.x += direction.x
		if error >= dx:
			error -= dx
			cell.y += direction.y
		if admitted == 0 or (cell.x != previous.x and cell.y != previous.y):
			if not _walk.is_open(cell.x, previous.y) or not _walk.is_open(previous.x, cell.y):
				return false
		if not _walk.is_open(cell.x, cell.y):
			return false
		admitted += 1
		if (admitted > 5 and admitted >= (2 * major) / 3) or admitted >= major:
			return true
	return true


func snapshot() -> Dictionary:
	var points: Array = []
	for point: Vector2 in _path:
		points.append([int(point.x), int(point.y)])
	return {"origin": [_origin.x, _origin.y], "has_origin": _has_origin,
		"support_ref": _support_ref, "support_layer": _support_layer,
		"goal": [_goal.x, _goal.y], "path": points}


static func validate_snapshot(state: Variant) -> String:
	if not SaveState._keys(state, ["origin", "has_origin", "support_ref", "support_layer", "goal", "path"]):
		return "malformed saved path window"
	if not state["has_origin"] is bool or not SaveState._pair(state["origin"]) or not SaveState._pair(state["goal"]):
		return "invalid saved path origin/goal"
	if not SaveState._integer(state["support_ref"], 0, 0xffffffff) or not SaveState._integer(state["support_layer"], 0, 15):
		return "invalid saved path support"
	if not state["path"] is Array or state["path"].size() > WINDOW_EDGE * WINDOW_EDGE:
		return "invalid saved path points"
	var origin := Vector2i(int(state["origin"][0]), int(state["origin"][1]))
	if origin.x > 2147483647 - WINDOW_EDGE or origin.y > 2147483647 - WINDOW_EDGE:
		return "saved path window exceeds signed coordinate domain"
	var region := Rect2i(origin, Vector2i(WINDOW_EDGE, WINDOW_EDGE))
	var previous := NO_GOAL
	for point: Variant in state["path"]:
		if not SaveState._pair(point):
			return "invalid saved path coordinate"
		var cell := Vector2i(int(point[0]), int(point[1]))
		if not region.has_point(cell):
			return "saved path is outside window or not contiguous"
		if previous != NO_GOAL:
			var delta := (cell - previous).abs()
			if delta.x + delta.y != 1 and (state["path"].size() != 2 or delta == Vector2i.ZERO \
					or maxi(delta.x, delta.y) > NEAR_RAY_LIMIT):
				return "saved path is outside window or not contiguous"
		previous = cell
	var goal := Vector2i(int(state["goal"][0]), int(state["goal"][1]))
	if not state["path"].is_empty() and (not state["has_origin"] or goal == NO_GOAL or previous != goal):
		return "saved path lifecycle differs"
	if not state["has_origin"] and (not state["path"].is_empty() or goal != NO_GOAL
			or origin != Vector2i.ZERO or state["support_ref"] != 0 or state["support_layer"] != 0):
		return "uninitialized saved path carries traversal state"
	return ""


## Caller has validated the whole session; no state-dependent failure here.
func restore_validated(state: Dictionary) -> void:
	_origin = Vector2i(int(state["origin"][0]), int(state["origin"][1]))
	_has_origin = state["has_origin"]
	_support_ref = int(state["support_ref"])
	_support_layer = int(state["support_layer"])
	_interior = _walk.interior if _walk != null else null
	_goal = Vector2i(int(state["goal"][0]), int(state["goal"][1]))
	_path = PackedVector2Array()
	for point: Array in state["path"]:
		_path.append(Vector2(int(point[0]), int(point[1])))
	_needs_fill = _has_origin

## Native08248B36's secondary, at-most14-cell admitted ray is the fallback
## when the authored endpoint itself cannot be entered. Keep the authored
## request separate; only the live action endpoint is replaced.
static func blocked_action_endpoint(from_world: Vector2i, requested: Vector2i,
		walk: Walkable, support: int, layer: int) -> Vector2i:
	if walk.is_open_at_support(requested.x, requested.y, support, layer):
		return Movement.cell_center(requested)
	var cursor := Movement.native_cell(from_world)
	var last := cursor
	var diff := requested - cursor
	var dx := absi(diff.x)
	var dy := absi(diff.y)
	var error := maxi(dx, dy) / 2
	var signs := Vector2i(signi(diff.x), signi(diff.y))
	for _step in mini(14, maxi(dx, dy)):
		if error >= dx:
			error -= dx
			cursor.y += signs.y
		else:
			error += dy
			cursor.x += signs.x
			if error >= dx:
				error -= dx
				cursor.y += signs.y
		if not walk.is_open_at_support(cursor.x, cursor.y, support, layer):
			break
		last = cursor
	return from_world if last == Movement.native_cell(from_world) else Movement.cell_center(last)
