extends RefCounted
## Gold 82F2D06 reserves kind823 identities while the cast control owns the actor.
## Once released, drops belong to the world, not to that control or its listener.
const Drop := preload("res://world/native_meteor_drop.gd")
const ACTION := "positioned_meteor"
const FLIGHTS := "meteor_flights"
const SLOTS := 20
const INTERIOR := Rect2i(120, 120, 343220, 343220)


static func begin(session, actor: ActorState, packet: Dictionary, apply: bool) -> bool:
	var motion := actor.native_motion
	var runtime := actor.native_runtime
	var center: Vector2i = packet["raw"]
	if packet["layer"] != 0 or not INTERIOR.has_point(center) or motion == null \
			or actor.support_ref != 0 or actor.support_layer != 0 or (actor.native_flags & 2) != 0 \
			or runtime.has(ACTION) or runtime["secondary"] != 0 \
			or actor.native_movement.state252 not in [0, 1, 6, 11] \
			or runtime["multiplayer"] or (runtime["flags512"] & 0x10) != 0 \
			or not runtime["relations924"].is_empty(): return false
	var rank: int = session.positioned_source_rank(actor, 26)
	var count: int = session._art_data.positioned_spell(26, rank).get("meteor_count", 0)
	var rate: int = actor.native_profile.get("defence", 0)
	if count < 1 or count > SLOTS or rate < 100 or rate > 260 \
			or not is_finite(session._native_balance.npc_spell_power(rank)): return false
	var pose := 154 if actor.native_type in [182, 183] else (81 if runtime["class"] == 10 else 157)
	var descriptor := motion.descriptor(pose)
	if descriptor.is_empty():
		var window := motion.control_window(true)
		if float(window["end"]) - float(window["start"]) <= 1000.0: return false
	if not apply: return true
	var control := 0 if descriptor.is_empty() else motion.start_attack(pose, rate, 1.0, runtime["multiplier713"], 0.2)
	if not descriptor.is_empty() and control <= 0: return false
	var first: int = session._allocate_native_reference()
	session.native_next_reference += SLOTS - 1
	actor.heading = Vector2.ZERO
	actor.native_movement.stop()
	actor.native_movement.state252 = 6
	actor.native_movement.substate254 = 1
	runtime["secondary"] = 4
	runtime["state336"] = 4
	runtime["state338"] = 1
	runtime["flags512"] |= 0x10
	runtime[ACTION] = {"control": control, "center": center, "rank": rank, "rate": rate,
		"first": first, "released": false}
	return true


static func windup(session, actor: ActorState) -> void:
	var spell: Dictionary = actor.native_runtime[ACTION]
	var control: int = spell["control"]
	if control != 0 and not actor.native_motion.owns_control(control):
		clear(actor)
		return
	var window := actor.native_motion.control_window(true)
	if control != 0 and (actor.native_motion.pending_control() or window["identity"] != control): return
	if not spell["released"]:
		if control != 0 and float(window["remaining"]) >= float(window["duration"]) * 0.5: return
		_launch(session, actor, spell)
		spell["released"] = true
		actor.native_runtime["state338"] = 4 if control != 0 else 1
	if control != 0:
		if float(window["remaining"]) >= 0.3: return
		actor.native_motion.finish_attack(control, spell["rate"])
	clear(actor)


static func clear(actor: ActorState) -> void:
	var runtime := actor.native_runtime
	runtime.erase(ACTION)
	runtime["flags512"] &= ~0x10
	if actor.native_movement.state252 == 6 and runtime["secondary"] == 4:
		actor.native_movement.state252 = 0
		actor.native_movement.substate254 = 0
		runtime["secondary"] = 0
		runtime["state336"] = 0
		runtime["state338"] = 0


static func _launch(session, actor: ActorState, spell: Dictionary) -> void:
	var rank: int = spell["rank"]
	var count: int = session._art_data.positioned_spell(26, rank)["meteor_count"]
	var fields: Dictionary = actor.native_profile["native_fields"]
	var channels := Vector4.ZERO
	for i in 4:
		channels[i] = float(fields[150 + 4 * i]) + float(fields[182 + 4 * i])
	var active: Array = session.native_source_context.get_or_add(FLIGHTS, [])
	for i in count:
		var x: int = session.ambient.draw()
		var y: int = session.ambient.draw()
		var crater: int = session.ambient.draw() & 1
		var delay: int = session.ambient.draw()
		var yaw: float = session.ambient.draw() * 0.0000000029258362
		var pitch: float = session.ambient.draw() * 0.0000000029258362
		var drop := Drop.start(spell["center"], Vector3i(x, y, delay), session.ambient.detail_level)
		drop.merge({"id": int(spell["first"]) + i, "source_id": actor.id, "source_ref": actor.native_reference,
			"rank": rank, "channels": channels, "crater": crater, "angles": Vector2(yaw, pitch)})
		active.append(drop)


