extends RefCounted

const PORTAL := "hellgate_down1"
const PORTAL_CELL := Vector2i(789,5084)
const PORTAL_RAW := Vector2i(42373,272867)
const PORTAL_OFFSET := 2235663
const DUST_RAW := Vector2i(42150,272560)
const DUST_START := 64104
const DUST_END_AT := 8.0 + 255.0 / 150.0 # 848B726 stops emission at 8s; existing particles drain alpha at 150/s.
const ARRIVAL := Vector2i(1170,4231)
const PULSE_RGB := 0xff0000
const FIRST_TIMER := 1501
const TIMER_DELAYS := [4,1,2,3]
const TIMER_OFFSET := 64284
const PULSES := {
	64475: [Vector2i(781,5082),Vector2i(782,5081),Vector2i(782,5082),Vector2i(783,5082),Vector2i(784,5082),
		Vector2i(789,5080),Vector2i(789,5081),Vector2i(790,5079),Vector2i(790,5080),Vector2i(790,5081)],
	64735: [Vector2i(789,5082),Vector2i(790,5083),Vector2i(790,5084),Vector2i(785,5083),
		Vector2i(786,5084),Vector2i(786,5085),Vector2i(787,5072),Vector2i(787,5074)],
	64943: [Vector2i(789,5082),Vector2i(790,5083),Vector2i(790,5084),Vector2i(785,5083),
		Vector2i(786,5084),Vector2i(786,5085),Vector2i(789,5076),Vector2i(779,5081)]}

static func dust_index(offset: int) -> int:
	var delta := offset - DUST_START
	return 10 + delta / 30 if delta >= 0 and delta < 180 and delta % 30 == 0 else -1

static func effect_raw(handle: String) -> Vector2i:
	if handle == PORTAL: return PORTAL_RAW
	for index in range(10,16):
		if handle == dust_handle(index): return DUST_RAW
	return Vector2i.ZERO

static func dust_handle(index: int) -> String:
	return "chapter15_dust_%d" % index


static func owns_pulse(raw: Variant) -> bool:
	if not raw is Vector2i: return false
	var cell := Movement.native_cell(raw)
	if raw != Movement.cell_center(cell): return false
	for cells: Array in PULSES.values():
		if cells.has(cell): return true
	return false

static func pulse_cell(offset: int) -> Vector2i:
	for start: int in PULSES:
		var delta := offset - start
		var cells: Array = PULSES[start]
		if delta >= 0 and delta < cells.size() * 26 and delta % 26 == 0: return cells[delta / 26]
	return Vector2i.ZERO

static func timer_matches(id: int, delay: int, procedure: String) -> bool:
	var index := id - FIRST_TIMER
	return index >= 0 and index < TIMER_DELAYS.size() and delay == TIMER_DELAYS[index] \
		and procedure == "timer_hq_%d" % id
