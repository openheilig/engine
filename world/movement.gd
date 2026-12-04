class_name Movement
extends RefCounted
## Owned native-world movement arithmetic and local actor admission. Cell space
## is the renderer/navigation adapter, never a second speed or axis-slide solver.
## Sources: LGP 8244CFA/8249872/82D9286/82D8BFC, corroborated ENG/RUS.

const WORLD_TO_CELL := 0.018633900210261345
const CELL_TO_WORLD := 53.66563
const MAX_ELAPSED := 0.30000001
const Q16 := 65536
const Q10 := 1024

var configured: bool = false
var steering_qualified: bool = false
var walk_speed: int = 0
var run_speed: int = 0
var percentage: int = 0
var actor_multiplier: float = 0.0
var game_speed: float = 0.0
var mode: int = 0
var rate: int = 0
var creature_flags: int = 0
var is_horse: bool = false
var linked_ref: int = 0
var state252: int = 0
var substate254: int = 0
var world_position: Vector2i = Vector2i.ZERO
var positioned: bool = false
var distance_q16: int = 0
var axis_q10: Vector2i = Vector2i.ZERO
var previous_direction: Vector2 = Vector2.ZERO
var turn_accumulator: float = 0.0
var elapsed: float = 0.0
var last_update: int = 0
var local_target: Vector2 = Vector2(INF, INF)
var previous_cell: Vector2i = Vector2i.ZERO
var older_cell: Vector2i = Vector2i.ZERO
var direct_active: bool = false
## Bound by Sim, not a focus/camera position or permission override.
var focus_actor: bool = false
var remaining_units: int = 0
var command_accepted: bool = false
var _float32 := PackedFloat32Array([0.0])
var _step_elapsed: float = 0.0
var _step_previous_direction: Vector2 = Vector2.ZERO
var _turn_admitted: bool = false

func configure(walk: int, run: int, stat_percentage: int, multiplier: float, balance_speed: float, rate_mode: int) -> String:
	configured = false
	rate = 0
	if walk < 0 or walk > 65535 or run < 0 or run > 65535 or stat_percentage < 0 or stat_percentage > 32767:
		return "native movement creature/stat values out of range"
	if rate_mode != 1 and rate_mode != 2:
		return "native movement mode is not qualified"
	if not is_finite(multiplier) or not is_finite(balance_speed) or multiplier <= 0.0 or balance_speed <= 0.0:
		return "native movement multipliers are not qualified"
	var selected := walk if rate_mode == 1 else run
	if selected <= 0:
		return "native movement selected creature speed is missing; type fallback is not qualified"
	var native_multiplier := _f32(multiplier)
	var native_balance := _f32(balance_speed)
	if not is_finite(native_multiplier) or not is_finite(native_balance) or native_multiplier <= 0.0 or native_balance <= 0.0:
		return "native movement multipliers exceed float32 domain"
	var factor := _f32(float(stat_percentage) * 0.0099999998 * native_multiplier)
	var raw_rate := float(selected) * (factor * native_balance)
	if not is_finite(raw_rate) or raw_rate < 0.0 or raw_rate >= 32768.0:
		return "native movement rate exceeds signed Q16 domain"
	var native_rate := int(raw_rate)
	# Native shifts a signed i32 rate by 16 before integrating. Do not invent
	# overflow/wrap travel for content outside that representable domain.
	if native_rate < 0 or native_rate > 32767:
		return "native movement rate exceeds signed Q16 domain"
	walk_speed = walk
	run_speed = run
	percentage = stat_percentage
	actor_multiplier = native_multiplier
	game_speed = native_balance
	mode = rate_mode
	rate = native_rate
	elapsed = 0.0
	configured = true
	return ""

func configure_steering(flags: int, horse: bool, linked: int, native_state: int = 0, native_substate: int = 0) -> String:
	steering_qualified = false
	if flags < 0 or flags > 65535 or linked < 0 or linked > 0xffffffff or native_state < 0 or native_state > 65535 or native_substate < 0 or native_substate > 65535:
		return "native movement steering metadata out of range"
	creature_flags = flags
	is_horse = horse
	linked_ref = linked
	state252 = native_state
	substate254 = native_substate
	steering_qualified = true
	return ""

