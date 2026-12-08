extends RefCounted
## Engine checkpoint over shared save fragments. It never reads or replaces an AMS2 file.

const Source := preload("res://formats/armalion_source.gd")
const MoveCurve := preload("res://world/armalion_move_curve.gd")
const Common := preload("res://formats/common.gd")
const ArmalionModels := preload("res://formats/armalion_models.gd")
const SCHEMA := 1


static func capture(session: GameSession) -> Dictionary:
	var hero := session._armalion_hero()
	if hero == null or session._armalion_source.content_identity.is_empty(): return {}
	var command := [] if session._armalion_route.is_empty() else [session._armalion_route,
		session._armalion_leg, session._armalion_goal, session._armalion_leg_origin,
		session._armalion_distance, session._armalion_pace, session._armalion_blend_age,
		session._armalion_entering_speed]
	return {"schema": SCHEMA, "content_identity": session._armalion_source.content_identity,
		"state": SaveState.snapshot({"registry": session.registry, "player_id": hero.id}),
		"items": session.items.snapshot(), "next_item_id": session.items.next_id(),
		"calendar_seconds": Common.float64_hex(session.armalion_clock_seconds),
		"triggers": Array(session._armalion_triggers.snapshot_states()),
		"native_world": var_to_bytes([session.native_source_context, command]).hex_encode()}


