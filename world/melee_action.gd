class_name MeleeAction
extends RefCounted
## Ordinary 81D83E8 / 81E8EBA action owner; 81E90EC remains the event boundary.
## Integration order: motion.advance(delta) ONCE, action.step(live_context), then
## movement mutations via motion.apply_locomotion (never motion.step), then
## motion.consume_request(delta). Drain/ack staged events before recipient work.
## sample_* is render chronology and is deliberately never consulted here.
const Common := preload("res://formats/common.gd")
const Talk := preload("res://world/talk_command.gd")
const INT_FIELDS := ["phase", "substate", "source_id", "target_id", "generation",
	"cycle", "control_identity", "motion_id", "byte396", "byte397", "byte398",
	"skill_id", "skill_mode", "event_serial"]
## Returned by request() when the actor's retained control mode disagrees
## with the corrected durable derivation; the session retires the retained
## control at its close boundary and retries once.
const STALE_MODE_REFUSAL := "new melee requires the corrected equipment mode"

var phase := 0
var substate := 0
var source_id := 0
var target_id := 0
var generation := 0
var cycle := 0
var control_identity := 0
var motion_id := 0
var byte396 := 0
var byte397 := 0
var byte398 := 0
var skill_id := 0
var skill_mode := 0
var scale := 1.0
var event_serial := 0
var pending_events: Array[Dictionary] = []
var _motion: ActorMotion

## Required context is live, not a cached start guard. IDs are engine identities;
## source_reference is separately the source creation-origin native reference.
## flags512 is the actor+512 DWORD, source_flags is actor+20, flags500 is +500.
## source_controllable = 81369D0 (row class1); reduced_reach = row flags+6 bit2.
## source/target_layer are +36; source/target_support are +44, NOT these bytes.
## event_operands retains native held item/owner/skill/effect construction inputs.
## profile is the full current ActorStats.native_profile, not a fitted damage value.
## Group585 decisions belong to the source primary/script owner, not the
## recipient guard of this ordinary secondary melee action.
func validate_context(context: Dictionary) -> String:
	for key in ["source_id", "target_id", "source_reference", "source_body", "target_body", "source_model_entry",
			"source_flags", "target_flags", "flags500", "flags512", "weapon_mode",
			"target_weapon_mode", "source_layer", "target_layer", "source_support", "target_support",
			"action_gate607", "global_flags", "target_mode504", "target_mode672"]:
		if not _integer(context.get(key)):
			return "native melee requires integer context %s" % key
	if context["source_id"] <= 0 or context["target_id"] <= 0 \
			or context["source_id"] == context["target_id"] or context["source_reference"] <= 0:
		return "native melee requires distinct actors and a native source reference"
	if context["source_body"] <= 0:
		return "ordinary melee requires a valid source creature type"
	for key in ["source_alive", "target_alive", "target_creature", "hostile", "los",
			"continuation", "source_controllable", "reduced_reach", "target_untargetable"]:
		if not context.get(key) is bool:
			return "native melee requires boolean context %s" % key
	if not context.get("source_xy") is Vector2i or not context.get("target_xy") is Vector2i:
		return "native melee requires authoritative raw integer XY"
	if not context.get("motion") is ActorMotion:
		return "native melee requires the actor's actual ActorMotion owner"
	var motion: ActorMotion = context["motion"]
	if motion.model_entry != context["source_model_entry"] or motion.weapon_mode != context["weapon_mode"]:
		return "native melee context disagrees with mounted body/equipment mode"
	if not motion.error.is_empty():
		return motion.error
	if not context.get("profile") is Dictionary or context["profile"].has("error") \
			or not _integer(context["profile"].get("attack")) \
			or not context["profile"].get("native_fields") is Dictionary:
		return "native melee requires the full current native actor profile"
	if not context.get("event_operands") is Dictionary:
		return "native melee requires retained source event operands"
	if not _number(context.get("speed528")) or float(context["speed528"]) <= 0.0 \
			or not _number(context.get("multiplier713")) or float(context["multiplier713"]) <= 0.0:
		return "native melee requires live actor speed528/multiplier713"
	# The source bound stays <=12: mode13 (pistol) is never an ordinary melee
	# initiation source -- refused here, before any ambient draw. A qualified
	# recipient may legitimately wield mode13.
	if context["weapon_mode"] < 0 or context["weapon_mode"] > 12 \
			or context["target_weapon_mode"] < 0 or context["target_weapon_mode"] > 13:
		return "ordinary melee requires actual admitted equipment modes"
	if not context.get("draw") is Callable or not context["draw"].is_valid():
		return "native melee requires the single ambient draw owner"
	return ""

