extends "res://checks/check.gd"
## Authored balance/world inputs exercise the production planner's actual boundary.
const Fill := preload("res://world/fill_sector.gd")

class Tuning extends RefCounted:
	var found := true
	var floats := {1956: 300.0, 2512: 1000.0, 2432: 0.8, 2440: 1.2}
	var ints: Dictionary = {}
	func _init() -> void:
		for offset: int in [1932, 2448, 4540, 4564]:
			for index: int in 6:
				ints[offset + index * 4] = 0
	func f32(offset: int, fallback: float = 0.0) -> float:
		return floats.get(offset, fallback)
	func i32(offset: int, fallback: int = 0) -> int:
		return ints.get(offset, fallback)

class Draws extends RefCounted:
	var values: Array[int] = []
	var count := 0
	func draw() -> int:
		var result := values[count] if count < values.size() else 0
		count += 1
		return result

class Terrain extends RefCounted:
	var cells := {Vector2i(0, 0): true, Vector2i(1, 0): true, Vector2i(2, 0): true, Vector2i(3, 0): true}
	var center_only := false
	var reject_center := false
	var calls: Array = []
	func admit(cell: Vector2i, ray: bool, type_id: int) -> bool:
		calls.append([cell, ray, type_id])
		if not cells.has(cell) or (not ray and reject_center):
			return false
		if not ray:
			return true
		if center_only:
			return false
		for step: Vector2i in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
			if cells.has(cell + step) and cells.has(cell + step * 2) and cells.has(cell + step * 3):
				return true
		return false

func _ctx() -> Dictionary:
	return {"sector": Vector2i.ZERO, "hero_level": 10, "difficulty": 1,
		"detail_level": 1, "stats_duration_ms": 0, "hero_source_byte": 0,
		"clock_ms": 2000000, "enter_mode": true, "region_id": 7, "region_present": true, "cache_present": true,
		"region_dungeon": false, "region_timestamp_ms": 0, "last_region": 100,
		"sector_timestamp_ms": 0, "weapon_pool_empty": true,
		"ordinary_types": [516, 592, 593, 520, 521], "equipment_none_types": [516, 592, 593, 520, 521],
		"source_overrides_empty": true, "count_percent_override": 0,
		"level_override_low": 0, "level_override_high": 0,
		"dungeon_birth_by_sector": {Vector2i.ZERO: false},
		"level_cap_by_sector": {Vector2i.ZERO: 65535}, "dynamic_refs_above_16": true}

func _class_of(type_id: int) -> int:
	return 6 if type_id in [516, 592, 593, 513, 589, 590, 520, 521] else -1

func _args(count: int = 1) -> Array:
	return [[0x36, 100], [0x35, Vector3i(count, count, 4096)], [0x19, Vector3i(516, 100, 0)]]

func _plan(args: Array, ctx: Dictionary, tuning: Tuning, draws: Draws, terrain: Terrain) -> Dictionary:
	return Fill.plan(args, ctx, tuning, _class_of, terrain.admit, draws.draw)

## Authored bytecode fixture feeds the real VM and population consumers.
func _decoded_pair(tag: int, pair: Vector2i, tail: PackedByteArray) -> Array:
	var code := PackedByteArray()
	code.resize(13)
	code.encode_u16(0, ScriptVM.OP_FILL_SECTOR)
	code[4] = tag
	code.encode_s32(5, pair.x)
	code.encode_s32(9, pair.y)
	code.append_array(tail)
	code.encode_u16(2, code.size())
	return ScriptVM.new().decode(code, 0, code.size())[0]["args"]

