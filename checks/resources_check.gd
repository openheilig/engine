extends "res://checks/check.gd"
## Authored resource file: ID/name lookup, index-order independence and markup.
## No retail wording, corpus counts or self-confirming slot-neighbor assertions.
const Resources := preload("res://formats/resources.gd")
func _init() -> void:
	super()
	var path := "user://resources-check-%d.res" % OS.get_process_id()
	var records := [
		["AUTHORED_INDEX_ZERO", "Index-only value"],
		["1024", "Acknowledgement caption"],
		["AUTHORED_LONG_SYMBOLIC_KEY", "Named value"],
		["AUTHORED_7_TITLE", "Composed value"],
	]
	var payload := PackedByteArray()
	var offsets: Array[int] = []
	var sizes: Array[int] = []
	for record: Array in records:
		offsets.append(records.size() * 16 + payload.size() + (0 if payload.is_empty() else 4))
		var encoded := str(record[1]).to_utf16_buffer()
		sizes.append(encoded.size())
		if not payload.is_empty():
			payload.append_array(PackedByteArray([0, 0, 0, 0]))
		payload.append_array(encoded)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not expect(file != null, "authored resource fixture opens"):
		finish(1)
		return
	file.store_32(records.size())
	for index in records.size():
		file.store_32(Resources.name_hash(records[index][0]))
		file.store_32(offsets[index])
		file.store_32(0)
		file.store_32(sizes[index])
	file.store_buffer(payload)
	file.close()
	var reader := Resources.new(path)
	expect(reader.resolve("res:1024") == "Acknowledgement caption",
		"numeric script reference resolves its ID, not the serialized index")
	expect(reader.resolve("ReS:AUTHORED_LONG_SYMBOLIC_KEY") == "Named value",
		"symbolic reference uses the name namespace")
	expect(reader.by_id(Resources.name_hash("1024") - (1 << 31)) == "Acknowledgement caption",
		"pre-hashed negative ID is not hashed a second time")
	expect(reader.by_name("authored_long_symbolic_key") == "Named value",
		"name lookup preserves case-insensitive identity")
	expect(reader.resolve("res:2048") == "" and reader.slot(-1) == "" and reader.slot(4) == "",
		"missing IDs and raw index boundaries do not select another caption")
	expect(reader.resolve("literal authored name") == "literal authored name",
		"non-resource names remain literal")
	expect(reader.compose("res:AUTHORED_+Var(Number)+_TITLE", 7) == "Composed value",
		"composition resolves the instantiated key")
	expect(reader.compose("res:AUTHORED_+Var(Number)+_TITLE", 8) == "",
		"absent composed key does not fabricate a title")
	# Rendered controls must not leak as visible <n>/<color...> glyphs, and
	# default/word/current colors remain separate operations.
	expect(Resources.presentation_text("First<n><n>Second<color=FF123456>base<colorw=FF654321>word<colorl=FFABCDEF>line")
		== "First\n\nSecond\\dFF123456base\\wFF654321word\\cFFABCDEFline",
		"resource markup produces native newline/default/word/current controls")
	expect(Resources.presentation_text("Unrecognized <authored>") == "Unrecognized <authored>",
		"unknown markup is not silently stripped")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	finish()
