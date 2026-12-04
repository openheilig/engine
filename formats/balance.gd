extends RefCounted
const Pak := preload("res://formats/pak.gd")
## bin/balance.bin -- the global tuning table, read at the offsets the key map
## names (research/formats/generated/balance-keymap.tsv, 354 of 379 keys
## resolved to offsets).
##
## The fixed tuning region has unnamed scalar slots; names were recovered from
## the text loader's stores and live beside the offsets below. The shipping
## binary loader also reads a length-prefixed fixed region and trailing keyed
## collections. horse_profile walks that framing rather than treating runtime
## container locations as file offsets (see research/formats/balance-bin.md).
##
## Only the offsets this project actually consumes are named. Adding one means
## looking it up in the key map, not guessing.

const F32 := 4

## The saturating-rating triplets. Each family stores {off, s, w} at three
## consecutive f32 slots, and the family's name is retail's own key prefix.
## AW is Angriffswert (attack rating), VW Verteidigungswert (defence rating).
## See Combat.skill_rating for what the three numbers do.
const AW := {
	"STK": 188, "SK": 116, "AK": 140, "KK": 164, "FK": 92, "BK": 212,
	"FEK": 236, "W": 380, "HR": 404,
}
const VW := {"W": 392, "HP": 416}
## Boss and champion defence multipliers, from the same table.
const VW_FAK_BOSS := 2252
const VW_FAK_CHAMP := 2256
## The derived-stat kernel's offset, used by Combat.stat_kernel.
const BAL_STAT_OFF := 32

## THE DIFFICULTY LEVEL-BAND ADJUSTMENTS, and they were the last unread input to
## the creature-level clamp (Sacred.SpawnLevels.level_for).
##
## Both are SIX-ELEMENT int32 ARRAYS, indexed by the difficulty index. The key
## map names only the first element of each, which is why they read as scalars:
## the gap to the next named key is exactly 24 bytes in both cases (`OffLevel`
## 1932 -> `Respawn` 1956, `LevelKap` 2448 -> `ObereEXPAnteil` 2472), and the
## parser that fills them (`sub_812BA04`) splits a `key = a,b,c,d,e,f` line and
## caps the count at six.
##
##   OffLevel  = [0, 35,  70, 128,   0, 0]   added to the band's LOW bound
##   LevelKap  = [50, 120, 190, 250, 250, 0] added to the band's HIGH bound
##
## They are int32 despite sitting in a float table: the writers are `fistp`
## after `strtod` with the FPU rounding forced to truncate (`0x8130cf0`) and a
## plain store after `strtol` (`0x8130b1f`). Read as floats they are denormals.
const OFF_LEVEL := 1932
const LEVEL_KAP := 2448
const DIFFICULTIES := 6
## Index 5 is the fallback and is {0, 0} -- no adjustment at all, so the band's
## own bounds are used verbatim. Index 4 is dead data: no code path selects it.
const DIFF_FALLBACK := 5

var found := false
var _b := PackedByteArray()
var _horse_ready: bool = false
var _horse_offsets: Dictionary[int, int] = {}
var _horse_problem: Dictionary = {}
var _positive_lists: Dictionary[int, Array] = {}
var _rarity_thresholds: Dictionary[int, int] = {}
var _quality_weights: Dictionary[int, int] = {}
var _unique_offset: int = -1
var _unique_ready: bool = false
var _unique_thresholds: Dictionary[int, Vector3] = {}
var _unique_problem: Dictionary = {}


func _init(install: String) -> void:
	_b = FileAccess.get_file_as_bytes(Pak.resolve(install.path_join("bin/balance.bin")))
	found = _b.size() > 0


## The f32 at `offset`, or `fallback` when the file is missing or too short.
## A missing balance.bin must not silently become zero: every value here is a
## divisor or a curve bound, and zero changes the arithmetic rather than
## disabling it.
func f32(offset: int, fallback: float = 0.0) -> float:
	if not found or offset < 0 or offset + F32 > _b.size():
		return fallback
	return _b.decode_float(offset)


func i32(offset: int, fallback: int = 0) -> int:
	if not found or offset < 0 or offset + F32 > _b.size():
		return fallback
	return _b.decode_s32(offset)