func _f32(value: float) -> float:
	_float32[0] = value
	return _float32[0]

## Inverse of the float32 view projection: recover the nearest native integer
## rather than losing a world unit on each float round trip. Admission below
## still uses the native signed truncation; this is not a nearest-floor query.
static func cell_to_world(cell: Vector2) -> Vector2i:
	return Vector2i(roundi(float(cell.x) / WORLD_TO_CELL), roundi(float(cell.y) / WORLD_TO_CELL))

static func world_to_cell(world: Vector2i) -> Vector2:
	return Vector2(float(world.x) * WORLD_TO_CELL, float(world.y) * WORLD_TO_CELL)

static func native_cell(world: Vector2i) -> Vector2i:
	return Vector2i(int(float(world.x) * WORLD_TO_CELL), int(float(world.y) * WORLD_TO_CELL))

static func cell_center(cell: Vector2i) -> Vector2i:
	return Vector2i(int((float(cell.x) + 0.5) * CELL_TO_WORLD), int((float(cell.y) + 0.5) * CELL_TO_WORLD))


## Item facing is a screen angle. Invert the original 96x48 world lattice
## to recover the two native direction components before placing the body.
static func heading_from_degrees(degrees: float) -> Vector2:
	if not is_finite(degrees):
		return Vector2(NAN, NAN)
	var angle := degrees * 0.017453292
	var screen := Vector2(cos(angle), sin(angle))
	var diagonal := Vector2(48.0 / CELL_TO_WORLD, 24.0 / CELL_TO_WORLD)
	var inverse_det := Vector2(1.0 / (2.0 * diagonal.x * diagonal.y), 0).x
	return Vector2((screen.x * diagonal.y + screen.y * diagonal.x) * inverse_det,
		(screen.y * diagonal.x - screen.x * diagonal.y) * inverse_det)


func cell_budget(dt: float) -> float:
	return float(rate) * minf(maxf(dt, 0.0), MAX_ELAPSED) * WORLD_TO_CELL if configured else 0.0

func bind_position(cell: Vector2, facing: Vector2 = Vector2.ZERO) -> void:
	bind_native_position(cell_to_world(cell), facing)

## Native CREATE/import boundaries already own an integer coordinate. Keep
## their signed truncation separate from inverse live-view adapter recovery.
func bind_native_position(world: Vector2i, facing: Vector2 = Vector2.ZERO) -> void:
	world_position = world
	positioned = true
	previous_direction = facing
	previous_cell = native_cell(world_position)
	older_cell = previous_cell

## Explicit external accepted placements (contact/teleport) must rebind the
## integer coordinate, but keep earned native distance/axis residues.
func rebind_position(cell: Vector2) -> void:
	world_position = cell_to_world(cell)
	positioned = true

func ready() -> bool:
	return configured and steering_qualified and (((creature_flags & 0x80) == 0 and not (is_horse and (linked_ref == 0 or linked_ref > 16))) or (turn_context_a >= 0 and turn_context_b >= 0))

func begin_step(actor: ActorState, dt: float, update_counter: int = -1) -> int:
	remaining_units = 0
	command_accepted = false
	if not positioned:
		bind_position(actor.cell, actor.facing)
	if not configured or not steering_qualified or not is_finite(dt) or dt <= 0.0:
		return 0
	if ((creature_flags & 0x80) != 0 or (is_horse and (linked_ref == 0 or linked_ref > 16))) and (turn_context_a < 0 or turn_context_b < 0):
		return 0
	var effective := _f32(dt)
	if update_counter >= 0:
		var skipped := update_counter - last_update
		if skipped > 2:
			effective = _f32(effective * float(skipped))
			if skipped > 20:
				last_update = update_counter
		last_update = update_counter
	effective = minf(effective, _f32(MAX_ELAPSED))
	distance_q16 += int(float(rate << 16) * effective)
	elapsed = _f32(elapsed + effective)
	_step_elapsed = elapsed
	_step_previous_direction = previous_direction
	if distance_q16 < Q16:
		distance_q16 = maxi(distance_q16, 0)
		return 0
	remaining_units = distance_q16 >> 16
	distance_q16 &= 65535
	return remaining_units

