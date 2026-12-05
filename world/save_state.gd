class_name SaveState
extends RefCounted
## Engine-owned fragment8. Source reference/runtime, owned raw pursuit routes,
## action controls and once-only lethal stages accompany movement and clocks.
## Earlier representations are refused; validation precedes live mutation.

const SCHEMA := 8
const MAX_EXACT_ID := 9007199254740991
const Common := preload("res://formats/common.gd")
const ACTOR_FIELDS := ["id", "record_id", "native_type", "native_flags", "cell_x", "cell_y", "facing_x", "facing_y", "heading_x", "heading_y", "support_layer", "support_ref", "hp", "hp_max", "flags", "ticks", "movement_phase", "direct_movement", "local_command_direct", "native_movement", "native_motion", "native_source"]


static func snapshot(session: Dictionary) -> Dictionary:
	var reg: ActorRegistry = session["registry"]
	var sim: Sim = session.get("sim")
	var actors: Array = []
	for id in reg.ids():
		actors.append(actor_snapshot(reg.get_actor(id)))
	var quest: QuestLog = session.get("quest_log")
	var cast: Array = []
	var qcast := quest as QuestCast
	if qcast != null:
		for e in qcast.cast:
			var cell: Vector2i = e["cell"]
			var origin: Vector2i = e["spawn_world"]
			cast.append({"handle": e["handle"], "creature": e["creature"],
				"name": e["name"], "task": e["task"], "art": e["art"],
				"cell_x": cell.x, "cell_y": cell.y, "compass": e["compass"],
				"spawn_world": [origin.x, origin.y], "goto_set": e["goto_set"],
				"actor_id": int(e["actor_id"]), "deleted": bool(e["deleted"]),
				"creation": var_to_bytes(e["creation"]).hex_encode(), "main": int(e["main"]),
				"off": int(e["off"]), "layer": int(e.get("layer", 0)),
				"bootstrap": bool(e.get("bootstrap", false))})
	return {
		"schema": SCHEMA, "tick": sim.tick if sim != null else session.get("tick", 0),
		"tick_hz": sim.tick_hz if sim != null else session.get("tick_hz", Sim.TICK_HZ),
		"player_id": session.get("player_id", 0), "next_actor_id": reg.next_id(),
		"actors": actors, "quest_states": quest.vars() if quest != null else {},
		"quest_entered": Array(quest.entered_ids()) if quest != null else [], "cast": cast,
		"sim": _sim_snapshot(sim) if sim != null else null,
	}
static func actor_snapshot(a: ActorState) -> Dictionary:
	return {"id": a.id, "record_id": a.record_id,
		"native_type": a.native_type, "native_flags": a.native_flags,
		"cell_x": a.cell.x, "cell_y": a.cell.y,
		"facing_x": a.facing.x, "facing_y": a.facing.y,
		"heading_x": a.heading.x, "heading_y": a.heading.y,
		"support_layer": a.support_layer, "support_ref": a.support_ref,
		"hp": a.hp, "hp_max": a.hp_max, "flags": a.flags,
		"ticks": a.ticks_simulated, "movement_phase": a.movement_phase,
		"direct_movement": a.direct_movement,
		"local_command_direct": a.local_command_direct,
		"native_movement": a.native_movement.snapshot(),
		"native_motion": a.native_motion.snapshot() if a.native_motion != null else null,
		"native_source": a.native_snapshot()}



static func _sim_snapshot(sim: Sim) -> Dictionary:
	var state := {"tick": sim.tick, "tick_hz": sim.tick_hz,
		"last_elapsed": Common.float64_hex(sim.last_elapsed), "capped_elapsed": Common.float64_hex(sim.capped_elapsed),
		"counter_rate": Common.float64_hex(sim.counter_rate),
		"focus_actor_id": sim.focus_actor_id, "pending_goal_actor_id": sim.pending_goal_actor_id,
		"pending_goal": [sim.pending_goal.x, sim.pending_goal.y],
		"pending_goal_tick": sim.pending_goal_tick,
		"pending_origin_offset": [sim.pending_origin_offset.x, sim.pending_origin_offset.y],
		"path_step": sim._path_step,
		"path_window": sim.path_window.snapshot() if sim.path_window != null else null}
	if sim.point_destination_raw != PathWindow.NO_GOAL:
		state["point_destination_raw"] = [sim.point_destination_raw.x, sim.point_destination_raw.y]
	return state


