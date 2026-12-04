extends RefCounted
## Engine-only interpreter of installed dialogue definitions/procedures.
## LGP dispatcher sub_826AEF2, definition lookup sub_825D466, NPCstate
## sub_8294750/sub_824F354, button sub_82A8AE6 and quest lifecycle
## sub_825E2F2/sub_825FFE2. No inferred dialogue labels or callback success.
const VM := preload("res://world/script.gd")
const Vectoren := preload("res://formats/vectoren.gd")
const Pak := preload("res://formats/pak.gd")

var _host: WeakRef
var host: RefCounted:
	get:
		return _host.get_ref()
var resources: RefCounted
var table: RefCounted
var code := PackedByteArray()
var vm := VM.new()
## Index zero is the native empty sentinel; definitions are 80-byte records.
var definitions: Array[Dictionary] = []
var texts: Array[Dictionary] = []
var choices: Array[Dictionary] = []
var last_error := ""
var active_handle := ""
var revision := 0
var _checking: Dictionary[int, bool] = {}
var _depth := 0
var owner_id := 0
var active_definition := ""
## Execution contexts are stack-local, never the most recent StartQuest.
var current_quest := -1
var current_definition := ""
var _admission_modes: Array[int] = []

func begin_validation() -> void:
	_admission_modes.append(host.script_mode if _admission_modes.is_empty() else _admission_modes[-1])

func end_validation() -> void:
	_admission_modes.pop_back()

func _init(dir: String, cast: RefCounted, res: RefCounted) -> void:
	_host = weakref(cast)
	resources = res
	table = Vectoren.new(dir)
	code = FileAccess.get_file_as_bytes(Pak.resolve(dir.path_join("funkcode.bin")))
	host.dialogue = self

## Bootstrap variables are initialized in the VERIFIED native branch order.
## Placement remains the existing Startcode reader's job, not full execution of
## every bootstrap effect (notably movie/map initialization).
func bootstrap(start) -> bool:
	last_error = ""
	var records := vm.decode(start.code, 0, start.code.size())
	if records.is_empty():
		return _fail("unreadable StartCode")
	var selected := vm.reachable(records, host.named_variables(), host)
	if not selected.get("ok", false):
		return _fail(str(selected.get("error", "StartCode condition refused")))
	for record: Dictionary in selected["records"]:
		var op := int(record["op"])
		var args: Array = record["args"]
		if op == VM.OP_DIALOG_DEF:
			if not append_definition(start.code.slice(int(record["offset"]) + 4, int(record["offset"]) + int(record["length"]))):
				return false
		elif op in [65, VM.OP_SET_VAR, VM.OP_SET_VAR_BIT]:
			if args.size() != 2 or int(args[0][0]) != 1 or int(args[1][0]) != 11:
				return _fail("unsupported bootstrap variable operand")
			if op == VM.OP_SET_VAR_BIT:
				host.set_var(str(args[0][1]), int(args[1][1]))
			else:
				host.set_script_var(str(args[0][1]), int(args[1][1]))
	if not host.import_bootstrap(start):
		return false
	# Execute only recovered startup requests after definition/position import.
	# Unsupported startup media/world initialization is not a whole-VM run.
	for record: Dictionary in selected["records"]:
		if int(record["op"]) in [VM.OP_DIALOG, VM.OP_GAME_ACTIVE]:
			if not validate_record(record) or not vm._apply(record, host):
				return false
	if not table.has_quest(host.active_main_quest):
		host.active_main_quest = -1
	return true

func append_definition(body: PackedByteArray) -> bool:
	if body.size() != 80:
		return _fail("dialogue definition must be 80 bytes")
	var proc := body.decode_s32(68)
	if proc < 0 or table.proc_at(proc).is_empty():
		return _fail("dialogue procedure index %d is absent" % proc)
	if definitions.is_empty():
		definitions.append({"id": 0, "name": "", "procedure": 0, "state": 0, "actor_id": 0})
	definitions.append({"id": body.decode_s32(0), "name": body.slice(4, 68).get_string_from_ascii(),
		"procedure": proc, "state": body.decode_s32(72), "actor_id": 0})
	return true

func definition_index(name: String) -> int:
	for i in definitions.size():
		if str(definitions[i]["name"]).nocasecmp_to(name) == 0:
			return i
	return -1

func definition_id(id: int) -> int:
	if id == 0:
		return 0
	for i in definitions.size():
		if int(definitions[i]["id"]) == id:
			return i
	return -1

## Native -2 preserves, other nonpositive values clear. Clearing removes the
## previous definition's actor back-reference, not just a visible label.
func bind_dialogue(handle: String, index: int) -> bool:
	var entry: Dictionary = host.entry(handle)
	if entry.is_empty():
		return _fail("NPCstate handle %s does not exist" % handle)
	if index == -2:
		return true
	if index >= definitions.size():
		return _fail("NPCstate dialogue index %d is absent" % index)
	var previous := int(entry.get("dialogue", 0))
	if previous > 0 and previous < definitions.size():
		definitions[previous]["actor_id"] = 0
	index = maxi(0, index)
	entry["dialogue"] = index
	entry["dialogue_enabled"] = index > 0
	entry["object_flags"] = (int(entry.get("object_flags", 0)) | 0x80000) if index > 0 else (int(entry.get("object_flags", 0)) & ~0x80000)
	if index > 0:
		definitions[index]["actor_id"] = int(entry.get("actor_id", 0))
	return true