static func restore(source: Source, snap: Dictionary) -> Dictionary:
	if source.content_identity.is_empty() or snap.get("schema") != SCHEMA or snap.get("content_identity") != source.content_identity:
		return {"error": "checkpoint requires the exact original executable or image and schema"}
	var september := source.build == "2001-09-20"
	var fragment: Variant = snap.get("state")
	var gear: Variant = snap.get("items")
	var trigger_rows: Variant = snap.get("triggers")
	var encoded: Variant = snap.get("native_world")
	var seconds: Variant = snap.get("calendar_seconds", GameSession.ArmalionClock.START)
	if seconds is String:
		seconds = Common.float64_value(seconds)
	if not (seconds is float or seconds is int) or not is_finite(seconds) \
			or seconds < 0.0 or seconds >= GameSession.ArmalionClock.DAY:
		return {"error": "invalid original Armalion local clock"}
	if not fragment is Dictionary or not gear is Array or not trigger_rows is Array \
			or not encoded is String or encoded.length() < 16 or encoded.length() > 2 * ActorState.MAX_SOURCE_BYTES \
			or not SaveState._integer(fragment.get("player_id"), 1) \
			or not SaveState._integer(snap.get("next_item_id"), 1, SaveState.MAX_EXACT_ID - 1):
		return {"error": "Armalion checkpoint fragments are missing or malformed"}
	var owner := int(fragment["player_id"])
	var raw: PackedByteArray = encoded.hex_decode()
	var blocks: Variant = bytes_to_var(raw) if raw.hex_encode() == encoded else null
	if not blocks is Array or blocks.size() != 2 or not blocks[0] is Dictionary or not blocks[1] is Array:
		return {"error": "invalid Armalion checkpoint world packet"}
	var active_view: Variant = blocks[0].get("armalion_active_view", 0)
	if not active_view is int or active_view < 0 or active_view > 2 \
			or (september and blocks[0].has("armalion_active_view")):
		return {"error": "invalid original Armalion active view"}
	var candidate := GameSession.new()
	candidate.registry = ActorRegistry.new()
	candidate.items = ItemInstances.from_snapshot(gear)
	if candidate.items == null or not candidate.items.restore_next_id(int(snap["next_item_id"])).is_empty():
		return {"error": "invalid Armalion checkpoint item owners"}
	var triggers := source.open_trigger_state()
	if triggers == null or trigger_rows.size() != triggers.count():
		return {"error": "Armalion checkpoint trigger table differs"}
	for state: Variant in trigger_rows:
		if not SaveState._integer(state, 0, 65535): return {"error": "invalid Armalion trigger state"}
	triggers.restore_states(PackedInt32Array(trigger_rows))
	candidate._bind_armalion_world(source, triggers)
	var group := 0 if september else -1
	if not september:
		for item: ItemInstances.Instance in candidate.items.equipped_by(owner):
			if item.slot == 9: return {"error": "unqualified December checkpoint off hand"}
			if item.slot == 10: group = source.december_starter_hand_group(source.item_definition_by_id(item.definition_id))
	var factory := func(row: Dictionary, _motion: Dictionary) -> Variant:
		var figure := source.item_definition_by_id(int(row["native_type"]))
		if (int(row["id"]) != owner and not september) or figure.get("category") != 3 or figure["model"].is_empty():
			return {"error": "checkpoint animation has no original body"}
		return ArmalionMotion.from_armalion_character(source.models, figure["model"]["entry"], group, september)
	var issue := SaveState.restore(fragment, {"registry": candidate.registry, "native_motion_factory": factory})
	if not issue.is_empty(): return {"error": issue}
	candidate.player_id = owner
	candidate.armalion_clock_seconds = float(seconds)
	candidate.native_source_context = blocks[0]
	issue = _validate_world(candidate, source)
	if issue.is_empty() and september:
		var hero := candidate._armalion_hero()
		if hero.native_target_id != 0 and (blocks[1].is_empty() \
				or (candidate._armalion_talk_actor(hero, hero.native_target_id) == null
					and not candidate.armalion_hostile_target(hero.native_target_id))):
			return {"error": "September checkpoint target does not own an active approach"}
		var strike: Variant = candidate.native_source_context.get("armalion_melee", [])
		if not strike is Array or (not strike.is_empty() and (not blocks[1].is_empty()
				or hero.native_target_id != 0 or candidate._armalion_actions_locked()
				or not _valid_melee(candidate, hero, strike))):
			return {"error": "September checkpoint has no matching original weapon action"}
		var defense: Variant = candidate.native_source_context.get("armalion_defense", [])
		if not defense is Array or (not defense.is_empty() and (not strike.is_empty()
				or not blocks[1].is_empty() or hero.native_target_id != 0 or candidate._armalion_actions_locked()
				or not _valid_defense(candidate, source, hero, defense))):
			return {"error": "September checkpoint has no matching original defense action"}
		var npc_actions: Variant = candidate.native_source_context.get("armalion_npc_melee", {})
		if not npc_actions is Dictionary: return {"error": "invalid original NPC weapon actions"}
		for id: Variant in npc_actions:
			var npc := candidate.registry.get_actor(id) if id is int and id != owner else null
			if npc == null or npc.hp <= 0 or npc.native_motion == null or not npc_actions[id] is Array \
					or not _valid_melee(candidate, npc, npc_actions[id], true):
				return {"error": "September checkpoint has no matching original NPC weapon action"}
		var guards: Variant = candidate.native_source_context.get("armalion_npc_guard", {})
		if not guards is Dictionary: return {"error": "invalid original NPC guard actions"}
		for id: Variant in guards:
			var npc := candidate.registry.get_actor(id) if id is int and id != owner else null
			if npc == null or npc.hp <= 0 or npc.native_motion == null or npc_actions.has(id) \
					or not guards[id] is Array or not _valid_defense(candidate, source, npc, guards[id], true):
				return {"error": "September checkpoint has no matching original NPC guard"}
		if not _valid_ranged_state(candidate, not blocks[1].is_empty()):
			return {"error": "September checkpoint has no matching original bow or flight"}
		if not _valid_pursuits(candidate):
			return {"error": "September checkpoint has no matching original hostile approach"}
		var dialogue: Variant = candidate.native_source_context.get("armalion_dialogue", {})
		var retreats: Variant = candidate.native_source_context.get("armalion_retreats", {})
		if not retreats is Dictionary: return {"error": "invalid September retreat ledger"}
		for id: Variant in retreats:
			var runner := candidate.registry.get_actor(id) if id is int and id != owner else null
			if runner == null or runner.hp <= 0 or runner.native_motion == null or npc_actions.has(id) \
					or guards.has(id) or candidate.native_source_context.get("armalion_pursuits", {}).has(id) \
					or candidate.native_source_context.get("armalion_draws", {}).has(id) \
					or not GameSession.ArmalionPursuit.valid_retreat(retreats[id], runner):
				return {"error": "September checkpoint has no matching original retreat"}
		if not dialogue is Dictionary or (not dialogue.is_empty() \
				and (not blocks[1].is_empty() or not _valid_dialogue(candidate, source, hero, dialogue))):
			return {"error": "September checkpoint has no matching original dialogue wait"}
	if issue.is_empty(): issue = _restore_route(candidate, source, blocks[1])
	return {"session": candidate} if issue.is_empty() else {"error": issue}


