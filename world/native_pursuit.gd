class_name NativePursuit
extends RefCounted
## Data-only ordinary primary/secondary operands, separate from primary target260.
## Actor owns raw points749/cursor877; admission clears transient601, not ref382.
const Talk := preload("res://world/talk_command.gd")
const FIELDS := ["target_xy", "endpoint", "layer", "support", "mode", "stop_mode", "radius", "live_reference", "transient_reference", "inverted", "secondary", "substate", "retry", "attempt", "retreat_attempt", "force", "last_endpoint", "request_counter", "points", "cursor", "admission", "ray_result"]
var target_xy := Vector2i.ZERO
var endpoint := Vector2i.ZERO
var layer := 0
var support := 0
var mode := 0
var stop_mode := 0
var radius := 0
var live_reference := 0
var transient_reference := 0
var inverted := false
var secondary := 0
var substate := 0
var retry := 0
var attempt := 0
var retreat_attempt := 0
var force := 0
var last_endpoint := Vector2i.ZERO
var request_counter := 0
var points: Array[Vector2i] = []
var cursor := 0
var admission := 0
var ray_result := 0

static func is_porto_market_support(type: int, support_ref: int) -> bool:
	return support_ref == 741226 and type in [76,260,669]

func moving() -> bool:
	return secondary == 1 and live_reference != 0 and substate in [0, 1, 2]

func approach(actor: ActorState, target: ActorState, pair_radius: int, retreat: bool) -> void:
	target_xy = target.native_movement.world_position
	endpoint = 2 * actor.native_movement.world_position - target_xy if retreat else target_xy
	layer = target.support_layer
	support = target.support_ref
	mode = 0
	stop_mode = 15
	radius = pair_radius
	live_reference = target.native_reference
	transient_reference = target.native_reference
	inverted = retreat
	if int(actor.native_runtime.get("secondary", 0)) != 1:
		substate = 0
		points.clear()
		cursor = 0
	secondary = 1
	actor.native_runtime["secondary"] = 1
	actor.native_runtime["state336"] = 1
	actor.native_runtime["state338"] = substate
	actor.native_runtime["flags512"] = (int(actor.native_runtime.get("flags512", 0)) & ~0x800) | (0x800 if inverted else 0)
	actor.heading = Vector2.ZERO
	actor.native_movement.local_target = Vector2(INF, INF)
	actor.local_command_direct = false

func install(result: Dictionary, counter: int) -> void:
	admission = int(result["result"])
	ray_result = int(result["ray_result"])
	points.assign(result["points"])
	cursor = 0
	transient_reference = 0
	request_counter = counter
	last_endpoint = endpoint
	force = 123 if points.size() >= 3 else 0

func needs_refresh(counter: int, counter_rate: float, native_reference: int, leader: int) -> bool:
	var interval := 0.5 if native_reference <= 16 or leader in range(1, 17) else 2.5
	return substate == 0 or endpoint != last_endpoint \
		or cursor > 1 and points.size() - cursor <= 1 \
		or counter - request_counter >= int(interval * counter_rate) \
		or cursor == 1 and points.size() > 1 and Talk.raw_distance(points[0], points[1]) <= 99

func live_stop(position: Vector2i, live_position: Vector2i) -> bool:
	if substate != 1 or stop_mode == 0 or radius <= 0: return false
	var distance := Talk.raw_distance(position, live_position if stop_mode == 15 else endpoint)
	return distance > radius if inverted else distance < radius

func terminal() -> void:
	substate = 2
	cursor = points.size()

func clear() -> void:
	target_xy = Vector2i.ZERO
	endpoint = Vector2i.ZERO
	layer = 0
	support = 0
	mode = 0
	stop_mode = 0
	radius = 0
	live_reference = 0
	transient_reference = 0
	inverted = false
	secondary = 0
	substate = 0
	retry = 0
	attempt = 0
	retreat_attempt = 0
	force = 0
	last_endpoint = Vector2i.ZERO
	request_counter = 0
	points.clear()
	cursor = 0
	admission = 0
	ray_result = 0

func snapshot() -> Dictionary:
	var nodes: Array = []
	for point: Vector2i in points: nodes.append([point.x, point.y])
	return {"target_xy": [target_xy.x, target_xy.y], "endpoint": [endpoint.x, endpoint.y],
		"layer": layer, "support": support, "mode": mode, "stop_mode": stop_mode,
		"radius": radius, "live_reference": live_reference, "transient_reference": transient_reference,
		"inverted": inverted, "secondary": secondary, "substate": substate, "retry": retry, "attempt": attempt,
		"retreat_attempt": retreat_attempt, "force": force,
		"last_endpoint": [last_endpoint.x, last_endpoint.y], "request_counter": request_counter,
		"points": nodes, "cursor": cursor, "admission": admission, "ray_result": ray_result}

static func validate(state: Variant) -> String:
	if not SaveState._keys(state, FIELDS): return "saved pursuit operands differ"
	for field: String in ["target_xy", "endpoint", "last_endpoint"]:
		if not SaveState._pair(state[field]): return "invalid raw pursuit " + field
	for field: String in ["layer", "support", "mode", "stop_mode", "radius", "live_reference", "transient_reference", "secondary", "substate", "retry", "attempt", "retreat_attempt", "force", "request_counter", "cursor", "ray_result"]:
		var maximum := 2147483647
		if field == "layer": maximum = 15
		elif field == "support": maximum = 0xffffffff
		elif field in ["attempt", "retreat_attempt", "stop_mode"]: maximum = 255
		elif field in ["live_reference", "transient_reference"]: maximum = 65535
		elif field == "radius": maximum = 32767
		elif field in ["secondary", "substate"]: maximum = 2
		elif field == "retry": maximum = 1
		elif field == "ray_result": maximum = 4
		if not SaveState._integer(state[field], 0, maximum): return "invalid pursuit " + field
	if state["mode"] != 0 or int(state["force"]) not in [0, 123] \
			or not SaveState._integer(state["admission"], -1, 1) \
			or not state["inverted"] is bool or not state["points"] is Array or state["points"].size() > 15:
		return "unsupported saved ordinary pursuit route"
	for point: Variant in state["points"]:
		if not SaveState._pair(point): return "invalid raw route point"
	if state["cursor"] > state["points"].size(): return "saved pursuit cursor exceeds owned route"
	if state["live_reference"] == 0 and (not state["points"].is_empty() or state["transient_reference"] != 0):
		return "saved route has no live secondary owner"
	if state["secondary"] == 1 and state["live_reference"] == 0:
		return "saved moving secondary lacks its live source reference"
	return ""

func restore(state: Variant) -> String:
	var reason := validate(state)
	if reason != "": return reason
	for field: String in FIELDS:
		if field in ["target_xy", "endpoint", "last_endpoint"]:
			set(field, Vector2i(int(state[field][0]), int(state[field][1])))
		elif field == "points":
			points.clear()
			for point: Array in state[field]: points.append(Vector2i(int(point[0]), int(point[1])))
		elif field == "inverted": inverted = state[field]
		else: set(field, int(state[field]))
	return ""