func set_definition_state(name: String, value: int) -> bool:
	var index := definition_index(name)
	if index < 0:
		return _fail("SetDialogState definition %s absent" % name)
	definitions[index]["state"] = value
	return true

func open(handle: String) -> Dictionary:
	last_error = ""
	var entry: Dictionary = host.entry(handle)
	if entry.is_empty() or entry.get("deleted", false):
		_fail("dialogue NPC %s does not exist" % handle)
		return result()
	var index := int(entry.get("dialogue", 0))
	if index <= 0 or index >= definitions.size():
		_fail("NPC %s has no bound dialogue" % handle)
		return result()
	if not _owner_is_live(int(entry["actor_id"])):
		_fail("NPC %s has no live presentation owner" % handle)
		return result()
	return _open_index(index, int(entry["actor_id"]), str(entry["handle"]))

func open_definition(name: String, actor_id: int) -> Dictionary:
	last_error = ""
	var index := definition_index(name)
	if index <= 0 or host.session == null or actor_id != host.session.player_id \
			or host.session.registry.get_actor(actor_id) == null:
		_fail("self dialogue requires its installed definition and active hero")
		return result()
	return _open_index(index, actor_id, "")

func _definition_procedure(index: int) -> Dictionary:
	var name := str(definitions[index]["name"])
	var procedure: Dictionary = table.procedure("Dialog:" + name)
	if procedure.is_empty():
		procedure = table.procedure(name)
	return table.proc_at(int(definitions[index]["procedure"])) if procedure.is_empty() else procedure

func _open_index(index: int, actor_id: int, handle: String) -> Dictionary:
	var previous := current_definition
	current_definition = str(definitions[index]["name"])
	var procedure := _definition_procedure(index)
	var admitted := _preflight(procedure)
	current_definition = previous
	if not admitted:
		return result()
	revision += 1
	texts.clear()
	choices.clear()
	active_handle = handle
	owner_id = actor_id
	active_definition = str(definitions[index]["name"])
	current_definition = active_definition
	_run(procedure)
	if handle.is_empty() and host.hero_definition == active_definition:
		host.hero_definition = "" # Producer clears actor dialogue, not definition actor back-reference.
	current_definition = previous
	return result()

func choose(index: int, expected_revision: int) -> Dictionary:
	last_error = ""
	if expected_revision != revision or active_definition.is_empty() or index < 0 or index >= choices.size():
		_fail("stale or absent dialogue choice")
		return result()
	if not _owner_is_live(owner_id):
		_fail("dialogue presentation owner has retired")
		return result()
	var target := str(choices[index]["procedure"])
	# A button calls precisely the installed named procedure; no synthetic
	# acceptance branch and no re-running the NPC's opening procedure.
	var procedure: Dictionary = table.procedure(target)
	var previous := current_definition
	current_definition = active_definition
	if not _preflight(procedure):
		current_definition = previous
		return result()
	revision += 1
	texts.clear()
	choices.clear()
	var executed := _run(procedure)
	current_definition = previous
	if not executed:
		return result()
	if choices.is_empty() and texts.is_empty():
		active_handle = ""
		active_definition = ""
	return result()

func _owner_is_live(actor_id: int) -> bool:
	if host.session == null or host.session.registry == null:
		return false
	var actor: ActorState = host.session.registry.get_actor(actor_id)
	return actor != null and actor.hp > 0 and (actor.flags & ActorState.FLAG_ALIVE) != 0

func close() -> void:
	revision += 1
	active_handle = ""
	active_definition = ""
	owner_id = 0
	texts.clear()
	choices.clear()

func result() -> Dictionary:
	var entry: Dictionary = host.entry(active_handle) if not active_handle.is_empty() else {}
	var index := definition_index(active_definition)
	var portrait := int(definitions[index]["state"]) if active_handle.is_empty() and index > 0 else -1
	if portrait > 0:
		portrait += 1 # definition state uses the same native zero-based gfx namespace
	if not entry.is_empty() and int(entry.get("creature", 0)) == 679:
		# Native gfx835 is zero-based; UiElements catalogs the sheet records from1.
		portrait = 835 + 1
	return {"ok": last_error.is_empty(), "error": last_error, "handle": active_handle,
		"texts": texts.duplicate(true), "choices": choices.duplicate(true), "revision": revision,
		"owner_id": owner_id, "definition": active_definition,
		"speaker_key": str(entry.get("handle", "")), "portrait_element_id": portrait}

