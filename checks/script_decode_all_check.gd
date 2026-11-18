extends "res://checks/check.gd"
## script_decode_all_check.gd -- the widened ScriptVM decoder must consume
## the WHOLE Seraphim funkcode.bin record by record, exactly, with zero
## refusals: 125055 records / 102 distinct opcodes, matching the Python
## reference decode (analysis/tools/formats/startcode.py, finding 1293).
##
## THE METRIC IS CONSUMPTION, not a rate: the cursor must land exactly on
## EOF. A parse percentage would be the hollow metric again -- garbage
## absorbs silently through zero-width markers unless the LENGTHS are right,
## and only exact consumption proves them.
##
## Bug-compatibility notes the decoder implements (each found by a real
## record this file's history refused or mis-read):
##   * unlisted sub-0xa2 tags are zero-width markers; 0xa2+ ends the record
##   * VARIANT: sentinel-string vs fixed payload; a shorter tail than the
##     selector falls through to the fixed read; an overrunning fixed
##     payload is a silent break (engine reads on)
##   * NUMSTR: u32 + string (+ conditional second string behind the
##     negative-u32 gate, never on 0x7a); ANY truncation here is a silent
##     break, never a record failure
##   * only the STR families treat a missing NUL as invalid (ok=false)

const TREE := "type_npc_seraphim"
const WANT_RECORDS := 125055
const WANT_OPS := 102


func _init() -> void:
	super()
	var install := Sacred.find_install()
	assert(not install.is_empty(), "retail install is required")
	var code := FileAccess.get_file_as_bytes(
		install.path_join("bin").path_join(TREE).path_join("funkcode.bin"))
	assert(code.size() > 0, "funkcode.bin must exist")
	var vm := ScriptVM.new()
	_level_operands(install, vm)
	# This owned six-byte op41 ends with a truncated four-byte tag02.
	# The maintained decoder tolerates fixed payload overruns without
	# weakening FillSector's full triple or marker admission.
	var truncated := vm.decode(code, 547069, 6)
	expect(truncated.size() == 1 and int(truncated[0]["op"]) == 41 \
		and truncated[0]["args"].is_empty(), "owned op41 fixed-width tail remains a framed, empty argument record")
	var p := 0
	var total := 0
	var bad := 0
	var ops := {}
	while p + 4 <= code.size():
		var l := code.decode_u16(p + 2)
		if l < 4 or p + l > code.size():
			bad += 1
			printerr("record at %d declares length %d" % [p, l])
			break
		var decoded := vm.decode(code, p, l)
		if decoded.size() != 1:
			bad += 1
			printerr("decode refused the record at %d (op %d)" % [p, code.decode_u16(p)])
			break
		var op := code.decode_u16(p)
		ops[op] = int(ops.get(op, 0)) + 1
		total += 1
		p += l
	expect(p == code.size(), "the cursor must consume the file exactly (stopped at %d of %d)" % [p, code.size()])
	expect(bad == 0, "no record may be refused")
	expect(total == WANT_RECORDS, "record count must be %d, got %d" % [WANT_RECORDS, total])
	expect(ops.size() == WANT_OPS, "distinct opcode count must be %d, got %d" % [WANT_OPS, ops.size()])
	print("script_decode_all_check\tOK\trecords=%d\tops=%d" % [total, ops.size()])
	finish()


func _level_operands(install: String, vm: ScriptVM) -> void:
	var startup := Sacred.Startcode.new(install.path_join("bin/type_npc_seraphim"))
	for value in [0, 1000, -1, 0x12345678]:
		var record := PackedByteArray()
		record.resize(14)
		record.encode_u16(0, 1)
		record.encode_u16(2, record.size())
		record[4] = 31
		record.encode_s32(5, value)
		record[9] = 2
		record.encode_s32(10, 336)
		var decoded := vm.decode(record, 0, record.size())
		expect(decoded.size() == 1 and decoded[0]["args"] == [[31, value], [2, 336]],
			"literal DWORD level must retain its complete value and following body")
		var args := startup._read_args(record, 4, record.size())
		expect(args.size() == 2 and args[0][0] == 31 and args[1][0] == 2,
			"startup decoder must retain the body after a literal level")
		if args.size() == 2:
			var payload: PackedByteArray = args[0][1]
			expect(payload.size() == 4 and payload.decode_s32(0) == value,
				"startup level payload must remain an exact DWORD")
	var directory := install.path_join("bin/addon/type_npc_daemonin")
	var table := Sacred.Vectoren.new(directory)
	var code := FileAccess.get_file_as_bytes(directory.path_join("funkcode.bin"))
	for spec in [["QIS_OnEnter7605", 38, 336, "pos_7605_ziel", "od_hornet_queen_7605"],
			["QIS_OnEnter7606", 0, 247, "pos_7606_ziel", "od_7606"]]:
		var procedure: Dictionary = table.procedure(spec[0])
		var offset: int = int(procedure["offset"]) + int(spec[1])
		var decoded := vm.decode(code, offset, code.decode_u16(offset + 2))
		var host := QuestCast.new()
		if expect(decoded.size() == 1 and vm._apply(decoded[0], host),
				"owned creation after level1000 must retain its required body operand"):
			expect(host.cast[0]["creature"] == spec[2] and host.cast[0]["task"] == spec[4] \
				and host.cast[0]["creation"]["explicit_level"] == 1000 \
				and decoded[0]["args"].has([4, spec[3]]),
				"owned level/body/named-position/task operands must survive together")
	var variable := PackedByteArray([1, 0, 0, 0, 31, 0x9f, 0xef, 0xbe, 0xed, 0xfe])
	variable.append_array("LEVEL".to_ascii_buffer())
	variable.append(0)
	variable.append_array(PackedByteArray([2, 80, 1, 0, 0]))
	variable.encode_u16(2, variable.size())
	expect(vm.decode(variable, 0, variable.size()).is_empty(),
		"scoped numeric-variable level must refuse without its variable owner")
	expect(startup._read_args(variable, 4, variable.size()).is_empty(),
		"startup decoder must not invent a scoped variable level")
