extends RefCounted
##1071:8312C1C controls/markers/subtype15.18:82FAAF0 pose163 and
##82FA326 remaining-fraction0.56 trigger. Actor runtime owns both; Sim clocks them.
const Talk := preload("res://world/talk_command.gd")

## Read-only controller availability is shared with cursor admission.
static func admission(session, actor: ActorState, art_id: int) -> Dictionary:
	var mode := actor.native_motion.weapon_mode
	if art_id == 1071 and mode in [7, 12]:
		# 8197C8A row 4: SERAPHIM has only the base control for these modes.
		var ranged_motion := 114 if mode == 7 else 139
		var descriptor := actor.native_motion.descriptor(ranged_motion)
		if not is_finite(float(descriptor.get("release_property", NAN))):
			return {"ok": false, "error": "Ranged Attack has no readable native release control."}
		return {"ok": false, "error": "Ranged Attack requires type3079 flight and collision in secondary5."}
	var motion: int = 163 if art_id == 18 else {2: 212, 4: 214, 8: 216}.get(mode, 211)
	if art_id == 1071:
		var markers: Array[float] = session.native_models().native_art_impacts(actor.native_motion.model_entry, motion)
		if markers.is_empty(): return {"ok": false, "error": "The owned Attack control has no complete marker table."}
	elif actor.native_motion.descriptor(motion).is_empty():
		return {"ok": false, "error": "The owned Irritation cast control is unavailable."}
	return {"ok": true, "motion": motion}

static func begin(session, actor: ActorState, target: ActorState, art_id: int) -> Dictionary:
	var admitted := admission(session, actor, art_id)
	if not admitted["ok"]:
		return admitted
	var motion: int = admitted["motion"]
	var multiplier := float(actor.native_runtime["multiplier713"]) * (0.73000002 if motion == 211 else 1.0)
	session.cancel_talk()
	session.cancel_attack(actor.id)
	session._stop_talk_movement()
	session.pending_pickup_id = 0
	var percentage := int(actor.native_profile["defence" if art_id == 18 else "attack"])
	var control := actor.native_motion.start_attack(motion, percentage,
		float(actor.native_runtime["speed528"]), multiplier, 0.2 if art_id == 18 else 0.5)
	if control == 0: return {"ok": false, "error": actor.native_motion.error}
	actor.native_runtime["art_action"] = {"id": art_id, "target": target.id,
		"target_ref": target.native_reference, "control": control, "motion": motion, "strike": 0}
	var secondary := 4 if art_id == 18 else 9
	actor.native_runtime["secondary"] = secondary
	actor.native_runtime["state336"] = secondary
	actor.native_runtime["state338"] = 1
	actor.native_target_id = target.id
	actor.native_movement.stop()
	actor.heading = Vector2.ZERO
	actor.native_movement.state252 = 6 if art_id == 18 else 11
	actor.native_movement.substate254 = 1
	var delta := target.native_movement.world_position - actor.native_movement.world_position
	if delta != Vector2i.ZERO: actor.facing = Vector2(delta).normalized()
	return {"ok": true, "art": art_id}

static func finish(actor: ActorState) -> void:
	var state: Dictionary = actor.native_runtime.get("art_action", {})
	if state.is_empty(): return
	actor.native_motion.finish_attack(int(state["control"]), int(actor.native_profile["attack"]))
	actor.native_runtime.erase("art_action")
	actor.native_runtime["secondary"] = 0
	actor.native_runtime["state336"] = 0
	actor.native_runtime["state338"] = 0
	actor.native_target_id = 0
	actor.native_movement.state252 = 0
	actor.native_movement.substate254 = 0

