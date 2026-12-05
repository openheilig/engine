extends RefCounted
## Pure single-player ambient planner. World/trigger admission and the persisted
## integer RNG stream belong to the runtime, not this script or a tree singleton.
const Balance := preload("res://formats/balance.gd")
const WILDLIFE := [513, 514, 515, 516, 520, 521, 522, 523, 524, 525, 526, 527, 528, 530, 531, 532, 533, 540, 541, 544, 560, 561, 562, 563, 565, 566, 589, 590, 592, 593]
const CELL_SCALE := 53.66563
const I32_MISSING := -2147483649
## Native explicit leader type sets (00018.c:1066-1233); class 14/9 rows of
## any other type lead through the same shared counter.
const LEADER_CLASS14_TYPES := [259, 260, 304, 305, 306, 307, 308, 313, 314]
const LEADER_CLASS9_TYPES := [187, 205, 206, 207, 208, 253, 254, 255]

static func _pair(value: Variant) -> Variant:
	if value is Vector2i:
		return value
	if value is PackedByteArray and value.size() == 8:
		return Vector2i(value.decode_s32(0), value.decode_s32(4))
	return null

static func _cell_draw(lower: Vector2i, upper: Vector2i, draw: Callable) -> Vector2i:
	var x := lower.x
	var y := lower.y
	if upper.x > lower.x:
		x += int(draw.call()) % (upper.x - lower.x + 1)
	if upper.y > lower.y:
		y += int(draw.call()) % (upper.y - lower.y + 1)
	return Vector2i(x, y)


## Native leader bookkeeping between equipment realization and the first
## placement attempt (00018.c:1066-1113): the shared counter v291 starts at
## zero, so the first row of the class-14/class-9 sets is its leader, and the
## drawn size (rand()%2+3, halved in dungeon regions) reloads it. The size
## draw is consumed only on the crossing row. Native's other counter and
## always-leader sets (00018.c:1115-1233: v290/v289, types 326/567/43/37/
## 67/48/258/118/76/146/140/141/349/342/343/212) stay deliberately unmounted:
## the lane arms only the all-207/208 witness, whose rows reach v291 alone.
static func _leader_quota(type_id: int, source_class: int, counters: Array,
		dungeon: bool, random_draw: Callable) -> int:
	if not (source_class == 14 or type_id in LEADER_CLASS14_TYPES
			or source_class == 9 or type_id in LEADER_CLASS9_TYPES):
		return 0
	var before: int = counters[0]
	if before > 0:
		counters[0] = before - 1
		return 0
	var drawn := int(random_draw.call()) % 2 + 3
	counters[0] = drawn / 2 if dungeon else drawn
	return counters[0]

static func _corners(args: Array, sector: Vector2i) -> Array[Vector2i]:
	var lower := Vector2i(-1, 0)
	var upper := Vector2i(-1, 0)
	for field: Array in args:
		match field[0]:
			0x34:
				lower = _pair(field[1]) * 64
				upper = lower + Vector2i(63, 63)
			0x04, 0x0c:
				var corner: Vector3i = _triple(field[1])
				lower = Vector2i(corner.x, corner.y)
				if upper.x < 0:
					upper = lower
			0x0d:
				var corner: Vector3i = _triple(field[1])
				upper = Vector2i(corner.x, corner.y)
				if lower.x < 0:
					lower = upper
	if lower.x < 0 and sector.x >= 0 and sector.y >= 0:
		lower = sector * 64
		upper = lower + Vector2i(63, 63)
	return [lower, upper]

## Region/cache lookup precedes native corner sorting.
static func source_origin(args: Array, sector: Vector2i) -> Vector2i:
	if validate(args) != "":
		return Vector2i(-1, 0)
	return _corners(args, sector)[0]

static func bounds(args: Array, sector: Vector2i) -> Rect2i:
	if validate(args) != "":
		return Rect2i()
	var corners := _corners(args, sector)
	var lower := Vector2i(mini(corners[0].x, corners[1].x), mini(corners[0].y, corners[1].y))
	var upper := Vector2i(maxi(corners[0].x, corners[1].x), maxi(corners[0].y, corners[1].y))
	return Rect2i(lower, upper - lower + Vector2i.ONE)

