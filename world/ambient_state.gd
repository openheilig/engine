extends RefCounted
## Session-owned source population lifetime. Integer draws are a persisted port
## stream, NOT a claim of libc RNG seed/state or native randomized positions.
const RNG_MODULUS := 2147483647
const RNG_MULTIPLIER := 16807
var rng_state: int = 1
var last_region: int = 0xffffffff
var clock_ms: int = 0
var stats_duration_ms: int = 0
var difficulty: int = 0
var detail_level: int = 0
## Derived equipment-set piece counts; index28 is NOT a skill/effect byte.
var hero_set_counts := PackedByteArray()
var hero_source_class: int = 1
var hero_personal_flags: int = 0
var sectors: Dictionary[Vector2i, Dictionary] = {}
var actors: Array[Dictionary] = []
var last_tick: int = 0

func initialize(inputs: Dictionary) -> void:
	rng_state = int(inputs["rng_state"])
	last_region = int(inputs["last_region"])
	clock_ms = int(inputs["clock_ms"])
	stats_duration_ms = int(inputs["stats_duration_ms"])
	difficulty = int(inputs["difficulty"])
	detail_level = int(inputs["detail_level"])
	hero_set_counts = PackedByteArray(inputs["hero_set_counts"])
	last_tick = int(inputs["last_tick"])
	hero_source_class = int(inputs["hero_source_class"])
	hero_personal_flags = int(inputs["hero_personal_flags"])

## Native duration update truncates the sum per frame and saturates below
## INT_MAX. Its gate is the actual hero personal bit15, not visibility.
func advance(tick: int, delta_seconds: float, active: bool, hero_live: bool) -> void:
	if tick == last_tick:
		return
	var delta_ms := PackedFloat32Array([PackedFloat32Array([delta_seconds])[0] * 1000.0])[0]
	clock_ms = int(float(clock_ms) + delta_ms) & 0xffffffff
	if not hero_live:
		stats_duration_ms = 0
	elif active and (hero_personal_flags & 0x8000) != 0 \
			and delta_ms < float((2147483646 - stats_duration_ms) & 0xffffffff):
		stats_duration_ms = int(float(stats_duration_ms) + delta_ms) & 0xffffffff
	last_tick = tick

func draw() -> int:
	rng_state = (rng_state * RNG_MULTIPLIER) % RNG_MODULUS
	return rng_state

func copy() -> RefCounted:
	var staged: RefCounted = get_script().new()
	staged.initialize({"rng_state": rng_state, "last_region": last_region,
		"clock_ms": clock_ms, "stats_duration_ms": stats_duration_ms,
		"difficulty": difficulty, "detail_level": detail_level,
		"hero_set_counts": Array(hero_set_counts), "last_tick": last_tick,
		"hero_source_class": hero_source_class, "hero_personal_flags": hero_personal_flags})
	staged.sectors = sectors.duplicate(true)
	staged.actors = actors.duplicate(true)
	return staged

## Commit an already-private admitted state without replacing this session
## owner. Cached motion/corpse callables must keep drawing from the same stream.
func commit(staged: RefCounted) -> void:
	rng_state = staged.rng_state
	last_region = staged.last_region
	clock_ms = staged.clock_ms
	stats_duration_ms = staged.stats_duration_ms
	difficulty = staged.difficulty
	detail_level = staged.detail_level
	hero_set_counts = staged.hero_set_counts
	hero_source_class = staged.hero_source_class
	hero_personal_flags = staged.hero_personal_flags
	last_tick = staged.last_tick
	sectors = staged.sectors
	actors = staged.actors

func sector_state(sector: Vector2i, region: int, initial_timer_ms: int, initial_values: Vector3i = Vector3i.ZERO) -> Dictionary:
	if not sectors.has(sector):
		sectors[sector] = {"region": region, "environment_timestamp_ms": initial_timer_ms,
			"timestamp_ms": 0, "retained": [], "spawn_count_percent": initial_values.x & 0xffff,
			"spawn_level_low": initial_values.y & 0xffff, "spawn_level_high": initial_values.z & 0xffff}
	return sectors[sector]