static func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


static func _integer(value: Variant, minimum: int = 0, maximum: int = MAX_EXACT_ID) -> bool:
	return _number(value) and value >= minimum and value <= maximum and value == int(value)


static func _pair(value: Variant) -> bool:
	return value is Array and value.size() == 2 and _integer(value[0], -2147483648, 2147483647) and _integer(value[1], -2147483648, 2147483647)


static func _keys(value: Variant, keys: Array) -> bool:
	if not value is Dictionary or value.size() != keys.size():
		return false
	for key in keys:
		if not value.has(key):
			return false
	return true


static func _validate_motion_fields(state: Variant) -> String:
	var keys: Array = ActorMotion.INTEGER_FIELDS + ActorMotion.FLOAT_FIELDS
	if not _keys(state, keys):
		return "saved native motion fields differ"
	for key: String in ActorMotion.INTEGER_FIELDS:
		# weapon_mode13 is Gold's pistol column (87938E0); 14 stays refused.
		var maximum := 13 if key == "weapon_mode" else (2 if key == "mode" else 2147483647)
		if not _integer(state[key], 1 if key == "mode" else 0, maximum):
			return "invalid saved native motion " + key
	for key: String in ActorMotion.FLOAT_FIELDS:
		var value := Common.float64_value(state[key])
		if not is_finite(value) or value < 0.0 and key not in ["active_start", "queued_start"]:
			return "invalid exact saved native control " + key
	if Common.float64_value(state["game_speed"]) <= 0.0:
		return "invalid saved native motion GameSpeed"
	return ""


static func _validate_sim(state: Variant, snap: Dictionary, session: Dictionary, ids: Dictionary) -> String:
	var sim: Sim = session.get("sim")
	if state == null:
		return "saved simulation state is missing" if sim != null else ""
	if sim == null:
		return "saved simulation requires a live Sim"
	var keys := ["tick", "tick_hz", "last_elapsed", "capped_elapsed", "counter_rate", "focus_actor_id",
		"pending_goal_actor_id", "pending_goal", "pending_goal_tick", "pending_origin_offset", "path_step", "path_window"]
	if state is Dictionary and state.has("point_destination_raw"):
		keys.append("point_destination_raw")
	if not _keys(state, keys):
		return "malformed saved simulation"
	if state["tick"] != snap["tick"] or state["tick_hz"] != snap["tick_hz"] or sim.tick_hz != int(snap["tick_hz"]):
		return "saved simulation clock differs"
	for key: String in ["tick", "tick_hz", "focus_actor_id", "pending_goal_actor_id", "path_step"]:
		if not _integer(state[key]):
			return "invalid saved simulation " + key
	if not _integer(state["pending_goal_tick"], -1) or (int(state["pending_goal_tick"]) != -1 and state["pending_goal_tick"] <= state["tick"]):
		return "invalid pending goal clock"
	for key: String in ["last_elapsed", "capped_elapsed"]:
		var elapsed := Common.float64_value(state[key])
		if not is_finite(elapsed) or elapsed < 0.0:
			return "invalid saved elapsed clock"
	var counter_rate := Common.float64_value(state["counter_rate"])
	if not is_finite(counter_rate) or counter_rate < 1.0:
		return "invalid saved native counter rate"
	for key: String in ["focus_actor_id", "pending_goal_actor_id"]:
		if state[key] != 0 and not ids.has(int(state[key])):
			return "saved simulation refers to absent actor"
	if not _pair(state["pending_goal"]) or not _pair(state["pending_origin_offset"]):
		return "invalid saved pending goal/origin"
	var no_goal := Vector2i(int(state["pending_goal"][0]), int(state["pending_goal"][1])) == PathWindow.NO_GOAL
	if no_goal != (state["pending_goal_actor_id"] == 0) or no_goal and state["pending_goal_tick"] != -1:
		return "saved pending goal lifecycle differs"
	if not no_goal and state["pending_goal_actor_id"] != state["focus_actor_id"]:
		return "saved goal does not belong to focus actor"
	if state.has("point_destination_raw"):
		var raw: Variant = state["point_destination_raw"]
		var goal: Variant = state["pending_goal"] if not no_goal else \
			state["path_window"].get("goal") if state["path_window"] is Dictionary else null
		if not _pair(raw) or not _pair(goal) or \
				Movement.native_cell(Vector2i(int(raw[0]), int(raw[1]))) != Vector2i(int(goal[0]), int(goal[1])):
			return "saved point destination is not in its route cell"
	if (state["path_window"] == null) != (sim.path_window == null):
		return "saved path window configuration differs"
	if state["path_window"] != null:
		var reason := PathWindow.validate_snapshot(state["path_window"])
		if not reason.is_empty():
			return reason
		if sim.interior != null and not sim.interior.support_is_valid(
				int(state["path_window"]["support_ref"]), int(state["path_window"]["support_layer"])):
			return "saved path has an unresolved authored support"
		var count: int = state["path_window"]["path"].size()
		if int(state["path_step"]) > PathWindow.WINDOW_EDGE * PathWindow.WINDOW_EDGE or (count > 0 and int(state["path_step"]) > count):
			return "saved path cursor exceeds path"
	return ""


