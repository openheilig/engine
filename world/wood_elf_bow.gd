extends RefCounted
## 81D257A -> 81D3352 -> 834E88A/834AD60, ordinary local Wood Elf bow.
const Geometry := preload("res://view/native_actor_shadow.gd")
const Talk := preload("res://world/talk_command.gd")
const TYPE := 3070
const SPEED := 600.0
const LIFE := 1.5
const RANGE := 650 # 81D257A idle targeted upper bound: 250 + 0x190.
const MAX_ACTIVE := 16
const BOW := 7902
const MOTION := 114

static func supports(session, actor: ActorState) -> bool:
	return actor.id == session.player_id and actor.native_type == 5 and actor.native_motion != null \
		and actor.native_motion.weapon_mode == 7 and (actor.native_flags & 0x2002) == 0

static func admit(session, actor: ActorState, target: ActorState) -> String:
	if not session.game_active or not session.native_pose_anchor.is_valid(): return "The shortbow requires its live pose and world owners."
	if not actor.native_movement.positioned or not target.native_movement.positioned \
			or actor.support_layer != 0 or target.support_layer != 0 or actor.support_ref != 0 or target.support_ref != 0:
		return "This shortbow path is only supported on ordinary ground."
	if Talk.raw_distance(actor.native_movement.world_position, target.native_movement.world_position) > RANGE:
		return "The target is out of shortbow range."
	if target.native_motion == null or not session._native_los(actor, target).get("los", false):
		return "The target is not visible to the shortbow."
	if actor.native_motion.descriptor(MOTION).is_empty(): return "The owned shortbow release motion is unavailable."
	return ""

static func begin(session, actor: ActorState, target: ActorState) -> String:
	var ref := 0
	for item: ItemInstances.Instance in session.items.all_instances():
		if item.owner_id == actor.id and item.location == ItemInstances.Location.EQUIPPED:
			if item.slot == 13: return "This shortbow path requires a single equipped bow."
			if item.slot == 12 and item.definition_id == BOW: ref = item.source_ref
	if ref <= 0: return "This shortbow path requires the Wood Elf's owned starter bow."
	var control := actor.native_motion.start_attack(MOTION, int(actor.native_profile["attack"]),
		float(actor.native_runtime["speed528"]), float(actor.native_runtime["multiplier713"]), 0.25)
	if control <= 0: return actor.native_motion.error
	actor.native_target_id = target.id
	actor.native_runtime["bow_action"] = {"target_ref": target.native_reference,
		"weapon_ref": ref, "control": control, "released": false}
	actor.native_runtime["secondary"] = 5
	actor.native_runtime["state336"] = 5
	actor.native_runtime["state338"] = 1
	var delta := target.native_movement.world_position - actor.native_movement.world_position
	if delta != Vector2i.ZERO: actor.facing = Vector2(delta).normalized()
	return ""

static func cancel(actor: ActorState) -> void:
	if not actor.native_runtime.has("bow_action"): return
	if actor.native_motion != null:
		actor.native_motion.interrupt_control(int(actor.native_runtime["bow_action"]["control"]))
	actor.native_runtime.erase("bow_action")

static func windup(session, actor: ActorState) -> void:
	var state: Dictionary = actor.native_runtime["bow_action"]
	var motion := actor.native_motion
	var target: ActorState = session.registry.get_actor(actor.native_target_id)
	if not supports(session, actor) or not motion.owns_control(state.control):
		session.cancel_attack(actor.id)
		return
	if not state.released and (not session.is_hostile(actor.native_target_id) or target.native_reference != state.target_ref):
		session.cancel_attack(actor.id)
		return
	var window := motion.control_window(true)
	if int(window.identity) != state.control: return
	if state.released:
		if float(window.remaining) > 0.0: return
		session.cancel_attack(actor.id)
		return
	var fraction := 1.0 - float(motion.descriptor(MOTION)["release_property"])
	if fraction <= 0.0: fraction = 0.5
	if float(window.duration) <= 0.0 or float(window.remaining) / float(window.duration) > fraction: return
	var problem := admit(session, actor, target)
	if not problem.is_empty():
		session.cancel_attack(actor.id)
		return
	var delta := target.native_movement.world_position - actor.native_movement.world_position
	if delta != Vector2i.ZERO: actor.facing = Vector2(delta).normalized()
	var start: Vector3 = session.native_pose_anchor.call(actor, "Bip01 L Hand")
	var aim: Vector3 = session.native_pose_anchor.call(target, "Bip01 Neck")
	var aim_xy := Geometry.lattice_to_native(Vector2(target.native_movement.world_position))
	aim.x = aim_xy.x
	aim.y = aim_xy.y
	if not start.is_finite() or not aim.is_finite() or start.is_equal_approx(aim) or session.bow_arrows.size() >= MAX_ACTIVE:
		session.error = "The shortbow could not sample its authored hand and target at release."
		session.cancel_attack(actor.id)
		return
	state.released = true
	actor.native_runtime["state338"] = 2
	var reference: int = session._allocate_native_reference()
	session.bow_arrows.append({"reference": reference, "owner": actor.native_reference,
		"target_ref": target.native_reference, "weapon_ref": state.weapon_ref,
		"position": start, "direction": (aim - start).normalized(), "remaining": LIFE})
	session.bow_released.emit(reference, actor.native_movement.world_position)