func _init() -> void:
	super()
	var tuning := Tuning.new()
	var terrain := Terrain.new()
	var draws := Draws.new()
	var ctx := _ctx()
	var result := _plan(_args(6), ctx, tuning, draws, terrain)
	expect(result["ok"] and result["births"].size() == 4, "count truncates multiplier before inclusive area division")
	expect(ctx == _ctx(), "planner never mutates caller context")
	if result["ok"] and not result["births"].is_empty():
		var birth: Dictionary = result["births"][0]
		expect(birth["cell"] == Vector2i.ZERO and birth["world_position"] == Vector2i(26, 26), "real admission yields native truncated cell-center coordinates")
		expect(birth["level"] == 9 and birth["alert"] == 100 and birth["membership"] == 0, "jitter and source tag36 flow into real births")
		expect(result["context"]["sector_timestamp_ms"] == 0, "birth does not stamp exit-owned sector cache")
	var second := _plan(_args(6), result["context"], tuning, Draws.new(), terrain)
	expect(second["ok"] and second["births"].size() == 4, "two fresh identical rolls are not deduplicated")
	ctx["sector_timestamp_ms"] = 123
	ctx["last_region"] = 7
	draws = Draws.new()
	result = _plan(_args(6), ctx, tuning, draws, terrain)
	expect(result["ok"] and result["births"].is_empty() and draws.count == 0, "same-region exit snapshot suppresses without RNG")
	ctx = _ctx()
	ctx["clock_ms"] = 300000
	draws = Draws.new()
	result = _plan(_args(), ctx, tuning, draws, terrain)
	expect(result["ok"] and result["births"].is_empty() and draws.count == 0, "region timer uses literal uptime inclusive threshold")
	ctx = _ctx()
	ctx["detail_level"] = 0
	result = _plan(_args(), ctx, tuning, Draws.new(), terrain)
	expect(result["ok"] and result["births"].is_empty(), "DETAILLEVEL zero filters native wildlife ids")
	terrain = Terrain.new()
	terrain.center_only = true
	draws = Draws.new()
	result = _plan(_args(), _ctx(), tuning, draws, terrain)
	expect(result["ok"] and result["births"].is_empty() and terrain.calls.size() == 51, "first-pass fifty failures retire despite later center success")
	terrain = Terrain.new()
	terrain.reject_center = true
	result = _plan(_args(), _ctx(), tuning, Draws.new(), terrain)
	expect(result["ok"] and result["births"].size() == 1 and terrain.calls.size() == 51, "second-pass exhaustion keeps successful first-pass cell")
	terrain = Terrain.new()
	draws = Draws.new()
	draws.values = [0, 0, 0, 0, 0, 0, 0, 1, 1, 360]
	result = _plan(_args(), _ctx(), tuning, draws, terrain)
	expect(result["ok"] and result["births"].size() == 1 and result["births"][0]["type"] == 592 and result["births"][0]["facing_degrees"] == 360 and draws.count == 10, "variant RNG follows both placements and precedes facing")
	ctx = _ctx()
	ctx["weapon_pool_empty"] = false
	draws = Draws.new()
	result = _plan(_args(), ctx, tuning, draws, terrain)
	expect(not result["ok"] and draws.count == 0, "unsupported equipment pools refuse before RNG")
	expect(Fill.validate([[0x19, 516]]) != "", "lossy VM triple refuses instead of inventing weight and membership")
	_check_zero_weight_rows(tuning)
	_more_invariants()
	finish()

func _check_zero_weight_rows(tuning: Tuning) -> void:
	var args := [[0x19, Vector3i(520, 0, 3)], [0x19, Vector3i(521, 100, 1)], [0x19, Vector3i(520, 0, 2)]]
	for roll in [0, 99]:
		var draws := Draws.new()
		draws.values = [0, 0, roll]
		var result := _plan(args, _ctx(), tuning, draws, Terrain.new())
		var births: Array = result["births"]
		var expected := 3 if roll == 0 else 1
		expect(result["ok"] and births.size() == 1 and births[0]["membership"] == expected,
				"authored zero-weight rows retain the native inclusive choice at roll %d" % roll)
	var invalid := args.duplicate()
	invalid[2] = [0x19, Vector3i(520, -1, 2)]
	var draws := Draws.new()
	var result := _plan(invalid, _ctx(), tuning, draws, Terrain.new())
	expect(not result["ok"] and draws.count == 0, "negative weight still refuses before any draw")


