extends RefCounted
## Staged LGP 83711A6: no registry, ownership, placement or private RNG.
## Gold ENG 5D5080 / RUS 5D54C0 independently agree on the constructor lane.
## readers: items, weapons, wpmod, balance (initialized normalized readers),
## difficulty:int, rarity_thresholds:Array[Vector2i] (RareTranslationMap),
## positive_ranges:Array[Vector2i] (selected RarePositiveList), socket_limit:int
## (selected 815EC98 first record +8, zero only for a known empty vector), and
## source_name:String (815B3A2 at the resolved base type). New constructors have
## no inserted socket items: socket capacities are +12..19, not modifiers.
## random_draw supplies one shared nonnegative raw integer per native rand().
## A deterministic port stream is not qualification of native libc rand().

const SIZE: int = 130
const CLASS_MASK: int = 0xc0003f
const PERCENT: float = 0.009999999776482582
const EPSILON: float = 0.00000011920928955078125
const EWT_NAMES := ["Schwert", "Dolch", "Degen", "Saebel", "2HSchwert", "Axt", "2HAxt",
	"Schild", "Bogen", "Armbrust", "Klingenwaffe", "Kettenwaffe", "Peitsche", "Ruestung",
	"Ring", "Amulett", "Helm", "Armschiene", "Beinschiene", "Guertel", "Schulter", "Speer",
	"Keule", "Stab", "Magierstab", "Zaumzeug", "Schuhe", "Handschuhe", "Fluegel", "Item",
	"Pistole", "Muskete", "Kanone"]
const DIFFICULTY_FACTORS: Array[float] = [1.0, 1.34, 1.67, 2.0, 2.34]
const DAMAGE_EXTRAS: Array[float] = [0.0, 0.34, 0.67, 1.0, 1.34]
const INVERSE_FACTORS: Array[float] = [1.0, 0.75187969, 0.60240966, 0.5, 0.42918456]
# Native 8126944 initialization plus 866223A's +599, preserving insertion order.
const SKILL_GROUPS: Dictionary = {
	1: [2,14,25,12,27,20,1,15,17,16,18,26,19,28,5,6,24,7,4,3,13,10,11,8,9,23,22,21],
	2: [2,25,23], 3: [10,11,8,9], 4: [5,6,24,7,4,3,13],
	5: [22,21], 6: [2,25,10,11,8,9], 7: [14,12,15,17,16,18],
	8: [2,27,26,13,8,23], 9: [2,25,7,14,19,8],
	10: [2,25,6,14,1,10], 11: [2,25,20,28,11,9], 12: [2], 13: [2],
}
# Native 8128748 / 865Fxxx initializers; these are source dispatch constants,
# not copied executable/data bytes or a generated replacement drop pool.
const SPELL_GROUPS: Dictionary = {
	14: [36,38,39,40,41,42,37,3,1019,21,20,19,17,18,15,13,22,5,24,23,11,2,25,16,26,28,29,1,33,27,34,35,4,7,30,31,32],
	15: [1001,1002,1000,1009],
	16: [1003,1013,1012,1010,1014,1015,1016,1001,1002,1000,1009],
	17: [1019,21,20,19,17,18,15,13,22],
	18: [1001,1002,1009,1020,1054,1017,1069,1018],
	19: [36,38,39,40,41,42,37,3], 20: [1006,1007,1008,1004,1005,1000,1001,1002],
	21: [1042,1043,1044,1045,1046,1068,1065,1066,1067],
	22: [1051,1052,1053,1048,1049,1047,1050], 23: [1030,1031,1033,1032,1034,1035,1036,1037],
	24: [1022,1024,1026,1028,1025,1027,1029,1000,1001,1002,1009],
	25: [5,24,23,11,2,25,16,26,28,29,1,33,27,34,35,4,7,30,31,32],
	26: [5,24,23,11], 27: [2,25,16,26], 28: [27,34,35,4],
	29: [28,29,1,33], 30: [7,30,31,32],
	31: [1078,1079,1080,1082,1083,1084,1089],
	32: [1087,1086,1085,55,56,57,58,59], 33: [1094,1097,1098,1099,1100],
	34: [60,62,63,64,65,66,67],
}