static func flight(session, dt: float) -> void:
	var owner: ActorState = session.registry.get_actor(session.player_id)
	var projectile_radius: float = session._native_items.shadow_radius_of(TYPE)
	for index in range(session.bow_arrows.size() - 1, -1, -1):
		var arrow: Dictionary = session.bow_arrows[index]
		if session.sim.interior == null:
			session.bow_arrows.clear()
			return
		if owner == null or owner.native_reference != arrow.owner or float(arrow.remaining) <= 0.0:
			session.bow_arrows.remove_at(index)
			continue
		var start: Vector3 = arrow.position
		var end: Vector3 = start + arrow.direction * (SPEED * dt)
		var from_xy := Geometry.native_to_lattice(Vector3(start.x, start.y, 0))
		var to_xy := Geometry.native_to_lattice(Vector3(end.x, end.y, 0))
		var point := Vector2i(to_xy)
		var data: PackedByteArray = session.sim.interior.cell_data(Movement.native_cell(point))
		if data.size() != Sacred.CELL or (data[31] & 15) == 1 or ((data[31] & 15) != 2 and (data[30] & 8) != 0) \
				or end.z <= Geometry.support_height_native(point, data, 0, 0.0):
			session.bow_arrows.remove_at(index)
			continue
		var recipient: ActorState = null
		var first := INF
		# shortcut: actors in the committed registry, not ordered retail sector object vectors;
		# upgrade when mixed static/object contacts are mounted.
		for id: int in session.registry.ids():
			var actor: ActorState = session.registry.get_actor(id)
			if actor == owner or not session._native_alive(actor) or not session.ambient_actor_active(id) \
					or not actor.native_movement.positioned or actor.support_layer != 0 or actor.support_ref != 0 \
					or (actor.native_flags & 6) != 0: continue
			var radius: float = projectile_radius + session._native_items.shadow_radius_of(actor.native_type)
			var xy := Vector2(actor.native_movement.world_position)
			var closest := Geometry2D.get_closest_point_to_segment(xy, from_xy, to_xy)
			if xy.distance_squared_to(closest) >= radius * radius: continue
			if actor.native_reference == arrow.target_ref:
				recipient = actor
				break
			var distance := from_xy.distance_squared_to(closest)
			if distance < first:
				first = distance
				recipient = actor
		if recipient == null:
			arrow.position = end
			arrow.remaining = float(arrow.remaining) - dt
			continue
		# Retire before the event can kill, reward, or invoke a script callback.
		session.bow_arrows.remove_at(index)
		var reference: int = arrow.reference
		var previous := recipient.hp
		if session._native_alive(owner) and session.is_hostile(recipient.id) \
				and session._refresh_actor_profile(owner).is_empty() and session._refresh_actor_profile(recipient).is_empty():
			var event := {"serial": reference, "weapon_mode": 7, "payload_kind": 0, "skill_mode": 0,
				"source_operands": {"held": {"definition": BOW, "reference": arrow.weapon_ref}, "second_hand": 0}}
			event["attack_payload"] = session._build_native_attack_payload(event, owner)
			session._receive_attack(event, owner, recipient)
		session.bow_contact.emit(reference, recipient.id, previous - recipient.hp)

static func valid_arrow(row: Variant, hero_ref: int, next_ref: int) -> bool:
	if not row is Dictionary or row.size() != 7: return false
	for key in ["reference", "owner", "target_ref", "weapon_ref"]:
		if not row.get(key) is int or int(row[key]) <= 0 or int(row[key]) >= next_ref: return false
	return row.owner == hero_ref and row.position is Vector3 and row.position.is_finite() \
		and row.direction is Vector3 and row.direction.is_finite() and is_equal_approx(row.direction.length_squared(), 1.0) \
		and row.remaining is float and is_finite(row.remaining) and row.remaining >= -0.3 and row.remaining <= LIFE