static func flight(session, elapsed: float) -> void:
	var active: Array = session.native_source_context[FLIGHTS]
	var draw := Callable(session.ambient, "draw")
	var i := 0
	while i < active.size():
		var drop: Dictionary = active[i]
		var phase: int = drop["phase"]
		if Drop.advance(drop, elapsed, draw):
			_impact(session, drop)
		elif phase == 0 and drop["phase"] == 1:
			var gain := float(int(session.ambient.draw()) % 10) * 0.022222223 + 0.40000001
			var sample := 2024 if (int(session.ambient.draw()) & 1) != 0 else 2025
			session.meteor_fall.emit(drop["id"], sample, gain, drop["point"])
		if Drop.retired(drop):
			active.remove_at(i)
		else:
			i += 1
	if active.is_empty(): session.native_source_context.erase(FLIGHTS)


static func _impact(session, drop: Dictionary) -> void:
	var source: ActorState = session.registry.get_actor(drop["source_id"])
	# 819A932 rejects a still-present dead caster. The native stale-ref distance
	# check has not been mounted, so only live source recipients are admitted here.
	if not session._native_alive(source) or source.native_reference != drop["source_ref"]: return
	var radius: float = session._native_items.shadow_radius_of(823)
	var point: Vector2i = drop["point"]
	var rank: int = drop["rank"]
	var raw: Vector4i = session._art_data.meteor_damage_channels(rank)
	var power: float = session._native_balance.npc_spell_power(rank)
	for i in 4:
		raw[i] = mini(65534, int(float(raw[i]) * drop["channels"][i] * power))
	for id: int in session.registry.ids():
		var target: ActorState = session.registry.get_actor(id)
		if source == target or not session._native_alive(target) or target.native_runtime.is_empty() \
				or target.support_ref != 0 or target.support_layer != 0 or (target.native_flags & 4) != 0: continue
		var reach: float = radius + session._native_items.shadow_radius_of(target.native_type)
		if (target.native_movement.world_position - point).length_squared() >= reach * reach: continue
		if not session._source_event_adapter._hostility(target, source).get("hostile", false): continue
		session._receive_meteor(source, target, raw)


static func valid_action(runtime: Dictionary, movement: Dictionary, motion: Variant, next_ref: int) -> bool:
	if not runtime.has(ACTION): return true
	var spell: Variant = runtime[ACTION]
	if not spell is Dictionary or spell.size() != 6 or runtime.get("origin") != "authored" \
			or not spell.get("center") is Vector2i or not INTERIOR.has_point(spell["center"]) \
			or not _in(spell.get("rank"), 1, 65535) or not _in(spell.get("rate"), 100, 260) \
			or not _in(spell.get("first"), 17, next_ref - SLOTS) \
			or not spell.get("released") is bool or not _in(spell.get("control"), 0, 0x7fffffff) \
			or not motion is Dictionary or not runtime.get("flags512") is int: return false
	var control: int = spell["control"]
	return movement.get("state252") == 6 and runtime.get("secondary") == 4 \
		and (runtime["flags512"] & 0x10) != 0 \
		and ((control == 0 and not spell["released"]) or control in [motion.get("active_identity"),
			motion.get("queued_identity"), motion.get("request_identity")])


static func valid_flights(value: Variant, actors: Dictionary, refs: Dictionary, next_ref: int) -> bool:
	if not value is Array or value.is_empty(): return false
	var seen := {}
	for drop: Variant in value:
		if not Drop.valid(drop) or drop.size() != 15 or not _in(drop.get("id"), 17, next_ref - 1) \
				or seen.has(drop["id"]) or refs.has(drop["id"]) \
				or not _in(drop.get("source_ref"), 17, next_ref - 1) \
				or not _in(drop.get("source_id"), 1, 0x7fffffff) or not _in(drop.get("rank"), 1, 65535) \
				or not _in(drop.get("crater"), 0, 1) or not drop.get("angles") is Vector2 \
				or not drop["angles"].is_finite() or not drop.get("channels") is Vector4 \
				or not drop["channels"].is_finite(): return false
		var source: Dictionary = actors.get(drop["source_id"], {})
		if (source.is_empty() and refs.has(drop["source_ref"])) or (not source.is_empty() \
				and source["native_source"]["reference"] != drop["source_ref"]): return false
		seen[drop["id"]] = true
	return true


static func _in(value: Variant, low: int, high: int) -> bool:
	return value is int and value >= low and value <= high