static func _valid_pursuits(session: GameSession) -> bool:
	var state := session.native_source_context
	var pursuits: Variant = state.get("armalion_pursuits", {})
	if not pursuits is Dictionary: return false
	for id: Variant in pursuits:
		var npc := session.registry.get_actor(id) if id is int and id != session.player_id else null
		var chase: Variant = pursuits[id]
		if npc == null or npc.hp <= 0 or npc.native_motion == null \
				or not chase is Array or chase.size() != 8 or not chase[0] is int or chase[0] == id \
				or not chase[1] is Vector2i or not chase[2] is PackedVector2Array \
				or chase[2].size() < 2 or chase[2].size() > 2601 or not chase[3] is int \
				or chase[3] < 1 or chase[3] >= chase[2].size() or not chase[4] is Vector2i \
				or not chase[5] is float or not is_finite(chase[5]) or chase[5] < 0.0 \
				or not chase[6] is float or not is_finite(chase[6]) or chase[6] < 0.0 or chase[6] > 0.25 \
				or not chase[7] is Vector2 or not chase[7].is_finite() or chase[7].x <= 0 or chase[7].y <= 0:
			return false
		var target := session.registry.get_actor(chase[0])
		if not GameSession.ArmalionPursuit._can_follow(session, npc, target) \
				or state.get("armalion_npc_melee", {}).has(id) or state.get("armalion_draws", {}).has(id) \
				or state.get("armalion_npc_guard", {}).has(id):
			return false
		var walk := GameSession.ArmalionPursuit.WALK
		if npc.native_motion.active != walk and npc.native_motion.queued != walk: return false
		var travel := ArmalionModels.travel_fields(session._armalion_source.models, npc.native_motion.model_entry, walk)
		if chase[7] != Vector2(travel.x / 100.0, travel.y / 1000.0): return false
		var route: PackedVector2Array = chase[2]
		for cell: Vector2 in route:
			if not cell.is_finite() or cell != cell.floor() \
					or not session._armalion_source.has_sector(Vector2i(cell) / 64): return false
		var leg: int = chase[3]
		var near := (Movement.native_cell(chase[4]) - Vector2i(route[leg - 1])).abs()
		if near.x > 1 or near.y > 1: return false
	return true


static func _valid_defense(session: GameSession, source: Source, hero: ActorState, action: Array, npc := false) -> bool:
	if action.size() != 3 or not action[0] is int or action[0] == hero.id \
			or session.registry.get_actor(action[0]) == null or not action[1] is int or not action[2] is int:
		return false
	var weapon := session._armalion_melee_weapon(hero)
	return action[1] == weapon.x and action[2] == source.september_defense_motion(weapon.x, weapon.y != 0) \
		and hero.native_motion.active == action[2] and not GameSession._armalion_defense_expired(hero, npc)