static func realize(level: int, rarity: int, stat_type: int, variant: int,
		descriptor: PackedByteArray, keep_base: bool, instance_flags: int,
		extra8: bool, extra9: int, readers: Dictionary, random_draw: Callable) -> Dictionary:
	var roll := NativeRoll.new()
	roll.readers = readers
	roll.random_draw = random_draw
	var problem: String = roll.prepare(stat_type, descriptor, keep_base)
	if not problem.is_empty():
		return {"error": problem, "draw_count": 0}
	var effective: int = level & 0xffff
	var factor: float = roll.balance_value(4384)
	effective = mini(effective, int(216.0 / factor)) & 0xffff
	var scale: float = NativeRoll._f32((roll.balance_value(516) - roll.balance_value(512)) * effective * PERCENT + roll.balance_value(512))
	if roll.fixed[39] > effective * factor and factor > EPSILON:
		effective = int(roll.fixed[39] / factor + 0.5) & 0xffff
	var mask: int = descriptor.decode_u32(4) & CLASS_MASK
	if roll.category in [5, 13, 8]:
		mask = 0
	roll.inline_data = descriptor.duplicate()
	if not keep_base:
		roll.inline_data.fill(0)
	roll.inline_data.encode_u32(0, roll.base_type)
	roll.inline_data.encode_u32(4, ((roll.fixed[38] & 0xff) << 8) | mask)
	roll.channels(scale, true)
	roll.channels(scale, false)
	if extra9 != 0:
		var sum: int = 0
		for channel in 4:
			sum += roll.inline_data.decode_s16(36 + channel * 2)
			roll.word(36 + channel * 2, 0)
		roll.word(36 + (extra9 - 1 if extra9 in [2,3,4] else 0) * 2, sum)
	for rating in 2:
		var offset: int = 32 + rating * 3
		if roll.draw(100) < roll.fixed[offset]:
			roll.word(44 + rating * 2, int(roll.range_draw(roll.fixed[offset + 1], roll.fixed[offset + 2]) * scale * PERCENT))
	for offset in [21,22,23,24]:
		roll.inline_data[offset] = 0
	for slot in 3:
		var chance: int = roll.fixed[42 + slot * 3]
		var id: int = roll.fixed[51 + slot]
		if chance <= 100 and id != 0 and roll.draw(100) < chance:
			var divisor: int = roll.fixed[43 + slot * 3]
			var magnitude: int = int(float(effective) / divisor + 0.5) if divisor != 0 else int(effective * 0.2 + 0.5)
			var classes: Dictionary = {10:2,11:1,12:16,13:8,14:4,15:32,16:0x400000,17:0x800000}
			if classes.has(id):
				roll.flags(roll.inline_data.decode_u32(4) | int(classes[id]))
			if id > 100:
				roll.inline_data[26] = (id - 100) & 0xff
				roll.inline_data[27] = magnitude & 0xff
	if not keep_base:
		roll.authored_modifier(effective)
	if (roll.inline_data.decode_u32(4) & CLASS_MASK) == 0:
		roll.restore_class_mask()
		if (roll.inline_data.decode_u32(4) & CLASS_MASK) == 0:
			roll.flags(roll.inline_data.decode_u32(4) | CLASS_MASK)
	roll.inline_data[25] = effective & 0xff
	roll.recalculate_rarity()
	if not keep_base:
		roll.finish_rarity(roll.threshold(rarity & 0xffff) & 0xffff)
		roll.finish_name_draws()
	roll.flags(roll.inline_data.decode_u32(4) | 0x10000000)
	if roll.difficulty >= 0 and roll.difficulty <= 4:
		roll.flags(roll.inline_data.decode_u32(4) | ((roll.difficulty + 1) << 24))
	roll.recalculate_value()
	if not roll.error.is_empty():
		return {"error": roll.error, "draw_count": roll.draw_count}
	var modifiers: Array[PackedByteArray] = []
	return {"native_inline": roll.inline_data, "native_modifiers": modifiers,
		"instance_flags": instance_flags & 0xffffffff, "stat_type": roll.base_type,
		"set_id": roll.source_set, "native_modifier_set_ids": PackedInt32Array(),
		"native_modifier_stat_types": PackedInt32Array(), "native_modifier_categories": PackedInt32Array(),
		"wpmod_record": roll.record, "movement_penalty": roll.fixed[6],
		"draw_count": roll.draw_count, "rarity": (roll.inline_data.decode_u32(4) >> 16) & 15,
		"rarity_thresholds": roll.thresholds,
		"category": roll.category, "source_name_roll": roll.name_roll,
		"requirements": {"level": int(roll.inline_data[20]), "source_byte25": int(roll.inline_data[25]),
			"attributes": PackedInt32Array([roll.inline_data[21],roll.inline_data[22],roll.inline_data[23],roll.inline_data[24]]),
			"skill": int(roll.inline_data[26]), "skill_rank": int(roll.inline_data[27]),
			"class_mask": roll.inline_data.decode_u32(4) & CLASS_MASK},
		"source_arguments": {"level": level & 0xffff, "rarity": rarity & 0xffff, "stat_type": stat_type,
			"variant": variant, "keep_base": keep_base, "extra8": extra8, "extra9": extra9},
		"source_notification_requested": extra8}