func commit_context(context: Dictionary) -> Array[int]:
	var retired: Array[int] = []
	if not context["cache_present"]:
		return retired
	var sector: Vector2i = context["cache_sector"]
	var current := sector_state(sector, context["region_id"], context["region_timestamp_ms"], context["environment_values"])
	if context["cache_clear_current"]:
		for id: int in current["retained"]:
			retired.append(id)
		current["retained"].clear()
	if context["cache_invalidate_other_regions"]:
		for other: Dictionary in sectors.values():
			if other["region"] != context["region_id"]:
				other["timestamp_ms"] = 0
				for id: int in other["retained"]:
					if not retired.has(id):
						retired.append(id)
				other["retained"].clear()
	last_region = context["last_region"]
	if context["region_present"]:
		current["environment_timestamp_ms"] = context["region_timestamp_ms"]
	# Successful births deliberately never write sector timestamp/retained.
	return retired

func snapshot() -> Dictionary:
	var sector_rows: Array = []
	var coordinates: Array = sectors.keys()
	coordinates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.y < b.y or a.y == b.y and a.x < b.x)
	for sector: Vector2i in coordinates:
		var state: Dictionary = sectors[sector]
		sector_rows.append({"sector": [sector.x, sector.y], "region": state["region"],
			"environment_timestamp_ms": state["environment_timestamp_ms"],
			"timestamp_ms": state["timestamp_ms"], "retained": state["retained"].duplicate(true),
			"spawn_count_percent": state["spawn_count_percent"], "spawn_level_low": state["spawn_level_low"],
			"spawn_level_high": state["spawn_level_high"]})
	return {"rng_state": rng_state, "last_region": last_region, "clock_ms": clock_ms,
		"stats_duration_ms": stats_duration_ms, "difficulty": difficulty, "detail_level": detail_level,
		"hero_set_counts": Array(hero_set_counts), "last_tick": last_tick,
		"hero_source_class": hero_source_class, "hero_personal_flags": hero_personal_flags,
		"sectors": sector_rows, "actors": actors.duplicate(true)}

static func integer(value: Variant, low: int, high: int) -> bool:
	return (value is int or value is float) and is_finite(float(value)) \
		and value == int(value) and value >= low and value <= high