func append_text(args: Array) -> bool:
	if args.size() != 1 or int(args[0][0]) != 0x1e:
		return _fail("unsupported executed text operand")
	var key := str(args[0][1])
	var text := _resolve(key)
	if text.is_empty():
		return _fail("installed dialogue prose %s unresolved" % key)
	# Native tag 1e clears the previous resource list before this line, unless
	# the append modifier is set. Unsupported modifier shapes are refused.
	texts.clear()
	texts.append({"key": key, "text": text})
	return true

func append_button(args: Array) -> bool:
	if args.size() != 2 or int(args[0][0]) != 1 or int(args[1][0]) != 1:
		return _fail("unsupported executed SetButton operand")
	if choices.size() >= 5:
		return true # native bounded caption slots, not an unsupported-op skip
	var key := str(args[0][1])
	var target := str(args[1][1])
	var text := _resolve(key)
	if text.is_empty() or table.procedure(target).is_empty():
		return _fail("SetButton caption or procedure absent: %s -> %s" % [key, target])
	choices.append({"key": key, "text": text, "procedure": target})
	return true

func _resolve(key: String) -> String:
	if resources == null:
		return ""
	if key.to_lower().begins_with("res:"):
		var payload := key.substr(4).strip_edges()
		return resources.by_id(payload.to_int()) if payload.is_valid_int() else resources.by_name(payload)
	return resources.by_name(key)

## StartQuest validates/runs Trigger, then OnEnter once. EndQuest runs OnExit
## only for a running quest; native completion is NOT a write to variable 03.
func start_quest(quest: int) -> bool:
	if host.is_running(quest) or host.is_done(quest):
		return true
	if not _validate_quest(quest, true):
		return false
	var trigger: Dictionary = table.hook(quest, Vectoren.H_TRIGGER)
	if not trigger.is_empty() and not _run(trigger):
		return false
	host.mark_entered(quest)
	var enter: Dictionary = table.hook(quest, Vectoren.H_ON_ENTER)
	return _run(enter) if not enter.is_empty() else true

func end_quest(quest: int) -> bool:
	if not host.is_running(quest):
		return true
	if not _validate_quest(quest, false):
		return false
	var exit: Dictionary = table.hook(quest, Vectoren.H_ON_EXIT)
	if not exit.is_empty() and not _run(exit):
		return false
	host.mark_finished(quest)
	return true

func _validate_quest(quest: int, starting: bool) -> bool:
	if not table.has_quest(quest):
		return _fail("quest %d absent" % quest)
	if _checking.has(quest):
		return _fail("recursive quest callback %d" % quest)
	_checking[quest] = true
	var ok := true
	var hooks: Array = [Vectoren.H_TRIGGER, Vectoren.H_ON_ENTER] if starting else [Vectoren.H_ON_EXIT]
	for hook in hooks:
		var procedure: Dictionary = table.hook(quest, hook)
		if not procedure.is_empty() and not _preflight(procedure):
			ok = false
			break
	_checking.erase(quest)
	return ok

func _preflight(procedure: Dictionary) -> bool:
	if procedure.is_empty():
		return _fail("procedure absent")
	var length := int(procedure["length"])
	if length == 0:
		return true
	var records := vm.decode(code, int(procedure["offset"]), length)
	if records.is_empty():
		return _fail("procedure %s malformed" % procedure["name"])
	var previous_quest := current_quest
	current_quest = int(table.procedure(str(procedure["name"])).get("quest", current_quest))
	var selected := vm.reachable(records, host.named_variables(), host)
	if not selected.get("ok", false):
		current_quest = previous_quest
		return _fail("%s: %s" % [procedure["name"], selected.get("error", "condition refused")])
	var admitted := true
	host.begin_script_validation()
	for record: Dictionary in selected["records"]:
		var op := int(record["op"])
		if not VM.IMPLEMENTED.has(op):
			admitted = _fail("%s executes unsupported opcode %d" % [procedure["name"], op])
			break
		if not validate_record(record):
			if last_error.is_empty():
				_fail("%s refuses operand for opcode %d" % [procedure["name"], op])
			admitted = false
			break
	current_quest = previous_quest
	host.end_script_validation()
	return admitted

func _run(procedure: Dictionary) -> bool:
	if _depth >= 32:
		return _fail("procedure recursion limit")
	if not _preflight(procedure):
		return false
	_depth += 1
	var previous_quest := current_quest
	current_quest = int(table.procedure(str(procedure["name"])).get("quest", current_quest))
	var ok := vm.run(code, int(procedure["offset"]), int(procedure["length"]), host)
	_depth -= 1
	current_quest = previous_quest
	if not ok and last_error.is_empty():
		_fail("%s refused executed opcode %d" % [procedure["name"], vm.refused_op])
	return ok

