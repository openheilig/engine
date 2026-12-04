extends "res://checks/check.gd"


func _init() -> void:
	super()
	var install := Sacred.find_install()
	if not expect(not install.is_empty(), "the owned Gold source must be mounted"):
		finish(); return
	var vm := ScriptVM.new()
	var ancaria := FileAccess.get_file_as_bytes(Sacred.Pak.resolve(install.path_join("bin/type_npc_seraphim/funkcode.bin")))
	var underworld := FileAccess.get_file_as_bytes(Sacred.Pak.resolve(install.path_join("bin/addon/type_npc_zwerg/funkcode.bin")))
	for fixture: Array in [
			[ancaria, 161588, "res:ENDGEGNER_10252_A", "pos_TrigArea_Eck1_10252", 26],
			[ancaria, 195079, "res:19554", "pos_Hoehle9521", 1],
			[underworld, 15177, "res:19554", "pos_Hoehle9521", 1],
			[underworld, 94376, "res:ENDGEGNER1", Vector3i(352, 1725, 0), 26]]:
		var code: PackedByteArray = fixture[0]
		var offset: int = fixture[1]
		if not expect(offset + 4 <= code.size(), "the actual positioned attack record must be mounted"): continue
		var result := vm.decode(code, offset, code.decode_u16(offset + 2))
		if not expect(result.size() == 1 and result[0]["op"] == ScriptVM.OP_ATTACK,
				"the original positioned record retains opcode92 at %d" % offset): continue
		var args: Array = result[0]["args"]
		expect(ScriptVM.positioned_attack(args) == {"handle": fixture[2], "point": fixture[3], "art": fixture[4]},
			"the actual caster, separate destination and native spell ID survive decoding at %d" % offset)
		var invalid := args.duplicate(true)
		invalid[1] = [1, "HERO"]
		expect(ScriptVM.positioned_attack(invalid).is_empty(), "a creature referent cannot be accepted as a point")
	finish()
