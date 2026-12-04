extends RefCounted
## 83479EA -> 8350E18 / 815A90A. Region and hero operands belong to GameSession.
const TRADE_EXPONENT := 0.25985101157642426 # -f32(log(0.9)) / f32(log(1.5)).
const UINT_MAX := 0xffffffff

static func price(item: ItemInstances.Instance, balance: Sacred.Balance, region: float,
		trading: int, level: int, charisma: int, buying: bool) -> int:
	region = _f32(region)
	if item == null or item.native_inline.size() != ItemInstances.NATIVE_PAYLOAD_SIZE \
			or not is_finite(region) or region <= 0.0 or trading < 0 or trading > 255 \
			or level < 1 or level > 0xffff or charisma < 0 or charisma > 0xffff:
		return -1
	var total := int(item.native_inline.decode_u32(8))
	for socket: PackedByteArray in item.native_modifiers:
		if socket.size() != ItemInstances.NATIVE_PAYLOAD_SIZE:
			return -1
		total += socket.decode_u32(8)
	var regional := float(total & UINT_MAX) / region
	if not is_finite(regional) or regional > UINT_MAX:
		return -1
	var value := int(regional)
	var spread := _f32(1.0 - 1.0 / pow(1.0 + (10.0 if trading == 0 else 1.0 / trading), TRADE_EXPONENT))
	if buying:
		var cost := int(value * (1.0 + spread))
		return cost if cost <= UINT_MAX else -1
	if balance == null:
		return -1
	var gold_per_level := balance.f32(2300, NAN) # GoldXLev
	var charisma_scale := balance.f32(2304, NAN) # GoldX2Lev
	var curve := _f32((trading + 20.0) * 0.05000000074505806 * gold_per_level * level \
		+ level * (charisma * 10.0 / ((level + 9.0) * 15.0) * charisma_scale * level))
	if not is_finite(curve) or curve < 0.0:
		return -1
	var reduced := _f32(int(value * (1.0 - spread)))
	var ratio := curve / reduced if reduced > 0.001 else 10000.0
	return int(reduced * _f32(1.0 - 1.0 / (1.0 + ratio)))

static func _f32(value: float) -> float:
	return PackedFloat32Array([value])[0]
