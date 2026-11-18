class_name Replay
extends RefCounted
## Inputs carry actual elapsed intervals, not an inferred nominal tick clock.
## Body lines contain only requested commands; native state belongs in dumps.

const FORMAT_VERSION := 6
const Common := preload("res://formats/common.gd")


## The RECORD side. Opens `path` for writing in _init(); callers must check
## is_open() before use, following Sacred.Pak's own open-check-degrade shape
## (sacred.gd:118-129) rather than proceeding with a null handle.
class Recorder extends RefCounted:
	var _f: FileAccess

	## Header position identifies initial conditions, never drives placement.
	func _init(path: String, tick_hz: int, spawn_cell: Vector2, player_id: int) -> void:
		if tick_hz < 1 or tick_hz > 240 or player_id <= 0 or not spawn_cell.is_finite():
			push_error("Replay.Recorder: invalid initial conditions")
			return
		_f = FileAccess.open(path, FileAccess.WRITE)
		if _f == null:
			push_error("Replay.Recorder: cannot open %s for writing (%s)" % [
				path, error_string(FileAccess.get_open_error())])
			return
		_f.store_line("header\tfmt=%d\ttickhz=%d\tspawn=%s\tplayerid=%d\t" % [
			FORMAT_VERSION, tick_hz, Replay._json([spawn_cell.x, spawn_cell.y]), player_id])

	func is_open() -> bool:
		return _f != null

	## elapsed is REQUIRED. goal/route/target are explicit caller inputs,
	## never resolved actor positions or computed paths.
	func write_input(tick: int, intent: Vector2, elapsed: float,
			goal: Vector2i = PathWindow.NO_GOAL, route_cell: Vector2i = PathWindow.NO_GOAL,
			direct: bool = false, mode: int = 2,
			local_target: Vector2 = Vector2(INF, INF), input_clock: Dictionary = {}) -> Error:
		if _f == null:
			return ERR_CANT_OPEN
		if not local_target.is_finite() and local_target != Vector2(INF, INF):
			push_error("Replay.Recorder: invalid local target")
			return ERR_INVALID_DATA
		var target: Variant = [local_target.x, local_target.y] if local_target.is_finite() else null
		var data := {"tick": tick, "heading": [intent.x, intent.y], "elapsed": Common.float64_hex(elapsed),
			"goal": [goal.x, goal.y], "route": [route_cell.x, route_cell.y],
			"direct": direct, "mode": mode, "local_target": target, "input_clock": input_clock}
		var reason := Replay.validate_input(data)
		if not reason.is_empty():
			push_error("Replay.Recorder: " + reason)
			return ERR_INVALID_DATA
		_f.store_line("input\tdata=%s\t" % Replay._json(data))
		return OK

	func close() -> void:
		if _f != null:
			_f.close()
			_f = null


