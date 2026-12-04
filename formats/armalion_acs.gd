extends RefCounted
## ACS v2 instruction framing, not execution. The US September registrations
## are in 004CF6C0, December's in armalion-dec01/00035.c. RPC numbers differ.

# [name, argument count, string operand or -1, writes register 0]
const SEPTEMBER := {
	8: ["console_getInput", 0, -1, true],
	9: ["dialogMgr_setEnable", 2, -1, false],
	10: ["dialogMgr_reset", 0, -1, false],
	11: ["diary_logQuest", 5, -1, false],
	12: ["engine_setMode", 2, -1, false],
	15: ["view_setLocked", 1, -1, false],
	19: ["view_setPosition", 3, -1, false],
	20: ["view_setPositionInc", 2, -1, false],
	25: ["item_create", 4, 0, true],
	26: ["item_createOnPatch", 4, 0, true],
	27: ["item_createOnPatchX", 4, 0, true],
	28: ["item_destroy", 1, -1, false],
	29: ["item_setLookup", 2, -1, false],
	30: ["item_getLookup", 1, -1, true],
	33: ["creature_moveTo", 4, -1, false],
	35: ["creature_setFacing", 2, -1, false],
	38: ["creature_setBehaviour", 8, -1, false],
	39: ["creature_setDialog", 2, 1, false],
	41: ["creature_onDeath", 2, 1, false],
	45: ["creature_equipItem", 3, 2, false],
	47: ["creature_setAlliance", 4, -1, false],
	50: ["creature_addExperience", 2, -1, false],
	51: ["creature_morph", 2, -1, false],
	52: ["creature_setLevel", 2, -1, false],
	56: ["trigger_setType", 2, -1, false],
	57: ["trigger_setState", 2, -1, false],
	58: ["trigger_resetState", 2, -1, false],
	59: ["trigger_chkState", 2, -1, true],
	61: ["playSfx", 3, 0, false],
	63: ["playSpeechResource", 1, -1, false],
	64: ["playMusic", 1, -1, false],
	67: ["printTextResource", 4, -1, false],
	68: ["scriptTimed", 3, 0, false],
	72: ["questSetFlag", 2, -1, true],
	77: ["questCheckFlagAnd", 2, -1, true],
}
# These registrations have identical wire signatures, not identical behavior.
const DECEMBER := {9: 8, 10: 9, 28: 26, 30: 28, 32: 29, 33: 30, 42: 35, 46: 38,
	47: 39, 55: 45, 57: 47, 62: 52, 81: 67, 91: 77}
const WIDTHS := {0: 1, 1: 1, 2: 1, 3: 1, 4: 3, 5: 3, 6: 2, 16: 2, 17: 2, 18: 2,
	32: 4, 33: 4, 64: 3, 65: 3, 254: 3}


static func decode(bytes: PackedByteArray, start: int, count: int, december: bool) -> Dictionary:
	if start < 0 or count < 0 or start > bytes.size() or count * 4 > bytes.size() - start:
		return _error(0, "function extent is out of bounds")
	var instructions: Array[Dictionary] = []
	var positions := {}
	var targets := PackedInt32Array()
	var word := 0
	while word < count:
		var offset := start + word * 4
		var op := bytes.decode_u32(offset)
		var width := int(WIDTHS.get(op, 0))
		var args: Array = []
		var instruction := {"word": word, "opcode": op, "arguments": args}
		if op == 255:
			if word + 2 > count: return _error(word, "truncated RPC id")
			var id := bytes.decode_u32(offset + 4)
			var signature: Variant = SEPTEMBER.get(DECEMBER.get(id, -1) if december else id)
			if signature == null: return _error(word, "unqualified RPC %d" % id)
			width = 2 + int(signature[1])
			if width > count - word: return _error(word, "truncated RPC arguments")
			var string_slot: int = signature[2]
			for i in int(signature[1]):
				var value := bytes.decode_s32(offset + (2 + i) * 4)
				if i != string_slot:
					args.append(value)
					continue
				# The string pointer is relative to its own argument word.
				if 2 + i + value != width: return _error(word, "RPC string does not follow its arguments")
				var first := offset + width * 4
				var last := first
				var end := start + count * 4
				while last < end and bytes[last] != 0: last += 1
				if last == end: return _error(word, "unterminated RPC string")
				args.append(bytes.slice(first, last).get_string_from_ascii())
				@warning_ignore("integer_division")
				width += (last - first + 1) / 4 + 1
			instruction["id"] = id
			instruction["name"] = signature[0]
			instruction["writes_r0"] = signature[3]
		else:
			if width == 0 or op == 6 and not december: return _error(word, "unqualified opcode %d" % op)
			if width > count - word: return _error(word, "truncated operands")
			for i in range(1, width): args.append(bytes.decode_s32(offset + i * 4))
			match op:
				4, 64:
					if not _register(args[0]) or not _register(args[1]): return _error(word, "invalid register")
				5, 65:
					if not _register(args[0]): return _error(word, "invalid register")
				6:
					if args[0] < 0 or args[0] > 7: return _error(word, "invalid RPC register selector")
				16, 17, 18: targets.append(args[0])
				32, 33:
					if not _register(args[1]) or (args[0] == 0 and not _register(args[2])):
						return _error(word, "invalid boolean operand register")
				0:
					if word + 1 != count: return _error(word, "instructions after terminator")
		if width > count - word: return _error(word, "truncated RPC string padding")
		positions[word] = true
		instructions.append(instruction)
		word += width
	for target: int in targets:
		if target != count and not positions.has(target): return _error(target, "branch does not name an instruction boundary")
	return {"ok": true, "instructions": instructions, "word_count": count}


static func _register(value: int) -> bool:
	return value >= 0 and value < 16


static func _error(word: int, message: String) -> Dictionary:
	return {"ok": false, "error": "ACS word %d: %s" % [word, message]}