static func tick(session, actor: ActorState) -> String:
	var state: Dictionary = actor.native_runtime["art_action"]
	if not actor.native_motion.owns_control(int(state["control"])):
		finish(actor)
		return ""
	var target: ActorState = session.registry.get_actor(int(state["target"]))
	if target == null or target.native_reference != int(state["target_ref"]) or not session.is_hostile(target.id):
		target = _next_melee_target(session, actor) if int(state["id"]) == 1071 else null
		if target == null:
			finish(actor)
			return ""
		state["target"] = target.id
		state["target_ref"] = target.native_reference
		actor.native_target_id = target.id
		var delta := target.native_movement.world_position - actor.native_movement.world_position
		if delta != Vector2i.ZERO: actor.facing = Vector2(delta).normalized()
	if int(state["id"]) == 18: return _tick_irritation(session, actor, target, state)
	if not _within_melee_reach(actor, target):
		finish(actor)
		return ""
	var window := actor.native_motion.control_window(int(state["strike"]) > 0)
	if int(window["identity"]) != int(state["control"]) or actor.native_motion.pending_control(): return ""
	var markers: Array[float] = session.native_models().native_art_impacts(actor.native_motion.model_entry, int(state["motion"]))
	var index := int(state["strike"])
	if index >= markers.size():
		finish(actor)
		return ""
	var duration := float(window["duration"])
	if duration <= 0: return "Attack control has no positive native duration."
	if float(window["remaining"]) / duration >= 1.0 - markers[index]: return ""
	var context: Dictionary = session._melee_context(actor, target, true)
	if context.has("error"): return str(context["error"])
	if not context["los"]:
		finish(actor)
		return ""
	# Profile refresh replaces runtime dictionaries; advance the current owner.
	state = actor.native_runtime["art_action"]
	var art := {}
	for row: Dictionary in actor.native_runtime["combat_arts"]:
		if int(row["id"]) == 1071: art = row
	if art.is_empty(): return "Attack control lost its learned art."
	var factor: float = session._art_data.effect(1071, int(art["level"]), int(art["temp"]))
	if not is_finite(factor) or factor <= 0: return "Attack has an invalid source scale."
	state["strike"] = index + 1 # Own the marker before a hit can invoke a callback or save.
	if index == 0: charge(actor, art)
	actor.native_melee.event_serial += 1
	var event := {"source_operands": context["event_operands"], "payload_kind": 15,
		"scale": factor, "skill_mode": 0, "skill_id": 1071,
		"weapon_mode": actor.native_motion.weapon_mode, "serial": actor.native_melee.event_serial}
	event["attack_payload"] = session._build_native_attack_payload(event, actor)
	session._receive_attack(event, actor, target)
	return ""

static func _within_melee_reach(actor: ActorState, target: ActorState) -> bool:
	var reach := (Talk.body_radius(actor.native_type, actor.native_motion.weapon_mode)
		+ Talk.body_radius(target.native_type, target.native_motion.weapon_mode)) / 2 + 45
	return Talk.raw_distance(actor.native_movement.world_position, target.native_movement.world_position) <= reach


static func _next_melee_target(session, actor: ActorState) -> ActorState:
	var best: ActorState
	var best_distance := INF
	for id: int in session.registry.ids():
		if not session.is_hostile(id): continue
		var candidate: ActorState = session.registry.get_actor(id)
		if candidate.native_motion == null or candidate.support_layer != actor.support_layer \
				or not candidate.native_movement.positioned or not _within_melee_reach(actor, candidate):
			continue
		var distance := Vector2(candidate.native_movement.world_position - actor.native_movement.world_position).length_squared()
		if distance >= best_distance: continue
		var sight: Dictionary = session._native_los(actor, candidate)
		if not sight.get("los", false): continue
		best = candidate
		best_distance = distance
	return best

static func charge(actor: ActorState, selected: Dictionary) -> void:
	var kind := 1 if int(selected["id"]) in [1019, 1085, 1086, 1087] else int(selected["kind"])
	var delta := float(selected["total"])
	if (int(actor.native_runtime["block_flags"]) & (8 if kind == 1 else 4)) != 0: delta *= 0.8
	for row: Dictionary in actor.native_runtime["combat_arts"]:
		var row_kind := 1 if int(row["id"]) in [1019, 1085, 1086, 1087] else int(row["kind"])
		if row_kind == kind:
			row["remaining"] = PackedFloat32Array([clampf(float(row["remaining"]) + delta, 0.0, float(row["total"]))])[0]

static func validate(state: Variant) -> String:
	if not state is Dictionary or state.size() != 6: return "Saved art control has an invalid shape."
	for key in ["id", "target", "target_ref", "control", "motion", "strike"]:
		if not state.get(key) is int: return "Saved art control requires integer operands."
	if state["id"] not in [1071, 18] or state["target"] <= 0 or state["target_ref"] <= 0 or state["control"] <= 0:
		return "Saved art control has invalid identity."
	if (state["id"] == 1071 and (state["motion"] not in [211,212,214,216] or state["strike"] < 0 or state["strike"] > 24)) \
			or (state["id"] == 18 and (state["motion"] != 163 or state["strike"] not in [0, 1])):
		return "Saved art control has invalid motion or progress."
	return ""

static func _tick_irritation(session, actor: ActorState, target: ActorState, state: Dictionary) -> String:
	# 82FA326 receives the original clip timestamps even if one update overshoots its end.
	var window := actor.native_motion.control_window(true)
	if window["identity"] != state["control"] or actor.native_motion.pending_control(): return ""
	var duration := float(window["duration"])
	if duration <= 0: return "Irritation control has no positive duration."
	if int(state["strike"]) == 0 and float(window["remaining"]) / duration < 0.5600000000000001:
		var art := {}
		for row: Dictionary in actor.native_runtime["combat_arts"]:
			if int(row["id"]) == 18: art = row
		if art.is_empty(): return "Irritation lost its learned row."
		state["strike"] = 1
		var reason: String = session._apply_irritation(actor, target, art)
		if not reason.is_empty(): return reason
		charge(actor, art)
	if int(state["strike"]) == 1 and float(window["remaining"]) < 0.3: finish(actor)
	return ""