## The state-dump writer, shared by the record run and the replay run.
## Driven from Sim.output_hook so both runs dump at exactly the same point
## in the tick (D-12, D-13) -- never called directly from a frame callback,
## which would let the two runs drift relative to each other by a tick.
class Dumper extends RefCounted:
	var _f: FileAccess

	func _init(path: String) -> void:
		_f = FileAccess.open(path, FileAccess.WRITE)
		if _f == null:
			push_error("Replay.Dumper: cannot open %s for writing (%s)" % [
				path, error_string(FileAccess.get_open_error())])

	func is_open() -> bool:
		return _f != null

	## Update header and authoritative actor dump at Sim's output boundary.
	func write_tick(tick: int, reg: ActorRegistry) -> void:
		if _f == null:
			return
		_f.store_line("tick\ttick=%d\tcount=%d\t" % [tick, reg.count()])
		var lines: Array[String] = []
		reg.dump(lines)
		for line: String in lines:
			_f.store_line(line)

	## Plan 04-02, D-16: one line whenever path_window recentres or (re)computes
	## a path this tick -- `event` is exactly the Dictionary
	## PathWindow.track() returned (never re-derived here). Called from the
	## same output_hook as write_tick(), so both land at the same point in
	## the tick on both the record run and the replay run (D-12, D-13).
	## Skipped entirely on a tick where `event` is empty (nothing to report).
	func write_astar(tick: int, event: Dictionary) -> void:
		if _f == null or event.is_empty():
			return
		var origin: Vector2i = event["origin"]
		var goal: Vector2i = event["goal"]
		var path_len: int = event["path_len"]
		_f.store_line("astar\ttick=%d\torigin=%d,%d\tgoal=%d,%d\tlen=%d\t" % [
			tick, origin.x, origin.y, goal.x, goal.y, path_len])

	## One line per swap transition, from Interior.last_changes() as passed
	## through the same output_hook on record and replay. Nothing camera-,
	## streaming-, or time-derived reaches this file; data is never re-derived.
	func write_swap(tick: int, changes: Array) -> void:
		if _f == null or changes.is_empty():
			return
		for change: Dictionary in changes:
			var parts := Interior.unpack_region_key(change["key"])
			_f.store_line("swap\ttick=%d\tregion=%d,%d,%d\tstate=%s\tfamily=%s\t" % [
				tick, parts.x, parts.y, parts.z,
				Interior.state_name(change["to"]), change["family"]])

	func close() -> void:
		if _f != null:
			_f.close()
			_f = null


## Unknown versions, missing elapsed, and malformed commands fail closed.
## Clock tokens qualify the source input but do not drive a camera on replay.
static func replay(path: String, sim: Sim, reg: ActorRegistry, player_id: int,
		perturb_tick: int = -1, perturb_mode: String = "", origin_perturb: Vector2i = Vector2i.ZERO) -> Error:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ERR_CANT_OPEN
	var header := _parse_fields(f.get_line())
	var player := reg.get_actor(player_id)
	if not SaveState._keys(header, ["_tag", "fmt", "tickhz", "spawn", "playerid"]) \
			or header["_tag"] != "header" or header["fmt"] != str(FORMAT_VERSION):
		f.close()
		return ERR_FILE_CORRUPT
	if header["tickhz"] != str(sim.tick_hz) or header["playerid"] != str(player_id) \
			or player == null or JSON.parse_string(header["spawn"]) != [player.cell.x, player.cell.y]:
		f.close()
		return ERR_INVALID_DATA
	# Parse the whole protocol before driving any update. No implicit defaults
	# turn absent/old fields into nominal dt or zero intent.
	var inputs: Array[Dictionary] = []
	var expected_tick := sim.tick + 1
	while not f.eof_reached():
		var line := f.get_line()
		if line.is_empty():
			continue
		var fields := _parse_fields(line)
		if not SaveState._keys(fields, ["_tag", "data"]) or fields["_tag"] != "input":
			f.close()
			return ERR_FILE_CORRUPT
		var data: Variant = JSON.parse_string(fields["data"])
		if not validate_input(data).is_empty() or int(data["tick"]) != expected_tick:
			f.close()
			return ERR_FILE_CORRUPT
		inputs.append(data)
		expected_tick += 1
	f.close()
	for data: Dictionary in inputs:
		var line_tick := int(data["tick"])
		var heading := Vector2(float(data["heading"][0]), float(data["heading"][1]))
		var goal := Vector2i(int(data["goal"][0]), int(data["goal"][1]))
		var route := Vector2i(int(data["route"][0]), int(data["route"][1]))
		var direct: bool = data["direct"]
		var target := Vector2(INF, INF) if data["local_target"] == null else Vector2(float(data["local_target"][0]), float(data["local_target"][1]))
		if route != PathWindow.NO_GOAL:
			player.cell = Vector2(route) + Vector2(0.5, 0.5)
			player.native_movement.rebind_position(player.cell)
			player.cell = Movement.world_to_cell(player.native_movement.world_position)
		if perturb_mode == "skip" and line_tick == perturb_tick:
			heading = Vector2.ZERO
			goal = PathWindow.NO_GOAL
			direct = false
			target = Vector2(INF, INF)
		elif perturb_mode == "nudge" and line_tick == perturb_tick:
			player.cell.x += 0.5
			player.native_movement.rebind_position(player.cell)
			player.cell = Movement.world_to_cell(player.native_movement.world_position)
		elif perturb_mode == "origin" and line_tick == perturb_tick:
			sim.pending_origin_offset = origin_perturb
		if direct:
			sim.pending_goal_actor_id = ActorRegistry.INVALID_ID
			sim.pending_goal = PathWindow.NO_GOAL
			sim.pending_goal_tick = -1
			if sim.path_window != null:
				sim.path_window.clear_goal()
		player.heading = heading
		player.local_command_direct = direct
		player.native_movement.local_target = target
		var movement := player.native_movement
		if movement.mode != int(data["mode"]):
			var reason := movement.configure(movement.walk_speed, movement.run_speed,
				movement.percentage, movement.actor_multiplier, movement.game_speed, int(data["mode"]))
			if not reason.is_empty():
				return ERR_INVALID_DATA
		if goal != PathWindow.NO_GOAL:
			sim.pending_goal_actor_id = player_id
			sim.pending_goal = goal
			sim.pending_goal_tick = -1
		sim.tick_once(reg, player.cell, Common.float64_value(data["elapsed"]))
	return OK


