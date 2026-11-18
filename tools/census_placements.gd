extends SceneTree
## Static source availability, not an active-world population or executed births.

func _init() -> void:
	var output: String = ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--output="):
			output = arg.trim_prefix("--output=")
	if output.is_empty():
		quit(1)
		return
	var install: String = Sacred.find_install()
	if install.is_empty():
		quit(1)
		return
	var vm: ScriptVM = ScriptVM.new()
	var result: Dictionary = {"class": "measured", "scope": "shared static definitions and per-campaign bootstrap constructor literals; no active-world/reachability claim", "trees": [], "statics": [], "invalid_statics": []}
	var failed: bool = false
	for campaign: String in ["ancaria", "underworld"]:
		var directory: String = install.path_join("bin")
		if campaign == "underworld":
			directory = directory.path_join("addon")
		for hero: String in ["daemonin", "darkelve", "elve", "gladiator", "magician", "seraphim", "vampirelady", "zwerg"]:
			var path: String = directory.path_join("type_npc_" + hero).path_join("startcode.bin")
			var code: PackedByteArray = FileAccess.get_file_as_bytes(path)
			var records: Array[Dictionary] = vm.decode(code, 0, code.size())
			var row: Dictionary = {"campaign": campaign, "tree": "type_npc_" + hero,
				"startcode_sha256": FileAccess.get_sha256(path), "code_bytes": code.size(), "records": records.size(), "constructors": [], "calls": []}
			if records.is_empty():
				failed = true
			for record: Dictionary in records:
				var op: int = record["op"]
				if op in [1, 8]:
					var ids: Array[int] = []
					for arg: Array in record["args"]:
						if int(arg[0]) == 2 and arg[1] is int:
							ids.append(arg[1])
					row["constructors"].append({"opcode": op, "offset": record["offset"], "length": record["length"], "literal_ids": ids})
				elif op == 22:
					row["calls"].append({"offset": record["offset"], "args": record["args"]})
			result["trees"].append(row)
	var world_path: String = install.path_join("world")
	var world: Sacred.World = Sacred.World.new(world_path)
	result["world_sectors"] = world.count()
	result["world_key_sha256"] = FileAccess.get_sha256(world_path.path_join("sectors.keyx"))
	result["world_data_sha256"] = FileAccess.get_sha256(world_path.path_join("sectors.wldx"))
	if not world.is_open() or world.count() == 0:
		failed = true
	var static_path: String = install.path_join("world/static.pak")
	var statics: Sacred.Statics = Sacred.Statics.new(Sacred.Pak.new(static_path))
	result["static_sha256"] = FileAccess.get_sha256(static_path)
	result["static_count"] = statics.count()
	for index: int in range(1, statics.count()):
		var blob: PackedByteArray = statics.blob(index)
		if blob.size() < 64 or blob.decode_u32(0) != index:
			result["invalid_statics"].append(index)
			failed = true
			continue
		result["statics"].append({"index": index, "type": blob.decode_u32(4), "sector_id": blob.decode_u16(12)})
	result["complete_decode"] = not failed
	var file: FileAccess = FileAccess.open(output, FileAccess.WRITE)
	if file == null:
		quit(1)
		return
	file.store_string(JSON.stringify(result) + "\n")
	file.close()
	print("census-placements\ttrees=%d\tstatics=%d\tcomplete_decode=%s" % [result["trees"].size(), result["statics"].size(), not failed])
	quit(1 if failed else 0)