## 8218312 applies SpellFakBoss first, otherwise SpellFakChamp, after the
## integer level/5 step. The serialized block has a four-byte size prefix.
func npc_spell_rank(level: int, flags500: int, flags696: int) -> int:
	@warning_ignore("integer_division")
	var rank := level / 5 + 1
	if (flags500 & 0x80000) == 0 and (flags696 & 0x40) == 0: return rank
	var scale := f32(4628 if (flags500 & 0x80000) != 0 else 4632, NAN)
	return (int(float(rank) * scale) & 0xffff) if is_finite(scale) and scale > 0.0 else -1


## 81FA382 reads the serialized f32 endpoints and i32 level breaks. Its
## denominator is the distance from the lower break, not the segment width.
func npc_spell_power(rank: int) -> float:
	if rank < 1 or rank > 65535 or _b.size() < 2064: return NAN
	var position := 5 * rank - 2
	var segment := 0
	while segment < 3 and (position < i32(2048 + 4 * segment) or position > i32(2052 + 4 * segment)):
		segment += 1
	var distance := position - i32(2048 + 4 * segment)
	if distance == 0: return NAN
	var lower := f32(2028 + 4 * segment)
	var power := lower + (f32(2032 + 4 * segment) - lower) / distance
	return 1.0 if power <= 0.0 else power


## One family's {off, s, w} as a Vector3, reading the three consecutive slots.
## `table` is AW or VW.
func triplet(table: Dictionary, family: String) -> Vector3:
	if not table.has(family):
		return Vector3.ZERO
	var o: int = table[family]
	return Vector3(f32(o), f32(o + F32), f32(o + F32 * 2))