static func _json(value: Variant) -> String:
	return JSON.stringify(value, "", true, true)


static func validate_clock(clock: Variant) -> String:
	if not clock is Dictionary:
		return "input clock is not an object"
	if clock.is_empty():
		return ""
	if not SaveState._keys(clock, ["clock", "press_clock", "last_moving_poll", "left_down", "direct_active"]):
		return "input clock fields differ"
	for key: String in ["clock", "press_clock", "last_moving_poll"]:
		if not SaveState._number(clock[key]):
			return "input clock has invalid " + key
	for key: String in ["left_down", "direct_active"]:
		if not clock[key] is bool:
			return "input clock has invalid " + key
	return ""


static func validate_input(data: Variant) -> String:
	if not SaveState._keys(data, ["tick", "heading", "elapsed", "goal", "route", "direct", "mode", "local_target", "input_clock"]):
		return "input fields differ"
	if not SaveState._integer(data["tick"], 1):
		return "invalid input tick"
	var elapsed := Common.float64_value(data["elapsed"])
	if not is_finite(elapsed) or elapsed <= 0.0:
		return "invalid exact input elapsed"
	if not SaveState._integer(data["mode"], 1, 2) or not data["direct"] is bool:
		return "invalid input direct/mode"
	if not SaveState._pair(data["goal"]) or not SaveState._pair(data["route"]):
		return "invalid requested goal/route"
	for key: String in ["heading", "local_target"]:
		if key == "local_target" and data[key] == null:
			continue
		if not data[key] is Array or data[key].size() != 2:
			return "invalid input " + key
		for value: Variant in data[key]:
			if not SaveState._number(value) or absf(float(value)) > 3.4028234663852886e38:
				return "invalid input " + key
	return validate_clock(data["input_clock"])


## Duplicate/malformed fields are corrupt, not last-write-wins inputs.
static func _parse_fields(line: String) -> Dictionary:
	var parts := line.split("\t")
	if parts.is_empty() or parts[0].is_empty():
		return {}
	var out := {"_tag": parts[0]}
	for i in range(1, parts.size()):
		var kv: String = parts[i]
		if kv.is_empty():
			continue
		var eq := kv.find("=")
		if eq <= 0 or out.has(kv.substr(0, eq)):
			return {}
		out[kv.substr(0, eq)] = kv.substr(eq + 1)
	return out