func request(context: Dictionary, payload_kind: int = 0, native_skill_id: int = 0,
		native_skill_mode: int = 0, native_scale: float = 1.0) -> Dictionary:
	var reason := validate_context(context)
	if not reason.is_empty():
		return {"outcome": "error", "error": reason}
	# A retained legacy control may still be stepping an in-flight action, but
	# it must not initiate new melee: the corrected derivation owns admission.
	if int(context.get("derived_weapon_mode", context["weapon_mode"])) != int(context["weapon_mode"]):
		return {"outcome": "refused", "reason": STALE_MODE_REFUSAL}
	if payload_kind < 0 or payload_kind > 255 or native_skill_id < 0 \
			or native_skill_mode < 0 or native_skill_mode > 255 or not is_finite(native_scale):
		return {"outcome": "error", "error": "invalid retained native melee event fields"}
	cancel()
	_motion = context["motion"]
	source_id = int(context["source_id"])
	target_id = int(context["target_id"])
	phase = 3
	substate = 0
	byte396 = 1 if context["continuation"] else 0
	byte398 = payload_kind
	skill_id = native_skill_id
	skill_mode = native_skill_mode
	scale = PackedFloat32Array([native_scale])[0]
	return _enter(context)

## Replacement/cancel owns only this action's control, not an unrelated move.
func cancel() -> void:
	if _motion != null and control_identity != 0:
		_motion.interrupt_control(control_identity)
	generation += 1
	phase = 0
	substate = 0
	source_id = 0
	target_id = 0
	cycle = 0
	control_identity = 0
	motion_id = 0
	byte396 = 0
	byte397 = 0
	byte398 = 0
	skill_id = 0
	skill_mode = 0
	scale = 1.0
	pending_events.clear()
	_motion = null

func active() -> bool:
	return phase == 3

func _enter(context: Dictionary) -> Dictionary:
	if not context["source_alive"] or not context["target_creature"] \
			or not context["target_alive"] or not context["los"]:
		substate = 2
		return {"outcome": "refused", "reason": "entry recipient/alive/LOS"}
	if int(context["source_reference"]) > 16:
		var defensive := _draw_mod(context, 4)
		if defensive < 0:
			return {"outcome": "error", "error": "invalid native defence-choice ambient draw"}
		if defensive == 1 and (context["target_mode504"] in [4, 8] or context["target_mode672"] in [3, 5]):
			var hand := 0 if (int(context["source_flags"]) & 0x2000) != 0 else int(context["weapon_mode"])
			var defend := 53 + hand
			if not _motion.descriptor(defend).is_empty():
				phase = 0
				substate = 0
				motion_id = defend
				return {"outcome": "defend", "native_secondary": 0, "native_substate": 101,
					"motion": defend, "native_operand344": 1}
	var distance := Talk.raw_distance(context["source_xy"], context["target_xy"])
	var radius := _radius(context)
	if context["source_support"] != context["target_support"] \
			and (int(context["source_flags"]) & 2) == 0 and (int(context["target_flags"]) & 2) == 0:
		substate = 2
		return {"outcome": "reposition", "target_id": target_id, "reason": "support mismatch"}
	if radius - 15 > distance and not context["source_controllable"]:
		substate = 2
		return {"outcome": "reposition", "target_id": target_id, "reason": "native minimum reach"}
	# 81D83E8 does not invent a maximum-distance entry cooldown. Its primary
	# pursuit owner positions an attacker; the impact has a separate wide reach.
	if _motion.queued != 0 and _motion.blend_left > 0.0 and _motion.request_motion != 0:
		return {"outcome": "waiting_control", "target_id": target_id}
	return _start(context, false)