static func validate(value: Variant, actor_rows: Variant) -> String:
	if not value is Dictionary or value.size() != 12 or not actor_rows is Array:
		return "missing or malformed ambient source lifetime"
	for key: String in ["clock_ms", "stats_duration_ms", "last_region"]:
		if not integer(value.get(key), 0, 0xffffffff):
			return "invalid ambient u32 " + key
	if not integer(value.get("rng_state"), 1, RNG_MODULUS - 1) \
			or not integer(value.get("difficulty"), 0, 4) \
			or not integer(value.get("detail_level"), 0, 2) \
			or not integer(value.get("last_tick"), 0, 9007199254740991) \
			or not integer(value.get("hero_source_class"), 0, 15) \
			or not integer(value.get("hero_personal_flags"), 0, 0xffffffff) \
			or not value.get("hero_set_counts") is Array or value["hero_set_counts"].size() != 100:
		return "invalid ambient RNG/settings/source counter"
	for byte: Variant in value["hero_set_counts"]:
		if not integer(byte, 0, 255):
			return "invalid derived hero equipment-set piece count"
	if not value.get("sectors") is Array or not value.get("actors") is Array:
		return "invalid ambient source tables"
	var previous := -1
	var owned_ids := {}
	for actor: Variant in actor_rows:
		if not actor is Dictionary or not integer(actor.get("id"), 1, 9007199254740991):
			return "invalid registry identity in ambient lifetime"
		owned_ids[int(actor["id"])] = actor
	var ambient_ids := {}
	for row: Variant in value["actors"]:
		var reason := validate_actor(row)
		if reason != "":
			return reason
		var id := int(row["actor_id"])
		if id <= previous or not owned_ids.has(id) or owned_ids[id].get("native_type") != row["type"]:
			return "ambient identity is noncanonical or disagrees with registry"
		ambient_ids[id] = true
		previous = id
	previous = -1
	var retained_owners := {}
	for row: Variant in value["sectors"]:
		if not row is Dictionary or row.size() != 8 or not row.get("sector") is Array \
				or row["sector"].size() != 2 or not integer(row["sector"][0], 0, 99) \
				or not integer(row["sector"][1], 0, 99) or not integer(row.get("region"), 0, 255) \
				or not integer(row.get("spawn_count_percent"), 0, 65535) \
				or not integer(row.get("spawn_level_low"), 0, 65535) \
				or not integer(row.get("spawn_level_high"), 0, 65535) \
				or not integer(row.get("environment_timestamp_ms"), 0, 0xffffffff) \
				or not integer(row.get("timestamp_ms"), 0, 0xffffffff) or not row.get("retained") is Array:
			return "invalid ambient sector cache"
		var key := int(row["sector"][1]) * 100 + int(row["sector"][0])
		if key <= previous:
			return "ambient sector cache is duplicated or noncanonical"
		previous = key
		for retained: Variant in row["retained"]:
			if not integer(retained, 1, 9007199254740991) or not ambient_ids.has(int(retained)) or retained_owners.has(int(retained)):
				return "ambient sector snapshot has an invalid or multiply owned actor identity"
			var actor: Dictionary = owned_ids[int(retained)]
			if not integer(actor.get("flags"), 0, 0xffffffff):
				return "ambient retained actor lacks valid lifecycle flags"
			if (int(actor["flags"]) & ActorState.FLAG_ALIVE) == 0:
				for key_name: String in ["cell_x", "cell_y"]:
					var coordinate: Variant = actor.get(key_name)
					if not (coordinate is int or coordinate is float) or not is_finite(float(coordinate)):
						return "ambient retained actor lacks a finite sector position"
				if Vector2i(floori(float(actor["cell_x"]) / 64.0), floori(float(actor["cell_y"]) / 64.0)) \
						!= Vector2i(int(row["sector"][0]), int(row["sector"][1])):
					return "dormant ambient actor disagrees with its retained sector owner"
			retained_owners[int(retained)] = true
	return ""

static func validate_actor(row: Variant) -> String:
	if not row is Dictionary or row.size() != 14:
		return "invalid ambient actor source fields"
	for key: String in ["actor_id", "type", "level", "facing_degrees", "membership", "alert", "source_flags", "source_class", "script_word", "flags500", "personal_flags512", "state252", "state336", "life1232"]:
		if not integer(row.get(key), -2147483648, 9007199254740991):
			return "invalid ambient actor source field " + key
	if row["actor_id"] < 1 or not integer(row["type"], 1, 65535) \
			or row["level"] < 0 or row["level"] > 65535 or row["facing_degrees"] < 0 \
			or row["facing_degrees"] > 360 \
			or row["source_class"] < 2 or row["source_class"] > 15:
		return "ambient actor source value out of range"
	return ""

func restore(value: Dictionary) -> void:
	initialize(value)
	sectors.clear()
	for row: Dictionary in value["sectors"]:
		sectors[Vector2i(int(row["sector"][0]), int(row["sector"][1]))] = {
			"region": int(row["region"]), "timestamp_ms": int(row["timestamp_ms"]),
			"environment_timestamp_ms": int(row["environment_timestamp_ms"]),
			"spawn_count_percent": int(row["spawn_count_percent"]), "spawn_level_low": int(row["spawn_level_low"]),
			"spawn_level_high": int(row["spawn_level_high"]),
			"retained": row["retained"].map(func(id: Variant) -> int: return int(id))}
	actors.clear()
	for row: Dictionary in value["actors"]:
		var canonical := {}
		for key: String in row:
			canonical[key] = int(row[key])
		actors.append(canonical)
