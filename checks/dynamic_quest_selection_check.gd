extends "res://checks/check.gd"

const Startcode := preload("res://formats/startcode.gd")
const Vectoren := preload("res://formats/vectoren.gd")
const TREE := "bin/type_npc_seraphim"


func _init() -> void:
	super()
	finish(0 if _check_mounted() else 1)


func _check_mounted() -> bool:
	# Read only the explicitly mounted install; don't persist an install preference.
	var install := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--install="): install = arg.trim_prefix("--install=")
	if not expect(not install.is_empty(), "pass --install=/path/to/install"): return false
	var dir := install.path_join(TREE)
	var table := Vectoren.new(dir)
	var code := FileAccess.get_file_as_bytes(dir.path_join("funkcode.bin"))
	if not expect(table.found and not code.is_empty(), "mount the Gold Seraphim procedure and pool tables"): return false
	var trigger := table.procedure("DQTrgRegion1")
	if not expect(not trigger.is_empty(), "find the authored Region1 trigger by name"): return false
	var giver := _first_opcode(code, trigger, 1)
	if not expect(giver == 587851 and code.decode_u16(giver + 2) == 68,
			"first authored Region1 CreateNPC retains its frame"): return false
	var startup := Startcode.new(dir)
	var args := startup._read_args(code, giver + 4, giver + 68)
	if not expect(not args.is_empty() and args[0] == [1, "res:DQ1_AUFTRAGGEBER1"],
			"first authored Region1 CreateNPC retains its handle"): return false
	var payload := _giver_payload(args)
	# Linux 00018.c:4015-4021,4649-4668 and 00061.c:3028-3046: tag 0x15
	# supplies the region/min/max/weight; 0xffff does not register. Otherwise
	# append actor reference/min/max/weight to the authored-id list in registration order.
	if not expect(payload.size() == 8, "first authored Region1 giver reaches the eight-byte tag 0x15"): return false
	var tuple := Vector4i(payload.decode_u16(0), payload.decode_u16(2), payload.decode_u16(4), payload.decode_u16(6))
	if not expect(tuple == Vector4i(1, 2, 6, 25),
			"first authored Region1 giver retains its region, inclusive bounds and weight"): return false
	var terminated := code.slice(giver, giver + 68)
	terminated[27] = 0 # Replace the creature tag with an argument terminator.
	if not expect(_giver_payload(startup._read_args(terminated, 4, terminated.size())).is_empty(),
			"tag 0x15 bytes after an early terminator must not count as an operand"): return false
	var duplicate_giver := code.slice(giver, giver + 68)
	var second := payload.duplicate()
	second.encode_u16(0, 0xffff)
	duplicate_giver.append(0x15)
	duplicate_giver.append_array(second)
	duplicate_giver.encode_u16(2, duplicate_giver.size())
	if not expect(_giver_payload(startup._read_args(duplicate_giver, 4, duplicate_giver.size())).is_empty(),
			"a duplicate tag 0x15 must not hide the native last tuple's no-registration sentinel"): return false
	var partial_span := trigger.duplicate()
	partial_span["length"] += 1 # Include only the first byte of the next record.
	if not expect(int(trigger["offset"]) + int(partial_span["length"]) <= code.size()
			and _first_opcode(code, partial_span, 1) == -1,
			"a partial trailing header invalidates the span even after a matching opcode"): return false

	# Linux 00018.c:11682-11714 and 00017.c:31219-31249: op25 looks up
	# the authored id or name, then passes the resulting zero-based pool index.
	var raw := FileAccess.open(dir.path_join("vectoren.bin"), FileAccess.READ)
	if not expect(raw != null, "read the on-disk pool order"): return false
	var quest_base := 4 + raw.get_32() * Vectoren.REC1
	raw.seek(quest_base)
	var pool_base := quest_base + 4 + raw.get_32() * Vectoren.REC2
	raw.seek(pool_base + 4) # First row, after the pool count.
	var region := table.dynamic_region(tuple.x)
	if not expect(raw.get_32() == tuple.x and region.get("name") == "Region1"
			and region.get("limit") == 3, "authored region id 1 maps to pool-table index 0, with cap 3"): return false

	# Linux 00017.c:31747-31841 (82649E4): bound actors count toward the cap
	# without entering the candidate list. Each candidate draws in [0, weight_sum]
	# and qualifies when weight >= draw; this check takes no draws.
	# 00017.c:31355-31441,31500-31525 (8262DD8): group bounds are inclusive,
	# used group types are excluded, and a sole eligible slot needs no draw.
	# Each group stores local spawn slots, not procedure indices; the pool
	# word must have a nonzero 16-bit procedure index and a zero high byte.
	var groups: Array = region["groups"]
	if not expect(groups.size() > 5, "Region1 retains group index 5"): return false
	var group: Dictionary = groups[5]
	var header: PackedInt32Array = group["header"]
	var slots: PackedInt32Array = group["slots"]
	if not expect(header[2] == tuple.z and header[3] == 1 and slots.size() > 3 and slots[3] == 49,
			"group 5 is eligible at the giver's inclusive upper bound and lists local spawn slot 49"): return false
	var spawn: PackedInt32Array = region["spawn"]
	var slot := slots[3]
	if not expect(slot < spawn.size(), "local slot 49 addresses the Region1 spawn pool"): return false
	var word := spawn[slot]
	var index := word & 0xffff
	if not expect((word & 0xff000000) == 0 and index == 6191, "spawn slot 49 points to eligible procedure index 6191"): return false
	var task := table.proc_at(index)
	if not expect(task.get("name") == "ToDo:-1.49" and task.get("offset") == 582619
			and task.get("length") == 161, "procedure index 6191 resolves the Region1 task, not another pool's same-named task"): return false
	var opening: int = task["offset"]
	if not expect(_first_opcode(code, task, 118) == opening and code.decode_u16(opening + 2) == 19,
			"the authored task begins with a 19-byte opcode 118 record"): return false
	var operands := Vector3i(code.decode_s32(opening + 5), code.decode_s32(opening + 10), code.decode_s32(opening + 15))
	if not expect(code[opening + 4] == 11 and code[opening + 9] == 11 and code[opening + 14] == 11
			and operands == Vector3i(4, 1, 2), "opcode 118 retains three literal DWORDs (4, 1, 2)"): return false
	var weights := _giver_weights(code, startup, trigger, giver, tuple)
	if not expect(weights.size() == 4, "all four giver frames belong to DQTrgRegion1 in registration order"): return false
	var short_trigger := trigger.duplicate()
	short_trigger["length"] = giver + 68 - int(trigger["offset"])
	if not expect(_first_opcode(code, short_trigger, 1) == giver \
			and _giver_weights(code, startup, short_trigger, giver, tuple).is_empty(),
			"a valid trigger prefix ending after giver one cannot borrow three frames outside its span"): return false
	short_trigger["length"] += 71 + 70 + 68 # One byte short of the fourth frame.
	if not expect(_giver_weights(code, startup, short_trigger, giver, tuple).is_empty(),
			"a trigger ending inside giver four cannot borrow its last byte"): return false
	if not _check_selection_rounds(region, tuple, weights): return false
	if not _check_task_tail(code, startup, task): return false
	if not _check_no_birth_task(code, table, region, tuple): return false
	var slot102 := table.proc_at(6207)
	var ended_variant := code.slice(585146, 585251)
	ended_variant[585208 - 585146] = 0 # Preserve opcode32, length, and both DWORD values.
	if not expect(not _matches_no_birth_task(ended_variant, {"offset": 0, "length": slot102["length"]}),
			"an opcode32 terminator cannot make the following DWORD an operand"): return false

	# The ordinary CallFunktion frame is not allocation opcode 25. This check
	# only decodes source, and does not admit or execute either call.
	var call := _first_opcode(code, trigger, 22)
	if not expect(call == 587586 and code.decode_u16(call + 2) == 19 and code[call + 4] == 1
			and code[call + 18] == 0 and code.slice(call + 5, call + 18).get_string_from_ascii() == "InitRg01Pools",
			"the trigger retains its distinct opcode 22 call to InitRg01Pools"): return false
	var start := table.procedure("DQStartRegion1")
	var dispatch := _first_opcode(code, start, 25)
	if not expect(dispatch == 588543 and code.decode_u16(dispatch + 2) == 9 \
			and code[dispatch + 4] == 11 and code.decode_s32(dispatch + 5) == 1,
			"Region1 source dispatches the authored id, not its pool index"): return false
	print("dynamic_quest_selection_check OK region_id=1 pool_index=0 eligible_slots=61 retry_draws=8 local_spawn_slot=49 procedure_index=6191 opcode118=(4, 1, 2) no_birth_slot=102")
	return true


