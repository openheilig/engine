extends RefCounted
## Selected Linux820E04C item bonuses,8219FCE temporary ranks,82047D4 totals.
const LOOKUP_GROUPS := [
	[1000,1078,1090,1057,1069,1065,1061,1073,1038],
	[1001,1079,1091,1058,1062,1066,1070,1074,1039],
	[1002,1080,1092,1059,1063,1067,1071,1075,1040],
	[1009,1093,1060,1064,1068,1072,1076,1041]]
const PAIRED := {1022:1023,1024:1025,1026:1027,1028:1029,
	1000:1038,1001:1039,1002:1040,1009:1041,1073:1038,1074:1039,1075:1040,
	1076:1041,1025:1024,1027:1026,1029:1028,1038:1073,1039:1074,1040:1075,1041:1076}
static func bonus(arts: Array, id: int, amount: int, actor_type: int) -> String:
	for art: Dictionary in arts:
		var art_id := int(art["id"])
		var selected := _matches(art_id, canonical(id))
		if id == 844:
			if not art.has("kind"):
				return "Art family metadata is unavailable."
			selected = actor_type != 8 and (int(art["kind"]) == 1 or art_id == 1019)
		elif id == 845:
			if not art.has("kind"):
				return "Art family metadata is unavailable."
			selected = int(art["kind"]) == 2 and art_id != 1019
		if selected:
			_add_rank(art, amount)
			if id not in [844,845]:
				var paired: int = PAIRED.get(art_id, -1)
				for partner: Dictionary in arts:
					if int(partner["id"]) == paired:
						_add_rank(partner, amount)
						break
				break
	return ""

static func rebuild(arts: Array, definitions: Dictionary) -> String:
	for art: Dictionary in arts:
		var id := int(art["id"])
		if not art.get("level") is int or art["level"] < 0 or art["level"] > 255 \
				or not art.get("temp") is int or art["temp"] < 0 or art["temp"] > 255:
			return "Art ranks must fit their native byte fields."
		var remaining: Variant = art.get("remaining", 0.0)
		if not (remaining is float or remaining is int) or not is_finite(float(remaining)) or remaining < 0:
			return "Art recovery remaining time must be finite and nonnegative."
		if not definitions.has(id):
			return "Regeneration coefficients are unavailable for art %d." % id
		var row: Dictionary = definitions[id]
		art["kind"] = int(row["kind"])
		art["total"] = PackedFloat32Array([Regen.total(row["base"], row["step"], int(art["level"]), int(art.get("temp", 0)))])[0]
		art["multiplier"] = 1.0
		art["remaining"] = minf(float(art.get("remaining", 0.0)), float(art["total"]))
	return ""

static func reduce_recovery(arts: Array, targets: Array, percentage: float) -> String:
	var divisor := percentage * 0.0099999998 + 1.0
	if not is_finite(divisor) or divisor <= 0:
		return "Art recovery reduction has an invalid divisor."
	for art: Dictionary in arts:
		if targets.has(int(art["id"])):
			art["total"] = maxf(1.0, PackedFloat32Array([float(art["total"]) / divisor])[0])
			art["remaining"] = minf(float(art.get("remaining", 0.0)), float(art["total"]))
	return ""

static func canonical(id: int) -> int:
	if id == 1094:
		return 1001
	if id == 1097:
		return 1002
	for entry: Array in LOOKUP_GROUPS:
		if entry.has(id):
			return int(entry[0])
	return id

static func _matches(art_id: int, id: int) -> bool:
	if art_id == id:
		return true
	for group: Array in LOOKUP_GROUPS:
		if group[0] == id:
			return group.has(art_id)
	return false

static func _add_rank(art: Dictionary, amount: int) -> void:
	var increment := amount & 0xffff
	if int(art.get("temp", 0)) + increment <= 255:
		art["temp"] = int(art.get("temp", 0)) + increment
