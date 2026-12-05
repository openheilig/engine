extends RefCounted
## 817227B/82F2B68/82F2D06: event261 owns primary6 and secondary4.
## The 774 emitter, not the animation release, owns the actual relocation.
const Phase := preload("res://world/native_teleport_phase.gd")
const ACTION := "positioned_teleport"


static func begin(session, actor: ActorState, packet: Dictionary, apply: bool) -> bool:
	var motion := actor.native_motion
	var runtime := actor.native_runtime
	var raw: Vector2i = packet["raw"]
	if packet["layer"] != 0 or (raw.x < 0) != (raw.y < 0) or motion == null \
			or actor.support_ref != 0 or actor.support_layer != 0 or runtime.has(ACTION) \
			or session.sim.walk == null or session.sim.interior == null \
			or (runtime["secondary"] != 0 and not (raw.x < 0 and runtime["secondary"] == 7)) \
			or (actor.native_movement.state252 not in [0, 1, 6, 11] \
				and not (raw.x < 0 and runtime.get("handle") == "res:17793" \
					and actor.native_type == 223 and actor.native_movement.state252 == 4)) \
			or runtime["multiplayer"] or (runtime["flags512"] & 0x10) != 0 \
			or not runtime["relations924"].is_empty(): return false
	var target := raw.abs()
	if raw.x >= 0:
		var rank: int = session.positioned_source_rank(actor, 1)
		var parameters: Dictionary = session._art_data.positioned_spell(1, rank)
		if parameters.is_empty(): return false
		target = _ground_ray(session, actor, raw, parameters["range_steps"])
	if _landing_support(session, actor, target) < 0: return false
	var pose := 154 if actor.native_type in [182, 183] else (81 if runtime["class"] == 10 else 163)
	var descriptor := motion.descriptor(pose)
	var window := motion.control_window(true)
	# 82D81DE does not replace a control if the requested clip is missing.
	# 82FA326 then consumes a retained native control longer than 1000 seconds.
	if descriptor.is_empty() and float(window["end"]) - float(window["start"]) <= 1000.0: return false
	var rate: int = actor.native_profile.get("defence", 0)
	if rate <= 0: return false
	if not apply: return true
	var control := 0 if descriptor.is_empty() else motion.start_attack(pose, rate, 1.0, runtime["multiplier713"], 0.2)
	if not descriptor.is_empty() and control <= 0: return false
	actor.heading = Vector2.ZERO
	actor.native_pursuit.clear()
	actor.native_movement.stop()
	actor.native_movement.state252 = 6
	actor.native_movement.substate254 = 1
	runtime["secondary"] = 4
	runtime["state336"] = 4
	runtime["state338"] = 1
	runtime["flags512"] |= 0x10
	runtime[ACTION] = {"control": control, "source": actor.native_movement.world_position,
		"target": target, "rate": rate, "phase": PackedFloat32Array(), "spark_age": 0.0}
	return true


static func _landing_support(session, actor: ActorState, target: Vector2i) -> int:
	var cell := Movement.native_cell(target)
	var ground: Dictionary = session.sim.native_recovery_position(actor, cell, 0)
	if ground.has("error"): return -1
	if ground.get("accepted", false): return 0
	# Event 8 inserts via 811577A, which can resolve a first-child relation on
	# a class-1/2 parent without changing the authored layer byte.
	var child: int = session.sim.interior.initial_support_ref(cell, actor.native_type, 0)
	return child if child != 0 else -1


static func _ground_ray(session, actor: ActorState, raw: Vector2i, steps: int) -> Vector2i:
	var stand := func(point: Vector2i) -> bool:
		var cell := Movement.native_cell(point)
		return session.sim.walk.is_open_at_support(cell.x, cell.y, 0, 0)
	var passage := func(point: Vector2i) -> bool:
		if stand.call(point): return true
		var tile: PackedByteArray = session.sim.interior.cell_data(Movement.native_cell(point))
		return tile.size() == Sacred.CELL and (tile[31] & 15) == 2
	return Phase.landing(actor.native_movement.world_position, raw, steps, true, passage, stand)