## One command entry. Destination callers with multiple native points instead
## call begin_step once and travel_segment repeatedly to preserve unused budget.
func step(actor: ActorState, target: Vector2, direct: bool, dt: float, walk: Walkable, update_counter: int = -1) -> void:
	if walk == null or not configured or not steering_qualified:
		return
	if not target.is_finite() or absf(target.x) > 2147483647.0 * WORLD_TO_CELL or absf(target.y) > 2147483647.0 * WORLD_TO_CELL:
		return
	if not positioned:
		bind_position(actor.cell, actor.facing)
	var endpoint := cell_to_world(target)
	if direct:
		if not direct_active:
			previous_cell = native_cell(world_position)
			older_cell = previous_cell
		direct_active = true
		elapsed = 0.0 # local helper rebuilds the native rate before integration
		endpoint = local_endpoint(endpoint, walk)
	else:
		direct_active = false
	begin_step(actor, dt, update_counter)
	travel_segment(actor, endpoint, walk)

func stop() -> void:
	direct_active = false
	remaining_units = 0
	command_accepted = false
	# Native stop does not erase +889/+893/+897, +504, or the last facing.

## Returns true only at the actual integer endpoint. Accepted points consume
## the budget; a rejection never earns an axis-separated alternate placement.
func travel_segment(actor: ActorState, endpoint: Vector2i, walk: Walkable) -> bool:
	if walk == null or not ready():
		return false
	var diff := endpoint - world_position
	var length := _integer_length(diff)
	if length == 0:
		# Cell-space callers may bind a fractional adapter position that already
		# quantizes to this endpoint. Commit its native projection before the
		# caller consumes the waypoint; there is no world travel to discard.
		actor.cell = world_to_cell(world_position)
		return true
	if remaining_units <= 0:
		command_accepted = _candidate_is_open(world_position, endpoint, walk)
		return false
	var consumed := mini(remaining_units, length)
	var old_axis := axis_q10
	var old_distance := distance_q16
	var candidate: Vector2i
	if consumed >= length:
		candidate = endpoint
	else:
		axis_q10.x += int(float(consumed * diff.x * Q10) / float(length))
		axis_q10.y += int(float(consumed * diff.y * Q10) / float(length))
		var x := int(float(axis_q10.x) / float(Q10))
		var y := int(float(axis_q10.y) / float(Q10))
		candidate = world_position + Vector2i(x, y)
		axis_q10 -= Vector2i(x, y) * Q10
	var direction := Vector2(diff) / float(length)
	if state252 != 4 or (substate254 != 7 and substate254 != 8):
		direction = _facing_direction(direction)
	var persistent_turn := (creature_flags & 0x80) != 0 or (is_horse and (linked_ref == 0 or linked_ref > 16))
	if persistent_turn and previous_direction.length_squared() > 0.0:
		candidate = _turned_candidate(direction, consumed, old_axis, walk)
		if not _turn_admitted:
			axis_q10 = old_axis
			distance_q16 = old_distance
			remaining_units = 0
			command_accepted = false
			return false
		direction = previous_direction
	else:
		elapsed = 0.0
	remaining_units -= consumed
	var requested := candidate
	candidate = _path_candidate(world_position, candidate, walk)
	if candidate != requested:
		remaining_units = 0
	if candidate == world_position and candidate != requested:
		command_accepted = false
		return false
	if not _candidate_is_open(world_position, candidate, walk):
		axis_q10 = old_axis
		distance_q16 = old_distance
		remaining_units = 0
		command_accepted = false
		return false
	command_accepted = true
	if candidate != world_position:
		_commit(actor, candidate, walk)
		previous_direction = direction
		actor.facing = direction
	# A short final endpoint is exact, not a float epsilon or nearest-floor snap.
	return world_position == endpoint

func _facing_direction(direction: Vector2) -> Vector2:
	if _step_previous_direction.length_squared() == 0.0:
		return direction
	var coefficient := 160.0 if rate <= 80 else (float(rate) * 2.0 if rate <= 219 else 440.0)
	var limit := float(percentage) * 0.0099999998 * actor_multiplier * _step_elapsed * coefficient * 0.017453292
	var difference := wrapf(direction.angle() - _step_previous_direction.angle(), -PI, PI)
	if absf(difference) > limit:
		return Vector2.from_angle(_step_previous_direction.angle() + clampf(difference, -limit, limit))
	return direction

