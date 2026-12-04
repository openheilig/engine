extends RefCounted
## LGP 82E1C51–82E1E56: x87 rounds to 64 significand bits between
## operations, then truncates each channel. Two doubles retain those bits on
## every target, including ARM. Only the RGB palette is computed here.

const SPLIT := 134217729.0  # 2^27 + 1, for the exact product residual
const INV_LN_2 := 1.4426950408889634
const ULP80 := 1.0842021724855044e-19  # 2^-63


static func encode(hero: int, enemy: int, green: float, yellow: float, red: float) -> Color:
	var scale := _number(float(hero + 9))
	var one := _number(1.0)
	var reciprocal := _divide(one, scale)
	var relative := _multiply(_number(float(enemy + 9)), reciprocal)
	var low := _number(green)
	if hero <= 10:
		low = _multiply(_number(float(hero + 6)), reciprocal)
	elif hero > 91:
		low = _divide(_number(float(hero - 6)), scale)
	var middle := _number(yellow)
	var offset := _subtract(relative, low)
	if not _positive(offset):
		return Color8(128, 128, 128)
	var ramp := _divide(offset, _subtract(middle, low))
	if not _positive(_subtract(ramp, _number(0.04))):
		return Color8(128, 128, 128)
	var high := _number(red)
	if _positive(_subtract(relative, high)):
		return Color8(255, 0, 0)
	var above_middle := _subtract(relative, middle)
	if not _positive(above_middle) and (above_middle[0] != 0.0 or above_middle[1] != 0.0):
		var reverse := _subtract(one, ramp)
		return Color8(43 + _channel(ramp, 177.0), 221 + _channel(ramp, 19.0), 15 + _channel(reverse, 23.0))
	ramp = _divide(above_middle, _subtract(high, middle))
	var reverse := _subtract(one, ramp)
	var r := _add(_multiply(ramp, _number(35.0)), _number(220.0))
	return Color8(_truncate(r), _channel(reverse, 240.0), _channel(reverse, 15.0))


static func _number(n: float) -> PackedFloat64Array:
	return PackedFloat64Array([n, 0.0])


static func _positive(a: PackedFloat64Array) -> bool:
	return a[0] > 0.0 or (a[0] == 0.0 and a[1] > 0.0)


static func _channel(a: PackedFloat64Array, factor: float) -> int:
	return _truncate(_multiply(a, _number(factor)))


static func _truncate(a: PackedFloat64Array) -> int:
	# The COLOR channels are nonnegative; an exact double integer can still
	# have a negative tail, which x87 truncation sees.
	var n := int(a[0])
	return n - 1 if a[0] == float(n) and a[1] < 0.0 else n


static func _sum_tail(a: float, b: float, head: float) -> float:
	var v := head - a
	return (a - (head - v)) + (b - v)


static func _round80(a: float, b: float) -> PackedFloat64Array:
	var head := a + b
	if head == 0.0:
		return _number(0.0)
	var tail := _sum_tail(a, b, head)
	var magnitude := absf(head)
	var binade := pow(2.0, floorf(log(magnitude) * INV_LN_2))
	if magnitude >= 2.0 * binade:
		binade *= 2.0
	elif magnitude < binade:
		binade *= 0.5
	if magnitude == binade and signf(head) * tail < 0.0:
		binade *= 0.5
	var ulp := binade * ULP80
	var units := tail / ulp
	var nearest := floorf(units)
	var fraction := units - nearest
	if fraction > 0.5 or (fraction == 0.5 and (int(nearest) & 1) != 0):
		nearest += 1.0
	return PackedFloat64Array([head, nearest * ulp])


static func _add(a: PackedFloat64Array, b: PackedFloat64Array) -> PackedFloat64Array:
	var h := a[0] + b[0]
	return _round80(h, _sum_tail(a[0], b[0], h) + (a[1] + b[1]))


static func _subtract(a: PackedFloat64Array, b: PackedFloat64Array) -> PackedFloat64Array:
	var h := a[0] - b[0]
	return _round80(h, _sum_tail(a[0], -b[0], h) + (a[1] - b[1]))


static func _product_tail(a: float, b: float, head: float) -> float:
	var asplit := SPLIT * a
	var bsplit := SPLIT * b
	var ah := asplit - (asplit - a)
	var bh := bsplit - (bsplit - b)
	var al := a - ah
	var bl := b - bh
	return ((ah * bh - head) + ah * bl + al * bh) + al * bl


static func _multiply(a: PackedFloat64Array, b: PackedFloat64Array) -> PackedFloat64Array:
	var h := a[0] * b[0]
	return _round80(h, _product_tail(a[0], b[0], h) + (a[0] * b[1] + a[1] * b[0]))


static func _divide(a: PackedFloat64Array, b: PackedFloat64Array) -> PackedFloat64Array:
	var h := a[0] / b[0]
	var product := h * b[0]
	var tail := _product_tail(h, b[0], product) + h * b[1]
	return _round80(h, ((a[0] - product) + (a[1] - tail)) / b[0])
