extends RefCounted
## Native primary KiTalk action10 (LGP sub_82EE0E8; ENG sub_529C60).
## Owns the primary/secondary command chronology, never movement or views.
## Sim dispatches the primary before that actor's secondary movement; 'open'
## hands off to the existing dialogue FIFO, not primary completion.
const Actor := preload("res://world/actor_state.gd")
const MAX_TYPE := 32351
const INTEGER_FIELDS := ["hero_id", "target_id", "hero_body", "target_body"]
const MOVEMENT_STATES := ["idle", "queued", "moving", "move_completed", "move_failed", "completed", "failed", "cancelled"]
const SECONDARY_STATES := MOVEMENT_STATES + ["talk_queued", "talking", "talk_completed"]
const SNAPSHOT_FIELDS := INTEGER_FIELDS + ["equipment", "primary", "secondary", "endpoint", "layer", "radius"]

var weapons: RefCounted
## 816A194: only these families construct cWeapon3D (family13 is cShield3D).
const WEAPON_FAMILIES := [5, 33]
## Immutable mounted item metadata: type -> (stamped descriptor row, category).
## The actor's equipped types live in the command, never inferred from names.
var _definitions: Dictionary[int, Vector2i] = {}
var hero_id := 0
var target_id := 0
var hero_body := 0
var target_body := 0
var _equipment := PackedInt32Array([0, 0, 0, 0])
var primary: int = 0
var secondary: String = "idle"
var _endpoint := Vector2i.ZERO
var _has_endpoint := false
var _layer := -1
var _radius := 0

func _init(weapon_reader: RefCounted) -> void:
	weapons = weapon_reader

func bind_definition(type: int, definition: PackedByteArray) -> String:
	if type < 1 or type > MAX_TYPE or definition.size() != 128:
		return "talk requires a valid normalized 128-byte item definition"
	return bind_equipment(type, definition.decode_u16(24), int(definition[46]))

## Already-normalized mounted metadata, without reconstructing 128 bytes.
func bind_equipment(type: int, descriptor_row: int, category: int) -> String:
	if type < 1 or type > MAX_TYPE or descriptor_row < 0 or category < 0 or category > 255:
		return "equipment requires a valid normalized item descriptor/category"
	_definitions[type] = Vector2i(descriptor_row, category)
	return ""

## sub_81988EC(actor,0) casts BOTH +468/+472 slots to cWeapon3D. Factory
## 816A194 constructs cWeapon3D only for families 5/33; family13 builds
## cShield3D and never survives that cast. Two surviving cast objects form
## dual mode8 -- but 28946-28955 returns mode0 when BOTH raw columns are 0;
## one zero column still forms mode8. Non-cast fields never leak a mode.
func equipped_mode(first_type: int, second_type: int) -> Dictionary:
	if first_type == 0 and second_type == 0:
		return {"ok": true, "mode": 0}
	if weapons == null or not weapons.found:
		return {"ok": false, "error": "weapon descriptor table is unavailable"}
	if first_type < 0 or second_type < 0 or first_type > MAX_TYPE or second_type > MAX_TYPE:
		return {"ok": false, "error": "equipped item type is outside native bounds"}
	if first_type != 0 and not _definitions.has(first_type) or second_type != 0 and not _definitions.has(second_type):
		return {"ok": false, "error": "equipped normalized item definition is not bound"}
	var first_mode := int(weapons.mode(_definitions[first_type].x)) if first_type != 0 else 0
	var second_mode := int(weapons.mode(_definitions[second_type].x)) if second_type != 0 else 0
	var first_weapon := first_type != 0 and WEAPON_FAMILIES.has(_definitions[first_type].y)
	var second_weapon := second_type != 0 and WEAPON_FAMILIES.has(_definitions[second_type].y)
	if first_weapon and second_weapon:
		return {"ok": true, "mode": 8 if first_mode != 0 or second_mode != 0 else 0}
	var mode := first_mode if first_weapon else (second_mode if second_weapon else 0)
	return {"ok": true, "mode": 12 if mode == 14 else mode}