static func tick(session, actor: ActorState, elapsed: float) -> void:
	var runtime := actor.native_runtime
	var spell: Dictionary = runtime[ACTION]
	var phase: PackedFloat32Array = spell["phase"]
	if phase.is_empty():
		var control: int = spell["control"]
		var window := actor.native_motion.control_window(true)
		if control != 0:
			if not actor.native_motion.owns_control(control):
				_clear(actor)
				return
			if actor.native_motion.pending_control() or window["identity"] != control \
					or window["remaining"] >= window["duration"]: return
			actor.native_motion.finish_attack(control, spell["rate"])
		spell["phase"] = Phase.start()
		actor.native_movement.state252 = 0
		actor.native_movement.substate254 = 0
		runtime["secondary"] = 0
		runtime["state336"] = 0
		runtime["state338"] = 0
		return
	if elapsed <= 1.0:
		spell["spark_age"] = float(spell.get("spark_age", 0.0)) + elapsed * spell["rate"] * 0.009999999776482582
	if Phase.advance(phase, elapsed, spell["rate"] * 0.009999999776482582):
		var target: Vector2i = spell["target"]
		var support := _landing_support(session, actor, target)
		if support >= 0:
			actor.native_movement.bind_native_position(target, actor.facing)
			actor.cell = Movement.world_to_cell(target)
			actor.support_ref = support
			actor.movement_phase = 0
			actor.direct_movement = false
			session._stamp_native_cell(actor)
			session.sync_remote_valor_listener(actor, session.registry.get_actor(session.player_id))
		runtime["flags512"] &= ~0x10
	if phase[0] == Phase.RETIRED: runtime.erase(ACTION)


static func _clear(actor: ActorState) -> void:
	var runtime := actor.native_runtime
	runtime.erase(ACTION)
	runtime["flags512"] &= ~0x10
	if actor.native_movement.state252 == 6 and runtime["secondary"] == 4:
		actor.native_movement.state252 = 0
		actor.native_movement.substate254 = 0
		runtime["secondary"] = 0
		runtime["state336"] = 0
		runtime["state338"] = 0


static func valid(runtime: Dictionary, movement: Dictionary, motion: Variant) -> bool:
	if not runtime.has(ACTION): return true
	if not runtime.get("flags512") is int or not runtime.get("secondary") is int: return false
	var spell: Variant = runtime[ACTION]
	if not spell is Dictionary or spell.size() not in [5, 6] or runtime.get("origin") != "authored" \
			or not spell.get("target") is Vector2i or not spell.get("source") is Vector2i \
			or not spell.get("phase") is PackedFloat32Array or not spell.get("rate") is int \
			or spell["rate"] < 1 or spell["rate"] > 260 or not spell.get("control") is int \
			or spell["control"] < 0 or not motion is Dictionary: return false
	var age: Variant = spell.get("spark_age", 0.0)
	if not age is float or not is_finite(age) or age < 0.0: return false
	for key: String in ["source", "target"]:
		if not Rect2i(0, 0, 6400, 6400).has_point(Movement.native_cell(spell[key])): return false
	var phase: PackedFloat32Array = spell["phase"]
	if phase.is_empty():
		return movement.get("state252") == 6 and runtime["secondary"] == 4 \
			and (runtime["flags512"] & 0x10) != 0 and (spell["control"] == 0 \
				or spell["control"] in [motion.get("active_identity"), motion.get("queued_identity"), motion.get("request_identity")])
	if phase.size() != 4 or phase[0] < 0 or phase[0] >= Phase.RETIRED or phase[0] != floorf(phase[0]): return false
	for value: float in phase:
		if not is_finite(value): return false
	return ((runtime["flags512"] & 0x10) != 0) == (phase[0] < 3)
