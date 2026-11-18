extends RefCounted
## LGP 821369A / 81A6256 / 81A7CF8. Pure, singleplayer ordinary-victim lane.
## Runtime query/effect/context values are inputs, not creature-definition flags.
const PERCENT: float = 0.009999999776482582
const EPSILON: float = 0.00000011920928955078125

static func f32(value: float) -> float:
	return PackedFloat32Array([value])[0]

static func difficulty_index(difficulty: int) -> int:
	return difficulty - 1 if difficulty >= 1 and difficulty <= 4 else 5

static func difficulty_factor(difficulty: int) -> float:
	return [1.0, 1.34, 1.67, 2.0, 2.3399999141693115][difficulty] if difficulty >= 1 and difficulty <= 4 else 1.0

static func inverse_level(level: int, difficulty: int, balance: RefCounted) -> int:
	var index: int = difficulty_index(difficulty)
	var offset: int = balance.i32(4564 + index * 4)
	var percent: int = balance.i32(4540 + index * 4)
	var value: float = 1.1
	if (offset & 0xffffffff) < (level & 0xffffffff):
		value = float((level - offset) & 0xffffffff) / (percent * PERCENT + 1.0) + 0.5
	return int(maxf(1.1, value))

static func relative_factor(victim_level: int, hero_level: int, difficulty: int, balance: RefCounted) -> float:
	var ratio: float = float(inverse_level(victim_level, difficulty, balance) + 9) / (hero_level + 9)
	var upper: float = balance.f32(2480)
	var lower: float = balance.f32(2484)
	var knee: float = float(hero_level + 6) / (hero_level + 9)
	if hero_level > 10:
		knee = balance.f32(2476) if hero_level <= 91 else float(hero_level - 6) / (hero_level + 9)
	var factor: float = 0.03999999910593033
	if ratio > knee:
		if ratio > upper:
			factor = upper / ratio
		elif ratio < lower:
			factor = (ratio - knee) / (lower - knee)
		else:
			factor = 1.0
	return maxf(0.03999999910593033, factor)

static func calculate(victim: Dictionary, beneficiary: Dictionary, context: Dictionary, readers: Dictionary) -> Dictionary:
	for key in ["level", "flags502", "flags696", "type"]:
		if not victim.has(key):
			return {"error": "821369A missing victim %s" % key}
	for key in ["level", "query843", "signed1258", "flags179", "effects33_5", "party_count", "context_bytes"]:
		if not beneficiary.has(key):
			return {"error": "821369A missing beneficiary %s" % key}
	if not context.has("difficulty") or not readers.has("balance") or not readers.has("creatures") or not readers.has("items"):
		return {"error": "821369A requires difficulty and initialized Balance/Creatures/Items"}
	var balance: RefCounted = readers.balance
	var difficulty: int = context.difficulty
	var index: int = difficulty_index(difficulty)
	for offset in [1908 + index * 4, 2480, 2484, 2476]:
		if not is_finite(balance.f32(offset, NAN)):
			return {"error": "821369A missing Balance field %d" % offset}
	if balance.i32(4540 + index * 4) * PERCENT + 1.0 == 0.0:
		return {"error": "81A7CF8 zero inverse-level divisor"}
	var level: int = int(beneficiary.level) & 0xffff
	var victim_level: int = int(victim.level) & 0xffff
	# This producer intentionally excludes PvP/type-pair XP and the ambiguous
	# >99 award-multiplier decompile. The approved actors/hero are levels 1..2.
	if level > 99:
		return {"error": "8213ED6 high-level award multiplier requires qualified runtime input"}
	var creature_row: int = readers.items.creature_row_of(int(victim.type))
	if creature_row <= 0:
		return {"amount": 0, "inverse_level": inverse_level(victim_level, difficulty, balance)}
	var creature_id: int = readers.creatures.id_at_row(creature_row)
	var coefficients: Vector2i = readers.creatures.exp_pair(creature_id)
	var native_level: int = inverse_level(victim_level, difficulty, balance) & 0xffff
	var base: float = f32(coefficients.x + native_level * coefficients.y)
	base = f32(base * balance.f32(1908 + index * 4))
	if difficulty not in [3, 4]:
		var cap_index: int = difficulty if difficulty in [1, 2] else 0
		var cap: int = balance.i32(2448 + cap_index * 4)
		if level > cap:
			base = f32(float(cap * cap) / (level * level) * base)
	var extras: float = f32(float(beneficiary.query843) * base * PERCENT)
	var factor: float = f32(difficulty_factor(difficulty))
	if int(beneficiary.signed1258) < 0:
		extras = f32(factor * base * 0.05999999865889549 + extras)
	if (int(beneficiary.flags179) & 1) != 0:
		for contribution: float in beneficiary.effects33_5:
			extras = f32(base * contribution + extras)
	if (int(beneficiary.flags179) & 0x10) != 0:
		extras = f32(int(beneficiary.party_count) * base * 0.07000000029802322 + extras)
	var subtotal: float = f32(base + extras)
	if (int(victim.flags502) & 8) != 0:
		subtotal = f32(subtotal + subtotal)
	elif (int(victim.flags696) & 0x40) != 0:
		subtotal = f32(subtotal * 1.5)
	subtotal = f32(relative_factor(victim_level, level, difficulty, balance) * subtotal)
	var bytes: PackedByteArray = beneficiary.context_bytes
	if bytes.size() > 19 and bytes[19] > 4:
		subtotal = f32((factor * 0.10000000149011612 + 1.0) * subtotal)
	if subtotal <= 0.0:
		subtotal = 1.0
	# 8213ED6 is exactly one at the admitted low levels.
	var taper: float = 1.0
	if difficulty >= 0 and difficulty <= 3:
		var lo: int = balance.i32(2492 + difficulty * 4)
		var hi: int = balance.i32(2496 + difficulty * 4) if difficulty < 3 else 206
		if level > lo + 10:
			if hi - lo - 9 == 0:
				return {"error": "821369A zero high-level taper divisor"}
			taper = maxf(0.0, float(hi + 1 - level) / (hi - lo - 9))
	subtotal = f32(taper * subtotal)
	return {"amount": int(maxf(1.0, subtotal)), "inverse_level": native_level, "base": base, "subtotal": subtotal}