func validate_record(record: Dictionary) -> bool:
	var op := int(record["op"])
	var args: Array = record["args"]
	match op:
		VM.OP_INC_VAR:
			return host.validate_inc_script_var(args)
		VM.OP_NOP: return true
		VM.OP_DIALOG_DEF:
			var body: PackedByteArray = record["definition"]
			if body.size() == 80 and not table.proc_at(body.decode_s32(68)).is_empty():
				return true
		VM.OP_END_QUEST:
			if args.is_empty() and table.has_quest(current_quest):
				return _validate_quest(current_quest, false)
			# Native numeric operands resolve explicit quests; only absence
			# uses the current procedure association (LGP 08298D44, ENG/RUS).
			if args.size() == 1 and int(args[0][0]) == 11 and table.has_quest(int(args[0][1])):
				var quest := int(args[0][1])
				return _validate_quest(quest, false) if host.is_running(quest) else true
		VM.OP_START_QUEST:
			if args.size() == 1 and int(args[0][0]) == 11:
				var quest := int(args[0][1])
				if host.is_running(quest) or host.is_done(quest):
					return true
				return _validate_quest(quest, true)
		VM.OP_ACTIVATE_QUEST:
			return args.size() == 1 and int(args[0][0]) == 11 and table.has_quest(int(args[0][1]))
		VM.OP_GOLD:
			if args.size() == 2 and int(args[0][0]) == 1 and int(args[1][0]) == 11 and str(args[0][1]).nocasecmp_to("hero") == 0 and host.session != null:
				return true
		VM.OP_DELETE_NPC:
			if args.size() == 1 and int(args[0][0]) == 1 and host.validate_delete_npc(str(args[0][1])):
				return true
		VM.OP_COMPASS_POS:
			if args.size() in [2, 3] and args.all(func(arg: Array) -> bool: return int(arg[0]) == 11) and table.has_quest(int(args[2][1]) if args.size() == 3 else current_quest):
				return true
		VM.OP_DIALOG_STATE:
			if args.size() == 1 and int(args[0][0]) == 11 and definition_index(current_definition) > 0:
				return true
			if args.size() == 2 and int(args[0][0]) == 1 and int(args[1][0]) == 11 and definition_index(str(args[0][1])) >= 0:
				return true
		VM.OP_SOUND:
			if args.size() == 1 and int(args[0][0]) == 1:
				return true
		VM.OP_DIALOG:
			if args.size() == 1 and int(args[0][0]) == 1 and definition_index(str(args[0][1])) > 0:
				return true
		VM.OP_RESET_VAR_BIT:
			if args.size() == 2 and int(args[0][0]) == 1 and int(args[1][0]) == 11 and host.named_variable(str(args[0][1])).get("found", false) and str(args[0][1]).nocasecmp_to("HeroQBit") != 0:
				return true
		VM.OP_DELETE_TRIGGER:
			return host.validate_delete_base_trigger(args)
		VM.OP_CREATE_TRIGGER:
			return host.validate_create_trigger(args)
		VM.OP_TRIGGER_PATCH:
			return host.validate_trigger_patch(args)
		VM.OP_TELEPORT:
			return host.validate_teleport(args) and ((host.script_mode if _admission_modes.is_empty() else _admission_modes[-1]) & 1) != 0
		VM.OP_ATTACK:
			return ((host.script_mode if _admission_modes.is_empty() else _admission_modes[-1]) & 1) == 0 \
				and host.validate_positioned_attack(record)
		VM.OP_ANIM_MODE, VM.OP_ANIM_MODE_INTERRUPT:
			if args.is_empty() and host.session != null:
				if not _admission_modes.is_empty():
					_admission_modes[-1] |= 3 if record["op"] == VM.OP_ANIM_MODE_INTERRUPT else 1
				return true
		VM.OP_ACTOR_WAIT, VM.OP_ACTOR_ANIMATION:
			var mode: int = host.script_mode if _admission_modes.is_empty() else _admission_modes[-1]
			return (mode & 1) != 0 and (host.queue_actor_wait(args, false) if record["op"] == VM.OP_ACTOR_WAIT \
				else host.queue_actor_animation(args, false))
		VM.OP_PLAY_MODE:
			if host.session != null and (args.is_empty() or args.size() == 1 and int(args[0][0]) == 1 and not host.entry(str(args[0][1])).is_empty()):
				if not _admission_modes.is_empty() and (args.is_empty() or (_admission_modes[-1] & 1) == 0):
					_admission_modes[-1] &= ~3
				return true
		VM.OP_GAME_ACTIVE:
			if host.session != null and (args.is_empty() or args.size() == 1 and int(args[0][0]) == 11):
				return true
		VM.OP_INFO_PLAYER:
			if host.session != null and args.size() == 1 and int(args[0][0]) == 11 and int(args[0][1]) in [7, 100]:
				return true
			if host.session != null and args.size() == 2 and int(args[0][0]) == 11 and int(args[0][1]) in [0, 1] and int(args[1][0]) == 1 and not _resolve(str(args[1][1])).is_empty():
				return true
		VM.OP_TEXT:
			if args.size() == 1 and int(args[0][0]) == 0x1e and not _resolve(str(args[0][1])).is_empty():
				return true
		VM.OP_BUTTON:
			if args.size() == 2 and int(args[0][0]) == 1 and int(args[1][0]) == 1 and not _resolve(str(args[0][1])).is_empty() and not table.procedure(str(args[1][1])).is_empty():
				return true
		VM.OP_SET_NPC_STATE:
			if args.size() == 2 and int(args[0][0]) == 1 and int(args[1][0]) in [9, 10] and not host.entry(str(args[0][1])).is_empty():
				return true
		VM.OP_CREATE_NPC:
			var has_handle := false
			var has_body := false
			for arg in args:
				if int(arg[0]) == 1: has_handle = true
				if int(arg[0]) == 2: has_body = true
				if int(arg[0]) == 9 and definition_index(str(arg[1])) < 0:
					return _fail("CreateNPC dialogue %s absent" % arg[1])
			if has_handle and has_body: return true
		_:
			# Existing verified core handlers retain their convention.
			return true
	return _fail("unsupported executed operand for opcode %d" % op)

