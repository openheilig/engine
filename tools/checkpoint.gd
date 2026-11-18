class_name ScenarioCheckpoint
extends RefCounted
## Schema 2: one live state per presented image, owned by Drive's timeline.
## No pre-drive snapshot, sentinel equality, pose epsilon or pixel allowance.
## Partial captures may be retained for private diagnosis, never marked complete.

const SCHEMA := 2
var state: Dictionary = {}


## JSON turns typed/packed arrays into plain arrays and ints into floats.
## Compare explicit values without coercing strings/bools/unset sentinels.
static func matches_json(actual: Variant, reference: Variant) -> bool:
	if actual is Dictionary:
		if not reference is Dictionary or actual.size() != reference.size():
			return false
		for key: Variant in actual:
			if not reference.has(key) or not matches_json(actual[key], reference[key]):
				return false
		return true
	if actual is Array or actual is PackedInt32Array or actual is PackedInt64Array \
			or actual is PackedStringArray:
		if not reference is Array or actual.size() != reference.size():
			return false
		for index: int in actual.size():
			if not matches_json(actual[index], reference[index]):
				return false
		return true
	if actual is int or actual is float:
		return (reference is int or reference is float) \
			and is_finite(float(actual)) and is_finite(float(reference)) and actual == reference
	return typeof(actual) == typeof(reference) and actual == reference


static func reference_error(reference: Variant, expected: Dictionary) -> String:
	var fields: Array[String] = ["schema", "run_id", "identity", "scenario", "route",
		"steps", "shots_ms", "freeze_anim", "complete", "captures"]
	if not reference is Dictionary or reference.size() != fields.size():
		return "reference envelope fields differ"
	for field: String in fields:
		if not reference.has(field):
			return "reference envelope missing %s" % field
	if not matches_json(SCHEMA, reference["schema"]) \
			or not reference["run_id"] is String or reference["run_id"].is_empty() \
			or not reference["complete"] is bool or not reference["complete"]:
		return "reference envelope is unsupported/incomplete"
	for field: String in ["identity", "scenario", "route", "steps", "shots_ms", "freeze_anim"]:
		if not expected.has(field) or not matches_json(expected[field], reference[field]):
			return "reference %s differs" % field
	if not expected["shots_ms"] is Array or expected["shots_ms"].is_empty() \
			or not reference["captures"] is Array \
			or reference["captures"].size() != expected["shots_ms"].size():
		return "reference capture selection differs/is empty"
	return ""


static func validate_scenario(definition: Dictionary) -> String:
	for field: String in ["name", "route", "class"]:
		if not definition.get(field) is String or definition[field].is_empty():
			return "scenario needs a nonempty %s" % field
	if not definition.get("campaign") is String \
			or not definition.get("steps") is Array \
			or not definition.get("shots_ms") is Array \
			or definition["shots_ms"].is_empty() \
			or not definition.get("checkpoints") is Dictionary:
		return "scenario lacks explicit campaign/timeline/captures/expectations"
	var previous := -1
	for step: Variant in definition["steps"]:
		if not step is Dictionary:
			return "malformed input step"
		var error := Drive.validate_step(step)
		if error != "":
			return error
		if step["ms"] < previous:
			return "input steps must be ordered"
		previous = int(step["ms"])
	previous = -1
	var declared_shots: Dictionary[int, bool] = {}
	for time: Variant in definition["shots_ms"]:
		if not (time is int or time is float) or not is_finite(float(time)) \
				or time != int(time) or time <= previous:
			return "shots must be unique ordered nonnegative integer times"
		previous = int(time)
		declared_shots[int(time)] = true
	for key: Variant in definition["checkpoints"]:
		if not key is String or not key.is_valid_int() \
				or key != str(int(key)) \
				or not declared_shots.has(int(key)) \
				or not definition["checkpoints"][key] is Dictionary:
			return "checkpoint expectation must belong to a declared shot"
	if definition.has("freeze_anim"):
		var time: Variant = definition["freeze_anim"]
		if not definition["steps"].is_empty() or not (time is int or time is float) \
				or not is_finite(float(time)) or time < 0:
			return "freeze_anim is only permitted for an input-free still"
	for obsolete: String in ["checkpoint", "pixel_gate", "pixel_gate_reason"]:
		if definition.has(obsolete):
			return "obsolete/default/advisory scenario field %s" % obsolete
	return ""