## The pre-correction classifier this port once shipped: it treated any
## nonzero first hand that was not category13 as a dual mode8 source. Kept
## ONLY to infer legacy saves whose cached control still matches that exact
## derivation; -1 when the pair is unbound.
func legacy_equipped_mode(first_type: int, second_type: int) -> int:
	if first_type == 0 and second_type == 0:
		return 0
	if weapons == null or not weapons.found \
			or first_type != 0 and not _definitions.has(first_type) \
			or second_type != 0 and not _definitions.has(second_type):
		return -1
	var first_mode := int(weapons.mode(_definitions[first_type].x)) if first_type != 0 else 0
	var second_mode := int(weapons.mode(_definitions[second_type].x)) if second_type != 0 else 0
	if first_type != 0 and second_type != 0 and _definitions[first_type].y != 13:
		return 8 if first_mode != 0 or second_mode != 0 else 0
	var mode := second_mode if second_type != 0 else first_mode
	return 12 if mode == 14 else mode

## Exact body table sub_81D2472, independently matching ENG sub_4DBC60 and
## RUS sub_4DC070. The pair radius is the integer average, NOT the sum.
static func body_radius(body: int, equipped_weapon_mode: int) -> int:
	if body == 4 or body >= 274 and body <= 303:
		return 80 if equipped_weapon_mode == 0 else 110
	match body:
		1, 32, 33, 34, 38, 45, 48, 49, 50, 51, 192, 316, 699:
			return 100
		2, 37, 44, 182, 188, 194, 260, 307, 308, 315, 322, 670, 671, 689, 690:
			return 120
		5, 6, 333:
			return 70
		52, 74, 88, 100, 101, 102, 103:
			return 480
		55:
			return 420
		183:
			return 300
		187, 205, 206, 207, 208, 253, 254, 255, 202, 203, 204, 344, 350, 351, 352, 359:
			return 200
		190, 193, 348:
			return 170
		259:
			return 110
		_:
			return 130


## sub_8180522 + sub_864F50A: integer nearest sqrt, not a cell radius or
## unrounded float length. Deltas outside native bounds saturate at32000.
static func raw_distance(first: Vector2i, second: Vector2i) -> int:
	var dx := second.x - first.x
	var dy := second.y - first.y
	if dx > 32000 or dx < -32000 or dy > 32000 or dy < -32000:
		return 32000
	var remainder := dx * dx + dy * dy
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

func pending() -> bool:
	return target_id != 0

## Inputs are native body IDs and equipped item TYPES, not RecordStore's
## high-bit geometry IDs. first/second equipment follows native +468/+472.
func request(hero: Actor, target: Actor, hero_body_id: int, target_body_id: int,
		hero_first: int, hero_second: int, npc_first: int, npc_second: int) -> Dictionary:
	_reset()
	if not _alive(hero) or not _alive(target) or hero.id <= 0 or target.id <= 0 or hero.id == target.id:
		return {"outcome": "error", "error": "talk requires distinct live actors"}
	if not hero.native_movement.positioned or not target.native_movement.positioned:
		return {"outcome": "error", "error": "talk requires authoritative positioned integer XY"}
	if hero_body_id < 1 or hero_body_id > MAX_TYPE or target_body_id < 1 or target_body_id > MAX_TYPE:
		return {"outcome": "error", "error": "talk requires native body identities"}
	hero_id = hero.id
	target_id = target.id
	hero_body = hero_body_id
	target_body = target_body_id
	_equipment = PackedInt32Array([hero_first, hero_second, npc_first, npc_second])
	var range_result := _range()
	if not range_result["ok"]:
		return _finish("error", str(range_result["error"]))
	return {"outcome": "approach", "queued": true, "move": false,
		"hero_id": hero_id, "target_id": target_id, "stop_radius_raw": int(range_result["radius"])}