func _more_invariants() -> void:
	var tuning := Tuning.new()
	var terrain := Terrain.new()
	var ctx := _ctx()
	var draws := Draws.new()
	draws.values = [0, 0, 0, 0, 0, 1, 0, 0, 0]
	var result := _plan(_args(), ctx, tuning, draws, terrain)
	expect(result["ok"] and result["births"][0]["cell"] == Vector2i(1, 0), "second pass uses center only and replaces ray-admitted first position")
	var point := [[0x04, Vector3i.ZERO], [0x19, Vector3i(516, 100, 0)]]
	draws = Draws.new()
	draws.values = [0, 0, 0, 1, 0, 91]
	result = _plan(point, ctx, tuning, draws, terrain)
	expect(result["ok"] and result["births"][0]["type"] == 593 and result["births"][0]["facing_degrees"] == 91 and draws.count == 6, "zero-width axes consume no RNG and variant selection is ordered")
	var sector_args := _decoded_pair(0x34, Vector2i(53, 41),
		PackedByteArray([0x02, 4, 2, 0, 0]))
	expect(Fill.bounds(sector_args, Vector2i.ZERO) == Rect2i(3392, 2624, 64, 64),
		"VM sector pair retains Y and selects its authored rectangle rather than the active sector")
	var inverted := [[0x04, Vector3i(3, 0, 0)], [0x0d, Vector3i.ZERO], [0x19, Vector3i(516, 100, 0)]]
	expect(Fill.bounds(inverted, Vector2i.ZERO) == Rect2i(0, 0, 4, 1) and Fill.source_origin(inverted, Vector2i.ZERO) == Vector2i(3, 0), "native late sorting retains original cache-lookup lower corner")
	ctx["count_percent_override"] = -50
	result = _plan(_args(8), ctx, tuning, Draws.new(), terrain)
	expect(result["ok"] and result["births"].size() == 3, "negative equal-count override full factor applies to lower and truncates before area")
	ctx = _ctx()
	ctx["count_percent_override"] = 50
	result = _plan(_args(8), ctx, tuning, Draws.new(), terrain)
	expect(result["ok"] and result["births"].size() == 8, "positive equal-count override half factor applies to lower")
	ctx = _ctx()
	tuning.ints[2448] = 10
	draws = Draws.new()
	draws.values = [0, 0, 2]
	var tail := PackedByteArray([0x35, 2, 0, 0, 0, 4, 0, 0, 0, 0, 16, 0, 0,
		0x19, 4, 2, 0, 0, 100, 0, 0, 0, 0, 0, 0, 0])
	result = _plan(_decoded_pair(0x33, Vector2i(5, 10), tail), ctx, tuning, draws, terrain)
	expect(result["ok"] and result["births"].size() == 3, "interior hero-band count draws inclusive range after jitter")
	result = _plan(_decoded_pair(0x33, Vector2i(5, -10), tail), ctx, tuning, Draws.new(), terrain)
	expect(result["ok"] and result["births"].size() == 1,
		"signed negative upper level bound keeps the native hero-level fallback count")
	tuning = Tuning.new()
	ctx["hero_level"] = 100
	ctx["stats_duration_ms"] = 121 * 60000
	ctx["hero_source_byte"] = 6
	result = _plan(_args(), ctx, tuning, Draws.new(), terrain)
	expect(result["ok"] and result["births"][0]["level"] == 103, "stats minutes curve and source-byte threshold affect native percentage level")
	ctx["hero_source_byte"] = 255
	var threshold := _plan(_args(), ctx, tuning, Draws.new(), terrain)
	expect(threshold["ok"] and threshold["births"][0]["level"] == result["births"][0]["level"], "source byte is threshold not proportional skill magnitude")
	ctx = _ctx()
	tuning.ints[4540] = -1
	result = _plan(_args(), ctx, tuning, Draws.new(), terrain)
	expect(result["ok"] and result["births"][0]["level"] == 300, "signed percentage sum converts unsigned before capped transformation")
	tuning = Tuning.new()
	ctx["difficulty"] = 2
	tuning.ints[1936] = 20
	tuning.ints[2452] = 30
	tuning.ints[4544] = 10
	tuning.ints[4568] = 2
	result = _plan(_args(), ctx, tuning, Draws.new(), terrain)
	expect(result["ok"] and result["births"][0]["level"] == 33, "difficulty consumes indexed owned arrays rather than first scalar")
	ctx = _ctx()
	ctx["dungeon_birth_by_sector"][Vector2i.ZERO] = true
	draws = Draws.new()
	draws.values = [0, 0, 0, 0, 0, 0, 0, 0, 90, 1]
	result = _plan(_args(), ctx, Tuning.new(), draws, terrain)
	expect(result["ok"] and result["births"][0]["level"] == 11 and result["births"][0]["facing_degrees"] == 90, "containing-sector descriptor boost draw follows facing")
	ctx = _ctx()
	ctx["last_region"] = 8
	ctx["sector_timestamp_ms"] = 10
	result = _plan(_args(), ctx, Tuning.new(), Draws.new(), terrain)
	expect(result["ok"] and result["births"].size() == 1 and result["context"]["cache_invalidate_other_regions"] and result["context"]["sector_timestamp_ms"] == 10, "region switch invalidates others but leaves current exit timestamp")
	draws = Draws.new()
	var suppressed := _plan(_args(), result["context"], Tuning.new(), draws, terrain)
	expect(suppressed["ok"] and suppressed["births"].is_empty() and draws.count == 0, "second region-switch roll suppresses only when original timestamp was nonzero")
	ctx = _ctx()
	ctx["equipment_none_types"] = []
	draws = Draws.new()
	result = _plan(_args(), ctx, Tuning.new(), draws, terrain)
	expect(result["ok"], "provisional: equipment/motion helper branch no longer blocks population")
	ctx = _ctx()
	ctx["source_overrides_empty"] = false
	result = _plan(_args(), ctx, Tuning.new(), Draws.new(), terrain)
	expect(not result["ok"], "unimplemented source population overrides refuse explicitly")
	ctx = _ctx()
	ctx["ordinary_types"] = []
	result = _plan(_args(), ctx, Tuning.new(), Draws.new(), terrain)
	expect(result["ok"], "provisional: hero-relation champion branch no longer blocks population")
	draws = Draws.new()
	result = _plan([[0x19, Vector3i(516, 1, 0)]], _ctx(), Tuning.new(), draws, terrain)
	expect(result["ok"] and result["births"].is_empty() and draws.count == 0 and result["context"]["cache_clear_current"], "native sum-one guard applies after cache before level jitter")
	var weights := [[0x04, Vector3i.ZERO], [0x19, Vector3i(520, 2, 0)], [0x19, Vector3i(521, 2, 0)]]
	draws = Draws.new()
	draws.values = [0, 0, 2, 13]
	result = _plan(weights, _ctx(), Tuning.new(), draws, terrain)
	expect(result["ok"] and result["births"][0]["type"] == 520 and result["births"][0]["facing_degrees"] == 13, "weighted draw preserves native cumulative less-or-equal boundary")
	for type_id: int in [592, 593]:
		draws = Draws.new()
		draws.values = [0, 0, 0, 1, 0, 33]
		result = _plan([[0x04, Vector3i.ZERO], [0x19, Vector3i(type_id, 100, 0)]], _ctx(), Tuning.new(), draws, terrain)
		expect(result["ok"] and result["births"][0]["type"] == (593 if type_id == 592 else 516) and draws.count == 6, "existing rabbit variants mutate once without recursively consuming variant RNG")
	ctx = _ctx()
	ctx["sector"] = Vector2i(80, 90)
	ctx["dungeon_birth_by_sector"] = {Vector2i(1, 0): false}
	ctx["level_cap_by_sector"] = {Vector2i(1, 0): 65535}
	terrain = Terrain.new()
	terrain.cells = {Vector2i(64, 0): true, Vector2i(65, 0): true, Vector2i(66, 0): true, Vector2i(67, 0): true}
	result = _plan([[0x34, Vector2i(1, 0)]] + _args(6), ctx, Tuning.new(), Draws.new(), terrain)
	expect(result["ok"] and result["births"].size() == 4 and result["births"][0]["cell"] == Vector2i(64, 0), "authored rectangle genuinely places beyond unrelated active-sector bounds")
	ctx = _ctx()
	ctx["detail_level"] = 0
	draws = Draws.new()
	result = _plan(_args(), ctx, Tuning.new(), draws, Terrain.new())
	expect(result["ok"] and result["context"]["cache_clear_current"] and result["context"]["region_timestamp_ms"] == ctx["clock_ms"] and draws.count == 0, "filtered-empty consumer still commits native timer/cache transitions without jitter")
	ctx = _ctx()
	ctx["detail_level"] = 2
	tuning = Tuning.new()
	tuning.floats[2432] = 1.5
	result = _plan(_args(6), ctx, tuning, Draws.new(), Terrain.new())
	expect(result["ok"] and result["births"].size() == 9, "detail-two population count follows current owned multiplier")
	ctx = _ctx()
	ctx["ordinary_types"].append(512)
	ctx["equipment_none_types"].append(512)
	draws = Draws.new()
	result = Fill.plan([[0x19, Vector3i(512, 100, 0)]], ctx, Tuning.new(), func(_type: int) -> int: return 6, Terrain.new().admit, draws.draw)
	expect(result["ok"] and result["births"].size() > 0 and result["births"][0]["type"] == 512, "provisional: leader types spawn as ordinary bodies")
	ctx = _ctx()
	draws = Draws.new()
	result = Fill.plan(_args(), ctx, Tuning.new(), func(_type: int) -> int: return 14, Terrain.new().admit, draws.draw)
	expect(result["ok"] and result["births"].size() > 0, "provisional: class14 populations spawn")
	draws = Draws.new()
	result = Fill.plan([[0x19, Vector3i(512, 100, 7)]], ctx, Tuning.new(), func(_type: int) -> int: return 2, Terrain.new().admit, draws.draw)
	expect(result["ok"] and result["births"].size() > 0 and int(result["births"][0]["membership"]) == 7, "nonzero membership is carried to the birth")
	tuning = Tuning.new()
	tuning.ints.erase(4540)
	draws = Draws.new()
	result = _plan(_args(), _ctx(), tuning, draws, Terrain.new())
	expect(not result["ok"] and draws.count == 0, "missing owned level array cannot become zero-filled fantasy")
	tuning = Tuning.new()
	ctx = _ctx()
	var negative_counts := [[0x04, Vector3i.ZERO], [0x33, Vector2i(5, 20)], [0x35, Vector3i(-4, -2, 1)], [0x19, Vector3i(516, 100, 0)]]
	draws = Draws.new()
	draws.values = [0, 0, 1, 0, 0, 0]
	result = _plan(negative_counts, ctx, tuning, draws, Terrain.new())
	expect(result["ok"] and result["births"].size() == 1 and draws.count == 6, "strict-interior negative count bounds sanitize high to one and consume inclusive draw")
	result = _plan([[0x04, Vector3i.ZERO], [0x35, Vector3i(-4, -4, -1)], [0x19, Vector3i(516, 100, 0)]], _ctx(), tuning, Draws.new(), Terrain.new())
	expect(result["ok"] and result["births"].size() == 3, "raw chosen negative count and negative normalizer are not globally clamped")
	expect(Fill.validate([[0x35, Vector3i(6, 6, 0)], [0x19, Vector3i(516, 100, 0)]]) != "", "zero normalizer refuses instead of manufacturing native fallback")
	ctx = _ctx()
	var before := ctx.duplicate(true)
	expect(Fill.validate_context(_args(), ctx, tuning, _class_of) == "" and ctx == before, "whole-hook context validation shares real preparation without mutation")
	result = Fill.plan(_args(6), _ctx(), Tuning.new(), func(_type: int) -> int: return 1, Terrain.new().admit, Draws.new().draw)
	expect(result["ok"] and result["births"].size() == 7, "first type's owned table class selects enemy multiplier without id heuristics")
	ctx = _ctx()
	ctx["hero_level"] = 100
	ctx["level_cap_by_sector"][Vector2i.ZERO] = 4
	result = _plan(_args(), ctx, Tuning.new(), Draws.new(), Terrain.new())
	expect(result["ok"] and result["births"][0]["level"] == 4, "final source binding caps later hero levels to owned birth-sector LevelKap plus env213")
	ctx["level_cap_by_sector"][Vector2i.ZERO] = 0
	result = _plan(_args(), ctx, Tuning.new(), Draws.new(), Terrain.new())
	expect(result["ok"] and result["births"][0]["level"] == 0, "native final cap-zero does not invent a minimum-one correction")
	ctx["level_cap_by_sector"].clear()
	draws = Draws.new()
	result = _plan(_args(), ctx, Tuning.new(), draws, Terrain.new())
	expect(not result["ok"] and draws.count == 0, "unknown containing-sector final cap refuses before RNG")
	ctx = _ctx()
	ctx["dynamic_refs_above_16"] = false
	result = _plan(_args(), ctx, Tuning.new(), Draws.new(), Terrain.new())
	expect(not result["ok"], "native source object-reference category must be admitted explicitly")
	ctx = _ctx()
	ctx["cache_present"] = false
	ctx["region_present"] = false
	ctx["clock_ms"] = 0
	ctx["last_region"] = 8
	ctx["sector_timestamp_ms"] = 99
	result = _plan(_args(), ctx, Tuning.new(), Draws.new(), Terrain.new())
	expect(result["ok"] and result["births"].size() == 1 and result["context"]["last_region"] == 8 and not result["context"]["cache_clear_current"] and not result["context"]["cache_invalidate_other_regions"], "source null origin-sector skips timer/cache without inventing suppression or global-region mutation")