func _turned_candidate(direction: Vector2, units: int, old_axis: Vector2i, walk: Walkable) -> Vector2i:
	var near_goal := local_target.is_finite() and (cell_to_world(local_target) - world_position).length_squared() <= 31999
	# The qualified ordinary actors never select this HorseData/bit80 branch.
	# Its native context counters must be supplied for special actors, not
	# guessed from obstacle counts (configure_turn_context below).
	_turn_admitted = false
	var special_context := turn_context_a > 1 or near_goal
	var coefficient: float
	var acceleration: float
	if mode == 1:
		coefficient = 0.083333336 if special_context else (0.013333334 if turn_context_b <= 2 else 0.039999999)
		acceleration = 4.0 if special_context else (1.5 if turn_context_b <= 2 else 2.5)
	else:
		coefficient = 0.050000001 if special_context else (0.0099999998 if turn_context_b <= 2 else 0.022222223)
		acceleration = 5.0 if special_context else (2.5 if turn_context_b <= 2 else 4.0)
	var target_turn := float(rate) * elapsed * coefficient
	var previous := previous_direction.normalized()
	var cosine := clampf(absf(direction.normalized().dot(previous)), 0.0, 1.0)
	var angle := atan2(sqrt(maxf(0.0, 1.0 - cosine * cosine)), cosine)
	var cross := direction.x * previous.y - direction.y * previous.x
	while true:
		turn_accumulator = _f32(move_toward(turn_accumulator, target_turn, acceleration * elapsed))
		var signed_angle := minf(angle, turn_accumulator) * (-1.0 if cross > 0.0 else 1.0)
		var rotated := previous.rotated(signed_angle)
		var budget := float(units) + float(distance_q16) * 0.000015258789
		var continuous_x := float(world_position.x) + float(rotated.x) * budget + float(old_axis.x) * 0.0009765625
		var continuous_y := float(world_position.y) + float(rotated.y) * budget + float(old_axis.y) * 0.0009765625
		var candidate := Vector2i(int(continuous_x), int(continuous_y))
		if _candidate_is_open(world_position, candidate, walk):
			_turn_admitted = true
			axis_q10 = Vector2i.ZERO
			var residue_x := float(candidate.x) - continuous_x
			var residue_y := float(candidate.y) - continuous_y
			distance_q16 = int(sqrt(residue_x * residue_x + residue_y * residue_y) * Q16)
			previous_direction = rotated
			return candidate
		if target_turn >= 6.28 or target_turn <= 0.0:
			return world_position
		target_turn *= 1.2
	return world_position

var turn_context_a: int = -1
var turn_context_b: int = -1
func configure_turn_context(context_a: int, context_b: int) -> String:
	if context_a < 0 or context_b < 0:
		return "native turning context is not qualified"
	turn_context_a = context_a
	turn_context_b = context_b
	return ""

static func _integer_length(diff: Vector2i) -> int:
	if absi(diff.x) > 32000 or absi(diff.y) > 32000:
		return 32000
	var remainder := diff.x * diff.x + diff.y * diff.y
	var root := 0
	var bit := 0x10000000
	while bit != 0:
		var trial := root + bit
		root >>= 1
		if trial <= remainder:
			remainder -= trial
			root += bit
		bit >>= 2
	return root + (1 if root < remainder else 0)

## Native world-unit Bresenham local scan, limited by the actor's selected
## rate at a cell boundary, not pointer distance or a distant AStar goal.
func local_endpoint(target: Vector2i, walk: Walkable) -> Vector2i:
	var cursor := world_position
	var current_cell := native_cell(cursor)
	var diff := target - cursor
	var dx := absi(diff.x)
	var dy := absi(diff.y)
	var major := maxi(dx, dy)
	var error := major / 2
	var signs := Vector2i(signi(diff.x), signi(diff.y))
	for index in major:
		var previous := cursor
		if error >= dx:
			error -= dx
			cursor.y += signs.y
		else:
			error += dy
			cursor.x += signs.x
			if error >= dx:
				error -= dx
				cursor.y += signs.y
		var crossed := native_cell(cursor)
		if crossed != current_cell:
			if not walk.is_open(crossed.x, crossed.y):
				return _obstacle_endpoint(current_cell, crossed, target, walk, index)
			if index >= rate:
				return cursor
			current_cell = crossed
		if cursor == target:
			return target
		if cursor == previous:
			return cursor
	return target