static func _triple(value: Variant) -> Variant:
	if value is Vector3i:
		return value
	if value is PackedByteArray and value.size() == 12:
		return Vector3i(value.decode_s32(0), value.decode_s32(4), value.decode_s32(8))
	return null

## All possible bodies from the validated source entries, including the native
## rabbit/bird variant draws. Admission cannot inspect only one starting species.
static func _variants(type: int) -> Array[int]:
	if type in [516, 592, 593]:
		return [516, 592, 593]
	if type == 513:
		return [513, 590, 589]
	return [type]

static func population_types(args: Array) -> Array[int]:
	var types: Array[int] = []
	if validate(args) != "":
		return types
	for field: Array in args:
		var type := int(field[1]) if field[0] == 0x02 \
			else int(_triple(field[1]).x) if field[0] == 0x19 else 0
		if type > 0:
			for variant: int in _variants(type):
				if not types.has(variant):
					types.append(variant)
	return types

## Ordinary nonhostile birth only: LGP 816B944/8281676 and ENG
## 52DE40/480D40 agree. The constructor's species/CIF bit is distinct from
## the creator's species bits; deer must not inherit rabbit 0x01000000.
static func birth_flags(type: int, creature_flags: int) -> int:
	var flags := 0
	if type in [71, 75, 513, 514, 515, 516, 560, 561, 562, 563, 565, 566, 589, 590, 592, 593, 594, 595, 596] \
			or (creature_flags & 0x20) != 0:
		flags |= 0x01000000
	if type in [512, 513, 514, 515, 516, 530, 531, 532, 533, 536, 537, 538, 540, 541, 543, 545, 567, 568, 569, 570, 589, 590, 594, 595, 596]:
		flags |= 0x40
	elif type in [520, 521, 522, 523, 524, 525, 526, 527, 528, 544, 550, 551, 552, 553, 554, 555, 556, 557, 558, 560, 561, 562, 563, 565, 566]:
		flags |= 0x10
	return flags

static func validate(args: Array) -> String:
	var entries := 0
	var weight := 0
	for field: Variant in args:
		if not field is Array or field.size() != 2 or not field[0] is int:
			return "FillSector requires typed tag/value operands"
		var tag: int = field[0]
		match tag:
			0x19, 0x35:
				var triple: Variant = _triple(field[1])
				if triple == null:
					return "FillSector tag0x%02x requires its complete signed i32 triple" % tag
				if tag == 0x19:
					if triple.x <= 0 or triple.y < 0:
						return "FillSector population entry requires positive type and nonnegative weight"
					entries += 1
					weight += triple.y
				else:
					if triple.z == 0:
						return "FillSector zero count normalizer is unsupported (native division would fault)"
			0x33, 0x34:
				if _pair(field[1]) == null:
					return "FillSector level/sector bounds require a complete i32 pair"
			0x04, 0x0c, 0x0d:
				var corner: Variant = _triple(field[1])
				if corner == null or corner.z != 0:
					return "FillSector requires a raw ground-cell rectangle corner"
			0x02:
				if not field[1] is int or field[1] <= 0:
					return "FillSector type entry requires a positive i32"
				entries += 1
				weight += 100
			0x0e:
				pass
			0x36:
				if not field[1] is int:
					return "FillSector alert requires an i32"
			_:
				return "FillSector unsupported population tag0x%02x (MP forms are not single-player)" % tag
	if entries == 0 or weight > 2147483647:
		return "FillSector requires a nonempty bounded weighted population"
	return ""

static func _failure(error: String) -> Dictionary:
	return {"ok": false, "error": error, "births": [], "context": {}}

static func _success(births: Array[Dictionary], context: Dictionary) -> Dictionary:
	return {"ok": true, "error": "", "births": births, "context": context}