## Composite9 retains consumed presentation identities beside fragment3 state.
## Restore rebuilds prose from owned resource keys; it never re-executes the
## opening procedure, rewards or pause effects.
func snapshot() -> Dictionary:
	var states: Array = []
	for definition in definitions:
		states.append({"id": int(definition["id"]), "name": str(definition["name"]),
			"procedure": int(definition["procedure"]), "state": int(definition["state"]),
			"actor_id": int(definition["actor_id"])})
	var targets := {}
	for quest in host.quest_targets:
		var target: Dictionary = host.quest_targets[quest]
		var cell: Vector2i = target["cell"]
		targets[str(quest)] = {"cell": [cell.x, cell.y], "radius": int(target["radius"])}
		if target.has("handle"): targets[str(quest)]["handle"] = str(target["handle"])
	var bindings := {}
	for entry: Dictionary in host.cast:
		bindings[str(entry["handle"])] = {
			"actor_id": int(entry.get("actor_id", 0)),
			"dialogue": int(entry.get("dialogue", 0)),
			"main": int(entry.get("main", 0)), "off": int(entry.get("off", 0)),
			"deleted": bool(entry.get("deleted", false)),
			"bootstrap": bool(entry.get("bootstrap", false)),
			"layer": int(entry.get("layer", 0))}
	return {"definitions": states, "completed": host.completed.keys(), "quest_targets": targets,
		"cast_bindings": bindings, "script_vars": host.script_vars.duplicate(),
		"book": host.lines.duplicate(true), "autosaves": host.autosaves,
		"quest_info": host.last_quest_info, "source_state": _source_snapshot(),
		"compass_selection":[host.active_main_quest,host.active_side_quest],
		"presentation": _presentation_snapshot()}

func _presentation_snapshot() -> Dictionary:
	if active_definition.is_empty() or (texts.is_empty() and choices.is_empty()):
		return {}
	var keys: Array[String] = []
	for text: Dictionary in texts:
		keys.append(str(text["key"]))
	var callbacks: Array[Dictionary] = []
	for choice: Dictionary in choices:
		callbacks.append({"key": str(choice["key"]), "procedure": str(choice["procedure"])})
	return {"definition": active_definition, "handle": active_handle,
		"owner_id": owner_id, "texts": keys, "choices": callbacks}

func _source_snapshot() -> Dictionary:
	var commands: Array = []
	for command: Dictionary in host.source_commands:
		var saved := command.duplicate()
		if command.has("cell"):
			var cell: Vector2i = command["cell"]
			saved["cell"] = [cell.x, cell.y]
		commands.append(saved)
	var triggers: Array = []
	for record: Dictionary in host.base_triggers:
		triggers.append(int(record["id"]))
	return {"mode": host.script_mode, "hero_definition": host.hero_definition,
		"commands": commands, "base_triggers": triggers, "base_trigger_count": host.base_trigger_catalog.size(),
		"effects": host.effects.duplicate(true)}