## Side candidates are derived from the failed crossed-cell normal, with
## native dot/forward admission tests. This is not x/y collision sliding.
func _obstacle_endpoint(base: Vector2i, blocked: Vector2i, target: Vector2i, walk: Walkable, scanned: int) -> Vector2i:
	var advance := blocked - base
	var left := base + Vector2i(-advance.y, advance.x)
	var right := base + Vector2i(advance.y, -advance.x)
	var desired := (Vector2(target) - Vector2(cell_center(base))).normalized()
	var left_dot := Vector2(left - base).normalized().dot(desired)
	var right_dot := Vector2(right - base).normalized().dot(desired)
	if left == previous_cell or left == older_cell:
		left_dot = -10.0
	if right == previous_cell or right == older_cell:
		right_dot = -10.0
	var left_forward := left + advance
	var right_forward := right + advance
	var left_twice := left + (left - base)
	var right_twice := right + (right - base)
	var left_ok := _open(left, walk) and ((left_dot > 0.0 and _open(left_forward, walk)) or (left_dot > 0.3 and _open(left_twice, walk)))
	var right_ok := _open(right, walk) and ((right_dot > 0.0 and _open(right_forward, walk)) or (right_dot > 0.3 and _open(right_twice, walk)))
	var selected := base
	if left_ok and (not right_ok or left_dot > right_dot):
		selected = left
	elif right_ok:
		selected = right
	elif _open(left, walk) and left_dot > -0.6 and (_open(left_forward, walk) or (_open(left_twice, walk) and _open(left_twice + advance, walk))):
		selected = left
	elif _open(right, walk) and right_dot > -0.6 and (_open(right_forward, walk) or (_open(right_twice, walk) and _open(right_twice + advance, walk))):
		selected = right
	if selected == native_cell(world_position) and selected != base:
		var forward := selected + advance
		selected = forward if _open(forward, walk) else selected + (selected - base)
	if scanned <= 29:
		# Source's short-scan dead-end escape inspects cardinal directions first,
		# then diagonals, all through the same unprivileged actor admission.
		var origin := native_cell(world_position)
		var first := -1
		var admitted := 0
		for index in LOCAL_NEIGHBORS.size():
			if _open(origin + LOCAL_NEIGHBORS[index], walk):
				if first < 0:
					first = index
				admitted += 1
		if first > 3 or admitted == 1:
			selected = origin + LOCAL_NEIGHBORS[first]
	return cell_center(selected)

const LOCAL_NEIGHBORS := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(1, 1), Vector2i(-1, 1)]

static func _open(cell: Vector2i, walk: Walkable) -> bool:
	return walk.is_open(cell.x, cell.y)

## Shared updater's multi-cell/diagonal traversal. A refused crossed cell
## clamps to the last admitted native cell origin; authored action/support
## cells clamp to their center. Neither branch is a nearest-floor search.
static func _path_candidate(from: Vector2i, candidate: Vector2i, walk: Walkable) -> Vector2i:
	var cursor := native_cell(from)
	var goal := native_cell(candidate)
	var diff := goal - cursor
	if absi(diff.x) <= 1 and absi(diff.y) <= 1 and (diff.x == 0 or diff.y == 0):
		return candidate
	var last_good := cursor
	var dx := absi(diff.x)
	var dy := absi(diff.y)
	var major := maxi(dx, dy)
	var error := major / 2
	var signs := Vector2i(signi(diff.x), signi(diff.y))
	for _index in major:
		if error >= dx:
			error -= dx
			cursor.y += signs.y
		else:
			error += dy
			cursor.x += signs.x
			if error >= dx:
				error -= dx
				cursor.y += signs.y
		if not walk.is_open(cursor.x, cursor.y):
			return Vector2i(int(float(last_good.x) * CELL_TO_WORLD), int(float(last_good.y) * CELL_TO_WORLD))
		if walk.interior != null:
			var data := walk.interior.navigation_cell(cursor, walk.support_ref, walk.support_layer)
			if data.size() != Sacred.CELL:
				return from
			var cls := data[31] & 15
			if cls == 5 or cls == 9 or cls == 10 or cls == 7 or cls == 6 or cls == 3 or cls == 8:
				return cell_center(cursor)
		last_good = cursor
	return candidate

