extends RefCounted
## 42E750 dispatches event3 with the actor referent. 42F700 selects ordinary
## walk; 43BE60/43C270 refresh the referent while it remains within 20 cells.
const Wave := preload("res://world/armalion_local_wave.gd")
const MoveCurve := preload("res://world/armalion_move_curve.gd")
const ArmalionModels := preload("res://formats/armalion_models.gd")
const WALK := 65
const TRACK_CELLS := 20
const RUN := 68

enum Result { LOST, MOVING, CONTACT }

var _curve := MoveCurve.new()
var _closed_centers := PackedVector2Array()


func begin(session, actor: ActorState, target: ActorState) -> bool:
	var travel: Vector3i = ArmalionModels.travel_fields(session._armalion_source.models, actor.native_motion.model_entry, WALK)
	if travel.x <= 0 or travel.y <= 0: return false
	var route := _route(session, actor, target)
	if route.size() < 2 or not actor.native_motion.begin_armalion_pose(1, 1.0): return false
	var pursuers: Dictionary = session.native_source_context.get("armalion_pursuits", {})
	pursuers[actor.id] = [target.id, Movement.native_cell(target.native_movement.world_position),
		route, 1, actor.native_movement.world_position, 0.0, 0.0, Vector2(travel.x / 100.0, travel.y / 1000.0)]
	session.native_source_context["armalion_pursuits"] = pursuers
	return true


func tick(session, actor: ActorState, target: ActorState, chase: Array, elapsed: float) -> int:
	if not _can_follow(session, actor, target): return Result.LOST
	if session._armalion_close_for_talk(actor, target, 1.5): return Result.CONTACT
	var goal := Movement.native_cell(target.native_movement.world_position)
	if goal != chase[1] and not _replan(session, actor, target, chase): return Result.LOST
	var origin: Vector2i = chase[4]
	var route: PackedVector2Array = chase[2]
	var end := _curve.project_base(Vector2(Movement.cell_center(Vector2i(route[chase[3]]))))
	var from := _curve.project_base(Vector2(origin))
	var delta := end - from
	var angle := delta.angle()
	var pace: Vector2 = chase[7]
	# shortcut: retain the shared aligned leg curve until original turn handoff is recovered.
	if not _curve.bind(from, angle, angle, pace.y): return Result.LOST
	chase[6] = minf(float(chase[6]) + elapsed, 0.25)
	var distance := _curve.advance_distance(chase[5], elapsed, pace.x * float(chase[6]) * 4.0, delta.length())
	if not session._commit_armalion_pursuit_sample(actor, _curve, distance):
		return Result.MOVING if _replan(session, actor, target, chase) else Result.LOST
	chase[5] = distance
	if session._armalion_close_for_talk(actor, target, 1.5): return Result.CONTACT
	if distance >= delta.length():
		chase[3] += 1
		if chase[3] >= route.size(): return Result.LOST
		chase[4] = actor.native_movement.world_position
		chase[5] = 0.0
	return Result.MOVING


## 42EDA0 intentionally uses the target's X in both operands.
static func retreat_aim(origin: Vector2i, target: Vector2i) -> Vector2i:
	return 2 * origin - Vector2i(target.x, target.x)


func begin_retreat(session, actor: ActorState, target: ActorState) -> bool:
	var delay: float = (3000 + session._armalion_random_byte()) * 0.001
	var travel: Vector3i = ArmalionModels.travel_fields(session._armalion_source.models, actor.native_motion.model_entry, RUN)
	var origin := actor.native_movement.world_position
	var aim := retreat_aim(origin, target.native_movement.world_position)
	if aim == origin or travel.x <= 0 or travel.y <= 0 or not actor.native_motion.begin_armalion_pose(2, 1.0):
		return false
	var retreats: Dictionary = session.native_source_context.get_or_add("armalion_retreats", {})
	retreats[actor.id] = [origin, aim, actor.facing, 0.0, delay]
	return true


func tick_retreat(session, actor: ActorState, action: Array, elapsed: float) -> bool:
	action[4] -= elapsed
	if action[4] <= 0.0: return false
	actor.native_motion.advance(elapsed)
	var travel: Vector3i = ArmalionModels.travel_fields(session._armalion_source.models, actor.native_motion.model_entry, RUN)
	var origin := _curve.project_base(Vector2(action[0]))
	var toward := float(action[5]) if action.size() == 6 else (_curve.project_base(Vector2(action[1])) - origin).angle()
	var facing: Vector2 = action[2]
	var from := toward if action.size() == 6 else _curve.project_base(facing).angle()
	if not _curve.bind(origin, from, toward, travel.y / 1000.0): return false
	var distance := _curve.advance_distance(action[3], elapsed, travel.x / 100.0, INF)
	# 43D760 probes 1.3 times the sum of the actor and turn radii.
	var radius := travel.y / 1000.0
	var body := _retreat_body_radius(actor.native_type)
	var lookahead := (body + radius) * 1.3
	_collect_closed_patches(session, actor)
	if session._commit_armalion_pursuit_sample(actor, _curve, distance + lookahead, true) \
			and _scenery_sweep_clear(action[3], distance + lookahead) \
			and _creature_sweep_clear(session, actor, body, action[3], distance + lookahead) \
			and session._commit_armalion_pursuit_sample(actor, _curve, distance):
		action[3] = distance
		return true
	var pivot := actor.native_movement.world_position
	var base := _curve.project_base(Vector2(pivot))
	for angle in _retreat_alternatives(toward):
		if not _curve.bind(base, angle, angle, travel.y / 1000.0): continue
		if not session._commit_armalion_pursuit_sample(actor, _curve, lookahead, true): continue
		if not _scenery_sweep_clear(0.0, lookahead): continue
		if not _creature_sweep_clear(session, actor, body, 0.0, lookahead): continue
		var step := _curve.advance_distance(0.0, elapsed, travel.x / 100.0, INF)
		if not session._commit_armalion_pursuit_sample(actor, _curve, step): continue
		action[0] = pivot
		action[3] = step
		if action.size() == 6: action[5] = angle
		else: action.append(angle)
		break
	return true