func capture(host: Node) -> String:
	if host._session == null or host._sim == null or host._registry == null \
			or host._quest_log == null or not host._checkpoint_made:
		return "no authoritative session/world to capture"
	var player: ActorState = host._registry.get_actor(host._player_id)
	if player == null or not player.cell.is_finite() or not player.facing.is_finite() \
			or player.hp < 0 or player.hp_max <= 0 or player.hp > player.hp_max:
		return "missing or invalid live player"
	if host._view == null or not host._view.is_settled():
		return "presented scene is still loading"
	var session: Dictionary = host._session.snapshot()
	if session.is_empty() or host._session.start_class != host._start_class \
			or host._session.start_template != host._start_template \
			or host._session.player_id != host._player_id \
			or host._session.registry != host._registry \
			or host._session.sim != host._sim:
		return "live actor/class/template/session identity differs"
	var profile: Dictionary = host._session.content_identity()
	if profile.is_empty() or not Sacred.last_profile \
			or not Sacred.last_profile.ok() \
			or Sacred.last_profile.root != host._session.install:
		return "live install/content profile is missing or differs"
	if not host._show_player or host._hide_player_mesh or host._player_view == null \
			or host._player_view.node == null or host._hud == null:
		return "scenario requires the visible player and uncropped production HUD"
	var handles: Dictionary = {}
	for entry: Dictionary in host._cast_snapshot():
		handles[entry["handle"]] = entry["creature"]
	var animation: Dictionary = host._anim_clip_state()
	if host._cam == null:
		return "scenario requires the source input clock"
	var input_clock: Dictionary = host._cam.input_clock_snapshot()
	var clock_error := Replay.validate_clock(input_clock)
	if not clock_error.is_empty() or input_clock.is_empty():
		return "scenario source input clock is missing or invalid"
	var pending: Variant = null
	if host._sim.pending_goal != PathWindow.NO_GOAL:
		pending = [host._sim.pending_goal.x, host._sim.pending_goal.y]
	var clicked: Variant = null
	if host._scenario_click_goal_count > 0:
		clicked = [host._scenario_click_goal.x, host._scenario_click_goal.y]
	state = {
		"sim_tick": host._sim.tick, "player_id": player.id,
		"player_cell": [player.cell.x, player.cell.y],
		"player_facing": [player.facing.x, player.facing.y],
		"player_hp": player.hp, "player_hp_max": player.hp_max,
		"player_flags": player.flags, "next_actor_id": host._registry.next_id(),
		"actor_count": host._registry.count(), "cast_handles": handles,
		"quest_states": host._quest_log.vars(),
		"quest_entered": Array(host._quest_log.entered_ids()),
		"quest_lines": host._quest_log.lines.size(),
		"anim_clip_name": animation["name"],
		"anim_clip_time": null if is_nan(animation["time"]) else animation["time"],
		"scene_ready": true, "pending_goal": pending,
		"path_goal_active": host._sim.path_window != null and host._sim.path_window.has_goal(),
		"click_goal": clicked, "click_goal_count": host._scenario_click_goal_count,
		"input_clock": input_clock,
		"session": session,
	}
	return ""


func expect(requirements: Dictionary, initial_cell := Vector2.INF) -> String:
	for key: Variant in requirements:
		if key not in ["expect", "arrive", "expect_anim", "require_click_goal"]:
			return "unsupported checkpoint requirement %s" % str(key)
	var expected: Variant = requirements.get("expect", {})
	if not expected is Dictionary:
		return "expected state must be an object"
	for field: Variant in expected:
		if not state.has(field) or not matches_json(state[field], expected[field]):
			return "expected %s=%s, live=%s" % [
				str(field), str(expected[field]), str(state.get(field))]
	if requirements.has("expect_anim") \
			and requirements["expect_anim"] != state["anim_clip_name"]:
		return "expected animation %s, live=%s" % [
			str(requirements["expect_anim"]), str(state["anim_clip_name"])]
	for field: String in ["arrive", "require_click_goal"]:
		if requirements.has(field) and requirements[field] != true:
			return "%s must be an explicit true requirement" % field
	if requirements.get("arrive", false) or requirements.get("require_click_goal", false):
		if state["click_goal_count"] < 1 or state["click_goal"] == null:
			return "input never produced a live click goal"
	if requirements.get("arrive", false):
		var cell := Vector2(state["player_cell"][0], state["player_cell"][1])
		if not initial_cell.is_finite() or cell == initial_cell:
			return "arrival lacks an observed pre-input displacement"
		var goal := Vector2(state["click_goal"][0], state["click_goal"][1]) + Vector2(0.5, 0.5)
		if cell.distance_to(goal) > 0.6:
			return "player did not arrive within 0.6 cells of clicked centre"
		if state["pending_goal"] != null or state["path_goal_active"]:
			return "movement still has a pending/active goal"
	return ""


static func save_envelope(path: String, envelope: Dictionary) -> String:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return "cannot open %s (%s)" % [path, error_string(FileAccess.get_open_error())]
	file.store_string(JSON.stringify(envelope, "\t", true, true))
	file.flush()
	var error := file.get_error()
	file.close()
	return "" if error == OK else "cannot write %s (%s)" % [path, error_string(error)]