## Whole-candidate admission, including crossed cells for long contact pushes.
## Native conversion truncates signed world coordinates, not floor-divides them.
static func _candidate_is_open(from: Vector2i, candidate: Vector2i, walk: Walkable) -> bool:
	var a := native_cell(from)
	var b := native_cell(candidate)
	if a == b:
		return true
	var diff := b - a
	var dx := absi(diff.x)
	var dy := absi(diff.y)
	var major := maxi(dx, dy)
	var error := major / 2
	var signs := Vector2i(signi(diff.x), signi(diff.y))
	for _index in major:
		if error >= dx:
			error -= dx
			a.y += signs.y
		else:
			error += dy
			a.x += signs.x
			if error >= dx:
				error -= dx
				a.y += signs.y
		if not walk.is_open(a.x, a.y):
			return false
	return true

static func sweep(from: Vector2, delta: Vector2, walk: Walkable) -> Vector2:
	if walk == null or delta == Vector2.ZERO or not from.is_finite() or not delta.is_finite():
		return from
	var candidate := from + delta
	return candidate if _candidate_is_open(cell_to_world(from), cell_to_world(candidate), walk) else from

func _commit(actor: ActorState, candidate: Vector2i, walk: Walkable) -> void:
	var departed := native_cell(world_position)
	if native_cell(candidate) != departed:
		older_cell = previous_cell
		previous_cell = departed
	world_position = candidate
	actor.cell = world_to_cell(candidate)
	if walk.interior != null and not focus_actor:
		walk.interior.refresh_actor_support(actor)
		walk.support_ref = actor.support_ref
		walk.support_layer = actor.support_layer

func snapshot() -> Dictionary:
	return {"configured": configured, "steering_qualified": steering_qualified,
		"walk_speed": walk_speed, "run_speed": run_speed, "percentage": percentage,
		"actor_multiplier": actor_multiplier, "game_speed": game_speed, "mode": mode, "rate": rate,
		"creature_flags": creature_flags, "is_horse": is_horse, "linked_ref": linked_ref,
		"state252": state252, "substate254": substate254, "positioned": positioned,
		"world_position": [world_position.x, world_position.y], "distance_q16": distance_q16,
		"axis_q10": [axis_q10.x, axis_q10.y], "previous_direction": [previous_direction.x, previous_direction.y],
		"turn_accumulator": turn_accumulator, "elapsed": elapsed, "last_update": last_update,
		"local_target": [local_target.x, local_target.y] if local_target.is_finite() else null,
		"previous_cell": [previous_cell.x, previous_cell.y], "older_cell": [older_cell.x, older_cell.y],
		"direct_active": direct_active, "turn_context_a": turn_context_a, "turn_context_b": turn_context_b}