func _validate_source(state: Variant, bindings: Dictionary) -> String:
	if not state is Dictionary or state.size() != 6 or not _integer(state.get("mode")) \
			or int(state["mode"]) < 0 or int(state["mode"]) > 3 \
			or not state.get("hero_definition") is String or not state.get("commands") is Array \
			or not state.get("base_triggers") is Array or not state.get("effects") is Array:
		return "missing or malformed source script state"
	if not _integer(state.get("base_trigger_count")) or int(state["base_trigger_count"]) != host.base_trigger_catalog.size():
		return "source base trigger declaration identity differs"
	if not state["hero_definition"].is_empty() and definition_index(state["hero_definition"]) <= 0:
		return "saved hero definition is absent"
	var seen := {}
	for id: Variant in state["base_triggers"]:
		if not _integer(id) or int(id) < 0 or int(id) >= host.base_trigger_catalog.size() or seen.has(int(id)):
			return "invalid surviving source base trigger"
		seen[int(id)] = true
	for command: Variant in state["commands"]:
		if not command is Dictionary or not command.get("handle") is String or not _integer(command.get("kind")):
			return "malformed source actor task"
		var binding: Dictionary = {}
		for handle: String in bindings:
			if handle.nocasecmp_to(command["handle"]) == 0:
				binding = bindings[handle]
		if binding.is_empty() or binding.get("deleted", true):
			return "source actor task has no live cast identity"
		var kind := int(command["kind"])
		if kind == 2:
			if command.size() != 3 or not command.get("target") is String or not bindings.has(command["target"]):
				return "invalid saved actor-idle barrier"
			continue
		if kind == 3:
			if command.size() != 4 or not SaveState._integer(command.get("motion"), 1, 254) \
					or not command.get("started") is bool:
				return "invalid saved actor animation task"
			continue
		if kind == 5:
			if command.size() != 2: return "malformed task-mode terminator"
		elif kind in [1, 9]:
			if command.size() != (7 if kind == 1 else 4) or not SaveState._pair(command.get("cell")):
				return "malformed source destination task"
			for coordinate: Variant in command["cell"]:
				if int(coordinate) <= 0 or int(coordinate) >= 6400:
					return "source task coordinate outside supported world"
			if not _integer(command.get("layer")) or int(command["layer"]) < (-1 if kind == 1 else 0) or int(command["layer"]) > 15:
				return "invalid source destination layer"
			if kind == 1:
				if not command.has("origin") or not command.get("started") is bool or not SaveState._integer(command.get("attempts"), 0, 5):
					return "missing source Goto phase/counter"
				var origin: Variant = command.get("origin")
				if origin != null:
					if not origin is Array or origin.size() != 3 \
							or not SaveState._integer(origin[0], -2147483648, 2147483647) \
							or not SaveState._integer(origin[1], -2147483648, 2147483647) \
							or not SaveState._integer(origin[2], 0, 15):
						return "invalid source Goto retry origin"
				if not command["started"] and (int(command["attempts"]) != 0 or origin != null) \
						or int(command["attempts"]) > 0 and origin == null \
						or command["started"] and int(command["layer"]) == -1:
					return "inconsistent source Goto lifecycle"
		else:
			return "unsupported saved actor FIFO task"
	for effect: Variant in state["effects"]:
		if not _validate_effect(effect):
			return "unsupported or malformed pending source effect"
	return ""

func _validate_effect(effect: Variant) -> bool:
	if not effect is Dictionary or not effect.get("kind") is String:
		return false
	for value: Variant in effect.values():
		if not value is String and not _integer(value):
			return false
	match effect["kind"]:
		"PlaySound":
			return effect.size() == 2 and effect.get("name") is String and host.sound_supported(effect["name"])
		"ActorTaskMode":
			return effect.size() == 4 and effect.get("event") == 19 and effect.get("subtype") == 3 and int(effect.get("value", -1)) in [0, 1]
		"InfoPlayer":
			match int(effect.get("mode", -1)):
				100: return effect.size() == 3 and effect.get("movie_mode") == 3
				7: return effect.size() == 6 and effect.get("event") == 19 and effect.get("subtype") == 4 and effect.get("value") == 0 and effect.get("parameter") == 0
				0, 1: return effect.size() == 10 and effect.get("resource_key") is String and not _resolve(effect["resource_key"]).is_empty() and effect.get("audio_event") == 9 and effect.get("audio_subtype") == 200 + int(effect["mode"]) and effect.get("audio_value") == 1 and effect.get("event") == 11 and effect.get("action") == 16 and effect.get("font") == 3 and effect.get("color") == 0
	return false

## JSON.parse_string represents its numbers as floats. Accept only exact,
## finite integral values that convert to int64 without overflow; strings,
## booleans, fractions and non-finite values are never coerced into state.
static func _integer(value: Variant) -> bool:
	if value is int:
		return true
	return value is float and is_finite(value) and value == floor(value) \
		and value >= -9223372036854775808.0 and value < 9223372036854775808.0