static func _valid_ranged_state(session: GameSession, moving: bool) -> bool:
	var state := session.native_source_context
	var draws: Variant = state.get("armalion_draws", {})
	var flights: Variant = state.get("armalion_flights", {})
	var serial: Variant = state.get("armalion_arrow_serial", 0)
	if not draws is Dictionary or not flights is Dictionary or not serial is int or serial < 0 \
			or serial >= SaveState.MAX_EXACT_ID or flights.size() > session.registry.count() * 8:
		return false
	for id: Variant in draws:
		var actor := session.registry.get_actor(id) if id is int else null
		var draw: Variant = draws[id]
		if actor == null or actor.hp <= 0 or actor.native_motion == null or not draw is Array \
				or draw.size() != 5 or not draw[0] is int or draw[0] == id \
				or session.registry.get_actor(draw[0]) == null or not draw[1] is int \
				or draw[1] != session._armalion_melee_weapon(actor).x or not draw[2] is int \
				or draw[2] not in [140, 141] or draw[2] != actor.native_motion.active \
				or draw[2] != session._armalion_source.september_ranged_motion(draw[1]) \
				or not draw[3] is float or not is_finite(draw[3]) or draw[3] < 0.0 or not draw[4] is bool:
			return false
		var hero: bool = id == session.player_id
		if hero and (moving or state.has("armalion_defense") or state.has("armalion_melee")
				or session._armalion_actions_locked()):
			return false
		if state.get("armalion_npc_melee", {}).has(id) or state.get("armalion_npc_guard", {}).has(id): return false
		var clock := actor.native_motion.descriptor(draw[2])
		var rate := GameSession._armalion_bow_rate(hero, draw[2])
		var lead := 50.0 if hero else 100.0
		if draw[3] >= float(clock["duration_ms"]) / rate - lead \
				or draw[4] != (draw[3] + 0.000001 >= float(clock["contact_ms"]) / (rate if draw[2] == 140 else 1.0) - lead):
			return false
	for key: Variant in flights:
		var shot: Variant = flights[key]
		if not key is int or key <= 0 or key > serial or not shot is Array or shot.size() != 10 \
				or not shot[0] is int or not shot[1] is int or shot[0] == shot[1] \
				or session.registry.get_actor(shot[0]) == null or session.registry.get_actor(shot[1]) == null \
				or not shot[2] is int or shot[2] < 0 or shot[2] > 65535 \
				or not shot[3] is int or shot[3] < 1 or shot[3] > 255 \
				or not shot[4] is Vector3 or not shot[4].is_finite() \
				or not shot[5] is Vector3 or not shot[5].is_finite() \
				or not is_equal_approx(shot[5].length_squared(), 1.0) \
				or not shot[6] is float or not is_finite(shot[6]) or shot[6] <= 0.0 \
				or shot[6] > GameSession.ArmalionArrow.LIFE \
				or not shot[7] is int or shot[7] < 0 or shot[7] > 15 \
				or not shot[8] is int or shot[8] < 0 or not shot[9] is bool:
			return false
		var patch := session._armalion_source.world_patch(session._armalion_arrow_geometry.ground_cell(shot[4]), shot[7])
		if patch.is_empty() or patch.get("support_ref", 0) != shot[8]: return false
	return true


static func _valid_melee(session: GameSession, hero: ActorState, strike: Array, npc := false) -> bool:
	if strike.size() != 5 or not strike[0] is int or strike[0] == hero.id \
			or session.registry.get_actor(strike[0]) == null or not strike[1] is int \
			or strike[1] != session._armalion_melee_weapon(hero).x or not strike[2] is int \
			or strike[2] != hero.native_motion.active or not strike[3] is float \
			or not is_finite(strike[3]) or strike[3] < 0.0 or not strike[4] is bool:
		return false
	var clock := hero.native_motion.descriptor(strike[2])
	if not clock.has("contact_ms"): return false
	var rate := 1.0 if npc else GameSession._armalion_combat_rate(strike[2])
	return strike[3] < float(clock["duration_ms"]) / rate - 50.0 \
		and strike[4] == (strike[3] + 0.000001 >= float(clock["contact_ms"]) - 50.0)