static func _prepare(args: Array, ctx: Dictionary, balance: RefCounted, class_of: Callable) -> Dictionary:
	var problem := validate(args)
	if problem != "":
		return _failure(problem)
	if not ctx.get("sector") is Vector2i:
		return _failure("FillSector requires an active sector")
	for key: String in ["hero_level", "difficulty", "detail_level", "stats_duration_ms", "hero_source_byte", "clock_ms", "region_id", "region_timestamp_ms", "last_region", "sector_timestamp_ms", "count_percent_override", "level_override_low", "level_override_high"]:
		if not ctx.get(key) is int:
			return _failure("FillSector missing integer source context: " + key)
	for key: String in ["enter_mode", "region_present", "cache_present", "region_dungeon", "weapon_pool_empty", "source_overrides_empty", "dynamic_refs_above_16"]:
		if not ctx.get(key) is bool:
			return _failure("FillSector missing boolean source context: " + key)
	if not ctx.get("ordinary_types") is Array:
		return _failure("FillSector requires proven ordinary birth relation types")
	if not ctx.get("equipment_none_types") is Array:
		return _failure("FillSector requires proven no-equipment model/helper types")
	if not ctx.get("dungeon_birth_by_sector") is Dictionary:
		return _failure("FillSector requires owned containing-sector type4 birth gates")
	if not ctx.get("level_cap_by_sector") is Dictionary:
		return _failure("FillSector requires owned final birth-sector level caps")
	if not ctx["dynamic_refs_above_16"]:
		return _failure("FillSector requires source dynamic-object reference admission above16")
	if ctx["enter_mode"] and not ctx["source_overrides_empty"]:
		return _failure("FillSector sector/region population override branch unsupported")
	if ctx["hero_level"] < 1 or ctx["hero_level"] > 65535 or ctx["detail_level"] < 0 or ctx["detail_level"] > 2 or ctx["hero_source_byte"] < 0 or ctx["hero_source_byte"] > 255:
		return _failure("FillSector source level/detail/byte context out of range")
	for key: String in ["stats_duration_ms", "clock_ms", "region_timestamp_ms", "sector_timestamp_ms"]:
		if ctx[key] < 0 or ctx[key] > 0xffffffff:
			return _failure("FillSector source u32 context out of range: " + key)
	if not ctx["weapon_pool_empty"]:
		return _failure("FillSector equipment-pool helper branch is unsupported")
	if balance == null or not balance.has_method("f32") or not balance.has_method("i32") or not class_of.is_valid():
		return _failure("FillSector requires owned balance and creature class binding")
	var entries: Array[Vector3i] = []
	var count_low := 1
	var count_high := 1
	var normalizer := 100
	var alert := 0
	var raw_low := 0
	var raw_high := 0
	for field: Array in args:
		match field[0]:
			0x19: entries.append(_triple(field[1]))
			0x02: entries.append(Vector3i(field[1], 100, 0))
			0x33:
				var pair: Vector2i = _pair(field[1])
				raw_low = pair.x
				raw_high = pair.y
			0x35:
				var triple: Vector3i = _triple(field[1])
				count_low = mini(triple.x, triple.y)
				count_high = maxi(triple.x, triple.y)
				normalizer = triple.z
			0x36: alert = maxi(0, field[1])
	var rectangle := bounds(args, ctx["sector"])
	var lower := rectangle.position
	var upper := rectangle.end - Vector2i.ONE
	if lower.x < 0:
		return _failure("FillSector negative source rectangle X")
	var area := rectangle.size.x * rectangle.size.y
	if area <= 0 or area > 2147483647:
		return _failure("FillSector rectangle area exceeds source integer range")
	for sector_y: int in range(floori(lower.y / 64.0), floori(upper.y / 64.0) + 1):
		for sector_x: int in range(floori(lower.x / 64.0), floori(upper.x / 64.0) + 1):
			var sector := Vector2i(sector_x, sector_y)
			if not ctx["dungeon_birth_by_sector"].get(sector) is bool:
				return _failure("FillSector missing owned birth-region gate for sector%s" % sector)
			var cap: Variant = ctx["level_cap_by_sector"].get(sector)
			if not cap is int or cap < 0 or cap > 0xffffffff:
				return _failure("FillSector missing/invalid final level cap for sector%s" % sector)
	var count_percent: int = ctx["count_percent_override"]
	var half_percent := int(count_percent / 2)
	if count_low == count_high:
		if count_percent >= 0:
			count_low = int(count_low * (100 + half_percent) / 100)
			count_high = int(count_high * (100 + count_percent) / 100)
		else:
			count_low = int(count_low * (100 + count_percent) / 100)
			count_high = int(count_high * (100 + half_percent) / 100)
	else:
		count_low = int(count_low * (100 + count_percent) / 100)
		count_high = int(count_high * (100 + count_percent) / 100)
	var classes: Dictionary = {}
	for entry: Vector3i in entries:
		for type_id: int in _variants(entry.x):
			if classes.has(type_id):
				continue
			var source_class: int = class_of.call(type_id)
			if source_class < 0:
				return _failure("FillSector missing owned creature class for type%d" % type_id)
			# Parity-ledger note: the equipment/motion helper branch and the
			# hero-relation level branch are not applied to unarmed types.
			classes[type_id] = source_class
	var diff := Balance.difficulty_index(ctx["difficulty"])
	var tuning: Dictionary = {}
	for offset: int in [1932 + diff * 4, 2448 + diff * 4, 4540 + diff * 4, 4564 + diff * 4]:
		var value: int = balance.i32(offset, I32_MISSING)
		if value == I32_MISSING:
			return _failure("FillSector missing owned balance i32 at%d" % offset)
		tuning[offset] = value
	for offset: int in [1956, 2512, 2432, 2440]:
		var value: float = balance.f32(offset, NAN)
		if not is_finite(value) or value < 0.0:
			return _failure("FillSector missing/invalid owned balance f32 at%d" % offset)
		tuning[offset] = value
	return {"ok": true, "error": "", "entries": entries, "count_low": count_low,
		"count_high": count_high, "normalizer": normalizer, "alert": alert,
		"raw_low": raw_low, "raw_high": raw_high, "lower": lower, "upper": upper,
		"area": area, "classes": classes, "diff": diff, "tuning": tuning}