## Every family in a table, sorted, so a gate can sweep them without repeating
## the list.
func families(table: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for k in table:
		out.append(k)
	out.sort()
	return out


## The difficulty INDEX retail derives from the selected difficulty, exactly as
## `sub_81806DC` and ~20 other sites do it:
##
##     4 -> 3,  3 -> 2,  2 -> 1,  1 -> 0,  anything else -> 5
##
## `difficulty` is 1..4 = Silver / Gold / Platinum / Niob. The odd shape is
## retail's own: the default arm is `5 * (d != 1)`, so 1 falls through to 0 and
## everything else lands on the no-adjustment fallback.
static func difficulty_index(difficulty: int) -> int:
	match difficulty:
		4: return 3
		3: return 2
		2: return 1
		1: return 0
	return DIFF_FALLBACK


## `(OffLevel[i], LevelKap[i])` for a difficulty, as the two amounts added to a
## sector band's low and high bounds. Zero-zero when balance.bin is missing,
## which is the identity and leaves the band untouched rather than inventing a
## shift.
func difficulty_adjust(difficulty: int) -> Vector2i:
	var i := difficulty_index(difficulty)
	if i < 0 or i >= DIFFICULTIES:
		return Vector2i.ZERO
	return Vector2i(i32(OFF_LEVEL + i * 4), i32(LEVEL_KAP + i * 4))


## One of the six-element int arrays, whole. For a caller that wants to see the
## whole progression rather than one difficulty's slot.
func int_array(offset: int, n: int = DIFFICULTIES) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in n:
		out.append(i32(offset + i * 4))
	return out


## `ProzAW[difficulty]` -- the factor a NON-HERO's attack and defence ratings
## are multiplied by. The two getters (sub_81FA5AA, sub_81FA622) apply it only
## when the creature's type-id exceeds 0x10, and the eight playable classes are
## 1..9, so it never touches the player. Retail ships
## [1.0, 1.5, 2.5, 4.5, 1.04, 0.65]: a monster on Niob hits and blocks at four
## and a half times its own numbers.
const PROZ_AW := 1812

func proz_aw(difficulty: int) -> float:
	var i := difficulty_index(difficulty)
	if i < 0 or i >= DIFFICULTIES:
		return 1.0
	return f32(PROZ_AW + i * 4, 1.0)


## Native HorseData lookup by the already-selected signed profile key. Success
## is {profile: int, values: PackedInt32Array}, with all seven signed integers;
## values[0] is the baseline before the actor kernel's signed16 conversion.
## Failure is {error: String, kind: String}: missing_data, missing_collection,
## malformed_data or absent_profile. A present zero never becomes an error.
## Framing/index validation is cached lazily over this reader's opened bytes.
## No profile selection, movement formula or fallback belongs in this reader.
func horse_profile(profile: int) -> Dictionary:
	if not _horse_ready:
		_index_horse_profiles()
	if not _horse_problem.is_empty():
		return _horse_problem
	if not _horse_offsets.has(profile):
		return {"error": "HorseData profile %d is absent" % profile, "kind": "absent_profile"}
	var offset: int = _horse_offsets[profile]
	var values := PackedInt32Array()
	values.resize(7)
	for field in 7:
		values[field] = _b.decode_s32(offset + field * 4)
	return {"profile": profile, "values": values}

## Source815EC98's selected global RarePositiveList fallback. Runtime
## data-manager overrides belong to the session; this reader never invents one.
func item_realization_tables(equipment_type: int) -> Dictionary:
	if not _horse_ready:
		_index_horse_profiles()
	if not _horse_problem.is_empty():
		return _horse_problem
	var rows: Array = _positive_lists.get(equipment_type, [])
	var ranges: Array[Vector2i] = []
	for row: Vector3i in rows:
		ranges.append(Vector2i(row.x, row.y))
	return {"equipment_type": equipment_type, "positive_ranges": ranges,
		"socket_limit": rows[0].z if not rows.is_empty() else 0,
		"rarity_thresholds": _ordered_pairs(_rarity_thresholds)}

## 8369CE6 projects ItemThrowProbabilities into fixed0..17 unsigned16 weights.
func item_quality_weights() -> Dictionary:
	if not _horse_ready:
		_index_horse_profiles()
	if not _horse_problem.is_empty():
		return _horse_problem
	var entries: Array[Vector2i] = []
	for quality: int in 18:
		var weight: int = _quality_weights.get(quality, 0)
		entries.append(Vector2i(quality, weight & 0xffff))
	return {"entries": entries}

## Collection5 is serialized into global+4992 (8B8A7A0), NOT the rarity
## pair map. 86607DC:1161-1167 reads {i32 id, f32 off, f32 scale, f32 weight}.
## Its absence/truncation does not invalidate C1-C4-only HorseData consumers.
## First serialized match wins: 8134A18 stops at the first matching vector row.
func unique_thresholds() -> Dictionary:
	if not _horse_ready:
		_index_horse_profiles()
	if not _horse_problem.is_empty():
		return _horse_problem
	if not _unique_ready:
		_unique_ready = true
		if _unique_offset < 0 or _unique_offset + 4 > _b.size():
			_unique_problem = {"error": "balance.bin lacks UniqueThreshold collection5 count", "kind": "missing_collection"}
		else:
			var count := _b.decode_u32(_unique_offset)
			var cursor := _unique_offset + 4
			@warning_ignore("integer_division")
			if count > (_b.size() - cursor) / 16:
				_unique_problem = {"error": "truncated balance.bin UniqueThreshold collection5 records", "kind": "malformed_data"}
			else:
				for _entry in count:
					var key: int = _b.decode_s32(cursor)
					if not _unique_thresholds.has(key):
						_unique_thresholds[key] = Vector3(
							_b.decode_float(cursor + 4), _b.decode_float(cursor + 8), _b.decode_float(cursor + 12))
					cursor += 16
	if not _unique_problem.is_empty():
		return _unique_problem
	return {"entries": _unique_thresholds.duplicate(), "source": "LGP:86607DC collection5/8134A18"}

## 86607DC's collection6 populates balance base+5004. The counted
## definitions form an ordered vector per skill; their order changes a roll.
func merchant_parts() -> Dictionary:
	if not _horse_ready:
		_index_horse_profiles()
	if not _horse_problem.is_empty():
		return _horse_problem
	if _unique_offset < 0 or _unique_offset + 4 > _b.size():
		return {"error": "MerchantParts requires the preceding UniqueThreshold collection"}
	var cursor := _unique_offset + 4 + _b.decode_u32(_unique_offset) * 16
	if cursor + 4 > _b.size():
		return {"error": "balance.bin lacks the MerchantParts collection count"}
	var count := _b.decode_u32(cursor)
	cursor += 4
	if count > (_b.size() - cursor) / 8:
		return {"error": "truncated MerchantParts skill records"}
	var pools: Dictionary[int, PackedInt32Array] = {}
	for _record in count:
		if cursor + 8 > _b.size():
			return {"error": "truncated MerchantParts skill record"}
		var skill := _b.decode_s32(cursor)
		var length := _b.decode_u32(cursor + 4)
		cursor += 8
		if skill <= 0 or length > (_b.size() - cursor) / 4:
			return {"error": "invalid MerchantParts skill/vector"}
		if length == 0: continue # The original only creates a map entry when pushing a definition.
		var pool: PackedInt32Array = pools.get(skill, PackedInt32Array())
		var start := pool.size()
		pool.resize(start + length)
		for index in length:
			var definition := _b.decode_s32(cursor)
			if definition <= 0 or definition >= 32352:
				return {"error": "invalid MerchantParts item definition"}
			pool[start + index] = definition
			cursor += 4
		pools[skill] = pool
	return {"entries": pools}

static func _ordered_pairs(values: Dictionary[int, int]) -> Array[Vector2i]:
	var keys := values.keys()
	keys.sort()
	var pairs: Array[Vector2i] = []
	for key: int in keys:
		pairs.append(Vector2i(key, values[key]))
	return pairs


func _index_horse_profiles() -> void:
	_horse_ready = true
	if _b.is_empty():
		_horse_problem = {"error": "balance.bin is unavailable or empty", "kind": "missing_data"}
		return
	var fixed_length: int = _horse_count(0, "fixed blob length")
	if fixed_length < 0:
		return
	var cursor: int = _horse_span(4, fixed_length, 1, "fixed blob")
	if cursor < 0:
		return
	var count: int = _horse_count(cursor, "collection 1")
	if count < 0:
		return
	cursor += 4
	# Eight bytes per entry is a lower bound even when every row count is zero.
	if _horse_span(cursor, count, 8, "collection 1 entry headers") < 0:
		return
	for _entry in count:
		if _horse_span(cursor, 1, 8, "collection 1 entry header") < 0:
			return
		var key := _b.decode_s32(cursor)
		var rows: int = _b.decode_u32(cursor + 4)
		var end := _horse_span(cursor + 8, rows, 12, "collection 1 rows")
		if end < 0:
			return
		cursor += 8
		var entries: Array[Vector3i] = []
		for _row in rows:
			entries.append(Vector3i(_b.decode_s32(cursor), _b.decode_s32(cursor + 4), _b.decode_s32(cursor + 8)))
			cursor += 12
		_positive_lists[key] = entries
	for collection in [2, 3]:
		count = _horse_count(cursor, "collection %d" % collection)
		if count < 0:
			return
		var end := _horse_span(cursor + 4, count, 8, "collection %d pairs" % collection)
		if end < 0:
			return
		cursor += 4
		for _pair in count:
			var key := _b.decode_s32(cursor)
			var value := _b.decode_s32(cursor + 4)
			if collection == 2:
				_quality_weights[key] = value
			else:
				_rarity_thresholds[key] = value
			cursor += 8
	count = _horse_count(cursor, "HorseData collection")
	if count < 0:
		return
	cursor += 4
	# Check the complete collection before publishing any profile, even when a
	# requested record precedes a truncated later record.
	if _horse_span(cursor, count, 32, "HorseData records") < 0:
		return
	for _entry in count:
		var key: int = _b.decode_s32(cursor)
		_horse_offsets[key] = cursor + 4
		cursor += 32
	_unique_offset = cursor


func _horse_count(cursor: int, section: String) -> int:
	if cursor == _b.size():
		_horse_problem = {"error": "balance.bin lacks %s count" % section, "kind": "missing_collection"}
		return -1
	if _horse_span(cursor, 1, 4, "%s count" % section) < 0:
		return -1
	return _b.decode_u32(cursor)


## Bound counts by available bytes BEFORE multiplying: unsigned32 lengths and
## counts cannot wrap an offset, exhaust a loop, or trigger huge allocations.
## There is no media-size/count cap unrelated to the actual supplied bytes.
func _horse_span(cursor: int, count: int, stride: int, section: String) -> int:
	if cursor < 0 or cursor > _b.size() or count < 0 or stride <= 0:
		_horse_problem = {"error": "invalid balance.bin %s span" % section, "kind": "malformed_data"}
		return -1
	@warning_ignore("integer_division")
	if count > (_b.size() - cursor) / stride:
		_horse_problem = {"error": "truncated balance.bin %s" % section, "kind": "malformed_data"}
		return -1
	return cursor + count * stride
