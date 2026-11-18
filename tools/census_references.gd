extends SceneTree
## W0 references use the production decoder, never the tolerant research decoder.
const Fill := preload("res://world/fill_sector.gd")

func _init() -> void:
	var output := ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--output="):
			output = arg.trim_prefix("--output=")
	if output.is_empty():
		push_error("census references requires --output")
		quit(1)
		return
	var install: String = Sacred.find_install()
	if install.is_empty():
		quit(1)
		return
	var vm := ScriptVM.new()
	var fixture := PackedByteArray([1, 0, 9, 0, 2, 57, 1, 0, 0])
	var decoded := vm.decode(fixture, 0, fixture.size())
	assert(decoded.size() == 1 and _ids(decoded[0]["args"]) == [313])
	assert(_ids([[31, 1000]]).is_empty())
	var result: Dictionary = {"class": "measured", "scope": "strict VM literal references; no execution/reachability/native semantics", "trees": []}
	var failed := false
	for campaign: String in ["ancaria", "underworld"]:
		var root := install.path_join("bin")
		if campaign == "underworld":
			root = root.path_join("addon")
		for hero: String in ["daemonin", "darkelve", "elve", "gladiator", "magician", "seraphim", "vampirelady", "zwerg"]:
			var tree := "type_npc_" + hero
			var path := root.path_join(tree)
			var vector_path := path.path_join("vectoren.bin")
			var code_path := path.path_join("funkcode.bin")
			var vector: Sacred.Vectoren = Sacred.Vectoren.new(path)
			var code := FileAccess.get_file_as_bytes(code_path)
			if not vector.found or code.is_empty():
				failed = true
				continue
			var row: Dictionary = {"campaign": campaign, "tree": tree,
				"inputs": {"vectoren.bin": FileAccess.get_sha256(vector_path), "funkcode.bin": FileAccess.get_sha256(code_path)},
				"references": [], "undecoded_spans": [], "nonliteral_creations": [], "fill_sector": []}
			for index: int in vector.procs:
				var procedure: Dictionary = vector.proc_at(index)
				var length := int(procedure.get("length", 0))
				if length == 0:
					continue
				var records := vm.decode(code, int(procedure["offset"]), length)
				if records.is_empty():
					row["undecoded_spans"].append({"index": index, "procedure": procedure})
					failed = true
					continue
				for record: Dictionary in records:
					if int(record["op"]) == 51:
						var args: Array = record["args"]
						var raw_types: Array[int] = _ids(args)
						for field: Array in args:
							if int(field[0]) == 0x19:
								if field[1] is Vector3i:
									raw_types.append(field[1].x)
								elif field[1] is PackedByteArray and field[1].size() == 12:
									raw_types.append(field[1].decode_s32(0))
						var reason: String = Fill.validate(args)
						row["fill_sector"].append({"index": index, "procedure": procedure,
							"record_offset": record["offset"], "literal_type_candidates": raw_types,
							"consumer_error": reason, "admitted_population_types": Fill.population_types(args)})
					if int(record["op"]) not in [1, 8]:
						continue
					var ids := _ids(record["args"])
					var reference: Dictionary = {"opcode": int(record["op"]), "index": index, "procedure": procedure,
						"record_offset": record["offset"], "record_length": record["length"], "literal_ids": ids}
					if ids.is_empty():
						reference["args"] = record["args"]
						row["nonliteral_creations"].append(reference)
					else:
						row["references"].append(reference)
			result["trees"].append(row)
	if result["trees"].size() != 16:
		failed = true
	result["complete_decode"] = not failed
	var file := FileAccess.open(output, FileAccess.WRITE)
	if file == null:
		quit(1)
		return
	file.store_string(JSON.stringify(result) + "\n")
	file.close()
	print("census-references\ttrees=%d\tcomplete_decode=%s" % [result["trees"].size(), not failed])
	quit(1 if failed else 0)

func _ids(args: Array) -> Array[int]:
	var result: Array[int] = []
	for arg: Array in args:
		if int(arg[0]) == 2 and arg[1] is int:
			result.append(int(arg[1]))
	return result