static func _valid_dialogue(session: GameSession, source: Source, hero: ActorState, state: Dictionary) -> bool:
	var speaker: Variant = state.get("actor")
	if not speaker is int or state.get("active") != true \
			or state.get("rng") != session.native_source_context.get("armalion_facing_rng_state"):
		return false
	var target := session._armalion_talk_actor(hero, speaker)
	if target == null or not session._armalion_close_for_talk(hero, target): return false
	var tape: Variant = state.get("suspended")
	var rows: Variant = state.get("rows")
	var choices: Variant = state.get("choices")
	if not tape is Dictionary or not tape.get("word") is int or not tape.get("registers") is PackedInt32Array \
			or tape["registers"].size() != 16 or not rows is Array or rows.size() > 64 \
			or not choices is Dictionary or choices.is_empty() or choices.size() > 16:
		return false
	for id: Variant in rows:
		if not id is int or source.september_text_resource(id).is_empty(): return false
	for answer: Variant in choices:
		var id: Variant = choices[answer]
		if not answer is int or answer < 1 or answer > 16 or not id is int \
				or source.september_text_resource(id).is_empty(): return false
	var body := source.script_instructions(target.native_runtime["dialogue"])
	if not body["ok"]: return false
	for ix in body["instructions"].size():
		var instruction: Dictionary = body["instructions"][ix]
		if instruction.get("name") != "console_getInput": continue
		var next_word: int = body["instructions"][ix + 1]["word"] if ix + 1 < body["instructions"].size() else body["word_count"]
		if next_word == tape["word"]: return true
	return false


