extends "res://checks/check.gd"
## Source-only: do not infer gameplay or VM execution from record presence.

const Startcode := preload("res://formats/startcode.gd")
const Vectoren := preload("res://formats/vectoren.gd")
const VALOR := "res:17793"
const MARKER := "pos_valor_hq_11"
const DIALOGUE := "dlg_valor_hq_11"


func _init() -> void:
	super()
	_exercise()
	finish()


func _exercise() -> void:
	var install := ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--install="): install = arg.trim_prefix("--install=")
	if not expect(install.is_absolute_path(), "supply the absolute owned Gold --install path"): return
	var tree := install.path_join("bin/addon/type_npc_zwerg")
	var vectors := Vectoren.new(tree)
	var start := Startcode.new(tree)
	var code := FileAccess.get_file_as_bytes(tree.path_join("funkcode.bin"))
	if not expect(vectors.found and start.framed_complete and not code.is_empty(), "read mounted Dwarf Gold source assets"): return
	if not expect(start.places.get(MARKER) == Vector2i(2320, 1246), "Valor's authored landing cell"): return

	var group := vectors.procedure("gd_1101")
	var setup := vectors.hook(11, Vectoren.H_ON_SETUP)
	var enter := vectors.hook(11, Vectoren.H_ON_ENTER)
	var exit := vectors.hook(11, Vectoren.H_ON_EXIT)
	if not expect(group.get("quest") == 11 and _owns_frames(code, group, 58160, 58329,
			[58160, 58165, 58174, 58227, 58277, 58309]),
			"GroupDead owns its sentinel and Valor handoff frames"): return
	if not expect(setup.get("name") == "QIS_OnSetUp11" and _owns_frames(code, setup, 58859, 59593,
			[59173, 59333, 59381]), "OnSetUp owns Valor and both guard constructors"): return
	if not expect(enter.get("name") == "QIS_OnEnter11" and _owns_frames(code, enter, 58338, 58570,
			[58420, 58538, 58553, 58557]), "OnEnter owns the Attack, ELSE and final call frames"): return
	if not expect(exit.get("name") == "QIS_OnExit11" and _owns_frames(code, exit, 58570, 58859,
			[58570, 58591]), "OnExit owns the atmosphere and journal frames"): return
	if not expect(not _owns_frames(code, enter, 58338, 58570, [58558])
			and not _owns_frames(code, {"offset": 58570, "length": 0}, 58570, 58859, [58570, 58591])
			and not _owns_frames(code.slice(0, 59592), setup, 58859, 59593, [59173, 59333, 59381]),
			"vector ownership refuses an interior byte, empty OnExit and setup truncated after both guards"): return
	if not expect(_body(code, 58160, 58, 5) == PackedByteArray([0xa0])
			and _body(code, 58165, 24, 9) == PackedByteArray([11, 0x4d, 4, 0, 0]),
			"GroupDead is the single-player opcode 24 sentinel with tag11 group 1101"): return

	for offset: int in [59333, 59381]:
		if not expect(_frame(code, offset, 1, 48), "framed guard constructor at %d" % offset): return
		var guard := start._read_args(code, offset + 4, offset + 48)
		if not expect(guard.size() == 8 and guard[0][0] == 2 and guard[0][1].decode_s32(0) == 197
				and guard[2] == [0x60, "tq_11"] and guard[3][0] == 17 and guard[3][1].decode_s32(0) == 1101
				and guard[4] == [5, "gd_1101"], "guard %d owns the authored group, sight and death hooks" % offset): return
	var attack := _args(start, code, 58538, 92, 15)
	if not expect(_body(code, 58420, 58, 5) == PackedByteArray([0xa0])
			and attack.size() == 2 and attack[0][0] == 17 and attack[0][1].decode_s32(0) == 1101
			and attack[1] == [1, "HERO"] and _frame(code, 58553, 59, 4)
			and _args(start, code, 58557, 22, 13) == [[1, "gd_1101"]],
			"OnEnter's group Attack precedes the ELSE; its CallFunktion ends the caller vector"): return

	var atmos := _args(start, code, 58570, 67, 21)
	var journal := _args(start, code, 58591, 53, 36)
	if not expect(atmos.size() == 2 and atmos[0] == [1, "atmos_rg51"]
			and journal.size() == 3 and journal[2] == [1, "res:HQ_1_1_LOG_OFFEN"],
			"the atmosphere and journal records are the start of OnExit, not an OnEnter suffix"): return

	if not expect(_frame(code, 59173, 1, 54), "Valor is created in Quest 11 setup"): return
	var valor_birth := start._read_args(code, 59177, 59193)
	if not expect(valor_birth.size() == 2 and valor_birth[0] == [1, VALOR] and valor_birth[1][0] == 2
			and valor_birth[1][1].decode_s32(0) == 223, "Valor's handoff reuses the setup ghost handle"): return
	var notice := _args(start, code, 58174, 132, 45)
	var compass := _args(start, code, 58309, 64, 20)
	if not expect(notice.size() == 2 and notice[0][0] == 11 and notice[0][1].decode_s32(0) == 0
			and notice[1] == [1, "res:HQ_1_1_INFO_TALK_TO_VALORGHOST"]
			and _args(start, code, 58227, 92, 50) == [[1, VALOR], [4, MARKER], [0x67, "ECS_TELEPORT"]]
			and _args(start, code, 58277, 3, 32) == [[1, VALOR], [9, DIALOGUE]]
			and compass.size() == 2 and compass[0] == [1, VALOR] and compass[1][0] == 11
			and compass[1][1].decode_s32(0) == 11, "GroupDead's tail addresses one Valor handle for Teleport, dialogue and Quest 11 compass"): return

	var opening := vectors.procedure("Dialog:" + DIALOGUE)
	var text := _body(code, 57958, 26, 31)
	if not expect(opening.get("quest") == 11 and _owns_frames(code, opening, 57958, 58063, [57958, 58029])
			and text.size() == 27 and text[0] == 0x1e and text[-1] == 0
			and text.slice(1, -1).get_string_from_ascii() == "HQ_1_1_NPC_AUFTRAG_QSTART"
			and _args(start, code, 58029, 60, 34) == [[1, "res:1024"], [1, "btn_ok_valor_hq_11"]],
			"Valor's opening owns the authored QSTART text and button"): return
	print("Gold Underworld Quest 11 source: guard constructors, GroupDead, owning vector frames and Valor handoff verified")


func _owns_frames(code: PackedByteArray, vector: Dictionary, first: int, end: int, pins: Array[int]) -> bool:
	if vector.get("offset") != first or vector.get("length") != end - first or end > code.size():
		return false
	var offset := first
	var pin := 0
	while offset < end:
		if end - offset < 4: return false
		var length := code.decode_u16(offset + 2)
		if length < 4 or length > end - offset: return false
		if pin < pins.size() and pins[pin] == offset: pin += 1
		offset += length
	return pin == pins.size()


func _frame(code: PackedByteArray, offset: int, op: int, length: int) -> bool:
	return offset + length <= code.size() and code.decode_u16(offset) == op and code.decode_u16(offset + 2) == length


func _body(code: PackedByteArray, offset: int, op: int, length: int) -> PackedByteArray:
	return code.slice(offset + 4, offset + length) if _frame(code, offset, op, length) else PackedByteArray()


func _args(start: Startcode, code: PackedByteArray, offset: int, op: int, length: int) -> Array:
	return start._read_args(code, offset + 4, offset + length) if _frame(code, offset, op, length) else []