## Native case1 waits only while distance>=radius AND secondary state336==1.
## Terminal-pending movement still has state1; failed/completed has state2.
func tick(registry: Object, movement_state: String, bound_dialogue: bool,
		current_equipment: Array = [], hero_body_id: int = -1,
		target_body_id: int = -1) -> Dictionary:
	if not pending():
		return {"outcome": "cancelled", "reason": "no pending talk"}
	if primary == 3:
		return _finish("completed", "")
	var hero: Actor = registry.get_actor(hero_id)
	var target: Actor = registry.get_actor(target_id)
	if not _alive(hero) or not _alive(target):
		return _finish("cancelled", "talk actor retired or died")
	if movement_state == "cancelled":
		return _finish("cancelled", "talk command superseded")
	if primary == 2:
		if secondary not in ["talk_queued", "talking"]:
			primary = 3
		return {"outcome": "wait", "hero_id": hero_id, "target_id": target_id}
	if not MOVEMENT_STATES.has(movement_state):
		return _finish("error", "unknown talk movement state")
	if not bound_dialogue:
		return _finish("cancelled", "target has no current dialogue binding")
	if not hero.native_movement.positioned or not target.native_movement.positioned:
		return _finish("error", "talk requires authoritative positioned integer XY")
	if not current_equipment.is_empty():
		if current_equipment.size() != 4:
			return _finish("error", "talk equipment requires four item types")
		for type in current_equipment:
			if not _integer(type) or int(type) < 0 or int(type) > MAX_TYPE:
				return _finish("error", "talk equipment type is invalid")
		_equipment = PackedInt32Array(current_equipment)
	if hero_body_id != -1:
		hero_body = hero_body_id
	if target_body_id != -1:
		target_body = target_body_id
	if hero_body < 1 or hero_body > MAX_TYPE or target_body < 1 or target_body > MAX_TYPE:
		return _finish("error", "current native body identity is invalid")
	var range_result := _range()
	if not range_result["ok"]:
		return _finish("error", str(range_result["error"]))
	_radius = int(range_result["radius"])
	var distance := raw_distance(hero.native_movement.world_position, target.native_movement.world_position)
	if primary == 0:
		if distance <= ((3 * _radius) >> 1):
			return _handoff()
		_endpoint = target.native_movement.world_position
		_has_endpoint = true
		_layer = target.support_layer
		primary = 1
		secondary = "queued"
		return _approach(true, distance)
	secondary = movement_state
	if distance >= _radius and secondary in ["queued", "moving", "move_completed", "move_failed"]:
		return _approach(false, distance)
	return _handoff()

func _approach(start: bool, distance: int) -> Dictionary:
	return {"outcome": "approach", "move": start, "hero_id": hero_id,
		"target_id": target_id, "endpoint": _endpoint, "layer": _layer,
		"stop_radius_raw": _radius, "distance_raw": distance}

func _handoff() -> Dictionary:
	primary = 2
	secondary = "talk_queued"
	if _talk_trace:
		print("talk-trace\thandoff\thero=%d\ttarget=%d" % [hero_id, target_id])
	return {"outcome": "open", "hero_id": hero_id, "target_id": target_id}


## --talk-trace: report the two decisions F1 depends on (handoff and the
## presentation tick) without changing any state.
static func _trace_enabled() -> bool:
	return "--talk-trace" in OS.get_cmdline_user_args() or "--talk-trace" in OS.get_cmdline_args()


var _talk_trace: bool = _trace_enabled()

func destination() -> Dictionary:
	if primary != 1 or not _has_endpoint:
		return {}
	return {"endpoint": _endpoint, "layer": _layer, "radius": _radius,
		"terminal_pending": secondary if secondary in ["move_completed", "move_failed"] else ""}

func movement_result(state: String) -> void:
	if primary == 1 and MOVEMENT_STATES.has(state):
		secondary = state

## Enqueue is secondary substate0, presentation owns substate1. Only the
## existing FIFO/runtime consuming or retiring it may end secondary talk.
func dialogue_tick(queued: bool, active: bool) -> void:
	if primary != 2:
		if _talk_trace:
			print("talk-trace\ttick-without-primary2\tqueued=%s\tactive=%s\tprimary=%d" % [queued, active, primary])
		return
	if _talk_trace:
		print("talk-trace\ttick\tqueued=%s\tactive=%s\tsecondary=%s" % [queued, active, secondary])
	if active:
		secondary = "talking"
	elif secondary == "talking":
		secondary = "talk_completed"
	elif secondary == "talk_queued" and not queued:
		secondary = "failed"

func cancel() -> Dictionary:
	return _finish("cancelled", "talk command superseded")

func _range() -> Dictionary:
	var hero_mode := equipped_mode(_equipment[0], _equipment[1])
	if not hero_mode["ok"]:
		return hero_mode
	var npc_mode := equipped_mode(_equipment[2], _equipment[3])
	if not npc_mode["ok"]:
		return npc_mode
	return {"ok": true, "radius": (body_radius(hero_body, int(hero_mode["mode"]))
		+ body_radius(target_body, int(npc_mode["mode"]))) >> 1}

static func _alive(actor: Actor) -> bool:
	return actor != null and actor.hp > 0 and (actor.flags & Actor.FLAG_ALIVE) != 0

func _finish(outcome: String, reason: String) -> Dictionary:
	var result := {"outcome": outcome, "hero_id": hero_id, "target_id": target_id}
	if not reason.is_empty():
		result["error" if outcome == "error" else "reason"] = reason
	_reset()
	return result

