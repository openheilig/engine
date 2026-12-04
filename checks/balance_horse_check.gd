extends "res://checks/check.gd"
## Does HorseData lookup respect native preceding framing and refuse bad media?
## godot --headless --path . --script res://checks/balance_horse_check.gd
## Add -- --install=/owned/install --horse-profile=<signed key> for a controlled
## corpus lookup; --horse-values=<seven comma-separated signed integers> compares
## an independently captured runtime record. Keep that output/capture private.
const Balance := preload("res://formats/balance.gd")

var _root: String

func _init() -> void:
	super()
	_root = "user://balance-horse-check-%d" % OS.get_process_id()
	if not expect(DirAccess.make_dir_recursive_absolute(_root.path_join("bin")) == OK,
			"create isolated authored fixture directory"):
		finish()
		return
	_boundaries()
	_authored_selection()
	_item_tables()
	_quality_projection()
	_unique_threshold_precedence()
	_corpus()
	DirAccess.remove_absolute(_root.path_join("bin/balance.bin"))
	DirAccess.remove_absolute(_root.path_join("bin"))
	DirAccess.remove_absolute(_root)
	finish()

func _authored_selection() -> void:
	var install := Sacred.find_install()
	if not expect(not install.is_empty(), "authored HorseData selection requires the owned corpus"):
		return
	var reader := Balance.new(install)
	expect(ActorStats.authored_horse_movement(reader, []) == {"profile": 1, "movement": 140},
		"an untagged authored horse resolves the mounted default baseline")
	expect(ActorStats.authored_horse_movement(reader, [[0x90, 9]]) == {"profile": 9, "movement": 175},
		"explicit CreateNPC tag144 resolves the Underworld horse baseline")
	expect(ActorStats.authored_horse_movement(reader, [[0x90, 9], [0x90, 0]]) == {"profile": 1, "movement": 140},
		"the last selector operand owns the effective HorseData row")
	expect(ActorStats.authored_horse_movement(reader, [[0x90, 255]]).get("kind") == "absent_profile",
		"an absent explicit key does not silently select the default")
	expect(ActorStats.authored_horse_movement(reader, [[0x90, 256]]).has("error"),
		"unsupported selector widths refuse rather than silently wrapping")