func validate_snapshot(fragment: Dictionary) -> String:
	var states: Variant = fragment.get("definitions")
	if not states is Array or states.size() != definitions.size():
		return "dialogue definition table differs"
	for i in definitions.size():
		var state: Variant = states[i]
		if not state is Dictionary or state.get("name") != definitions[i]["name"] or not _integer(state.get("procedure")) or not _integer(state.get("id")) or int(state["procedure"]) != int(definitions[i]["procedure"]) or int(state["id"]) != int(definitions[i]["id"]):
			return "dialogue definition identity differs at %d" % i
		if not _integer(state.get("state")) or not _integer(state.get("actor_id")) or int(state["actor_id"]) < 0:
			return "invalid dialogue definition state at %d" % i
	if not fragment.get("completed") is Array or not fragment.get("quest_targets") is Dictionary:
		return "invalid dialogue quest state"
	for quest in fragment["completed"]:
		if not _integer(quest) or not table.has_quest(int(quest)):
			return "invalid completed dialogue quest"
	for quest in fragment["quest_targets"]:
		var target: Variant = fragment["quest_targets"][quest]
		if not str(quest).is_valid_int() or not table.has_quest(int(quest)) or not target is Dictionary:
			return "invalid dialogue compass quest"
		var cell: Variant = target.get("cell")
		if not cell is Array or cell.size() != 2 or not _integer(cell[0]) or not _integer(cell[1]) or not _integer(target.get("radius")):
			return "invalid dialogue compass target"
		if target.has("handle") and not target["handle"] is String: return "invalid compass object handle"
	var selection: Variant = fragment.get("compass_selection",[1,-1])
	if not selection is Array or selection.size() != 2 or not _integer(selection[0]) or not _integer(selection[1]):
		return "invalid compass quest selection"
	for quest: Variant in selection:
		if int(quest) != -1 and not table.has_quest(int(quest)): return "unknown selected compass quest"
	if not fragment.get("cast_bindings") is Dictionary or not fragment.get("script_vars") is Dictionary or not fragment.get("book") is Array:
		return "invalid dialogue host state"
	if not _integer(fragment.get("autosaves")) or int(fragment["autosaves"]) < 0 or not _integer(fragment.get("quest_info")):
		return "invalid dialogue book effects"
	var handles := {}
	for handle in fragment["cast_bindings"]:
		if not handle is String or handles.has(handle.to_lower()):
			return "invalid duplicate dialogue handle"
		handles[handle.to_lower()] = true
		var binding: Variant = fragment["cast_bindings"][handle]
		if not binding is Dictionary:
			return "invalid dialogue cast binding"
		for field in ["actor_id", "dialogue", "main", "off", "layer"]:
			if not _integer(binding.get(field)):
				return "invalid dialogue cast %s" % field
		if int(binding["actor_id"]) < 0 or int(binding["dialogue"]) < 0 or int(binding["dialogue"]) >= states.size():
			return "invalid dialogue cast reference"
		if not binding.get("deleted") is bool or not binding.get("bootstrap") is bool:
			return "invalid dialogue cast lifecycle"
	for key in fragment["script_vars"]:
		if not key is String or not _integer(fragment["script_vars"][key]):
			return "invalid named script variable"
	for line in fragment["book"]:
		if not line is Dictionary or not _integer(line.get("quest")) or not _integer(line.get("kind")) or not line.get("key") is String or not line.get("text") is String:
			return "invalid dialogue quest book line"
	var source_error := _validate_source(fragment.get("source_state"), fragment["cast_bindings"])
	if not source_error.is_empty():
		return source_error
	return _validate_presentation(fragment.get("presentation"))

func _validate_presentation(value: Variant) -> String:
	if not value is Dictionary:
		return "missing source presentation state"
	if value.is_empty():
		return ""
	if value.size() != 5 or not value.get("definition") is String \
			or definition_index(value["definition"]) <= 0 or not value.get("handle") is String \
			or not _integer(value.get("owner_id")) or int(value["owner_id"]) <= 0 \
			or not value.get("texts") is Array or not value.get("choices") is Array \
			or value["choices"].size() > 5 \
			or (value["texts"].is_empty() and value["choices"].is_empty()):
		return "invalid source presentation identity"
	for key: Variant in value["texts"]:
		if not key is String or _resolve(key).is_empty():
			return "unresolved saved presentation resource"
	for choice: Variant in value["choices"]:
		if not choice is Dictionary or choice.size() != 2 or not choice.get("key") is String \
				or not choice.get("procedure") is String or _resolve(choice["key"]).is_empty() \
				or table.procedure(choice["procedure"]).is_empty():
			return "invalid saved presentation callback"
	return ""

## Parent calls before ANY session mutation, using the incoming legacy cast/
## registry channels, not the currently running session's identities.
func validate_bindings(fragment: Dictionary, cast_records: Array, actor_ids: PackedInt64Array, hero_id: int = 0) -> String:
	var error := validate_snapshot(fragment)
	if not error.is_empty():
		return error
	if hero_id == 0 and host.session != null:
		hero_id = host.session.player_id
	var incoming := {}
	for entry: Dictionary in cast_records:
		incoming[str(entry["handle"]).to_lower()] = entry
	if incoming.size() != fragment["cast_bindings"].size():
		return "dialogue cast membership differs"
	for handle in fragment["cast_bindings"]:
		if not incoming.has(str(handle).to_lower()):
			return "dialogue handle missing from cast"
		var binding: Dictionary = fragment["cast_bindings"][handle]
		var actor := int(binding["actor_id"])
		var saved: Dictionary = incoming[str(handle).to_lower()]
		if saved.get("actor_id") != actor or saved.get("deleted") != binding["deleted"]:
			return "dialogue/cast actor lifecycle differs"
		if actor != 0 and not bool(binding["deleted"]) and not actor_ids.has(actor):
			return "dialogue actor missing from registry"
	var presentation: Dictionary = fragment["presentation"]
	if not presentation.is_empty():
		var actor := int(presentation["owner_id"])
		if not actor_ids.has(actor):
			return "saved presentation owner missing from registry"
		var handle: String = presentation["handle"]
		if handle.is_empty():
			if actor != hero_id:
				return "saved self presentation has a foreign owner"
		else:
			var binding: Dictionary = incoming.get(handle.to_lower(), {})
			if binding.is_empty() or binding.get("deleted", true) or binding.get("actor_id") != actor:
				return "saved presentation has no live NPC binding"
	# Multiple NPCs may share a definition. Native keeps ONLY its last actor
	# back-reference; do not demand a false one-to-one binding convention.
	for index in fragment["definitions"].size():
		var actor := int(fragment["definitions"][index]["actor_id"])
		if actor == 0:
			continue
		if actor == hero_id and actor_ids.has(actor):
			continue
		var bound := false
		for binding: Dictionary in fragment["cast_bindings"].values():
			if int(binding["dialogue"]) == index and int(binding["actor_id"]) == actor and not bool(binding["deleted"]):
				bound = true
				break
		if not bound:
			return "dialogue actor back-reference has no bound NPC"
	return ""