func _giver_payload(args: Array) -> PackedByteArray:
	var payload := PackedByteArray()
	for arg: Array in args:
		if arg[0] != 0x15: continue
		if not payload.is_empty(): return PackedByteArray()
		payload = arg[1]
	return payload


## Test-only native table walk. The controlled draws below are not a claim
## about the original libc rand seed or the port's live RNG state.
func _eligible(region: Dictionary, low: int, high: int, used_types: Array) -> Array[Vector3i]:
	var result: Array[Vector3i] = []
	var groups: Array = region["groups"]
	var spawn: PackedInt32Array = region["spawn"]
	for index in groups.size():
		var group: Dictionary = groups[index]
		var header: PackedInt32Array = group["header"]
		if header[2] < low or header[2] > high or header[3] == 0 or used_types.has(header[3]): continue
		for slot: int in group["slots"]:
			var word := spawn[slot]
			if word & 0xff000000 or (word & 0xffff) == 0: continue
			result.append(Vector3i(index, slot, word & 0xffff))
	return result


func _giver_weights(code: PackedByteArray, startup: Startcode, trigger: Dictionary,
		first: int, tuple: Vector4i) -> Array[int]:
	var offset: int = trigger["offset"]
	var end := offset + int(trigger["length"])
	if offset < 0 or first < offset or end > code.size(): return []
	var weights: Array[int] = []
	var position := first
	for ordinal in 4:
		if position + 4 > end: return []
		var length := code.decode_u16(position + 2)
		if length < 4 or position + length > end: return []
		var args := startup._read_args(code, position + 4, position + length)
		if code.decode_u16(position) != 1 or args.is_empty() \
				or args[0] != [1, "res:DQ1_AUFTRAGGEBER%d" % (ordinal + 1)]: return []
		var payload := _giver_payload(args)
		if payload.size() != 8 or Vector4i(payload.decode_u16(0), payload.decode_u16(2), \
				payload.decode_u16(4), payload.decode_u16(6)) != tuple: return []
		weights.append(payload.decode_u16(6))
		position += length
	return weights