func _start(context: Dictionary, repeat: bool) -> Dictionary:
	var draw: Callable = context.get("draw", Callable())
	var selected := _motion.select_attack(int(context["source_body"]), int(context["source_flags"]),
		int(context["flags500"]) if repeat else int(context["flags500"]) & ~0x200000,
		int(context["flags512"]), draw, not bool(context["source_controllable"]))
	if selected == 0:
		return {"outcome": "error", "error": _motion.error}
	var metadata := _motion.descriptor(selected)
	var retained := metadata.is_empty()
	if retained:
		# 82D81DE leaves the current control unchanged for a zero reference.
		# Secondary3 still enters substate1 and reads that control's markers.
		metadata = _motion.descriptor(_motion.active)
	for key in ["impact_first", "impact_second", "descriptor_rate", "duration"]:
		if not _number(metadata.get(key)):
			return {"outcome": "error", "error": "unreadable effective native attack descriptor %s" % key}
	var percentage := int(context["profile"]["attack"])
	var identity := 0
	if not retained:
		identity = _motion.queue_attack(selected, percentage, float(context["speed528"]),
			float(context["multiplier713"])) if repeat else \
			_motion.start_attack(selected, percentage, float(context["speed528"]), float(context["multiplier713"]))
	if not retained and identity == 0:
		return {"outcome": "error", "error": _motion.error}
	control_identity = identity
	motion_id = selected
	cycle += 1
	byte397 = 0
	if repeat:
		byte398 = 0
	substate = 1
	return {"outcome": "queued_repeat" if repeat else "started", "control_identity": identity,
		"motion": selected, "generation": generation, "cycle": cycle,
		"clear_flags500": 0 if repeat else 0x200000, "remove_effect": 0 if repeat else 282,
		"face_raw_delta": [context["target_xy"].x - context["source_xy"].x,
			context["target_xy"].y - context["source_xy"].y]}

## Does NOT advance any clock and emits requests only, never HP/death/reward.
## pending_events remains durable until ack; returned events are newly staged.
func step(context: Dictionary) -> Dictionary:
	if not active():
		return {"outcome": "idle", "events": []}
	var reason := validate_context(context)
	if not reason.is_empty():
		return {"outcome": "error", "error": reason, "events": []}
	if context["source_id"] != source_id or context["target_id"] != target_id \
			or context["motion"] != _motion:
		return {"outcome": "error", "error": "native melee stable actor/control identity changed", "events": []}
	if not context["source_alive"]:
		cancel()
		return {"outcome": "cancelled", "events": []}
	byte396 = 1 if context["continuation"] else 0
	if substate == 0:
		return _enter(context)
	if substate == 2:
		return _wind_down(context)
	if control_identity != 0 and not _motion.owns_control(control_identity):
		cancel()
		return {"outcome": "interrupted", "events": []}
	# Native bit4 relies on this caller exit/reset, not a helper bit4 guard.
	# Retain consumed bytes across the update/save boundary, reset only here.
	if (byte397 & 1) != 0 and ((byte397 & 2) == 0 or (byte397 & 4) != 0):
		if _can_repeat(context):
			return _start(context, true)
		byte396 = 0
		substate = 2
		_finish_control(int(context["profile"]["attack"]))
		return {"outcome": "wind_down", "reset_speed528": true, "events": []}
	if _motion.pending_control() and byte397 == 0:
		return {"outcome": "waiting_control", "events": []}
	if not context["target_creature"] or not context["target_alive"]:
		substate = 2
		return {"outcome": "target_dead", "events": []}
	var window := _motion.control_window(byte397 != 0)
	if control_identity != 0 and window["identity"] != control_identity:
		return {"outcome": "waiting_control", "events": []}
	var metadata := _motion.descriptor(int(window["motion"]))
	if not _number(metadata.get("impact_first")) or not _number(metadata.get("impact_second")):
		return {"outcome": "error", "error": "active effective impact descriptor is unreadable", "events": []}
	var first := float(metadata["impact_first"])
	var second := float(metadata["impact_second"])
	if first <= 0.0:
		first = 0.5 # Readable nonpositive native slot8 consumer default only.
	var duration := float(window["duration"])
	var remaining := float(window["remaining"])
	var progress := (duration - remaining) / duration if duration != 0.0 else NAN
	var marker := 0
	if (byte397 & 1) != 0 or duration <= 15.0 and duration > 0.01 \
			and remaining > 0.01 and progress < first and int(window["motion"]) != 0:
		if (byte397 & 2) != 0 and (progress >= second or duration < 0.1 \
				or duration > 15.0 or remaining <= 0.01 or int(window["motion"]) == 0):
			byte397 |= 4
			marker = 2
	else:
		byte397 |= 1
		if int(context["weapon_mode"]) == 8 or second > 0.0:
			byte397 |= 2
		marker = 1
	if marker == 0:
		return {"outcome": "waiting_marker", "events": []}
	# Latch already changed: all refusals consume the marker, with no retry.
	var reach := _event_reach(context)
	var distance := Talk.raw_distance(context["source_xy"], context["target_xy"])
	if distance > reach or marker == 1 and int(context["source_body"]) == 75 \
			or marker == 2 and (int(context["source_flags"]) & 2) != 0:
		return _consumed(context, marker, "native impact reach/source guard", [])
	if not context["target_creature"] or not context["target_alive"] \
			or (int(context["target_flags"]) & 0x10) != 0 \
			or context["source_layer"] != context["target_layer"]:
		return _consumed(context, marker, "native event recipient guard", [])
	var event := _stage(context, marker, window)
	return _consumed(context, marker, "", [event])