func restore(fragment: Dictionary) -> String:
	var ids: PackedInt64Array = host.session.registry.ids() if host.session != null else PackedInt64Array()
	var error := validate_bindings(fragment, host.cast, ids)
	if not error.is_empty():
		return error
	for handle in fragment["cast_bindings"]:
		if host.entry(str(handle)).is_empty():
			return "dialogue handle missing from restored cast"
	for i in definitions.size():
		definitions[i]["state"] = int(fragment["definitions"][i]["state"])
		definitions[i]["actor_id"] = int(fragment["definitions"][i]["actor_id"])
	host.completed.clear()
	for quest in fragment["completed"]:
		host.completed[int(quest)] = true
	host.quest_targets.clear()
	for quest in fragment["quest_targets"]:
		var target: Dictionary = fragment["quest_targets"][quest]
		host.quest_targets[int(quest)] = {"cell": Vector2i(int(target["cell"][0]), int(target["cell"][1])), "radius": int(target["radius"])}
		if target.has("handle"): host.quest_targets[int(quest)]["handle"] = str(target["handle"])
	var selection: Array = fragment.get("compass_selection",[1,-1])
	host.active_main_quest = int(selection[0])
	host.active_side_quest = int(selection[1])
	host.script_vars.clear()
	for key in fragment["script_vars"]:
		host.script_vars[str(key)] = int(fragment["script_vars"][key])
	for handle in fragment["cast_bindings"]:
		var entry: Dictionary = host.entry(str(handle))
		var binding: Dictionary = fragment["cast_bindings"][handle]
		for field in binding:
			entry[field] = int(binding[field]) if field in ["actor_id", "dialogue", "main", "off", "layer"] else binding[field]
		entry["dialogue_enabled"] = int(entry["dialogue"]) > 0
		entry["object_flags"] = 0x80000 if int(entry["dialogue"]) > 0 else 0
	host.lines.clear()
	for line: Dictionary in fragment["book"]:
		host.lines.append({"quest": int(line["quest"]), "kind": int(line["kind"]),
			"key": str(line["key"]), "text": str(line["text"])})
	host.autosaves = int(fragment["autosaves"])
	host.last_quest_info = int(fragment["quest_info"])
	host.effects.clear()
	var source: Dictionary = fragment["source_state"]
	for effect: Dictionary in source["effects"]:
		var restored := {}
		for field: String in effect:
			restored[field] = effect[field] if effect[field] is String else int(effect[field])
		host.effects.append(restored)
	host.script_mode = int(source["mode"])
	host.hero_definition = str(source["hero_definition"])
	host.base_triggers.clear()
	for id: Variant in source["base_triggers"]:
		host.base_triggers.append(host.base_trigger_catalog[int(id)].duplicate())
	host.source_commands.clear()
	for command: Dictionary in source["commands"]:
		var restored := {"handle": str(command["handle"]), "kind": int(command["kind"])}
		match restored["kind"]:
			2: restored["target"] = command["target"]
			3: restored["motion"] = int(command["motion"])
		if command.has("cell"):
			restored["cell"] = Vector2i(int(command["cell"][0]), int(command["cell"][1]))
		if command.has("started"): restored["started"] = bool(command["started"])
		if command.has("layer"): restored["layer"] = int(command["layer"])
		if command.has("attempts"):
			restored["attempts"] = int(command["attempts"])
			restored["origin"] = null if command["origin"] == null else [int(command["origin"][0]), int(command["origin"][1]), int(command["origin"][2])]
		host.source_commands.append(restored)
	close()
	last_error = ""
	var presentation: Dictionary = fragment["presentation"]
	if not presentation.is_empty():
		active_definition = str(presentation["definition"])
		active_handle = str(presentation["handle"])
		owner_id = int(presentation["owner_id"])
		for key: String in presentation["texts"]:
			texts.append({"key": key, "text": _resolve(key)})
		for choice: Dictionary in presentation["choices"]:
			choices.append({"key": str(choice["key"]), "text": _resolve(choice["key"]),
				"procedure": str(choice["procedure"])})
	return ""

func _fail(error: String) -> bool:
	last_error = error
	return false
