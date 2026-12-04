extends SceneTree
## Content census — W0 of docs/full-reimplementation-plan.md.
##
##   godot --headless --path . --script res://tools/census.gd -- --tree=addon/type_npc_seraphim --operands=76
##
## Answers the question W0 asks before any work is sequenced: of every opcode the
## installed scripts actually use, how many does ScriptVM implement? It walks the
## quest hooks AND every section-1 procedure (the Sector*/Region* symbols), decodes
## the real bytes, and ranks missing handlers by static record count, not execution frequency.
##
## Evidence only. Nothing here admits semantics, and a decoded record is not an
## implemented behaviour: IMPLEMENTED is what the VM refuses to skip.
## --operands=OP counts decoded operand tag/type shapes in unique procedure spans.
##
## Output goes to stdout as `census\t...` lines so a caller can diff two runs.

func _init() -> void:
	var install: String = Sacred.find_install()
	if install == "":
		print("census\tNO_INSTALL"); quit(1); return
	var tree := "type_npc_seraphim"
	var operand_op := -1
	for arg in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if arg.begins_with("--tree="):
			tree = arg.trim_prefix("--tree=")
		elif arg.begins_with("--operands="):
			var opcode := arg.trim_prefix("--operands=")
			if not opcode.is_valid_int() or opcode.to_int() < 0 or opcode.to_int() > 65535:
				print("census\tINVALID_OPERAND_OPCODE"); quit(1); return
			operand_op = opcode.to_int()
	var dir := install.path_join("bin").path_join(tree)
	if not DirAccess.dir_exists_absolute(dir):
		print("census\tNO_TREE\t%s" % tree); quit(1); return
	var vec: Sacred.Vectoren = Sacred.Vectoren.new(dir)
	if not vec.found:
		print("census\tVECTOREN_UNREADABLE\t%s" % tree); quit(1); return
	var code: PackedByteArray = FileAccess.get_file_as_bytes(dir.path_join("funkcode.bin"))
	if code.is_empty():
		print("census\tFUNKCODE_UNREADABLE\t%s" % tree); quit(1); return
	var vm: ScriptVM = ScriptVM.new()

	print("census\ttree=%s\tquests=%d\tprocs=%d\tcode_bytes=%d"
		% [tree, vec.quests, vec.procs, code.size()])

	# --- quest hooks -------------------------------------------------------
	var hook_ops: Dictionary = {}
	var hook_records := 0
	var hook_procs := 0
	var hook_empty := 0
	for qid in vec.quest_ids():
		for h in Sacred.Vectoren.HOOKS:
			var hook: Dictionary = vec.hook(qid, h)
			if hook.is_empty() or int(hook["length"]) == 0:
				hook_empty += 1
				continue
			hook_procs += 1
			for op in vm.opcodes(code, int(hook["offset"]), int(hook["length"])):
				hook_ops[op] = int(hook_ops.get(op, 0)) + 1
				hook_records += 1
	print("census\thooks=%d\tempty=%d\trecords=%d" % [hook_procs, hook_empty, hook_records])

	# --- every section-1 procedure (Sector*/Region*/quest hooks alike) -----
	var proc_ops: Dictionary = {}
	var proc_records := 0
	var proc_seen := 0
	var proc_empty := 0
	var proc_invalid := 0
	var proc_duplicate := 0
	var unique_spans: Dictionary = {}
	var unique_ops: Dictionary = {}
	var unique_records := 0
	var shapes: Dictionary[String, int] = {}
	var operand_failed := 0
	for index in vec.procs:
		var proc: Dictionary = vec.proc_at(index)
		if proc.is_empty():
			continue
		var offset := int(proc.get("offset", 0))
		var length := int(proc.get("length", 0))
		if length == 0:
			proc_empty += 1
			continue
		if length < 0 or offset < 0 or offset + length > code.size():
			proc_invalid += 1
			continue
		proc_seen += 1
		var span := "%d:%d" % [offset, length]
		var duplicate: bool = unique_spans.has(span)
		if duplicate:
			proc_duplicate += 1
		else:
			unique_spans[span] = true
		for op in vm.opcodes(code, offset, length):
			proc_ops[op] = int(proc_ops.get(op, 0)) + 1
			proc_records += 1
			if not duplicate:
				unique_ops[op] = int(unique_ops.get(op, 0)) + 1
				unique_records += 1
		if operand_op >= 0 and not duplicate:
			var decoded := vm.decode(code, offset, length)
			if decoded.is_empty():
				operand_failed += 1
				continue
			for row: Dictionary in decoded:
				if int(row["op"]) != operand_op:
					continue
				var parts := PackedStringArray()
				for arg: Array in row["args"]:
					parts.append("%d:%s" % [arg[0], type_string(typeof(arg[1]))])
				var shape := ",".join(parts)
				shapes[shape] = shapes.get(shape, 0) + 1
	print("census\tprocs_walked=%d\tempty_spans=%d\tinvalid_spans=%d\tduplicate_spans=%d\tunique_spans=%d\trecords=%d"
		% [proc_seen, proc_empty, proc_invalid, proc_duplicate, unique_spans.size(), proc_records])
	_report("unique_spans", unique_ops, unique_records)

	_report("hooks", hook_ops, hook_records)
	_report("procs", proc_ops, proc_records)
	if operand_op >= 0:
		print("census\toperand_opcode=%d\tundecoded_spans=%d\tshapes=%s"
			% [operand_op, operand_failed, JSON.stringify(shapes)])
	quit(0 if operand_failed == 0 else 1)


## Histogram, then the refusal queue: opcodes used but absent from IMPLEMENTED,
## most-used first, because that is the order the work is worth doing in.
func _report(scope: String, ops: Dictionary, records: int) -> void:
	var keys: Array = ops.keys()
	keys.sort()
	var implemented := 0
	var missing := 0
	var missing_hits := 0
	var line := ""
	for op: int in keys:
		var hits := int(ops[op])
		var known: bool = ScriptVM.IMPLEMENTED.has(op)
		if known:
			implemented += hits
		else:
			missing += 1
			missing_hits += hits
		line += "%d:%d%s " % [op, hits, "" if known else "*"]
	print("census\t%s_distinct=%d\timplemented_hits=%d\tmissing_ops=%d\tmissing_hits=%d"
		% [scope, keys.size(), implemented, missing, missing_hits])
	print("census\t%s_histogram\t%s" % [scope, line.strip_edges()])

	var queue: Array = []
	for op: int in keys:
		if not ScriptVM.IMPLEMENTED.has(op):
			queue.append([int(ops[op]), op])
	queue.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var head := ""
	for entry: Array in queue.slice(0, 24):
		head += "%d:%d " % [entry[1], entry[0]]
	var shown := head.strip_edges()
	print("census\t%s_refusal_queue\t%s" % [scope, shown if shown != "" else "(none)"])
	if records > 0:
		print("census\t%s_coverage_pct=%.1f" % [scope, 100.0 * implemented / records])