func _consumed(context: Dictionary, marker: int, reason: String, events: Array) -> Dictionary:
	var result := {"outcome": "impact" if reason.is_empty() else "consumed",
		"marker": marker, "reason": reason, "events": events}
	# The caller's non-class1 arm leaves phase1 even if helper bit2 was enabled.
	# No second helper call may survive that native wind-down transition.
	if not context["source_controllable"]:
		byte396 = 0
		substate = 2
		_finish_control(int(context["profile"]["attack"]))
		result["reset_speed528"] = true
	return result

func _can_repeat(context: Dictionary) -> bool:
	return byte396 != 0 and context["source_controllable"] and context["source_alive"] \
		and context["target_creature"] and context["target_alive"] and context["hostile"] \
		and context["los"] and context["source_layer"] == context["target_layer"] \
		and Talk.raw_distance(context["source_xy"], context["target_xy"]) <= _continuation_reach(context)

func _wind_down(context: Dictionary) -> Dictionary:
	if not context["target_creature"] or not context["target_alive"] \
			or (int(context["target_flags"]) & 0x30) != 0:
		phase = 0
		if _motion != null:
			_finish_control(int(context["profile"]["attack"]))
		return {"outcome": "finished", "events": []}
	var reconsider := ((int(context["flags512"]) & 0x40) == 0 \
		and int(context["action_gate607"]) == 0) or (int(context["global_flags"]) & 0x20) != 0
	if reconsider and context["hostile"] and context["los"] and not context["target_untargetable"]:
		# Source phase2 retires the existing blend/request BEFORE testing the
		# remaining active cycle. It does not start a fresh cooldown clock.
		_motion.settle_blend()
		var window := _motion.control_window(true)
		var duration := float(window["duration"])
		var remaining := float(window["remaining"])
		if not (float(window["repetitions"]) <= 1.0 and float(window["end"]) - _motion.elapsed <= 0.3 \
				or duration > 0.0 and remaining / duration <= 0.1):
			return {"outcome": "wind_down", "events": []}
		var choice := _draw_mod(context, 5)
		if choice < 0:
			return {"outcome": "error", "error": "invalid native reconsideration ambient draw", "events": []}
		var reposition := choice == 0
		if not reposition and (int(context["flags512"]) & 0x40) != 0:
			choice = _draw_mod(context, 3)
			if choice < 0:
				return {"outcome": "error", "error": "invalid native reconsideration ambient draw", "events": []}
			reposition = choice != 0
		reposition = reposition or Talk.raw_distance(context["source_xy"], context["target_xy"]) >= _radius(context) + 30
		if not reposition:
			var restart := context.duplicate()
			restart["speed528"] = 1.0
			return _start(restart, true)
		_finish_control(int(context["profile"]["attack"]))
		phase = 0
		byte396 = 0
		byte397 = 0
		byte398 = 0
		return {"outcome": "reposition", "target_id": target_id, "events": []}
	if _motion.pending_control():
		if byte396 != 0 and _can_repeat(context):
			byte396 = 0
			return _start(context, true)
		return {"outcome": "wind_down", "events": []}
	_finish_control(int(context["profile"]["attack"]))
	phase = 0
	byte396 = 0
	byte397 = 0
	byte398 = 0
	return {"outcome": "reposition" if context["hostile"] and context["los"] else "finished",
		"target_id": target_id, "events": []}

func _finish_control(percentage: int) -> void:
	if control_identity == 0 and motion_id == 0: return # No selected control after entry refusal.
	_motion.finish_attack(control_identity if control_identity != 0 else _motion.active_identity, percentage)

func _draw_mod(context: Dictionary, modulus: int) -> int:
	var draw: Callable = context["draw"]
	var value: Variant = draw.call()
	return int(value) % modulus if value is int and value >= 0 and value <= 2147483647 else -1

func _radius(context: Dictionary) -> int:
	return (Talk.body_radius(int(context["source_body"]), int(context["weapon_mode"])) \
		+ Talk.body_radius(int(context["target_body"]), int(context["target_weapon_mode"]))) / 2

func _continuation_reach(context: Dictionary) -> int:
	return _radius(context) + (45 if int(context["source_reference"]) <= 16 else 15)

func _event_reach(context: Dictionary) -> int:
	var reach := int(float(_continuation_reach(context)) * \
		(1.5 if int(context["source_reference"]) <= 16 else 3.0))
	return int(float(reach) * 0.35714287) if context["reduced_reach"] else reach