func _reset() -> void:
	hero_id = 0
	target_id = 0
	hero_body = 0
	target_body = 0
	_equipment.fill(0)
	primary = 0
	secondary = "idle"
	_endpoint = Vector2i.ZERO
	_has_endpoint = false
	_layer = -1
	_radius = 0

func snapshot() -> Dictionary:
	return {"hero_id": hero_id, "target_id": target_id, "hero_body": hero_body,
		"target_body": target_body, "equipment": Array(_equipment),
		"primary": primary, "secondary": secondary,
		"endpoint": [_endpoint.x, _endpoint.y] if _has_endpoint else null,
		"layer": _layer, "radius": _radius}

static func _integer(value: Variant) -> bool:
	return value is int or value is float and is_finite(value) and value == floor(value) \
		and value >= -9223372036854775808.0 and value < 9223372036854775808.0

## Parent checks incoming registry IDs before replacing ANY live session state.
func validate_snapshot(state: Dictionary, actor_ids: PackedInt64Array) -> String:
	if state.size() != SNAPSHOT_FIELDS.size():
		return "invalid talk command shape"
	for field: String in SNAPSHOT_FIELDS:
		if not state.has(field):
			return "missing talk " + field
	for field in INTEGER_FIELDS:
		if not _integer(state.get(field)) or int(state[field]) < 0:
			return "invalid talk %s" % field
	var equipment: Variant = state.get("equipment")
	if not equipment is Array or equipment.size() != 4 \
			or not _integer(state.get("primary")) or int(state["primary"]) not in [0, 1, 2, 3] \
			or not state.get("secondary") is String or not SECONDARY_STATES.has(state["secondary"]) \
			or not _integer(state.get("layer")) or int(state["layer"]) < -1 or int(state["layer"]) > 65535 \
			or not _integer(state.get("radius")) or int(state["radius"]) < 0 or int(state["radius"]) > 480:
		return "invalid talk equipment/phase"
	var endpoint: Variant = state["endpoint"]
	if endpoint != null:
		if not endpoint is Array or endpoint.size() != 2:
			return "invalid retained talk endpoint"
		for axis: Variant in endpoint:
			if not _integer(axis) or axis < -2147483648 or axis > 2147483647:
				return "invalid retained talk endpoint"
	if (endpoint == null) != (int(state["layer"]) == -1):
		return "talk endpoint/support lifetime differs"
	var phase := int(state["primary"])
	var action := str(state["secondary"])
	if phase == 0 and (action != "idle" or endpoint != null or int(state["radius"]) != 0) \
			or phase == 1 and (endpoint == null or int(state["radius"]) == 0 or action not in ["queued", "moving", "move_completed", "move_failed", "completed", "failed"]) \
			or phase == 2 and (int(state["radius"]) == 0 or action not in ["talk_queued", "talking", "talk_completed", "failed"]) \
			or phase == 3 and (int(state["radius"]) == 0 or action not in ["talk_completed", "failed"]):
		return "talk primary/secondary lifetime differs"
	for type in equipment:
		if not _integer(type) or int(type) < 0 or int(type) > MAX_TYPE:
			return "invalid talk equipped type"
	var incoming_hero := int(state["hero_id"])
	var incoming_target := int(state["target_id"])
	if incoming_target == 0:
		if incoming_hero != 0 or int(state["hero_body"]) != 0 or int(state["target_body"]) != 0 or phase != 0 or equipment.any(func(type: Variant) -> bool: return int(type) != 0):
			return "inactive talk command contains pending state"
		return ""
	if incoming_hero == incoming_target or not actor_ids.has(incoming_hero) or not actor_ids.has(incoming_target):
		return "pending talk actor is absent from registry"
	if int(state["hero_body"]) < 1 or int(state["hero_body"]) > MAX_TYPE or int(state["target_body"]) < 1 or int(state["target_body"]) > MAX_TYPE:
		return "invalid pending talk body identity"
	return ""

func restore(state: Dictionary, actor_ids: PackedInt64Array) -> String:
	var error := validate_snapshot(state, actor_ids)
	if not error.is_empty():
		return error
	hero_id = int(state["hero_id"])
	target_id = int(state["target_id"])
	hero_body = int(state["hero_body"])
	target_body = int(state["target_body"])
	_equipment = PackedInt32Array(state["equipment"])
	primary = int(state["primary"])
	secondary = str(state["secondary"])
	_has_endpoint = state["endpoint"] != null
	_endpoint = Vector2i(int(state["endpoint"][0]), int(state["endpoint"][1])) if _has_endpoint else Vector2i.ZERO
	_layer = int(state["layer"])
	_radius = int(state["radius"])
	return ""
