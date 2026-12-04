extends RefCounted
## The portable machine owns registers only. Its caller stages effects and
## commits them only if the entire executed path is admitted.

static func run(body: Dictionary, dispatch: Callable, suspended: Dictionary = {}, answer: int = 0) -> Dictionary:
	if not body["ok"]: return body
	var instructions: Array = body["instructions"]
	var limit: int = body["word_count"]
	var locations := {limit: instructions.size()}
	for i in instructions.size(): locations[instructions[i]["word"]] = i
	var registers := PackedInt32Array()
	registers.resize(16)
	var register_arguments := 0
	var pc := 0
	if not suspended.is_empty():
		var word: Variant = suspended.get("word")
		var saved: Variant = suspended.get("registers")
		if not word is int or not locations.has(word) or not saved is PackedInt32Array or saved.size() != 16 or answer <= 0:
			return {"ok": false, "error": "invalid ACS continuation"}
		pc = locations[word]
		if pc == 0 or instructions[pc - 1].get("name") != "console_getInput":
			return {"ok": false, "error": "ACS continuation does not follow a dialogue wait"}
		registers = saved.duplicate()
		registers[0] = answer
	for step in instructions.size() * 8 + 1:
		if pc == instructions.size(): return {"ok": true}
		var instruction: Dictionary = instructions[pc]
		var op: int = instruction["opcode"]
		var args: Array = instruction["arguments"]
		pc += 1
		match op:
			0: return {"ok": true}
			1, 2: pass
			3: register_arguments = 0xffff
			4: registers[0] = int(registers[args[0]] == registers[args[1]])
			5: registers[0] = int(registers[args[0]] == args[1])
			6: register_arguments |= 1 << args[0]
			16, 17, 18:
				if op == 18 or (op == 17) == (registers[0] != 0): pc = locations[args[0]]
			32, 33:
				var lhs := registers[args[1]]
				var rhs: int = registers[args[2]] if args[0] == 0 else args[2]
				registers[0] = int((lhs | rhs if op == 32 else lhs & rhs) != 0)
			64: registers[args[0]] = registers[args[1]]
			65: registers[args[0]] = args[1]
			254:
				var choice: Dictionary = dispatch.call("randomRange", args)
				if not choice.get("ok", false) or not choice.get("r0") is int \
						or choice["r0"] < args[0] or choice["r0"] > args[1]:
					return _refuse(instruction, "unqualified original inclusive range")
				registers[0] = choice["r0"]
			255:
				if register_arguments != 0:
					args = args.duplicate()
					for i in args.size():
						# String pointers always resolve from the instruction, not a register.
						if args[i] is int and (register_arguments & (1 << i)) != 0: args[i] = registers[i]
				register_arguments = 0
				var reply: Dictionary = dispatch.call(instruction["name"], args)
				if not reply["ok"]:
					return _refuse(instruction, str(reply.get("error", instruction["name"])))
				if reply.get("wait", false):
					if instruction.get("name") != "console_getInput":
						return _refuse(instruction, "only native input may suspend an ACS function")
					return {"ok": true, "suspended": {"word": instructions[pc]["word"] if pc < instructions.size() else limit,
						"registers": registers}}
				if instruction["writes_r0"]:
					if not reply.get("r0") is int: return _refuse(instruction, "RPC did not supply a register value")
					registers[0] = reply["r0"]
			_: return _refuse(instruction, "unqualified opcode %d" % op)
	return {"ok": false, "error": "ACS execution exceeded its bounded instruction budget"}


static func _refuse(instruction: Dictionary, error: String) -> Dictionary:
	return {"ok": false, "error": "ACS word %d: %s" % [instruction["word"], error]}