func _stage(context: Dictionary, marker: int, window: Dictionary) -> Dictionary:
	event_serial += 1
	var event := {"event_kind": 5, "source_id": source_id, "target_id": target_id,
		"generation": generation, "cycle": cycle, "serial": event_serial,
		"control_identity": window["identity"], "motion": int(window["motion"]),
		"marker": marker, "flags397": byte397, "payload_kind": byte398,
		"skill_id": skill_id, "skill_mode": skill_mode, "scale": scale,
		"source_reference": int(context["source_reference"]),
		"weapon_mode": int(context["weapon_mode"]), "source_flags": int(context["source_flags"]),
		"source_xy": [context["source_xy"].x, context["source_xy"].y],
		"target_xy": [context["target_xy"].x, context["target_xy"].y],
		"source_layer": int(context["source_layer"]), "target_layer": int(context["target_layer"]),
		"source_operands": context["event_operands"].duplicate(true),
		"profile": context["profile"].duplicate(true)}
	pending_events.append(event)
	return event.duplicate(true)

## Parent stages recipient work durably before acknowledging this FIFO request.
func acknowledge(serial: int) -> String:
	if pending_events.is_empty() or int(pending_events[0]["serial"]) != serial:
		return "native melee acknowledgment differs from pending FIFO identity"
	pending_events.pop_front()
	return ""

func snapshot() -> Dictionary:
	var state := {}
	for key: String in INT_FIELDS:
		state[key] = get(key)
	state["scale"] = Common.float64_hex(scale)
	# Godot's Variant codec preserves the full profile's packed arrays and exact
	# doubles. Store only data, forbid objects on decode; JSON carries hex bytes.
	state["pending_events"] = var_to_bytes(pending_events).hex_encode()
	return state

func validate(state: Variant, motion: ActorMotion) -> String:
	if not state is Dictionary or state.size() != INT_FIELDS.size() + 2:
		return "saved native melee fields differ"
	for key: String in INT_FIELDS:
		if not _integer(state.get(key)) or int(state[key]) < 0 or int(state[key]) > 2147483647:
			return "invalid saved native melee %s" % key
	if int(state["phase"]) not in [0, 3] or int(state["substate"]) not in [0, 1, 2] \
			or state["byte396"] > 1 or int(state["byte397"]) not in [0, 1, 3, 7] \
			or state["byte398"] > 255 or state["skill_mode"] > 255 \
			or not is_finite(Common.float64_value(state.get("scale"))):
		return "saved native melee phase/latches differ"
	if state["phase"] == 3 and (motion == null or state["source_id"] <= 0 \
			or state["target_id"] <= 0 or state["source_id"] == state["target_id"] \
			or state["substate"] == 1 and not (motion.owns_control(int(state["control_identity"])) \
				or state["control_identity"] == 0 and motion.can_retain_attack_control(int(state["motion_id"])))):
		return "saved native melee actor/control binding differs"
	var encoded: Variant = state.get("pending_events")
	if not encoded is String or encoded.length() % 2 != 0 or encoded.length() > 16777216:
		return "saved native melee pending encoding differs"
	var bytes: PackedByteArray = encoded.hex_decode()
	if bytes.hex_encode() != encoded:
		return "saved native melee pending encoding is not canonical"
	var events: Variant = bytes_to_var(bytes) # Objects are not allowed.
	if not events is Array:
		return "saved native melee pending events differ"
	var previous := 0
	for event: Variant in events:
		if not event is Dictionary or not _integer(event.get("serial")) \
				or int(event["serial"]) <= previous or int(event["serial"]) > int(state["event_serial"]) \
				or event.get("source_id") != state["source_id"] or event.get("target_id") != state["target_id"] \
				or event.get("generation") != state["generation"] or event.get("event_kind") != 5 \
				or event.get("marker") not in [1, 2] or not event.get("profile") is Dictionary \
				or not event.get("source_operands") is Dictionary:
			return "saved native melee pending event identity differs"
		previous = int(event["serial"])
	return ""

func restore(state: Dictionary, motion: ActorMotion) -> String:
	var reason := validate(state, motion)
	if not reason.is_empty():
		return reason
	for key: String in INT_FIELDS:
		set(key, int(state[key]))
	scale = Common.float64_value(state["scale"])
	pending_events.clear()
	var events: Array = bytes_to_var(String(state["pending_events"]).hex_decode())
	for event: Dictionary in events:
		pending_events.append(event)
	_motion = motion
	return ""

static func _integer(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) == int(value)

static func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))