func _boundaries() -> void:
	# Independently authored framing: odd fixed lengths, nested nonempty rows,
	# two pair maps, then signed keys with zero and nonzero signed values.
	for fixed_size: int in [0, 3, 79]:
		var bytes: PackedByteArray = _fixture(fixed_size)
		var reader: Balance = _reader(bytes)
		var zero: Dictionary = reader.horse_profile(-7)
		expect(not zero.has("error") and zero.get("values") == PackedInt32Array([0, -2, 3, -4, 5, -6, 7]),
			"present zero baseline and signed record survive fixed length %d" % fixed_size)
		var nonzero: Dictionary = reader.horse_profile(42)
		expect(not nonzero.has("error") and nonzero.get("values") == PackedInt32Array([19, 18, 17, 16, 15, 14, -2147483648]),
			"nested rows and both pair maps lead to the correct seven integers")
		var absent: Dictionary = reader.horse_profile(99)
		expect(absent.get("kind") == "absent_profile", "missing key is not zero or missing collection")
		# Validate the whole HorseData collection, not just the requested record:
		# even truncating the later record must refuse the complete first record.
		for length in bytes.size():
			var shortened: Dictionary = _reader(bytes.slice(0, length)).horse_profile(-7)
			expect(shortened.has("error") and shortened.get("kind") != "absent_profile",
				"truncation at byte %d cannot be a valid missing key or partial success" % length)
		# Each u32 count/length can exceed signed32 and must be checked before
		# multiplying a stride or looping; these positions are hand-derived.
		for offset: int in [0, 4 + fixed_size, 12 + fixed_size, 44 + fixed_size, 60 + fixed_size, 72 + fixed_size, 84 + fixed_size]:
			var oversized: PackedByteArray = bytes.duplicate()
			oversized.encode_u32(offset, 0xffffffff)
			var bad: Dictionary = _reader(oversized).horse_profile(-7)
			expect(bad.get("kind") == "malformed_data", "oversized framing at %d is refused" % offset)
	# Prefix and all three preceding collections present, fourth count missing.
	var missing: PackedByteArray = _fixture(3).slice(0, 87)
	expect(_reader(missing).horse_profile(-7).get("kind") == "missing_collection",
		"absent HorseData count is distinguished from absent profile")
	var empty := PackedByteArray()
	for _word in 5:
		_word_u32(empty, 0)
	expect(_reader(empty).horse_profile(-7).get("kind") == "absent_profile",
		"explicit empty HorseData map is valid and contains no profile")
	var zero_rows := PackedByteArray()
	for word: int in [0, 1, 5, 0, 0, 0, 0]:
		_word_u32(zero_rows, word)
	expect(_reader(zero_rows).horse_profile(-7).get("kind") == "absent_profile",
		"preceding collection keys with zero rows remain valid framing")
	# Wrong fixed length and missing preceding framing cannot fall through to a
	# plausible profile result. The valid variable lengths above catch readers
	# that ignore the prefix or treat a runtime container offset as a file offset.
	var wrong: PackedByteArray = _fixture(3)
	wrong.encode_u32(0, 4)
	expect(_reader(wrong).horse_profile(-7).get("kind") == "malformed_data",
		"shifted fixed length refuses wrong preceding framing")
	wrong = _fixture(3)
	wrong = wrong.slice(0, 75) + wrong.slice(87)
	expect(_reader(wrong).horse_profile(-7).has("error"), "omitted third map is not accepted as HorseData")
	# Changing the file after opening must not mutate the reader's owned bytes
	# or make a cached absent lookup contaminate subsequent present lookups.
	var cached: Balance = _reader(_fixture(3))
	cached.horse_profile(99)
	expect(_reader(PackedByteArray()).horse_profile(-7).get("kind") == "missing_data",
		"unavailable media is not a present zero or absent key")
	expect(cached.horse_profile(-7).get("values") == PackedInt32Array([0, -2, 3, -4, 5, -6, 7]),
		"cached index retains the opened media snapshot after an absent lookup")

func _item_tables() -> void:
	var reader := _reader(_fixture(3))
	var selected: Dictionary = reader.call("item_realization_tables", 101)
	expect(not selected.has("error") and selected["socket_limit"] == 3
		and selected["positive_ranges"] == [Vector2i(1, 2), Vector2i(4, 5)]
		and selected["rarity_thresholds"] == [Vector2i(104, 11)],
		"source equipment key selects ordered bonus ranges and first row socket count")
	var absent: Dictionary = reader.call("item_realization_tables", 99)
	expect(not absent.has("error") and absent["socket_limit"] == 0 and absent["positive_ranges"].is_empty(),
		"an absent source equipment vector remains empty, not another key's socket limit")
	var shortened := _fixture(3)
	shortened.resize(shortened.size() - 1)
	expect(_reader(shortened).call("item_realization_tables", 101).has("error"),
		"malformed trailing collection prevents partial item-table publication")


func _quality_projection() -> void:
	var bytes: PackedByteArray = PackedByteArray()
	for value: int in [0, 0, 4]:
		_word_u32(bytes, value)
	for row: Array in [[0, 65536], [16, 65537], [17, 0xffffffff], [18, 65535]]:
		_word_u32(bytes, int(row[0]))
		_word_u32(bytes, int(row[1]))
	_word_u32(bytes, 0)
	_word_u32(bytes, 0)
	var result: Dictionary = _reader(bytes).item_quality_weights()
	if not expect(not result.has("error"), "authored quality map decodes"):
		return
	var expected: Array[Vector2i] = []
	for quality: int in 18:
		expected.append(Vector2i(quality, 0))
	expected[16] = Vector2i(16, 1)
	expected[17] = Vector2i(17, 65535)
	expect(result["entries"] == expected,
		"quality descriptors use only0..17, unsigned16 weights and zero absent weights")


