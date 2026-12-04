extends RefCounted
## 842798C/84272FE for the two kind823 smoke subtypes. Coordinates are
## local to the drop; the last emitter origin/clock precedes packed slots.
const HEADER := 4
const STRIDE := 11
const CAPACITY := 700
const RATE := 0.0012000000569969416
const RAND_UNIT := 0.0000000004656612873077393
const DETAIL_FACTORS := [2.2, 1.5, 1.0]
const PALETTES := [
	[Color(0.3359375, 0.3359375, 0.3359375, 0.99609375),
		Color(0.5234375, 0.453125, 0.078125, 0.5234375),
		Color(0.91015625, 0.5, 0.18359375, 0.59375),
		Color(0.59375, 0.32421875, 0.12109375, 0.8984375), Color.TRANSPARENT, Color.TRANSPARENT],
	[Color(0.16796875, 0.16796875, 0.16796875, 0.99609375),
		Color(0.46875, 0.5, 0.5, 0.99609375),
		Color(0.234375, 0.234375, 0.234375, 0.79296875), Color.TRANSPARENT]]
const SPANS := [[14, 13, 60, 107, 62], [24, 44, 188]]


static func start() -> PackedFloat32Array:
	return PackedFloat32Array([0.0, 0.0, 0.0, 0.0])


static func advance(rows: PackedFloat32Array, elapsed: float) -> bool:
	var live := rows.size() > HEADER
	var write_at := HEADER
	for i in range(HEADER, rows.size(), STRIDE):
		if rows[i + 7] <= 0.0 or rows[i + 9] <= 0.0: continue
		var alternate := rows[i + 10] != 0.0
		rows[i] += elapsed * rows[i + 3]
		rows[i + 1] += elapsed * rows[i + 4]
		rows[i + 2] += elapsed * rows[i + 5]
		rows[i + 5] -= elapsed * rows[i + 6]
		rows[i + 7] += elapsed * (8.0 if alternate else -5.0)
		rows[i + 9] -= elapsed * (150.0 if alternate else 400.0)
		if write_at != i:
			for lane in STRIDE: rows[write_at + lane] = rows[i + lane]
		write_at += STRIDE
	if write_at < rows.size(): rows.resize(write_at)
	return live


static func trail(rows: PackedFloat32Array, origin: Vector3, age: float, detail: int, draw: Callable) -> void:
	var last := Vector3(rows[0], rows[1], rows[2])
	var clock := rows[3]
	var step := RATE * float(DETAIL_FACTORS[detail])
	if clock == 0.0:
		_emit(rows, origin, _style(draw), false, draw)
		last = origin
		clock = age
	else:
		var elapsed := age - clock
		var room := CAPACITY - int((rows.size() - HEADER) / float(STRIDE))
		var count := mini(int(elapsed / step), room)
		if count < 1: return
		var stride := (origin - last) * (step / elapsed)
		var begin := rows.size()
		for index in count:
			last += stride
			clock += step
			var slot := begin + index * STRIDE
			var alternate := _style(draw)
			_emit(rows, last, alternate, false, draw)
			var tail := age - clock
			rows[slot] += tail * rows[slot + 3]
			rows[slot + 1] += tail * rows[slot + 4]
			rows[slot + 2] += tail * rows[slot + 5]
			rows[slot + 5] -= tail * rows[slot + 6]
			rows[slot + 7] += tail * (8.0 if alternate else -5.0)
			rows[slot + 9] -= tail * (150.0 if alternate else 400.0)
	rows[0] = last.x
	rows[1] = last.y
	rows[2] = last.z
	rows[3] = clock


static func burst(rows: PackedFloat32Array, draw: Callable) -> void:
	var alternate := _style(draw)
	var count := mini(10, CAPACITY - int((rows.size() - HEADER) / float(STRIDE)))
	for _i in count: _emit(rows, Vector3.ZERO, alternate, true, draw)


static func _style(draw: Callable) -> bool:
	return int(draw.call()) * (100.0 * RAND_UNIT) >= 80.0


static func _spread(draw: Callable, base: float, radius: float) -> float:
	return base + (int(draw.call()) * (2.0 * RAND_UNIT) - 1.0) * radius


static func _emit(rows: PackedFloat32Array, origin: Vector3, alternate: bool, impact: bool, draw: Callable) -> void:
	var p := origin
	var span := (2.0 if alternate else 3.0) if impact else 0.0
	if span != 0.0:
		p.x = _spread(draw, p.x, span)
		p.y = _spread(draw, p.y, span)
		p.z = _spread(draw, p.z, span)
	var velocity := Vector3(15.0, 15.0, 30.0) if impact else Vector3.ZERO
	var variation := 5.0 if impact else (0.0 if alternate else 3.0)
	if variation != 0.0:
		velocity.x = _spread(draw, velocity.x, variation)
		velocity.y = _spread(draw, velocity.y, variation)
		velocity.z = _spread(draw, velocity.z, variation)
	var size := _spread(draw, 15.0 if impact else (5.0 if alternate else 6.0), 5.0 if impact else 1.0)
	var gravity := _spread(draw, -5.0 if impact else 5.0, 2.0 if impact else 10.0) if alternate else 0.0
	var angle := _spread(draw, PI, PI)
	var i := rows.size()
	rows.resize(i + STRIDE)
	rows[i] = p.x
	rows[i + 1] = p.y
	rows[i + 2] = p.z
	rows[i + 3] = velocity.x
	rows[i + 4] = velocity.y
	rows[i + 5] = velocity.z
	rows[i + 6] = gravity
	rows[i + 7] = size
	rows[i + 8] = angle
	rows[i + 9] = 255.0
	rows[i + 10] = 1.0 if alternate else 0.0


static func palette() -> Array[PackedColorArray]:
	var out: Array[PackedColorArray] = []
	for variant in PALETTES.size():
		var colors := PackedColorArray()
		colors.resize(256)
		var index := 255
		for band in SPANS[variant].size():
			var count: int = SPANS[variant][band]
			var start: Color = PALETTES[variant][band]
			var end: Color = PALETTES[variant][band + 1]
			for i in count:
				var c := start.lerp(end, float(i) / float(count))
				colors[index] = Color(int(c.r * 255.0) / 255.0, int(c.g * 255.0) / 255.0,
					int(c.b * 255.0) / 255.0, int(c.a * 255.0) / 255.0)
				index -= 1
		out.append(colors)
	return out


static func valid(rows: Variant, age: float) -> bool:
	if not rows is PackedFloat32Array or rows.size() < HEADER or rows.size() > HEADER + CAPACITY * STRIDE \
			or (rows.size() - HEADER) % STRIDE != 0 or rows[3] < 0.0 or rows[3] > age: return false
	for value: float in rows:
		if not is_finite(value): return false
	for i in range(HEADER, rows.size(), STRIDE):
		if rows[i + 9] > 255.0 or rows[i + 10] not in [0.0, 1.0]: return false
	return true