## Factory contract: (incoming actor Dictionary, motion Dictionary) -> a NEW
## configured ActorMotion, or {error: String}. Null controls need no factory.
static func restore(snap: Dictionary, session: Dictionary) -> String:
	if not _integer(snap.get("schema"), 1) or snap["schema"] != SCHEMA:
		return "schema %s is not %d" % [str(snap.get("schema")), SCHEMA]
	for key: String in ["tick", "tick_hz", "player_id", "next_actor_id"]:
		if not _integer(snap.get(key), 1 if key in ["tick_hz", "next_actor_id"] else 0):
			return "invalid saved " + key
	if snap["tick_hz"] > 240:
		return "invalid saved tick rate"
	if not snap.get("actors") is Array or snap["actors"].size() > ActorRegistry.MAX_ACTORS:
		return "missing/oversized actors array"
	if not session.get("registry") is ActorRegistry:
		return "restore requires an actor registry"
	var staged := ActorRegistry.new()
	var ids := {}
	var previous_id := 0
	var factory: Variant = session.get("native_motion_factory")
	var motion_ids := {}
	var live_reg: ActorRegistry = session["registry"]
	for id: int in live_reg.ids():
		var live_motion := live_reg.get_actor(id).native_motion
		if live_motion != null:
			motion_ids[live_motion.get_instance_id()] = true
	for a: Variant in snap["actors"]:
		if not _keys(a, ACTOR_FIELDS):
			return "malformed actor fields"
		for field: String in ["id", "record_id", "native_type", "native_flags", "hp", "hp_max", "flags", "ticks", "support_layer", "support_ref", "movement_phase"]:
			var maximum := MAX_EXACT_ID
			if field in ["record_id", "native_type", "native_flags", "flags", "support_ref"]:
				maximum = 0xffffffff
			elif field == "support_layer":
				maximum = 15
			elif field == "movement_phase":
				maximum = 3
			if not _integer(a[field], 1 if field == "id" else 0, maximum):
				return "invalid actor " + field
		if a["id"] <= previous_id or a["id"] >= snap["next_actor_id"] or a["hp"] > a["hp_max"]:
			return "actor identity/watermark/health differs"
		for field: String in ["cell_x", "cell_y", "facing_x", "facing_y", "heading_x", "heading_y"]:
			if not _number(a[field]) or absf(float(a[field])) > 3.4028234663852886e38:
				return "invalid actor " + field
		if not a["direct_movement"] is bool or not a["local_command_direct"] is bool:
			return "invalid actor command/direct movement"
		var reason := Movement.validate(a["native_movement"])
		if not reason.is_empty():
			return reason
		var actor := ActorState.new()
		for field: String in ["id", "record_id", "native_type", "native_flags", "hp", "hp_max", "flags", "support_layer", "support_ref", "movement_phase"]:
			actor.set(field, int(a[field]))
		actor.ticks_simulated = int(a["ticks"])
		if actor.ticks_simulated > int(snap["tick"]) or int(a["native_movement"]["last_update"]) > int(snap["tick"]):
			return "saved actor update counter exceeds simulation clock"
		actor.cell = Vector2(float(a["cell_x"]), float(a["cell_y"]))
		actor.facing = Vector2(float(a["facing_x"]), float(a["facing_y"]))
		actor.heading = Vector2(float(a["heading_x"]), float(a["heading_y"]))
		actor.direct_movement = a["direct_movement"]
		actor.local_command_direct = a["local_command_direct"]
		reason = actor.native_movement.restore(a["native_movement"])
		if not reason.is_empty():
			return reason
		if actor.native_movement.positioned and actor.cell != Movement.world_to_cell(actor.native_movement.world_position):
			return "saved native position/cell projection differs"
		if a["native_motion"] != null:
			if not a["native_motion"] is Dictionary or not factory is Callable or not factory.is_valid():
				return "saved native motion requires a configured factory"
			reason = _validate_motion_fields(a["native_motion"])
			if not reason.is_empty():
				return reason
			var built: Variant = factory.call(a, a["native_motion"])
			if built is Dictionary:
				return str(built.get("error", "native motion factory refused")) if not str(built.get("error", "")).is_empty() else "native motion factory refused"
			if not built is ActorMotion:
				return "native motion factory did not produce ActorMotion"
			if motion_ids.has(built.get_instance_id()):
				return "native motion factory reused a live/shared control"
			motion_ids[built.get_instance_id()] = true
			reason = built.validate_snapshot(a["native_motion"])
			if not reason.is_empty():
				return reason
			reason = built.restore(a["native_motion"])
			if not reason.is_empty():
				return reason
			actor.native_motion = built
		reason = actor.restore_native(a["native_source"])
		if reason != "":
			return reason
		if actor.native_motion != null and actor.native_motion.active == 0 \
				and not (actor.id != snap["player_id"] and actor.native_motion.has_authored_empty_idle()) \
				and (actor.id != snap["player_id"] or actor.native_type != 1 \
				or actor.native_movement.state252 != 10 or actor.native_movement.substate254 != 2 \
				or actor.native_runtime.get("state336") != 7 or actor.native_runtime.get("state338") != 1):
			return "saved deferred native idle lacks its startup dialogue owner"
		if actor.native_pursuit.request_counter > int(snap["tick"]):
			return "saved pursuit refresh counter exceeds simulation clock"
		if actor.native_pursuit.live_reference != 0 and actor.native_pursuit.support != actor.support_ref:
			return "saved pursuit route uses another actor support"
		staged._by_id[actor.id] = actor
		staged._ids.append(actor.id)
		ids[actor.id] = true
		previous_id = actor.id
	var references: Dictionary[int, ActorState] = {}
	for actor: ActorState in staged._by_id.values():
		if actor.native_reference == 0: continue
		if references.has(actor.native_reference):
			return "saved source creation reference is duplicated"
		references[actor.native_reference] = actor
	for actor: ActorState in staged._by_id.values():
		if actor.native_target_id != 0 and not ids.has(actor.native_target_id):
			return "saved native pursuit refers to an absent actor"
		if actor.native_melee.target_id != 0 and not ids.has(actor.native_melee.target_id):
			return "saved native melee refers to an absent actor"
		if actor.native_pursuit.live_reference != 0:
			var live_target: ActorState = references.get(actor.native_pursuit.live_reference)
			if live_target == null:
				return "saved pursuit live reference is absent"
			if actor.native_target_id != 0 and actor.native_target_id != live_target.id:
				return "saved primary and live stopping targets disagree"
			if actor.native_pursuit.secondary != actor.native_runtime.get("secondary") \
					or actor.native_pursuit.substate != actor.native_runtime.get("state338"):
				return "saved pursuit secondary lifecycle disagrees with runtime"
			if actor.native_pursuit.moving() and (actor.hp == 0 or actor.native_motion == null):
				return "saved active pursuit lacks its live body/control"
	staged._next_id = int(snap["next_actor_id"])
	if snap["player_id"] != 0 and not ids.has(int(snap["player_id"])):
		return "saved player is absent"
	if not snap.get("quest_states") is Dictionary or not snap.get("quest_entered") is Array or not snap.get("cast") is Array or not snap.has("sim"):
		return "missing quest/cast/simulation state"
	for key: Variant in snap["quest_states"]:
		if not key is String or key.is_empty() or not _integer(snap["quest_states"][key], 0, 0xffffffff):
			return "invalid quest state"
	var entered := {}
	for id: Variant in snap["quest_entered"]:
		if not _integer(id) or entered.has(int(id)):
			return "invalid/duplicate entered quest"
		entered[int(id)] = true
	var handles := {}
	for e: Variant in snap["cast"]:
		if not _keys(e, ["handle", "creature", "name", "task", "art", "cell_x", "cell_y", "compass", "spawn_world", "goto_set", "actor_id", "deleted", "creation", "main", "off", "layer", "bootstrap"]):
			return "invalid cast fields"
		for key: String in ["handle", "name", "task", "art"]:
			if not e[key] is String:
				return "invalid cast string"
		if e["handle"].is_empty() or not e["compass"] is bool or not _integer(e["creature"], 0, 0xffffffff) or not _integer(e["cell_x"], -2147483648, 2147483647) or not _integer(e["cell_y"], -2147483648, 2147483647):
			return "invalid/duplicate cast identity"
		if not _pair(e["spawn_world"]) or not e["goto_set"] is bool \
				or not e["deleted"] is bool or not _integer(e["actor_id"]) \
				or e["actor_id"] != 0 and not e["deleted"] and not ids.has(int(e["actor_id"])) \
				or e["goto_set"] and Vector2i(int(e["cell_x"]), int(e["cell_y"])) == QuestCast.NO_CELL:
			return "invalid cast creation/command/binding state"
		var declaration: Variant = ActorState.decode_source_data(e["creation"])
		if not declaration is Dictionary or declaration.size() != 7 \
				or not declaration.get("death_callback") is String or not declaration.get("tags") is Array \
				or not _integer(declaration.get("source_offset"), -1, 2147483647) \
				or not _integer(declaration.get("explicit_level"), 0, 65535) \
				or not _integer(declaration.get("heading"), -1, 65535) \
				or not _integer(declaration.get("group"), 0, 0xffffffff) \
				or not declaration.get("suppress_realization") is bool \
				or not _integer(e["main"], 0, 0xffffffff) or not _integer(e["off"], 0, 0xffffffff) \
				or not _integer(e["layer"], 0, 15) or not e["bootstrap"] is bool:
			return "saved authored creation metadata differs"
		var key: String = e["handle"].to_lower()
		if handles.has(key):
			var source: QuestCast = session.get("quest_log") as QuestCast
			var first: Dictionary = handles[key]
			var second := staged.get_actor(int(e["actor_id"]))
			var source_offset := int(declaration["source_offset"])
			var predecessor: Vector2i = QuestCast.SAKKARA_PREDECESSOR.get(source_offset,Vector2i.ZERO)
			if key != "res:17792" or source == null or not source._owns_glorb_source() \
					or not entered.has(predecessor.y) or e["creature"] != 94 \
					or second == null or second.native_type != 94 or e["actor_id"] == first["actor_id"] \
					or not QuestCast.is_consumed_sakkara(staged.get_actor(int(first["actor_id"])), \
						ActorState.decode_source_data(first["creation"]), predecessor.x):
				return "invalid/duplicate cast identity"
		handles[key] = e
	var reason := _validate_sim(snap["sim"], snap, session, ids)
	if not reason.is_empty():
		return reason
	var incoming_quest: QuestLog = session.get("quest_log")
	if incoming_quest == null and (not snap["quest_states"].is_empty()
			or not snap["quest_entered"].is_empty() or not snap["cast"].is_empty()):
		return "saved quest state requires a live quest log"
	if not incoming_quest is QuestCast and not snap["cast"].is_empty():
		return "saved cast requires a live quest cast"
	# Commit: no fallible operation below this boundary.
	var reg: ActorRegistry = session["registry"]
	reg._by_id = staged._by_id
	reg._ids = staged._ids
	reg._next_id = staged._next_id
	var quest: QuestLog = session.get("quest_log")
	if quest != null:
		quest.restore_states(snap["quest_states"], snap["quest_entered"])
	var qcast := quest as QuestCast
	if qcast != null:
		qcast.cast.clear()
		qcast.reset_handles()
		for e: Dictionary in snap["cast"]:
			qcast.cast.append({"handle": e["handle"], "creature": int(e["creature"]),
				"name": e["name"], "task": e["task"], "art": e["art"], "dialogue": 0})
			qcast.cast[-1]["cell"] = Vector2i(int(e["cell_x"]), int(e["cell_y"]))
			qcast.cast[-1]["compass"] = e["compass"]
			qcast.cast[-1]["spawn_world"] = Vector2i(int(e["spawn_world"][0]), int(e["spawn_world"][1]))
			qcast.cast[-1]["goto_set"] = e["goto_set"]
			qcast.cast[-1]["actor_id"] = int(e["actor_id"])
			qcast.cast[-1]["deleted"] = e["deleted"]
			qcast.cast[-1]["creation"] = ActorState.decode_source_data(e["creation"])
			qcast.cast[-1]["main"] = int(e["main"])
			qcast.cast[-1]["off"] = int(e["off"])
			qcast.cast[-1]["layer"] = int(e["layer"])
			qcast.cast[-1]["bootstrap"] = bool(e["bootstrap"])
	var sim: Sim = session.get("sim")
	if sim != null:
		var state: Dictionary = snap["sim"]
		for key: String in ["tick", "tick_hz", "focus_actor_id", "pending_goal_actor_id", "pending_goal_tick"]:
			sim.set(key, int(state[key]))
		sim.last_elapsed = Common.float64_value(state["last_elapsed"])
		sim.capped_elapsed = Common.float64_value(state["capped_elapsed"])
		sim.counter_rate = Common.float64_value(state["counter_rate"])
		sim.pending_goal = Vector2i(int(state["pending_goal"][0]), int(state["pending_goal"][1]))
		var raw: Array = state.get("point_destination_raw", [PathWindow.NO_GOAL.x, PathWindow.NO_GOAL.y])
		sim.point_destination_raw = Vector2i(int(raw[0]), int(raw[1]))
		sim.pending_origin_offset = Vector2i(int(state["pending_origin_offset"][0]), int(state["pending_origin_offset"][1]))
		sim._path_step = int(state["path_step"])
		sim.last_registry = reg
		if sim.path_window != null:
			sim.path_window.restore_validated(state["path_window"])
	session["tick"] = int(snap["tick"])
	session["tick_hz"] = int(snap["tick_hz"])
	session["player_id"] = int(snap["player_id"])
	return ""