static func validate(data: Variant) -> String:
	if not data is Dictionary:
		return "native movement state is not an object"
	var keys := ["configured", "steering_qualified", "walk_speed", "run_speed", "percentage", "actor_multiplier", "game_speed", "mode", "rate", "creature_flags", "is_horse", "linked_ref", "state252", "substate254", "positioned", "world_position", "distance_q16", "axis_q10", "previous_direction", "turn_accumulator", "elapsed", "last_update", "local_target", "previous_cell", "older_cell", "direct_active", "turn_context_a", "turn_context_b"]
	if data.size() != keys.size():
		return "native movement state key set differs"
	for key: String in keys:
		if not data.has(key):
			return "native movement state missing " + key
	for key: String in ["configured", "steering_qualified", "is_horse", "positioned", "direct_active"]:
		if not data[key] is bool:
			return "native movement boolean invalid: " + key
	for key: String in ["walk_speed", "run_speed", "percentage", "mode", "rate", "creature_flags", "linked_ref", "state252", "substate254", "distance_q16", "last_update", "turn_context_a", "turn_context_b"]:
		if not _integer(data[key]):
			return "native movement integer invalid: " + key
	for key: String in ["actor_multiplier", "game_speed", "turn_accumulator", "elapsed"]:
		if not _number(data[key]) or float(data[key]) < 0.0:
			return "native movement float invalid: " + key
	for key: String in ["world_position", "axis_q10", "previous_cell", "older_cell"]:
		if not _pair(data[key], true):
			return "native movement pair invalid: " + key
		if float(data[key][0]) > 2147483647.0 or float(data[key][1]) > 2147483647.0:
			return "native movement signed coordinate out of range: " + key
	if not _pair(data["previous_direction"], false) or (data["local_target"] != null and not _pair(data["local_target"], false)):
		return "native movement direction/target invalid"
	if int(data["distance_q16"]) < 0 or int(data["distance_q16"]) > 92681 or absf(float(data["axis_q10"][0])) >= Q10 or absf(float(data["axis_q10"][1])) >= Q10 or int(data["last_update"]) < 0:
		return "native movement remainder/counter out of range"
	if int(data["turn_context_a"]) < -1 or int(data["turn_context_b"]) < -1:
		return "native movement turning context out of range"
	for key: String in ["walk_speed", "run_speed", "creature_flags", "state252", "substate254"]:
		if int(data[key]) < 0 or int(data[key]) > 65535:
			return "native movement metadata out of range: " + key
	if int(data["percentage"]) < 0 or int(data["percentage"]) > 32767 or int(data["mode"]) < 0 or int(data["mode"]) > 2 or int(data["linked_ref"]) < 0:
		return "native movement percentage/mode/relation out of range"
	if float(data["elapsed"]) > 3.4028234663852886e38 or float(data["turn_accumulator"]) > 3.4028234663852886e38:
		return "native movement float32 accumulator out of range"
	# Native885 is a prepared cache. Motion selection can change actor504
	# afterward without rebuilding that cache; preserve the captured rate.
	if int(data["rate"]) < 0 or int(data["rate"]) > 32767:
		return "native movement cached rate exceeds signed Q16 domain"
	if bool(data["configured"]):
		if int(data["mode"]) not in [1, 2] or float(data["actor_multiplier"]) <= 0.0 \
				or float(data["game_speed"]) <= 0.0 \
				or float(data["actor_multiplier"]) > 3.4028234663852886e38 \
				or float(data["game_speed"]) > 3.4028234663852886e38 \
				or (int(data["walk_speed"]) == 0 and int(data["run_speed"]) == 0):
			return "native movement configured source inputs are unavailable"
	elif int(data["rate"]) != 0:
		return "unconfigured native movement has a rate"
	return ""

static func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))

static func _integer(value: Variant) -> bool:
	return _number(value) and float(value) >= -2147483648.0 and float(value) <= 4294967295.0 and float(value) == float(int(value))

static func _pair(value: Variant, integer: bool) -> bool:
	return value is Array and value.size() == 2 and ((_integer(value[0]) and _integer(value[1])) if integer else (_number(value[0]) and _number(value[1]) and absf(float(value[0])) <= 3.4028234663852886e38 and absf(float(value[1])) <= 3.4028234663852886e38))

func restore(data: Variant) -> String:
	var error := validate(data)
	if not error.is_empty():
		return error
	for key: String in ["configured", "steering_qualified", "walk_speed", "run_speed", "percentage", "actor_multiplier", "game_speed", "mode", "rate", "creature_flags", "is_horse", "linked_ref", "state252", "substate254", "positioned", "distance_q16", "turn_accumulator", "elapsed", "last_update", "direct_active", "turn_context_a", "turn_context_b"]:
		set(key, data[key])
	world_position = Vector2i(int(data["world_position"][0]), int(data["world_position"][1]))
	axis_q10 = Vector2i(int(data["axis_q10"][0]), int(data["axis_q10"][1]))
	previous_direction = Vector2(float(data["previous_direction"][0]), float(data["previous_direction"][1]))
	previous_cell = Vector2i(int(data["previous_cell"][0]), int(data["previous_cell"][1]))
	older_cell = Vector2i(int(data["older_cell"][0]), int(data["older_cell"][1]))
	local_target = Vector2(INF, INF) if data["local_target"] == null else Vector2(float(data["local_target"][0]), float(data["local_target"][1]))
	remaining_units = 0
	return ""