static func _retreat_body_radius(type: int) -> int:
	# 419CF0 selector zero; talk uses a different selector.
	match type:
		17, 46, 47: return 30
		22: return 40
		40, 44: return 50
		_: return 10


func _collect_closed_patches(session, actor: ActorState) -> void:
	_closed_centers.clear()
	var center := Movement.native_cell(actor.native_movement.world_position)
	# 42C2D0 collects closed patch centers in a five-by-five neighborhood.
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			if dx == 0 and dy == 0: continue
			var cell := center + Vector2i(dx, dy)
			var patch: Dictionary = session._armalion_source.world_patch(cell, actor.support_layer)
			if patch.is_empty(): continue
			var support: Vector4i = session._armalion_floor_step(actor, center, cell, false, patch)
			if support.x != actor.support_ref or support.y != actor.support_layer or support.w >= 0:
				_closed_centers.append(_curve.project_base(Vector2(Movement.cell_center(cell))))


func _scenery_sweep_clear(start: float, end: float) -> bool:
	# 42BF10 uses radius 30 for closed patches and selector-three radius 5 for the mover.
	for center in _closed_centers:
		if _curve.sweep_distance_squared(center, start, end) < 35.0 * 35.0: return false
	return true


func _creature_sweep_clear(session, actor: ActorState, body: int, start: float, end: float) -> bool:
	# 42BF10 adds the selector-zero radii for each creature overlap.
	for id: int in session.registry.ids():
		if session._armalion_blocking_cell(actor, id, actor.support_ref) == null: continue
		var other: ActorState = session.registry.get_actor(id)
		if other.support_layer != actor.support_layer: continue
		var sum := body + _retreat_body_radius(other.native_type)
		var point := _curve.project_base(Vector2(other.native_movement.world_position))
		if _curve.sweep_distance_squared(point, start, end) < sum * sum: return false
	return true




static func _retreat_alternatives(angle: float) -> Array[float]:
	var a := 3.9820409
	var b := 2.3011401
	if absf(angle_difference(angle, a)) >= PI / 2.0: a -= PI
	if absf(angle_difference(angle, b)) >= PI / 2.0: b += PI
	if absf(angle_difference(angle, b)) < absf(angle_difference(angle, a)):
		return [b, a, angle + PI / 4.0, angle - PI / 4.0]
	return [a, b, angle + PI / 4.0, angle - PI / 4.0]


static func valid_retreat(action: Variant, actor: ActorState) -> bool:
	return action is Array and action.size() in [5, 6] and action[0] is Vector2i and action[1] is Vector2i \
		and (action.size() == 6 or action[0] != action[1]) and action[2] is Vector2 and action[2].is_finite() \
		and (action.size() == 5 or (action[5] is float and is_finite(action[5]))) \
		and action[3] is float and is_finite(action[3]) and action[3] >= 0.0 \
		and action[4] is float and action[4] > 0.0 and action[4] <= 3.255 \
		and (actor.native_motion.active == RUN or actor.native_motion.queued == RUN)


static func _can_follow(session, actor: ActorState, target: ActorState) -> bool:
	if target == null or target.hp <= 0 or actor.support_ref != target.support_ref \
			or actor.support_layer != target.support_layer: return false
	var separation := (Movement.native_cell(target.native_movement.world_position) \
		- Movement.native_cell(actor.native_movement.world_position)).abs()
	var allegiance: int = session._september_actor_faction(target).x
	return allegiance != 0 and maxi(separation.x, separation.y) <= TRACK_CELLS \
		and (session._september_actor_faction(actor).y & allegiance) == 0


func _replan(session, actor: ActorState, target: ActorState, chase: Array) -> bool:
	var route := _route(session, actor, target)
	if route.size() < 2: return false
	chase[1] = Movement.native_cell(target.native_movement.world_position)
	chase[2] = route
	chase[3] = 1
	chase[4] = actor.native_movement.world_position
	chase[5] = 0.0
	return true


func _route(session, actor: ActorState, target: ActorState) -> PackedVector2Array:
	if not _can_follow(session, actor, target): return PackedVector2Array()
	var origin := Movement.native_cell(actor.native_movement.world_position)
	var goal := Movement.native_cell(target.native_movement.world_position)
	var blocked: Dictionary[Vector2i, bool] = {}
	for id: int in session.registry.ids():
		if id == target.id: continue
		var cell: Variant = session._armalion_blocking_cell(actor, id, actor.support_ref)
		if cell is Vector2i and cell != origin: blocked[cell] = true
	var enter := func(cell: Vector2i) -> bool:
		if blocked.has(cell): return false
		var patch: Dictionary = session._armalion_source.world_patch(cell, actor.support_layer)
		var step: Vector4i = session._armalion_floor_step(actor, origin, cell, false, patch)
		return step.x == actor.support_ref and step.y == actor.support_layer and step.w < 0
	return Wave.september_route(origin, goal, enter)