func _check_selection_rounds(region: Dictionary, tuple: Vector4i, weights: Array[int]) -> bool:
	var eligible := _eligible(region, tuple.y, tuple.z, [])
	if not expect(eligible.size() == 61 and eligible[0] == Vector3i(1, 1, 6143) \
			and eligible[49] == Vector3i(5, 49, 6191), "inclusive bounds preserve authored group/member draw order"): return false
	if not expect(_eligible(region, tuple.y, tuple.z, [1]).size() == 40 \
			and _eligible(region, tuple.y, tuple.z, [1, 2]).size() == 17,
			"used type 1 excludes both groups 2 and 5; used type 2 excludes group 1 next"): return false
	# 82649E4: count bound live givers, then retry NOT-yet-picked candidates
	# in registration order. Every test uses the same inclusive weight sum.
	# With two selections made, roll 51 must still use modulo 101, not 51.
	var raw := PackedInt32Array([26, 25, 49, 0, 0, 51, 25, 0])
	var expected := [Vector4i(1, 5, 49, 6191), Vector4i(2, 1, 1, 6143), Vector4i(0, 3, 102, 6207)]
	if not expect(_selection_round(region, weights, tuple, [], raw) == {"draws": 8, "picks": expected},
			"four live givers: retry in registration order, interleave task draw, stop at three picks"): return false
	if not expect(_selection_round(region, weights, tuple, [0, 1, 2], PackedInt32Array()) \
			== {"draws": 0, "picks": []}, "already-bound live givers meet cap with no draws"): return false
	# Native v57 compares with min(cap, candidate_count), not cap minus bound.
	# With two already bound, the first roll 51 wraps to zero (only 50 weight).
	# Roll 50 then fails (it would pass if the selected weight were removed).
	var partial := _selection_round(region, weights, tuple, [0, 1], PackedInt32Array([51, 49, 50, 0, 0]))
	if not expect(partial == {"draws": 5, "picks": [Vector4i(2, 5, 49, 6191), Vector4i(3, 1, 1, 6143)]},
			"bound weight is excluded and selected weight retained, even past remaining capacity"): return false
	# Do not claim the shipped pool contains disabled words. Overlay each native
	# exclusion in memory on the final two mounted candidates (slots 102/103).
	var masked := region.duplicate()
	var words: PackedInt32Array = region["spawn"].duplicate()
	words[103] |= 0x01000000
	masked["spawn"] = words
	if not expect(_eligible(masked, tuple.y, tuple.z, [1, 2, 5]) == [Vector3i(3, 102, 6207)],
			"high-byte flag excludes a nonzero low word, leaving one slot"): return false
	var single := _selection_round(masked, [tuple.w], Vector4i(tuple.x, 4, 4, tuple.w), [],
		PackedInt32Array([25]))
	if not expect(single == {"draws": 1, "picks": [Vector4i(0, 3, 102, 6207)]},
			"one eligible slot consumes only the giver roll"): return false
	words[102] = 0x00010000
	masked["spawn"] = words
	return expect(_eligible(masked, tuple.y, tuple.z, [1, 2, 5]).is_empty(),
		"a zero procedure low word is ineligible even when the word is nonzero")


