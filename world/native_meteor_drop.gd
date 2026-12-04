extends RefCounted
## 82FB128 emits kind823 at an independently scattered point; 845804E and
## 84576D0 own its delayed fall and one transition into impact.
const Smoke := preload("res://world/native_meteor_smoke.gd")
const INITIAL_OFFSET := Vector2(-100, 500)
const VELOCITY := Vector2(160, -800)
const ROCK := "gibs01.grn"
const TEXTURES := ["PARTICLE_SMOKE04.TGA", "C_LAVA00.TGA", "FX_KRATER01.TGA", "FX_KRATER02.TGA", "PARTICLE_GLOW03.TGA"]

static func start(center: Vector2i, rolls: Vector3i, detail: int = 2) -> Dictionary:
	if mini(rolls.x, mini(rolls.y, rolls.z)) < 0: return {}
	return {"point": center + Vector2i(120 - rolls.x % 241, 120 - rolls.y % 241),
		"delay": Vector2((rolls.z % 801) * 0.001, 0).x, "age": 0.0,
		"offset": INITIAL_OFFSET, "phase": 0, "crater_clock": 0.0,
		"detail": clampi(detail, 0, 2), "smoke": Smoke.start()}


## The tick that starts the fall does not also advance its offset.
static func advance(drop: Dictionary, elapsed: float, draw: Callable) -> bool:
	if not is_finite(elapsed) or elapsed <= 0.0: return false
	drop["age"] = Vector2(float(drop["age"]) + elapsed, 0).x
	match drop["phase"]:
		0:
			if drop["age"] >= drop["delay"]: drop["phase"] = 1
		1:
			var offset: Vector2 = drop["offset"]
			var rows: PackedFloat32Array = drop["smoke"]
			Smoke.advance(rows, elapsed)
			Smoke.trail(rows, Vector3(offset.x, 0.0, offset.y), drop["age"], drop["detail"], draw)
			offset += VELOCITY * elapsed
			if offset.y > 0.0:
				drop["offset"] = offset
			else:
				drop["offset"] = Vector2.ZERO
				drop["phase"] = 2
				Smoke.burst(rows, draw)
				return true
		2:
			if not Smoke.advance(drop["smoke"], elapsed):
				drop["crater_clock"] = 15.0 / Smoke.DETAIL_FACTORS[drop["detail"]]
				drop["phase"] = 3
		3:
			drop["crater_clock"] = Vector2(float(drop["crater_clock"]) - elapsed, 0).x
			if drop["crater_clock"] <= 0.0:
				drop["crater_clock"] = 3.0
				drop["phase"] = 4
		4:
			drop["crater_clock"] = Vector2(float(drop["crater_clock"]) - elapsed, 0).x
	return false


static func retired(drop: Dictionary) -> bool:
	return drop["phase"] == 4 and drop["crater_clock"] <= 0.0


static func crater_alpha(drop: Dictionary) -> float:
	return float(clampi(int(85.0 * drop["crater_clock"]), 0, 255)) / 255.0 if drop["phase"] == 4 else 1.0


static func valid(drop: Variant) -> bool:
	if not drop is Dictionary or not drop.get("point") is Vector2i \
			or not Rect2i(0, 0, 6400, 6400).has_point(Movement.native_cell(drop["point"])) \
			or not drop.get("offset") is Vector2 or not drop["offset"].is_finite() \
			or not drop.get("phase") is int or drop["phase"] < 0 or drop["phase"] > 4 \
			or not drop.get("detail") is int or drop["detail"] not in [0, 1, 2]: return false
	for key: String in ["delay", "age", "crater_clock"]:
		if not drop.get(key) is float or not is_finite(drop[key]) or drop[key] < 0.0: return false
	if drop["delay"] > 0.800001 or retired(drop) or not Smoke.valid(drop.get("smoke"), drop["age"]): return false
	var rows: PackedFloat32Array = drop["smoke"]
	var clock: float = drop["crater_clock"]
	match drop["phase"]:
		0: return drop["age"] <= drop["delay"] and clock == 0.0 and rows.size() == Smoke.HEADER \
			and drop["offset"] == INITIAL_OFFSET
		1: return drop["age"] >= drop["delay"] and clock == 0.0 \
			and drop["offset"].y > 0.0 and drop["offset"].y <= INITIAL_OFFSET.y
		2: return drop["age"] > drop["delay"] and clock == 0.0 and drop["offset"] == Vector2.ZERO
	var cap: float = 3.0 if drop["phase"] == 4 else 15.0 / Smoke.DETAIL_FACTORS[drop["detail"]]
	return clock > 0.0 and clock <= cap and drop["offset"] == Vector2.ZERO and rows.size() == Smoke.HEADER