class NativeRoll:
	extends RefCounted
	static func _f32(value: float) -> float:
		return PackedFloat32Array([value])[0]

	static func _signed16(value: int) -> int:
		return ((value + 32768) & 0xffff) - 32768

	var readers: Dictionary
	var random_draw: Callable
	var inline_data: PackedByteArray
	var fixed: PackedInt32Array
	var blocks: Array
	var base_type: int
	var category: int
	var mode: int
	var source_set: int
	var source_name: String
	var difficulty: int
	var record: int
	var draw_count: int = 0
	var error: String = ""
	var thresholds: Array
	var positive: Array
	var socket_limit: int
	var balance: RefCounted
	var name_reference: int = 0
	var name_resolves: bool = false
	var name_roll: Dictionary = {}

	func prepare(stat_type: int, descriptor: PackedByteArray, keep_base: bool) -> String:
		if descriptor.size() != SIZE or not random_draw.is_valid():
			return "83711A6 requires a complete 130-byte descriptor and supplied draw callable"
		for key in ["items","weapons","wpmod","balance"]:
			if not readers.get(key) is RefCounted:
				return "83711A6 lacks initialized %s reader" % key
		for key in ["weapons","wpmod","balance"]:
			if not bool(readers[key].found):
				return "83711A6 lacks initialized %s reader" % key
		for key in ["difficulty","rarity_thresholds","positive_ranges","socket_limit"]:
			if not readers.has(key):
				return "83711A6 lacks source metadata %s" % key
		if not readers.difficulty is int or not readers.socket_limit is int:
			return "83711A6 source difficulty/socket limit have invalid types"
		if not readers.rarity_thresholds is Array or not readers.positive_ranges is Array:
			return "83711A6 requires ordered rarity thresholds and positive ranges"
		thresholds = readers.rarity_thresholds.duplicate()
		positive = readers.positive_ranges
		var previous: int = -1
		for pair: Variant in thresholds:
			if not pair is Vector2i or pair.x <= previous or pair.x < 0 or pair.y < 0:
				return "83711A6 malformed ordered RareTranslationMap"
			previous = pair.x
		for pair: Variant in positive:
			if not pair is Vector2i or pair.x < -1 or pair.y < -1:
				return "83711A6 malformed selected RarePositiveList"
		socket_limit = readers.socket_limit
		if socket_limit < 0 or socket_limit > 8:
			return "83711A6 source socket count exceeds native eight-slot payload"
		source_name = ""
		difficulty = readers.difficulty
		balance = readers.balance
		# Validate all fixed coefficients consumed by this lane before any draw.
		for offset in range(512, 732, 4):
			if not is_finite(balance.f32(offset, NAN)):
				return "83711A6 missing Balance field %d" % offset
		for offset in range(2528, 4304, 4):
			if not is_finite(balance.f32(offset, NAN)):
				return "81267A2 missing owned six-float curve field %d" % offset
		for offset in [2516,2520,2524,4328,4332,4336,4384,4592]:
			if not is_finite(balance.f32(offset, NAN)):
				return "83711A6 missing Balance field %d" % offset
		for offset in range(2308, 2400, 4):
			if balance.i32(offset, -2147483648) == -2147483648:
				return "836F004 missing owned special-bonus price field %d" % offset
		if balance.f32(4384) <= EPSILON or balance.f32(516) <= balance.f32(512):
			return "83711A6 invalid MinLevelFactor or SpawnWeapon scale divisor"
		if balance.i32(4532, -1) < 0 or balance.i32(4536, -1) < 0:
			return "836E0B0 missing native SlotFeasibility fields"
		var items: RefCounted = readers.items
		var weapons: RefCounted = readers.weapons
		var wpmod: RefCounted = readers.wpmod
		if not items.has_definition(stat_type) or not items.has_definition(descriptor.decode_u32(0)):
			return "83711A6 missing stat/descriptor item definition"
		category = items.category_of(stat_type)
		if category not in [5,6,8,13,17,18,19,20,21,22,23,24,25,29,33]:
			return "83711A6 descriptor is outside weapon/armour/accessory realization lane"
		if category in [5,13,8] or (descriptor.decode_u32(4) & CLASS_MASK) == 0:
			if not readers.get("source_name") is String:
				return "815EE24 lacks source equipment name for the clear-mask branch"
			source_name = readers.source_name
		base_type = stat_type if keep_base else items.base_definition_of(stat_type)
		if base_type < 1:
			return "83711A6 missing generated-parent descriptor"
		var lookup: int = base_type
		# 813D30A is a SINGLE conditional parent lookup, NOT the six-link peel.
		if (lookup >= 6501 and lookup <= 7998) or (lookup >= 2001 and lookup <= 2998):
			var parent_row: int = items.weapon_row_of(lookup)
			if parent_row < 0:
				return "813D30A missing generated descriptor parent"
			lookup = weapons.parent_type(parent_row)
			if (lookup >= 6500 and lookup <= 7999) or (lookup >= 2000 and lookup <= 2999):
				return "813D30A refuses a parent still in generated range"
		var records: PackedInt32Array = wpmod.records_for_item(lookup)
		if records.is_empty():
			return "813D30A has no first matching wpmod for %d" % lookup
		record = records[0]
		fixed.resize(54)
		for field in 54:
			fixed[field] = wpmod.field(record, field)
		if fixed[38] == 29 or items.category_of(descriptor.decode_u32(0)) in [16,28]:
			return "83711A6 source refuses EWT29/scroll/category28 roll"
		blocks = wpmod.raw_blocks(record)
		for block: Variant in blocks:
			if not block is PackedInt32Array or block.size() != 6:
				return "8370D10 requires complete raw wpmod modifier blocks"
		var row: int = items.weapon_row_of(base_type)
		if row < 0:
			return "836F004 missing resolved descriptor metadata"
		mode = weapons.mode(row)
		source_set = weapons.source_set(row)
		if source_set < 0:
			return "836F004 missing raw descriptor +35 gate"
		if not keep_base and (fixed[38] == 24 or (fixed[38] == 27 and category == 5)):
			if not readers.get("base_name_reference") is int:
				return "835711C lacks normalized item +32 base-name reference"
			var base_payload: PackedByteArray = weapons.native_payload(row)
			if base_payload.size() != SIZE:
				return "835711C lacks original descriptor flags"
			if source_set == 0 and (base_payload.decode_u32(4) & 0xf0000) <= 0x30000:
				name_reference = readers.base_name_reference
			if name_reference != 0:
				if not readers.get("base_name_resolves") is bool:
					return "8357534 lacks selected base-name resource resolution"
				name_resolves = readers.base_name_resolves
		return ""

	func balance_value(offset: int) -> float:
		return balance.f32(offset, NAN)

	func draw(modulus: int) -> int:
		if not error.is_empty():
			return 0
		if modulus < 1:
			error = "native realization encountered nonpositive draw modulus"
			return 0
		var raw: Variant = random_draw.call()
		draw_count += 1
		if not raw is int or raw < 0:
			error = "native realization requires nonnegative raw integer rand output"
			return 0
		return raw % modulus

	func range_draw(low: int, high: int) -> int:
		low = maxi(0, low)
		high = 1 if high < 0 else high
		if high < low:
			var swap: int = low
			low = high
			high = swap
		return low if low == high else low + draw(high - low + 1)

	func word(offset: int, value: int) -> void:
		inline_data.encode_u16(offset, value & 0xffff)

	func flags(value: int) -> void:
		inline_data.encode_u32(4, value & 0xffffffff)

	func difficulty_factor() -> float:
		return _f32(DIFFICULTY_FACTORS[difficulty]) if difficulty >= 0 and difficulty <= 4 else 1.0

	func inverse_factor() -> float:
		return _f32(INVERSE_FACTORS[difficulty]) if difficulty >= 0 and difficulty <= 4 else 1.0

	func channels(scale: float, damage: bool) -> void:
		var channel_start: int = 8 if damage else 20
		var payload_start: int = 36 if damage else 50
		for channel in 4:
			word(payload_start + channel * 2, 0)
		if fixed[channel_start] == 0 and fixed[channel_start + 3] == 0 and fixed[channel_start + 6] == 0 and fixed[channel_start + 9] == 0:
			return
		var total: float = maxf(1.0, _f32(fixed[6] * scale * PERCENT + 0.5))
		for channel in 4:
			var offset: int = channel_start + channel * 3
			if fixed[offset + 2] <= fixed[offset + 1]:
				fixed[offset + 2] = fixed[offset + 1] + 1
		var enabled: int = 0
		var last_value: int = 0
		var compensation: int = 0
		var extra: float = _f32(DAMAGE_EXTRAS[difficulty]) if damage and difficulty >= 0 and difficulty <= 4 else 0.0
		for channel in [1,2,3,0]:
			var offset: int = channel_start + channel * 3
			# The native chance call precedes the existing-channel / two-arm guard.
			var chance: int = draw(100)
			if chance >= fixed[offset] or inline_data.decode_u16(payload_start + channel * 2) != 0 or (channel == 3 and enabled == 2):
				continue
			var value: int
			if channel == 0 and last_value == 0:
				value = int(total)
			else:
				var amount: int = range_draw(fixed[offset + 1], fixed[offset + 2])
				var scaled_total: float = _f32((extra + 1.0) * total) if damage and channel in [2,3] else total
				var raw_value: float = _f32(amount * scaled_total * PERCENT - (compensation if damage and channel == 0 else 0))
				value = int(maxf(0.0 if damage and channel == 0 else (0.0 if channel == 0 else 1.0), raw_value))
			if channel != 0:
				last_value = value
				if damage:
					compensation = int((compensation + value * extra)) & 0xffffffff
				if channel in [1,2]:
					enabled += 1
			word(payload_start + channel * 2, inline_data.decode_u16(payload_start + channel * 2) + value)
		var sum: int = 0
		for channel in 4:
			sum += inline_data.decode_s16(payload_start + channel * 2)
		if sum == 0:
			sum = int(total)
			word(payload_start, sum)
		if sum != 0:
			for channel in 4:
				word(payload_start + channel * 2, int(inline_data.decode_s16(payload_start + channel * 2) * total / sum))
			var normalized: int = 0
			for channel in 4:
				normalized += inline_data.decode_s16(payload_start + channel * 2)
			var remainder: int = int(total - normalized + 0.5)
			for channel in 4:
				if inline_data.decode_u16(payload_start + channel * 2) != 0:
					word(payload_start + channel * 2, inline_data.decode_u16(payload_start + channel * 2) + remainder)
					break
		if damage:
			var spread: float = minf(100.0, _f32(fixed[7] * PERCENT))
			for channel in 4:
				word(28 + channel * 2, 0)
				var upper: int = inline_data.decode_s16(36 + channel * 2)
				if upper != 0:
					var delta: float = _f32(upper * spread)
					word(28 + channel * 2, int(maxf(1.0, _f32(upper - delta))))
					word(36 + channel * 2, int(upper + delta))

	func curve(id: int) -> PackedFloat32Array:
		id &= 0xffff
		var index: int = 70
		if id > 199:
			index = 71
			if id <= 999:
				index = 72 if id >= 600 and id <= 799 else (id - 800 if id >= 800 and id <= 869 else 73)
		var result := PackedFloat32Array()
		result.resize(6)
		for field in 6:
			result[field] = balance_value(2528 + index * 24 + field * 4)
		return result

	func pool(group: int) -> PackedInt32Array:
		var values := PackedInt32Array()
		if SKILL_GROUPS.has(group):
			for skill: int in SKILL_GROUPS[group]:
				values.append(skill + 599)
		elif SPELL_GROUPS.has(group):
			for spell: int in SPELL_GROUPS[group]:
				values.append(spell)
		return values

	func pick(values: PackedInt32Array) -> int:
		return values[0] if values.size() == 1 else values[draw(values.size())]

	func authored_modifier(level: int) -> void:
		var slot: int = 0
		while inline_data.decode_u16(58 + slot * 2) != 0 or inline_data.decode_u32(74 + slot * 4) != 0:
			slot += 1
			if slot > 7:
				slot = 7
				break
		for block: PackedInt32Array in blocks:
			if draw(100) >= (block[0] & 0xffff):
				continue
			var id: int = block[1] & 0xffff
			word(58 + slot * 2, (block[0] >> 16) & 0xffff)
			var descriptor_id: int = block[1] & 0xffffffff
			if block[3] != 0:
				descriptor_id = inline_data.decode_u32(74 + slot * 4)
				var values: PackedInt32Array = pool(block[3])
				if not values.is_empty():
					descriptor_id = pick(values)
					if (inline_data.decode_u32(4) & CLASS_MASK) == CLASS_MASK:
						word(58 + slot * 2, inline_data.decode_u16(58 + slot * 2) | (spell_class(descriptor_id) << 8))
			inline_data.encode_u32(74 + slot * 4, descriptor_id)
			var lo: int = _signed16(block[2] & 0xffff)
			var hi: int = _signed16((block[2] >> 16) & 0xffff)
			var amount: float = float(lo if lo == hi else range_draw(lo, hi))
			amount = _f32(_f32(amount) * difficulty_factor())
			var parameters: PackedFloat32Array = curve(descriptor_id)
			if (lo == 0 or hi == 0) and block[4] == 0 and block[5] == 0:
				inline_data.encode_u32(74 + slot * 4, 820)
				amount = 1.0
			if (descriptor_id & 0xffff0000) != 0:
				amount = minf(amount, difficulty_factor() * parameters[0])
			elif parameters[2] >= EPSILON:
				amount = _f32(difficulty_factor() * amount * _f32(float((level + 9) & 0xffffffff)) * PERCENT)
			else:
				amount = maxf(1.0, minf(amount, _f32(difficulty_factor() * parameters[3])))
			word(106 + slot * 2, int(maxf(1.0, _f32(amount))))
			if id >= 600 and id <= 798:
				var divisor: int = block[5] if block[5] != 0 else 10
				word(106 + slot * 2, maxi(1, int((level + 9) / divisor)))
			elif id <= 200:
				var divisor: int = block[4] if block[4] != 0 else 20
				word(106 + slot * 2, maxi(1, int((level + 9) / divisor)))
			return

	func threshold(rarity: int) -> int:
		for index in thresholds.size():
			var pair: Vector2i = thresholds[index]
			if pair.x == rarity:
				return pair.y
			if pair.x > rarity:
				thresholds.insert(index, Vector2i(rarity, 0))
				return 0
		# std::map operator[] inserts an absent requested key with value zero.
		thresholds.append(Vector2i(rarity, 0))
		return 0

	func restore_class_mask() -> void:
		if (base_type >= 3149 and base_type <= 3159) or (base_type >= 3105 and base_type <= 3143) or (base_type >= 3165 and base_type <= 3188) or (base_type >= 3545 and base_type <= 3549) or (base_type >= 140 and base_type <= 146) or (base_type >= 1300 and base_type <= 1319):
			return
		if base_type >= 4067 and base_type <= 4072 and (inline_data.decode_u32(4) & 0x40) == 0:
			return
		if source_name.contains("_ARMOR"):
			if source_name.contains("HORSE") or source_name.contains("_N0"):
				return
			flags(inline_data.decode_u32(4) & ~CLASS_MASK)
			var names: Array = [[8,["_DELF_","_delve_","_DELVE_","_DARKELVE_","_DARKELF_","_ELVE_MAGE_"]],
				[16,["_SORCESS_","_ELVE_","_elve_","_ELFE_","_WELF_"]], [4,["_MAGE_","_mage_","_MAGICIAN_"]],
				[32,["_VMPD_","_VLADY_","_VLady_","_vlad_","_VLADYD_"]], [1,["_SERA_","_Sera_","_AMAZONE_","_AMAZON_"]],
				[2,["_GLAD_","_Glad_","_WARRIOR_","_JASON_"]], [0x800000,["_DAEMONIA","_DAEM"]], [0x400000,["_DWARF"]]]
			for entry: Array in names:
				for token: String in entry[1]:
					if source_name.contains(token):
						flags(inline_data.decode_u32(4) | int(entry[0]))
						return
		elif source_name.contains("_OBJECT_AM") or source_name.contains("_OBJECT_BROSCHE"):
			flags(inline_data.decode_u32(4) & ~CLASS_MASK)
			for entry: Array in [[8,["_DARKELVE"]],[2,["_GLAD"]],[16,["_ELVE"]],[4,["_MAGI","_MaGI"]],[32,["_VLADY"]],[1,["_SERA"]],[0x800000,["_DAEMONIA","_DAEM"]],[0x400000,["_DWARF"]]]:
				for token: String in entry[1]:
					if source_name.contains(token):
						flags(inline_data.decode_u32(4) | int(entry[0]))
						return

	func slot_factor(slot: int, use_global_difficulty: bool) -> float:
		var eligibility: int = inline_data.decode_u16(58 + slot * 2)
		var value: float = balance_value(2524) if (eligibility & 0xf00) != 0 else 1.0
		if (eligibility & 0xff) != 0:
			value = _f32(value * balance_value(2520 if (eligibility & 0xff) == 1 else 2516))
		if category in [8,20]:
			value = _f32(value * curve(inline_data.decode_u32(74 + slot * 4))[5])
		var encoded_difficulty: int = ((inline_data.decode_u32(4) >> 24) & 15) - 1
		var index: int = difficulty if use_global_difficulty else encoded_difficulty
		if index >= 1 and index <= 4:
			value = _f32(value * _f32(INVERSE_FACTORS[index]))
		if not is_finite(value) or value <= 0.0:
			error = "native modifier curve has nonpositive rarity cost divisor"
			return 1.0
		return value

	func socket_factor() -> float:
		var value: float = 1.0
		for slot in 8:
			var grade: int = inline_data[12 + slot]
			if grade != 0:
				value += balance_value(4328 if grade == 1 else (4332 if grade == 2 else 4336))
		return value

	func recalculate_rarity() -> void:
		if (inline_data.decode_u32(4) & 0xf0000) == 0xf0000:
			return
		var total: float = 0.0
		for slot in 8:
			var descriptor_id: int = inline_data.decode_u32(74 + slot * 4)
			var id: int = descriptor_id & 0xffff
			if id == 0 or (slot == 0 and category not in [8,20] and (id < 840 or id > 870)):
				continue
			var data: PackedFloat32Array = curve(id)
			var factor: float = slot_factor(slot, false)
			var amount: int = inline_data.decode_s16(106 + slot * 2)
			var cap: float
			var unit: float
			if (descriptor_id & 0xff0000) != 0:
				cap = data[0] / factor
				unit = data[1] / factor
				if amount > int(data[0]) / factor:
					word(106 + slot * 2, int(cap + 0.5))
			elif data[2] >= 0.000009999999747378752:
				cap = (inline_data[25] + 9) * data[2] / factor
				unit = (inline_data[25] + 9) * data[4] / factor
				if amount > int(cap):
					word(106 + slot * 2, int(cap + 0.5))
			else:
				cap = data[3] / factor
				unit = data[4] / factor
				if amount > int(data[3]) / factor:
					word(106 + slot * 2, int(cap + 0.5))
			if inline_data.decode_u16(106 + slot * 2) == 0:
				word(106 + slot * 2, 1)
			if unit > PERCENT / factor:
				total = _f32(total + _f32(maxf(1.0, _f32(inline_data.decode_s16(106 + slot * 2) / unit + 0.5))))
		total = _f32(total * socket_factor())
		var rarity: int = 14
		for index in thresholds.size():
			var pair: Vector2i = thresholds[index]
			if pair.y >= total:
				rarity = maxi(0, index - 1)
				break
		flags((inline_data.decode_u32(4) & 0xfff0ffff) | (rarity << 16))

	func admitted(id: int, units: int) -> bool:
		var data: PackedFloat32Array = curve(id)
		var factor: float = data[5] if category in [8,20] else 1.0
		if (id & 0xffff0000) != 0:
			return data[1] <= PERCENT or factor / data[1] <= units
		if data[4] > PERCENT:
			if data[2] >= 0.000009999999747378752:
				return 1.0 / (factor * (inline_data[25] + 9) * data[4]) <= units
			return factor / data[4] <= units
		return true

	func increment(slot: int, units: int) -> int:
		if slot > 7:
			return 0
		var data: PackedFloat32Array = curve(inline_data.decode_u32(74 + slot * 4))
		var factor: float = slot_factor(slot, true)
		var old: int = inline_data.decode_s16(106 + slot * 2)
		var unit: float = data[1] if data[1] > PERCENT else data[4]
		if unit <= PERCENT:
			if old == 0:
				word(106 + slot * 2, 1)
			return 0
		var cap: float = data[0] if data[1] > PERCENT else data[3]
		if data[1] <= PERCENT and data[2] >= 0.000009999999747378752:
			var level: int = inline_data[25] + 9
			if old > int(level * data[2] / factor):
				old = _signed16(int(level * data[2] / factor))
			unit *= level
			cap = level * data[2]
		var addition: float = _f32(minf(_f32(units * unit / factor), _f32(cap / factor)) + 0.5)
		word(106 + slot * 2, int(maxf(1.0, addition) + old))
		if inline_data.decode_u16(106 + slot * 2) == 0:
			word(106 + slot * 2, 1)
		return int(inline_data.decode_s16(106 + slot * 2) / unit * factor + 0.5)

	func positive_id(id: int) -> bool:
		for pair: Vector2i in positive:
			if pair.x == id or (pair.x < id and pair.y >= id):
				return true
		return false

	func erase_value(values: PackedInt32Array) -> int:
		# Native reads erase(iterator)'s successor (stale last element at end).
		var index: int = 0 if values.size() == 1 else draw(values.size())
		var value: int = values[mini(index + 1, values.size() - 1)]
		values.remove_at(index)
		return value

	func generated_modifier(group: int, slot: int, units: int) -> bool:
		word(58 + slot * 2, 0)
		var mask: int = inline_data.decode_u32(4) & CLASS_MASK
		var id: int = 0
		var values := PackedInt32Array()
		match group:
			0,1:
				for channel in 4:
					if inline_data.decode_u16(36 + channel * 2) != 0 or inline_data.decode_u16(50 + channel * 2) != 0:
						values.append((801 if group == 0 else 805) + channel)
				var accepted: bool = false
				while not values.is_empty():
					id = erase_value(values)
					if group == 0:
						var selector: int = draw(6) + 1
						if selector == 5 and (mask & 0x2a) != 0:
							selector = draw(5) + 1
							if selector > 4:
								selector = 6
						id |= selector << 16
					if admitted(id, units):
						inline_data.encode_u32(74 + slot * 4, id)
						if mitigation_sum() != 0:
							word(58 + slot * 2, 0x8000)
						accepted = true
				return accepted
			2: id = draw(2) + 809
			3: id = draw(2) + 811
			4:
				if ((mask & 0x40002a) != 0 and mask != CLASS_MASK) or ((inline_data.decode_u32(4) >> 8) & 0xff) == 6:
					id = 814
				elif (mask & 4) != 0 and mask != CLASS_MASK:
					id = 813
				else:
					id = draw(2) + 813
			5:
				id = draw(6) + 815
				if (id == 819 and (mask & 0x40002a) != 0 and mask != CLASS_MASK) or ((inline_data.decode_u32(4) >> 8) & 0xff) == 6:
					id = 820
					if draw(5) <= 3:
						id = draw(4) + 815
			6:
				var arm: int = draw(2)
				var chosen: int = 0
				if mask == CLASS_MASK:
					if mode in [7,12,13,14] and inline_data[26] == 7:
						chosen = (19 if draw(2) != 0 else 17) if arm != 0 else (20 if draw(2) != 0 else 18)
					else:
						chosen = 14 if arm != 0 else 15
				elif (mask & 2) != 0: chosen = 16
				elif (mask & 16) != 0: chosen = 19 if arm != 0 else 20
				elif (mask & 8) != 0: chosen = 22 if arm != 0 else 21
				elif (mask & 4) != 0: chosen = 25
				elif (mask & 32) != 0: chosen = 23 if arm != 0 else 24
				elif (mask & 1) != 0: chosen = 17 if arm != 0 else 18
				values = pool(chosen)
				if values.is_empty():
					return false
				id = pick(values)
				if admitted(id, units):
					inline_data.encode_u32(74 + slot * 4, id)
					if mask == CLASS_MASK:
						word(58 + slot * 2, spell_class(id) << 8)
					return true
				return false
			7:
				var groups := PackedInt32Array()
				for pair: Vector2i in [Vector2i(2,6),Vector2i(16,9),Vector2i(8,8),Vector2i(4,7),Vector2i(32,11),Vector2i(1,10),Vector2i(0x400000,12),Vector2i(0x800000,13)]:
					if (mask & pair.x) != 0:
						groups.append(pair.y)
				if groups.is_empty():
					return false
				var candidates: PackedInt32Array = pool(pick(groups))
				for candidate: int in candidates:
					if category == 5 and not positive_id(candidate):
						continue
					if category == 13 and candidate == 605:
						continue
					values.append(candidate)
				if values.is_empty():
					return false
				id = pick(values)
			8:
				for pair: Vector2i in positive:
					if pair.x <= 839 or (pair.y != -1 and pair.y > 869):
						continue
					for candidate in range(pair.x, pair.y + 1):
						if candidate in [858,860,861,862,863]: continue
						if candidate == 845 and (mask & 4) != 0: continue
						if candidate == 850 and (mask & 32) == 0: continue
						if candidate == 851 and (mask & 32) != 0: continue
						if candidate == 844 and (mask & 0x2a) != 0: continue
						values.append(candidate)
				while not values.is_empty():
					id = erase_value(values)
					if admitted(id, units):
						inline_data.encode_u32(74 + slot * 4, id)
						return true
				return false
			_: return false
		if admitted(id, units):
			inline_data.encode_u32(74 + slot * 4, id)
			return true
		return false

	func modifier_group(id: int) -> int:
		if id >= 801 and id <= 804: return 0
		if id >= 805 and id <= 808: return 1
		if id >= 809 and id <= 810: return 2
		if id >= 811 and id <= 812: return 3
		if id >= 813 and id <= 814: return 4
		if id >= 815 and id <= 820: return 5
		if id <= 200 or (id >= 1000 and id <= 1200): return 6
		if id >= 600 and id <= 798: return 7
		if id >= 840 and id <= 869: return 8
		return 0

	func finish_rarity(target: int) -> void:
		var rarity: int = (inline_data.decode_u32(4) >> 16) & 15
		var value: float = float(threshold(rarity) & 0xffffffff)
		var accessory: bool = category in [8,20]
		var special: bool = category == 29 or (base_type >= 3197 and base_type <= 3204) or (base_type >= 3245 and base_type <= 3259)
		if draw(1000) < balance.i32(4532) and not accessory:
			var count: int = 0
			if socket_limit > 0:
				count = 1
				for unused in socket_limit - 1:
					if draw(1000) >= balance.i32(4536):
						break
					count += 1
			for slot in count:
				var offset: int = 0 if difficulty == 0 else (1 if difficulty == 1 else 2)
				inline_data[12 + slot] = clampi(draw(251) / 100 + offset, 1, 3)
		var factor: float = socket_factor()
		value = _f32(value * factor)
		if target == 0:
			var start: int = 74 if accessory else 78
			for offset in range(start, 106): inline_data[offset] = 0
			for offset in range(106 if accessory else 108, 122): inline_data[offset] = 0
			for offset in range(58 if accessory else 60, 74): inline_data[offset] = 0
		else:
			if target > value:
				if rarity == 15:
					return
				var deficit: int = int(target - value) & 0xffff
				if inline_data.decode_u32(74) == 0:
					inline_data.encode_u32(74, 820)
					word(106, 1)
				var allocations: Array[Vector2i] = []
				if accessory or special:
					allocations.append(Vector2i(1, deficit))
				else:
					var remaining: float = float(deficit)
					var next_slot: int = 1
					while remaining > 0.0 and error.is_empty():
						var changed: bool = false
						for index in allocations.size():
							if draw(100) <= 49 or allocations.size() == 4:
								allocations[index].y += 1
								remaining = _f32(remaining - factor)
								changed = true
						if not changed:
							allocations.append(Vector2i(next_slot, 1))
							next_slot += 1
							remaining = _f32(remaining - factor)
				var existing: int = modifier_group(inline_data.decode_u32(74) & 0xffff)
				var groups := PackedInt32Array()
				if special:
					var group: int = draw(4)
					while group == existing and error.is_empty(): group = draw(4)
					groups.append(group)
				elif accessory and draw(100) <= 49:
					groups.append(8)
				else:
					for index in allocations.size():
						var rare_bonus: bool = false
						if index == 0 and not accessory:
							var chance: float = float(draw(1000))
							var top: int = threshold(14) & 0xffffffff
							if top == 0:
								error = "836E0B0 missing/nonpositive RareTranslationMap key14 divisor"
								return
							rare_bonus = chance < _f32(target * 1000.0) / (2 * top)
						if rare_bonus:
							groups.append(8)
						else:
							var group: int = draw(8)
							while group == existing or groups.has(group):
								if not error.is_empty(): return
								group = draw(8)
							groups.append(group)
				var skipped: int = 0
				var group1_slot: int = -1
				for index in allocations.size():
					if target <= value: break
					var slot: int = maxi(1, allocations[index].x - skipped)
					var group: int = groups[index]
					if group == 1: group1_slot = slot
					if generated_modifier(group, slot, allocations[index].y):
						word(106 + slot * 2, 0)
						value = _f32(increment(slot, allocations[index].y) * factor + value + 0.5)
					else:
						skipped += 1
				var leftover: int = int(target - value)
				if leftover > 0:
					if group1_slot >= 0:
						value = _f32(value + increment(group1_slot, leftover))
					elif existing == 1 and modifier_group(inline_data.decode_u32(78) & 0xffff) == 0:
						value = _f32(value + increment(0, int(leftover / factor)))
					else:
						var saved_id: int = inline_data.decode_u32(78)
						var saved_amount: int = inline_data.decode_u16(108)
						var saved_flags: int = inline_data.decode_u16(60)
						word(60, 0)
						if generated_modifier(0 if existing == 1 else 1, 1, leftover):
							for slot in range(5, 1, -1):
								inline_data.encode_u32(74 + (slot + 1) * 4, inline_data.decode_u32(74 + slot * 4))
								word(106 + (slot + 1) * 2, inline_data.decode_u16(106 + slot * 2))
								word(58 + (slot + 1) * 2, inline_data.decode_u16(58 + slot * 2))
							inline_data.encode_u32(82, saved_id)
							word(110, saved_amount)
							word(62, saved_flags)
							word(108, 0)
							value = _f32(value + increment(0 if existing == 1 else 1, int(leftover / factor)))
		flags((inline_data.decode_u32(4) & 0xfff0ffff) | (int(minf(14.0, value)) << 16))

	func mitigation_sum() -> int:
		var value: int = 0
		for channel in 4: value += inline_data.decode_s16(50 + channel * 2)
		return value

	func finish_name_draws() -> void:
		# 8357534 names the realized payload before final flags and price.
		var ewt := int(fixed[38])
		var fallback := int(inline_data[5])
		name_roll["fallback"] = "EWT_" + ("Rucksack" if fallback == 32 else EWT_NAMES[fallback if fallback < 32 else 0])
		if fixed[38] == 24:
			if name_reference == 0:
				draw(40) # 83571F0 replaces the candidate but does not undo the draw.
				name_roll["resource_candidate"] = _staff_name_reference()
				return
			if name_resolves:
				name_roll["resource_candidate"] = name_reference
				return
		if fixed[38] == 27 and category == 5 and name_reference != 0 and name_resolves:
			name_roll["resource_candidate"] = name_reference
			return
		if ewt == -1:
			ewt = int({3:6, 4:23, 5:1, 7:8, 9:11, 10:10, 11:12, 12:9, 13:30, 14:31}.get(mode, -1))
			if mode in [1,2]:
				var axe := source_name.contains("AXT") or source_name.contains("AXE")
				ewt = (6 if axe else 4) if mode == 2 else (5 if axe else 0)
		if ewt >= 0 and ewt < EWT_NAMES.size():
			var quality := (inline_data.decode_u32(4) >> 16) & 15
			name_roll["generated_key"] = "Gen_%s_%s_%s" % [
				["st", "kl", "mi", "gr"][mini(3, (maxi(quality, 1) - 1) >> 2)],
				_name_element(), EWT_NAMES[ewt]]
		var count: int = 0
		for slot in 8:
			var descriptor_id: int = inline_data.decode_u32(74 + slot * 4)
			var id: int = descriptor_id & 0xffff
			if id == 0:
				continue
			var group: int = modifier_group(id)
			if group != 0 and group != 1:
				if id >= 840 and id <= 870:
					count += 1
				continue
			var data: PackedFloat32Array = curve(id)
			var factor: float = data[5] if category in [8,20] else 1.0
			var value: int = 0
			var amount: int = inline_data.decode_s16(106 + slot * 2)
			if (descriptor_id & 0xff0000) != 0:
				if data[0] == 0.0:
					error = "8357534 conditioned name-bonus curve has zero field0 divisor"
					return
				value = int(factor * amount * 100.0 / data[0] + 0.5)
			elif data[2] < 0.000009999999747378752:
				if data[3] == 0.0:
					error = "8357534 name-bonus curve has zero field3 divisor"
					return
				value = int(factor * amount * 100.0 / data[3] + 0.5)
			if (inline_data.decode_u16(58 + slot * 2) & 0xff) >= 2:
				value >>= 3
			count = int(count + maxf(1.0, _f32(value * 0.039999999105930328 + 0.5)))
		name_roll["suffix"] = mini(5, count) if count > 0 else draw(2)

	func _staff_name_reference() -> int:
		# 83571F0 selects a modifier family only when it wins outright.
		var counts := [0, 0, 0, 0, 0]
		for slot in 8:
			match inline_data.decode_u16(74 + slot * 4):
				4, 27, 34, 35, 615: counts[0] += 1
				2, 16, 25, 26, 616: counts[1] += 1
				1, 28, 29, 33, 617: counts[2] += 1
				5, 11, 23, 24, 614: counts[3] += 1
				7, 30, 31, 32, 618: counts[4] += 1
		var maximum := int(counts.max())
		if maximum == 0 or counts.count(maximum) != 1: return 0
		return 2650 + 20 * ((inline_data.decode_u32(4) >> 18) & 3) \
			+ 4 * counts.find(maximum) + clampi(maximum - 2, 0, 3)

	func _name_element() -> String:
		# 8356EC8 checks dominant damage, then resistance, then conversion bonuses.
		for offset in [36, 50]:
			var fire := inline_data.decode_s16(offset + 2)
			var magic := inline_data.decode_s16(offset + 4)
			var poison := inline_data.decode_s16(offset + 6)
			var total := inline_data.decode_s16(offset) + fire + magic + poison
			if fire > 0 and fire > magic and fire > poison:
				return "fe" if total != 0 and 100.0 * fire / total >= 51.0 else "ph"
			if magic > 0 and magic > fire and magic > poison:
				return "ma" if total != 0 and 100.0 * magic / total >= 41.0 else "ph"
			if poison > 0 and poison > fire and poison > magic:
				return "gi" if total != 0 and 100.0 * poison / total >= 31.0 else "ph"
		for slot in 8:
			var id := inline_data.decode_u16(74 + slot * 4)
			var amount := inline_data.decode_s16(106 + slot * 2) * 2
			if id in [802,806]: return "fe" if (amount & 511) > 50 else "ph"
			if id in [803,807]: return "ma" if (amount & 511) > 40 else "ph"
			if id in [804,808]: return "gi" if (amount & 511) > 30 else "ph"
		return "ph"

	func recalculate_value() -> void:
		# 836F004 equipment lane, newly constructed object has no inserted gems.
		var damage_high: int = 0
		var damage_low: int = 0
		var damage_price: float = 0.0
		var mitigation_price: float = 0.0
		for channel in 4:
			var high: int = inline_data.decode_s16(36 + channel * 2)
			var low: int = inline_data.decode_s16(28 + channel * 2)
			damage_high += high
			damage_low += low
			damage_price += (high + low) * balance_value([716,644,668,692][channel]) * 0.5
			mitigation_price += inline_data.decode_s16(50 + channel * 2) * balance_value([728,656,680,704][channel])
		damage_price = _f32(damage_price)
		mitigation_price = _f32(mitigation_price)
		var minimum_price: float = 0.0
		var price: int = 0
		if damage_price > 0.0:
			minimum_price = _f32(damage_price * _f32(damage_price * balance_value(528)) + _f32(damage_price * balance_value(524) + balance_value(520)))
			price = int(minimum_price)
		if mitigation_price > 0.0:
			minimum_price = _f32(mitigation_price * _f32(mitigation_price * balance_value(540)) + _f32(mitigation_price * balance_value(536) + balance_value(532)))
			price = int(price + minimum_price)
		for rating in 2:
			var amount: int = inline_data.decode_s16(44 + rating * 2)
			if amount != 0:
				var offset: int = 620 + rating * 12
				price = int(price + amount * (amount * balance_value(offset + 8)) + amount * balance_value(offset + 4) + balance_value(offset))
		var multiplier: float = 1.0
		for slot in 8:
			var descriptor_id: int = inline_data.decode_u32(74 + slot * 4)
			var id: int = descriptor_id & 0xffff
			if id == 0: continue
			var amount: int = inline_data.decode_s16(106 + slot * 2)
			var bonus_price: int = 0
			if id <= 199:
				bonus_price = int(amount * balance_value(544))
			elif id > 999:
				bonus_price = int(amount * balance_value(548))
			elif id >= 600 and id <= 798:
				bonus_price = int(amount * balance_value(552))
			elif id >= 840 and id <= 869:
				multiplier = 1.0
				var offsets: Dictionary = {840:2308,841:2312,842:2316,843:2320,844:2380,845:2376,846:2324,847:2384,848:2388,849:2372,850:2392,851:2396,852:2328,853:2332,854:2336,855:2340,856:2344,857:2348,859:2352,864:2368,865:2356,866:2360,867:2364}
				if offsets.has(id):
					bonus_price = balance.i32(offsets[id]) * (amount if id in [840,844,845,847,848,849,852,866] else 1)
			else:
				bonus_price = int(amount * balance_value(560 if id >= 815 and id <= 819 else 564))
			var data: PackedFloat32Array = curve(id)
			if (descriptor_id & 0xffff0000) != 0 or data[3] > EPSILON:
				var factor: float = data[5] if category in [8,20] else 1.0
				var difficulty_index: int = ((inline_data.decode_u32(4) >> 24) & 15) - 1
				if difficulty_index >= 1 and difficulty_index <= 4:
					factor = _f32(factor * _f32(INVERSE_FACTORS[difficulty_index]))
				if data[4] == 0.0:
					error = "836F004 modifier price curve has zero field4 divisor"
					return
				multiplier = _f32(multiplier + int(minf(_f32(amount / data[4] * factor), data[3])) * 0.1)
			else:
				price += maxi(0, bonus_price)
		price = int(maxf(1.0, multiplier) * float(maxi(int(minimum_price), price)))
		var rarity: int = (inline_data.decode_u32(4) >> 16) & 15
		price = int(price * (rarity * (0.5 if category in [8,20] else 0.125) + 1.0))
		price = int(price * socket_factor())
		var mean_damage: float = _f32((damage_high + damage_low) * 0.5) if damage_low != 0 else float(damage_high)
		var total: float = _f32(maxf(1.0, _f32(mean_damage + mitigation_sum())))
		if fixed[0] != 0:
			if fixed[6] == 0:
				error = "836F004 wpmod has zero fixed6 requirement divisor"
				return
			total = _f32(total * 100.0 / fixed[6])
		var requirement: float = maxf(1.0, _f32(total - balance_value(512))) * 100.0 / (balance_value(516) - balance_value(512))
		if (inline_data.decode_u32(4) & 0x80000000) == 0:
			inline_data[25] = (255 if requirement > 255.0 else int(requirement + 0.5)) & 0xff
			if inline_data[25] == 0: inline_data[25] = 1
			if (inline_data.decode_u32(4) & 0x30000000) != 0 and source_set == 0:
				recalculate_rarity()
		if price == 0 and inline_data.decode_u32(8) != 0:
			price = inline_data.decode_u32(8)
		inline_data.encode_u32(8, int(price * balance_value(4592)) & 0xffffffff)
		if base_type == 824:
			flags(inline_data.decode_u32(4) & 0xffffffc0)
		if base_type in [3268,1820]:
			inline_data[20] = 0
			inline_data[26] = 0
		for offset in [21,22,23,24]: inline_data[offset] = 0
		var level_requirement: int = int(maxf(1.0, _f32((inline_data[25] + 9) * balance_value(4384) - 8.5)))
		inline_data[20] = level_requirement & 0xff
		if (inline_data.decode_u32(4) & 0x80000000) == 0 and inline_data[122] != 0:
			inline_data[122] = level_requirement & 0xff
		flags(inline_data.decode_u32(4) | 0x80000000)

	func spell_class(id: int) -> int:
		if id >= 1017 and id <= 1020: return 1
		if id <= 42:
			if id >= 36: return 5
			if id == 3: return 5
			if id in [1,2,4,5,7,11,16] or (id >= 23 and id <= 35): return 3
			if id == 13 or id == 15 or (id >= 17 and id <= 22): return 1
			return 0
		if id >= 55 and id <= 59: return 8
		if id >= 60 and id <= 67: return 9
		if id >= 1000 and id <= 1016:
			if id in [1000,1001,1002,1009,1010,1011]: return 0
			if id >= 1004 and id <= 1008: return 5
			return 2
		if id >= 1021 and id <= 1027:
			return 7 if id in [1023,1025,1027] else (6 if id in [1022,1024] else 0)
		if id == 1028: return 6
		if id >= 1029 and id <= 1041: return 7
		if id >= 1042 and id <= 1053: return 4
		if id == 1054: return 1
		if id >= 1057 and id <= 1059: return 2
		if id >= 1061 and id <= 1063: return 5
		if id >= 1065 and id <= 1068: return 4
		if id >= 1069 and id <= 1072: return 1
		if id >= 1073 and id <= 1076: return 6
		if (id >= 1078 and id <= 1080) or (id >= 1082 and id <= 1089): return 8
		if id >= 1090 and id <= 1102: return 9
		return 0