## Zero-based giver ordinal stands in for the registered native ref; the
## fixture has only live candidates and isolates the selection draws.
## Task draws and temporary pool-word writes must interleave in the live owner.
func _selection_round(region: Dictionary, weights: Array[int], bounds: Vector4i,
		bound: Array, raw: PackedInt32Array) -> Dictionary:
	var picks: Array[Vector4i] = []
	var draw := 0
	var cap: int = region["limit"]
	var weight_sum := 0
	for i in weights.size():
		if not bound.has(i): weight_sum += weights[i]
	if bound.size() >= cap or weight_sum <= 1: return {"draws": draw, "picks": picks}
	var count := mini(cap, weights.size() - bound.size())
	var chosen := []
	var used_types := []
	while picks.size() < count:
		for i in weights.size():
			if bound.has(i) or chosen.has(i): continue
			if draw >= raw.size(): return {}
			var roll := raw[draw] % (weight_sum + 1)
			draw += 1
			if roll > weights[i]: continue
			var slots := _eligible(region, bounds.y, bounds.z, used_types)
			if slots.is_empty() or slots.size() > 1 and draw >= raw.size(): return {}
			var index := raw[draw] % slots.size() if slots.size() > 1 else 0
			if slots.size() > 1: draw += 1
			var slot := slots[index]
			used_types.append(region["groups"][slot.x]["header"][3])
			chosen.append(i)
			picks.append(Vector4i(i, slot.x, slot.y, slot.z))
			if picks.size() == count: break
	return {"draws": draw, "picks": picks}


func _check_no_birth_task(code: PackedByteArray, table: Vectoren, region: Dictionary, tuple: Vector4i) -> bool:
	# Smallest generation-only candidate: the authored escort task's body has
	# no CreateNPC. It still does not prove its target is available in play.
	var picks := _selection_round(region, [tuple.w], tuple, [], PackedInt32Array([25, 29]))
	if not expect(picks == {"draws": 2, "picks": [Vector4i(0, 3, 102, 6207)]},
			"controlled giver roll and slot ordinal select Region1's no-birth task"): return false
	var task := table.proc_at(6207)
	return expect(task.get("offset") == 585146 and _matches_no_birth_task(code, task) and region["reward"].size() == 3,
		"slot 102 retains its tagged variants, timeout and hide; no fallback reward draw")