func _unique_threshold_precedence() -> void:
	var bytes: PackedByteArray = _fixture(3)
	_word_u32(bytes, 3)
	for row: Array in [
		[868, Vector3(11.0, 22.0, 33.0)],
		[868, Vector3(44.0, 55.0, 66.0)],
		[931, Vector3(77.0, 88.0, 99.0)],
	]:
		_word_u32(bytes, int(row[0]))
		var curve: Vector3 = row[1]
		for value: float in [curve.x, curve.y, curve.z]:
			var offset: int = bytes.size()
			bytes.resize(offset + 4)
			bytes.encode_float(offset, value)
	var result: Dictionary = _reader(bytes).unique_thresholds()
	if not expect(not result.has("error"), "authored collection5 threshold rows decode"):
		return
	var entries: Dictionary = result["entries"]
	expect(entries.get(868) == Vector3(11.0, 22.0, 33.0),
		"first serialized threshold match wins over a later duplicate")
	expect(entries.get(931) == Vector3(77.0, 88.0, 99.0),
		"duplicate threshold handling preserves distinct keys")

func _corpus() -> void:
	var selected := ""
	var expected := ""
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--horse-profile="):
			selected = argument.trim_prefix("--horse-profile=")
		elif argument.begins_with("--horse-values="):
			expected = argument.trim_prefix("--horse-values=")
	if selected == "":
		expect(expected == "", "runtime values require an explicit profile key")
		return
	if not expect(_is_i32(selected), "corpus profile key must be a signed i32"):
		return
	var install: String = Sacred.find_install()
	if not expect(install != "", "controlled corpus lookup requires owned media"):
		return
	var result: Dictionary = Balance.new(install).horse_profile(selected.to_int())
	if not expect(not result.has("error"), "selected corpus profile lookup: %s" % result):
		return
	var values: PackedInt32Array = result["values"]
	if expected != "":
		var fields: PackedStringArray = expected.split(",", true)
		if not expect(fields.size() == 7, "runtime witness must contain all seven integers"):
			return
		var want := PackedInt32Array()
		for field: String in fields:
			if not expect(_is_i32(field), "runtime witness field must be a signed i32"):
				return
			want.append(field.to_int())
		expect(values == want, "owned-media record must equal the independently guarded runtime map record")
	print("balance_horse_check corpus profile=%s values=%s" % [selected, values])

func _is_i32(text: String) -> bool:
	return text.is_valid_int() and text.to_int() >= -2147483648 and text.to_int() <= 2147483647

func _reader(bytes: PackedByteArray) -> Balance:
	var file := FileAccess.open(_root.path_join("bin/balance.bin"), FileAccess.WRITE)
	if not expect(file != null, "open authored balance fixture"):
		return null
	file.store_buffer(bytes)
	file.close()
	return Balance.new(_root)

func _fixture(fixed_size: int) -> PackedByteArray:
	var bytes := PackedByteArray()
	_word_u32(bytes, fixed_size)
	for _byte in fixed_size:
		bytes.append(0xa5)
	_word_u32(bytes, 2) # Collection 1: two keys, two rows then one row.
	_word_u32(bytes, 101)
	_word_u32(bytes, 2)
	for value: int in [1, 2, 3, 4, 5, 6]:
		_word_u32(bytes, value)
	_word_u32(bytes, 102)
	_word_u32(bytes, 1)
	for value: int in [7, 8, 9]:
		_word_u32(bytes, value)
	_word_u32(bytes, 1) # Collection 2.
	_word_u32(bytes, 103)
	_word_u32(bytes, 10)
	_word_u32(bytes, 1) # Collection 3.
	_word_u32(bytes, 104)
	_word_u32(bytes, 11)
	_word_u32(bytes, 2) # Collection 4.
	for value: int in [-7, 0, -2, 3, -4, 5, -6, 7, 42, 19, 18, 17, 16, 15, 14, -2147483648]:
		var offset: int = bytes.size()
		bytes.resize(offset + 4)
		bytes.encode_s32(offset, value)
	return bytes

func _word_u32(bytes: PackedByteArray, value: int) -> void:
	var offset: int = bytes.size()
	bytes.resize(offset + 4)
	bytes.encode_u32(offset, value)