## Whole-hook preflight uses the identical preparation path without consuming RNG.
static func validate_context(args: Array, ctx: Dictionary, balance: RefCounted, class_of: Callable) -> String:
	return _prepare(args, ctx, balance, class_of)["error"]

static func plan(args: Array, ctx: Dictionary, balance: RefCounted, class_of: Callable, admit: Callable,
		random_draw: Callable, equip: Callable = Callable(),
		group_occupied: Callable = Callable()) -> Dictionary:
	var prepared := _prepare(args, ctx, balance, class_of)
	if not prepared["ok"]:
		return prepared
	if not admit.is_valid() or not random_draw.is_valid():
		return _failure("FillSector requires world admission and nonnegative integer RNG")
	var entries: Array[Vector3i] = prepared["entries"]
	var count_low: int = prepared["count_low"]
	var count_high: int = prepared["count_high"]
	var normalizer: int = prepared["normalizer"]
	var alert: int = prepared["alert"]
	var raw_low: int = prepared["raw_low"]
	var raw_high: int = prepared["raw_high"]
	var lower: Vector2i = prepared["lower"]
	var upper: Vector2i = prepared["upper"]
	var area: int = prepared["area"]
	var classes: Dictionary = prepared["classes"]
	var diff: int = prepared["diff"]
	var tuning: Dictionary = prepared["tuning"]
	var context := ctx.duplicate(true)
	context["cache_clear_current"] = false
	context["cache_invalidate_other_regions"] = false
	var births: Array[Dictionary] = []
	if ctx["enter_mode"] and ctx["region_present"]:
		var interval: int = int(tuning[2512]) if (int(ctx["region_dungeon"]) + int(ctx["region_timestamp_ms"] / 1000)) != 0 else int(tuning[1956])
		if int(ctx["clock_ms"] / 1000) <= interval:
			return _success(births, context)
		context["region_timestamp_ms"] = ctx["clock_ms"]
	if ctx["cache_present"]:
		if ctx["sector_timestamp_ms"] != 0 and ctx["region_id"] == ctx["last_region"]:
			return _success(births, context)
		context["cache_clear_current"] = true
		if ctx["region_id"] != ctx["last_region"]:
			context["cache_invalidate_other_regions"] = (ctx["last_region"] & 0xffffffff) < 100
			context["last_region"] = ctx["region_id"]
	# DETAILLEVEL is an id admission filter, not a count multiplier or a cache.
	if ctx["detail_level"] == 0:
		return _success(births, context)
	var hero: int = ctx["hero_level"]
	if raw_low <= 0 or raw_high <= 0:
		raw_low = hero
		raw_high = hero
	var sorted_low := mini(raw_low, raw_high)
	raw_high = maxi(raw_low, raw_high)
	raw_low = sorted_low
	if ctx["level_override_low"] > 0 and ctx["level_override_high"] > 0:
		raw_low = ctx["level_override_low"]
		raw_high = ctx["level_override_high"]
	var low: int = raw_low + tuning[1932 + diff * 4]
	var high: int = raw_high + tuning[2448 + diff * 4]
	var total := 0
	for entry: Vector3i in entries:
		total += entry.y
	if low <= 0 or total <= 1:
		return _success(births, context)
	var base: int = low if hero <= low else mini(hero, high)
	if base <= 5:
		base += int(random_draw.call()) % 2
	elif base < 30:
		base += int((int(random_draw.call()) % 4 + int(random_draw.call()) % 4) / 2) - 1
	elif base < 90:
		base += int((int(random_draw.call()) % 6 + int(random_draw.call()) % 6) / 2) - 2
	elif base < 250:
		base += int((int(random_draw.call()) % 10 + int(random_draw.call()) % 10) / 2) - 3
	var minutes := int(int(ctx["stats_duration_ms"] / 1000) / 60)
	var extra := int((100.0 * (1.0 - 1.0 / (1.0 + (minutes - 1) / 120.0))) * 0.1) if minutes >= 1 else 0
	if ctx["hero_source_byte"] > 5:
		var source_factors := [1.34, 1.67, 2.0, 2.3399999]
		extra = int(extra + (source_factors[diff] if diff < 4 else 1.0))
	var percent: int = (int(tuning[4540 + diff * 4]) + extra) & 0xffffffff
	var level := mini(300, int(maxf(1.0, base * (1.0 + percent * 0.0099999998) + tuning[4564 + diff * 4] + 0.5)))
	var chosen := count_low
	if hero > low:
		chosen = count_high
		if hero < high and count_low != count_high:
			var sanitized_low := maxi(0, count_low)
			var sanitized_high := 1 if count_high < 0 else count_high
			if sanitized_low == sanitized_high:
				chosen = sanitized_low
			else:
				var first := mini(sanitized_low, sanitized_high)
				var last := maxi(sanitized_low, sanitized_high)
				chosen = first + int(random_draw.call()) % (last - first + 1)
	var multiplier: float = tuning[2432] if classes[entries[0].x] in [3, 6, 4] else tuning[2440]
	var requested := maxi(1, int(area * int(chosen * multiplier) / normalizer))
	var rows: Array[Dictionary] = []
	# Native group counter v291 starts at zero (00018.c:891).
	var counters := [0]
	for _index: int in requested:
		var roll := int(random_draw.call()) % total
		var cumulative := 0
		var type_id := entries[0].x
		var membership := entries[0].z
		for entry: Vector3i in entries:
			cumulative += entry.y
			if roll <= cumulative:
				type_id = entry.x
				membership = entry.z
				break
		# Native rows start at the zero cell; only a placement writes one.
		var row := {"type": type_id, "cell": Vector2i.ZERO, "membership": membership,
			"queue": 0, "quota": 0, "group": 0}
		if equip.is_valid():
			# 827FC1E: the MakeGroup weapon pool resolves per row at planning,
			# ahead of the first placement attempt (00018.c:1048 before :1234),
			# so its draws and reserved identities precede every cell draw.
			var staged_equip: Dictionary = equip.call(type_id, level)
			if staged_equip.has("error"):
				return _failure(str(staged_equip["error"]))
			if not staged_equip.is_empty():
				row["equip"] = staged_equip
		if group_occupied.is_valid():
			# Leader bookkeeping follows equipment creation and precedes the
			# first placement attempt (00018.c:1066-1233).
			var quota := _leader_quota(type_id, int(classes[type_id]), counters,
				bool(ctx["region_dungeon"]), random_draw)
			if quota > 0:
				row["queue"] = 1
				row["quota"] = quota
		var placed := false
		for _attempt: int in 50:
			var cell := _cell_draw(lower, upper, random_draw)
			if not admit.call(cell, true, type_id):
				continue
			if row["queue"] == 1:
				# A leader keeps 2000 cells from every earlier leader row,
				# including failed ones parked at the zero cell
				# (00018.c:1279-1295).
				var clear := true
				for prior: Dictionary in rows:
					if prior["queue"] != 1:
						continue
					var delta: Vector2i = cell - prior["cell"]
					if int(sqrt(float(delta.x * delta.x + delta.y * delta.y))) <= 1999:
						clear = false
						break
				if not clear:
					continue
			row["cell"] = cell
			placed = true
			break
		if not placed:
			# First-placement failure destroys the row's created items but keeps
			# the cursor, the reserved identities, the consumed draws and the
			# original queue/quota flags (00018.c:1308-1333).
			row["type"] = 0
			row.erase("equip")
		rows.append(row)
	# Second pass (00018.c:1338-1486): a same-class row joins the first
	# quota-carrying leader with fresh 5000..10000 identities; everything
	# else keeps the uniform rectangle fallback.
	for row: Dictionary in rows:
		if row["queue"] != 0:
			continue
		var attached := false
		if group_occupied.is_valid():
			var leader: Dictionary = {}
			var follower_class: int = int(classes.get(row["type"], -1))
			for candidate: Dictionary in rows:
				if candidate["queue"] == 1 and candidate["quota"] > 0 \
						and int(classes.get(candidate["type"], -1)) == follower_class:
					leader = candidate
					break
			if not leader.is_empty():
				for _attempt: int in 50:
					var cell := Vector2i(leader["cell"].x + int(random_draw.call()) % 5 - 2,
						leader["cell"].y + int(random_draw.call()) % 5 - 2)
					if not admit.call(cell, false, row["type"]):
						continue
					if leader["group"] == 0:
						# The leader's identity is drawn once for its first
						# accepted follower and reused (00018.c:1379-1416).
						while true:
							var drawn := int(random_draw.call()) % 5001 + 5000
							if not group_occupied.call(drawn):
								leader["group"] = drawn
								leader["group_anchor"] = leader["cell"]
								break
					row["group"] = leader["group"]
					row["group_anchor"] = leader["cell"]
					row["cell"] = cell
					row["queue"] = 2
					leader["quota"] -= 1
					attached = true
					break
		if attached:
			continue
		# Even retired rows consume this fallback; a successful fallback never
		# revives type0 (00018.c:1425-1482).
		for _attempt: int in 50:
			var cell := _cell_draw(lower, upper, random_draw)
			if admit.call(cell, false, row["type"]):
				row["cell"] = cell
				row["queue"] = 2
				break
	for row: Dictionary in rows:
		var type_id: int = row["type"]
		if type_id == 0:
			continue
		if type_id == 516:
			if int(random_draw.call()) % 4 == 1:
				type_id = 593 if int(random_draw.call()) % 2 == 0 else 592
		elif type_id == 592:
			if int(random_draw.call()) % 6 == 1:
				type_id = 593 if int(random_draw.call()) % 2 == 0 else 516
		elif type_id == 593:
			if int(random_draw.call()) % 6 == 1:
				type_id = 516 if int(random_draw.call()) % 2 == 0 else 592
		elif type_id == 513:
			if int(random_draw.call()) % 9 == 1:
				type_id = 590 if int(random_draw.call()) % 2 == 0 else 589
		var cell: Vector2i = row["cell"]
		var facing := int(random_draw.call()) % 361
		var birth_level := level
		var birth_sector := Vector2i(floori(cell.x / 64.0), floori(cell.y / 64.0))
		if ctx["dungeon_birth_by_sector"][birth_sector]:
			birth_level += 1 + int(random_draw.call()) % 2
		var level_cap: int = ctx["level_cap_by_sector"][birth_sector]
		birth_level = mini(birth_level, level_cap)
		birth_level &= 0xffff
		var birth := {"type": type_id, "cell": cell,
			"world_position": Vector2i(int((cell.x + 0.5) * CELL_SCALE), int((cell.y + 0.5) * CELL_SCALE)),
			"level": birth_level, "facing_degrees": facing, "membership": int(row["membership"]),
			"alert": alert, "source_flags": 0}
		if row.has("equip"):
			birth["equip"] = row["equip"]
		if group_occupied.is_valid():
			# The row's group identity publishes with the birth
			# (00018.c:1379-1421 assigns it; :1757-1763 stores it on the
			# creature and registers it in the script group map).
			birth["group"] = int(row["group"])
			if int(row["group"]) > 0:
				birth["group_anchor"] = row["group_anchor"]
		births.append(birth)
	return _success(births, context)