static func _validate_world(session: GameSession, source: Source) -> String:
	var state := session.native_source_context
	var music: Variant = state.get("armalion_music_slot", 0)
	if not music is int or music not in [0, 2, 4] or (music != 0 and source.build != "2001-09-20"):
		return "invalid original Armalion music slot"
	var diary: Variant = state.get("armalion_diary", [])
	if not diary is Array: return "invalid Armalion diary"
	for row: Variant in diary:
		if source.build != "2001-09-20" or not row is Array or row.size() != 5 \
				or row[0] != 2 or row[1] not in [0, 1] or not row[2] is int or row[2] <= 0 or row[2] >= 255 \
				or row[3] != 0 or not row[4] is int or source.september_text_resource(row[4]).is_empty():
			return "invalid original Armalion diary entry"
	var lookup: Variant = state.get("armalion_lookup")
	var window: Variant = state.get("armalion_sector_window", [])
	var active: Variant = state.get("armalion_sector_hooks", {})
	var september := source.build == "2001-09-20"
	var watched: Variant = state.get("armalion_death_watch", [])
	var timers: Variant = state.get("armalion_timers", [])
	var scene: Variant = state.get("armalion_scene", {})
	if not watched is Array or not timers is Array or not scene is Dictionary \
			or (not september and (not watched.is_empty() or not timers.is_empty() or not scene.is_empty())):
		return "invalid Armalion callback ownership"
	var unique := {}
	for id: Variant in watched:
		if not id is int or unique.has(id): return "invalid September registered death reference"
		var actor := session.registry.get_actor(id)
		if actor == null or actor.native_death_consumed or actor.native_runtime.get("armalion_on_death", 0) == 0:
			return "inactive September registered death reference"
		unique[id] = true
	for timer: Variant in timers:
		if not timer is Array or timer.size() != 2 or not timer[0] is int \
				or timer[0] not in [source.script_id("timedScript_minotaurMorph"), source.script_id("timedScript_minotaurEngine")] \
				or not timer[1] is float or not is_finite(timer[1]) or timer[1] < 0.0 or timer[1] > 13.0:
			return "invalid original September timer"
	if scene.get("lock", 1) not in [0, 1, 2] or not scene.get("locked", false) is bool \
			or (scene.has("center") and scene["center"] != Vector2i(-104021, 244695)):
		return "invalid original September scripted camera"
	if september and (window != [] or active != {} \
			or not SaveState._integer(state.get("armalion_facing_rng_state"), 0, 0xffffffff)):
		return "September checkpoint has invalid world markers or CRT state"
	var weapon_index: Variant = state.get("armalion_weapon_roll_index", 0)
	if not weapon_index is int or weapon_index < 0 or weapon_index > 255 \
			or (not september and (weapon_index != 0 or state.has("armalion_melee") or state.has("armalion_defense")
				or state.has("armalion_npc_melee") or state.has("armalion_draws") or state.has("armalion_flights")
				or state.has("armalion_arrow_serial") or state.has("armalion_pursuits"))):
		return "invalid original September weapon random state"
	if state.get("armalion_build") != source.build or not lookup is Dictionary \
			or not SaveState._integer(state.get("cell_entry_serial"), 1) \
			or not window is Array or window.size() not in [0, 9] or not active is Dictionary \
			or not window.is_empty() and (not window[8] is Vector2i or source.december_sector_neighborhood(window[8]) != window):
		return "checkpoint world identity or sector window differs from the original"
	for sector: Variant in active:
		if not sector is Vector2i or not window.has(sector) or not source.has_sector(sector) or active[sector] != true:
			return "invalid checkpoint sector marker"
	var quest_flags: Variant = state.get("armalion_quest_flags", {})
	if not quest_flags is Dictionary: return "invalid Armalion checkpoint quest flags"
	for index: Variant in quest_flags:
		if not index is int or index < 0 or index >= 255 or not quest_flags[index] is int \
				or quest_flags[index] < -2147483648 or quest_flags[index] > 0xffffffff:
			return "invalid Armalion checkpoint quest flag word"
	var hero := session._armalion_hero()
	if hero == null or hero.native_motion == null:
		return "checkpoint has no original selected actor"
	var settings := source.september_character_settings(hero.native_type) if september \
		else source.december_character_settings(hero.native_type)
	if settings.is_empty() or hero.native_runtime.get("armalion_character_settings") != settings:
		return "checkpoint has no original selected actor"
	if hero.native_runtime.has("armalion_progression"):
		var grown: Variant = hero.native_runtime["armalion_progression"]
		if not september or not grown is PackedByteArray or grown.size() != 76 \
				or grown[0x28] != hero.native_runtime.get("level") \
				or grown.decode_u32(12) != hero.hp_max \
				or grown.decode_u32(4) < settings.decode_u32(4) \
				or source.september_add_experience(settings, grown.decode_u32(4) - settings.decode_u32(4)) != grown:
			return "checkpoint experience differs from original September progression"
	for id: int in session.registry.ids():
		var actor := session.registry.get_actor(id)
		var runtime := actor.native_runtime
		var figure := source.item_definition_by_id(actor.native_type)
		var cell := Movement.native_cell(actor.native_movement.world_position)
		var patch := source.world_patch(cell, actor.support_layer)
		if figure.get("category") != 3 or figure["model"].is_empty() or runtime.get("model") != figure["model"] \
				or runtime.get("armalion_build") != source.build or not actor.native_movement.positioned \
				or runtime.get("occupancy_cell") != cell or runtime.get("occupancy_layer") != actor.support_layer \
				or runtime.get("occupancy_support") != actor.support_ref or patch.is_empty() \
				or patch.get("support_ref", 0) != actor.support_ref \
				or not SaveState._integer(runtime.get("cell_entry_order"), 1, int(state["cell_entry_serial"])):
			return "checkpoint actor differs from its original body or occupancy"
		if september:
			var faction: Variant = runtime.get("alliance", [])
			if not faction is Array: return "invalid September alliance changes"
			for change: Variant in faction:
				if not change is Array or change.size() != 3 or not change[0] is int \
						or not change[1] is int or not change[2] is int:
					return "invalid September alliance change operands"
		var on_death: Variant = runtime.get("armalion_on_death", 0)
		if not on_death is int or (on_death != 0 and (actor == hero or not september \
				or on_death != source.script_id("onDeathSkeleton01"))):
			return "checkpoint actor has no owned original death script"
		if on_death != 0 and (unique.has(id) == actor.native_death_consumed \
				or (actor.native_death_consumed and (actor.hp != 0 or (actor.flags & ActorState.FLAG_ALIVE) != 0))):
			return "checkpoint death consumption disagrees with the exact watched actor"
	for key: Variant in lookup:
		var bound: Variant = lookup[key]
		if not key is int or key < 0 or key >= 4096 or not bound is int \
				or (bound not in [-1, 0] and session.registry.get_actor(bound) == null):
			return "checkpoint lookup does not own a live actor"
	for item: ItemInstances.Instance in session.items.all_instances():
		if session.registry.get_actor(item.owner_id) == null or source.item_definition_by_id(item.definition_id).is_empty() \
				or item.location not in [ItemInstances.Location.INVENTORY, ItemInstances.Location.EQUIPPED]:
			return "checkpoint item lacks its original definition or a live owner"
	return ""


