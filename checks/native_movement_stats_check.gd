extends "res://checks/check.gd"
## Authored instance bonuses: signed truncation, eligibility and malformed data.
var fails := 0

func _init() -> void:
	super()
	var stats := ActorStats.new()
	if not stats.has_method("apply_instance_percentages"):
		printerr("native movement stats: actual inline item bonuses are not implemented")
		finish(1)
		return
	var attrs := PackedInt32Array([13, 17, 23, 29, 31, 37])
	var block := _block()
	_slot(block, 0, 0, 811, 0, 7)
	_slot(block, 1, 0, 812, 0, -9)
	var got: Dictionary = stats.call("apply_instance_percentages", Vector3i(140, 120, 130), attrs, 1, block)
	_expect(got.get("percentages") == Vector3i(147, 120, 121), "flat instance bonuses must alter the supplied percentages")
	block = _block()
	_slot(block, 0, 0, 812, 1, -11)
	got = stats.call("apply_instance_percentages", Vector3i(140, 120, 130), attrs, 1, block)
	_expect(got.get("percentages") == Vector3i(140, 120, 128), "negative attribute-scaled addition truncates the total toward zero")
	block = _block()
	_slot(block, 0, 0x200, 812, 0, 11)
	_slot(block, 1, 1, 812, 0, 19)
	got = stats.call("apply_instance_percentages", Vector3i(140, 120, 130), attrs, 1, block)
	_expect(got.get("percentages") == Vector3i(140, 120, 130), "wrong class or conditional owner cannot grant a bonus")
	_slot(block, 0, 0x200, 812, 0, 11)
	got = stats.call("apply_instance_percentages", Vector3i(140, 120, 130), attrs, 2, block)
	_expect(got.get("percentages") == Vector3i(140, 120, 141), "matching class admits its real bonus")
	block = _block()
	_slot(block, 0, 0, 812, 0, 1)
	got = stats.call("apply_instance_percentages", Vector3i(140, 120, 32767), attrs, 1, block)
	_expect(got.get("percentages") == Vector3i(140, 120, -32768), "the native signed16 store is not an unbounded integer")
	block.resize(129)
	got = stats.call("apply_instance_percentages", Vector3i(140, 120, 130), attrs, 1, block)
	_expect(got.has("error"), "truncated inline state must not masquerade as no bonuses")
	print("native_movement_stats_check\tfails=%d" % fails)
	finish(1 if fails else 0)

func _block() -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(130)
	return b

func _slot(b: PackedByteArray, index: int, gate: int, stat: int, selector: int, magnitude: int) -> void:
	b.encode_u16(58 + index * 2, gate)
	b.encode_u32(74 + index * 4, stat | (selector << 16))
	b.encode_s16(106 + index * 2, magnitude)

func _expect(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		printerr(message)