func _matches_no_birth_task(code: PackedByteArray, task: Dictionary) -> bool:
	var base: int = task["offset"]
	if base < 0 or task["length"] != 105 or base + 105 > code.size(): return false
	var p := base
	for frame: Array in [[118, 14], [31, 25], [122, 14], [32, 19], [123, 19], [33, 14]]:
		if p + frame[1] > code.size() or code.decode_u16(p) != frame[0] or code.decode_u16(p + 2) != frame[1]:
			return false
		p += frame[1]
	return _tagged_dword(code, base + 4, 11, 2) and _tagged_dword(code, base + 9, 11, 3) \
		and _tagged_dword(code, base + 48, 56, 4320) \
		and _tagged_dword(code, base + 62, 11, 1) and _tagged_dword(code, base + 67, 11, 2) \
		and _tagged_dword(code, base + 81, 11, 1) and _tagged_dword(code, base + 86, 11, 2) \
		and _tagged_dword(code, base + 100, 11, 102)


func _tagged_dword(code: PackedByteArray, position: int, tag: int, value: int) -> bool:
	return code[position] == tag and code.decode_s32(position + 1) == value


func _check_task_tail(code: PackedByteArray, startup: Startcode, task: Dictionary) -> bool:
	# 8262DD8 appends a 52-byte quest row with role-33 giver relation,
	# binds the giver's quest slot, then WorkFunktion(index, giver, 0).
	# Opcode118 writes role 256 via that slot (829A8D0), not a journal entry.
	var ops := [118, 31, 1, 122, 32, 123, 33]
	var widths := [19, 25, 46, 14, 19, 19, 19]
	var p: int = task["offset"]
	for i in ops.size():
		if not expect(code.decode_u16(p) == ops[i] and code.decode_u16(p + 2) == widths[i],
				"slot 49's complete authored opcode118 tail is ordered and framed"): return false
		match ops[i]:
			31:
				if not expect(code.slice(p + 10, p + 24).get_string_from_ascii() == "DQ1_TOETE_ITEM",
						"task binds the mounted dialogue to the already-selected giver"): return false
			1:
				var args := startup._read_args(code, p + 4, p + widths[i])
				if not expect(args.size() == 6 and args[0] == [1, "res:DQ1_TOETE_NPC_ZIEL4"] \
						and args[1] == [4, "aaa"] and args[2][0] == 114 and args[3][0] == 8 \
						and args[4][0] == 18 and args[5][0] == 2 and args[5][1].decode_u32(0) == 47,
						"body 47 requires real source-relative creation and tag114 ownership"): return false
			122:
				if not expect(code[p + 9] == 56 and code.decode_s32(p + 10) == 1440, "authored quest timeout"): return false
			32, 123, 33:
				var first := 49 if ops[i] == 33 else 1
				var second := 33 if ops[i] == 33 else 2
				if not expect(code[p + 9] == 11 and code.decode_s32(p + 10) == first \
						and code[p + 14] == 11 and code.decode_s32(p + 15) == second, "authored tail variants"): return false
		p += widths[i]
	var position_args := startup._read_args(startup.code, 5318, 5338)
	return expect(p == int(task["offset"]) + int(task["length"]) \
		and startup.code.decode_u16(5314) == 23 and startup.code.decode_u16(5316) == 24 \
		and startup.places.get("aaa") == Vector2i(223, 5023) \
		and position_args.size() == 4 and position_args[-1][1].decode_s32(0) == 20 \
		and startup.code.decode_u16(504372) == 40 and startup.code.decode_u16(504374) == 84 \
		and startup.code.slice(504380, 504394).get_string_from_ascii() == "DQ1_TOETE_ITEM",
		"tail reaches span end; mounted startcode supplies aaa radius 20 and its dialogue definition")


func _first_opcode(code: PackedByteArray, procedure: Dictionary, opcode: int) -> int:
	var p: int = procedure["offset"]
	var end := p + int(procedure["length"])
	if p < 0 or end < p or end > code.size(): return -1
	var found := -1
	while p + 4 <= end:
		var length := code.decode_u16(p + 2)
		if length < 4 or p + length > end: return -1
		if found == -1 and code.decode_u16(p) == opcode: found = p
		p += length
	return found if p == end else -1