static func _restore_route(session: GameSession, source: Source, command: Array) -> String:
	if command.is_empty(): return ""
	if command.size() != 8 or not command[0] is PackedVector2Array or not command[1] is int \
			or not command[2] is Vector2i or not command[3] is Vector2i or not command[4] is float \
			or not command[5] is Vector2 or not command[6] is float or not command[7] is float:
		return "invalid Armalion checkpoint route fields"
	var route: PackedVector2Array = command[0]
	var leg: int = command[1]
	var goal: Vector2i = command[2]
	var origin: Vector2i = command[3]
	var distance: float = command[4]
	var pace: Vector2 = command[5]
	var age: float = command[6]
	var entering: float = command[7]
	if route.size() < 2 or route.size() > 2601 or leg < 1 or leg >= route.size() \
			or not is_finite(distance) or distance < 0.0 or not is_finite(age) or age < 0.0 or age > 0.25 \
			or not is_finite(entering) or entering < 0.0 or not pace.is_finite() or pace.x <= 0 or pace.y <= 0:
		return "Armalion checkpoint route exceeds native bounds"
	var hero := session._armalion_hero()
	var valid_pace := false
	var max_speed := 0.0
	var september := source.build == "2001-09-20"
	for slot: int in ([65, 68] if september else [72, 80]):
		var row := ArmalionModels.travel_fields(source.models, hero.native_motion.model_entry, slot + hero.native_motion.weapon_mode)
		max_speed = maxf(max_speed, float(row.x) / 100.0)
		valid_pace = valid_pace or pace == Vector2(float(row.x) / 100.0, float(row.y) / 1000.0)
	if not valid_pace or entering > max_speed + 0.001 or Vector2i(route[-1]) != Movement.native_cell(goal):
		return "Armalion checkpoint route disagrees with original pace or target"
	for cell: Vector2 in route:
		if not cell.is_finite() or cell != cell.floor() or not source.has_sector(Vector2i(cell) / 64):
			return "Armalion checkpoint route has no original cell"
	session._armalion_route = route
	session._armalion_goal = goal
	session._armalion_leg = leg
	session._armalion_pace = pace
	session._armalion_blend_age = age
	session._armalion_entering_speed = entering
	session._armalion_curve = MoveCurve.new()
	session._armalion_begin_leg(origin, hero.native_target_id != 0)
	var point := session._armalion_curve.sample(distance)
	var world := origin if distance == 0.0 else Vector2i(session._armalion_curve.unproject_base(Vector2(point.x, point.y)))
	if distance >= session._armalion_stop or world != hero.native_movement.world_position:
		return "Armalion checkpoint curve does not own the saved position"
	session._armalion_distance = distance
	return ""
