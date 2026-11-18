extends "res://checks/check.gd"
## Declared arithmetic inputs through real readers/selector, not RNG or actor outcomes.
const Balance := preload("res://formats/balance.gd")
const Loot := preload("res://world/loot_roll.gd")

func _init() -> void:
	super()
	var directory: String = "user://quality-selection-%d" % OS.get_process_id()
	if not expect(DirAccess.make_dir_recursive_absolute(directory.path_join("bin")) == OK,
			"create isolated quality fixture"):
		finish()
		return
	var fixed_size: int = 4896
	var entries_offset: int = 4 + fixed_size + 8
	var bytes: PackedByteArray = PackedByteArray()
	bytes.resize(entries_offset + 18 * 8 + 8)
	bytes.encode_u32(0, fixed_size)
	bytes.encode_u32(4 + fixed_size + 4, 18)
	bytes.encode_float(2480, 0.0)
	bytes.encode_float(4636, 0.5)
	for quality: int in 18:
		bytes.encode_u32(entries_offset + quality * 8, quality)
		bytes.encode_u32(entries_offset + quality * 8 + 4, 100 if quality < 2 else 0)
	var file: FileAccess = FileAccess.open(directory.path_join("bin/balance.bin"), FileAccess.WRITE)
	if not expect(file != null, "write authored quality fixture"):
		finish()
		return
	file.store_buffer(bytes)
	file.close()
	var balance: Balance = Balance.new(directory)
	var weights: Dictionary = balance.item_quality_weights()
	if not expect(not weights.has("error"), "source-framed quality descriptor view loads"):
		finish()
		return
	for row: Array in [[0, 1000, 1], [65536, 1000, 1], [1, 1500, 1],
			[65537, 1500, 1], [700, 1000, 0], [701, 1000, 0], [0xffffffff, 1000, 0]]:
		var producer := Loot.Producer.new()
		producer.victim = {"level": 1}
		producer.hero = {"level": 1}
		producer.difficulty = 1
		producer.balance = balance
		producer.quality_weights = weights["entries"]
		var threshold: int = row[1]
		producer.random_draw = func() -> int: return threshold - 1
		var actual: int = producer.quality(int(row[0]))
		expect(producer.error.is_empty() and actual == int(row[2]),
			"quality boost%d uses its unsigned low word before cap700" % int(row[0]))
	bytes.encode_float(2480, 1.5)
	bytes.encode_float(2484, 1.25)
	bytes.encode_float(4636, 0.15)
	bytes.encode_u32(entries_offset + 4, 200)
	bytes.encode_u32(entries_offset + 12, 200)
	file = FileAccess.open(directory.path_join("bin/balance.bin"), FileAccess.WRITE)
	if not expect(file != null, "write half-probability quality frame"):
		finish()
		return
	file.store_buffer(bytes)
	file.close()
	var half := Loot.Producer.new()
	half.victim = {"level": 3}
	half.hero = {"level": 3}
	half.difficulty = 1
	half.balance = Balance.new(directory)
	half.quality_weights = half.balance.item_quality_weights()["entries"]
	half.random_draw = func() -> int: return 1160
	expect(half.factor() == 0.5, "actual relative-factor helper selects half probability")
	expect(half.quality(1) == 0 and half.error.is_empty(),
		"quality scale keeps its scalar precision at the1161 threshold boundary")
	DirAccess.remove_absolute(directory.path_join("bin/balance.bin"))
	DirAccess.remove_absolute(directory.path_join("bin"))
	DirAccess.remove_absolute(directory)
	finish()
