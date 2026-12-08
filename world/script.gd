class_name ScriptVM
extends RefCounted
## The funkcode.bin bytecode interpreter, for the opcodes it can honestly
## execute and no others.
##
## Framing is the same everywhere in this format: `u16 opcode; u16 length`
## counting those four bytes, then a tagged argument list (row 711, confirmed
## against the interpreter's own `movsx eax, WORD PTR [ebx+0x2]`). Opcode NAMES
## come from retail's own script-compiler keyword tables, 120 of 141 (row 938).
##
## Unsupported EXECUTED records are refused before applying the hook. Native
## IF/ELSEIF/ELSE traversal selects the reachable records first; an unsupported
## record inside a skipped branch is not an executed effect. Conditions are
## evaluated against a shadow of the named variables, including earlier writes.
##
## Nothing here touches the scene tree, a node, or a thread (R10.1): a hook is
## bytes in, effects on a HOST object out.

## Tag -> payload width, for the tags the implemented opcodes use. Same shape
## as Sacred.Startcode.WIDTH and the same refusal: an unlisted tag inside a
## record is a parse error, because a shifted cursor turns a quest id into
## plausible nonsense.
const STR := -1
## A VARIANT tag reads a u32 FIRST and decides its own shape from it: SENTINEL
## means a NUL-terminated string follows, anything else means that u32 was the
## first of three i32. Both forms occur on tag 0x04 inside ONE hook -- quest 1's
## CreateNPC names its NPC with the string form, and the NPC_Goto two records
## later gives that NPC a cell with the triple -- so a reader that picks one
## shape and keeps it decodes half the hook as plausible nonsense.
## Transcribed from analysis/tools/formats/startcode.py, which is the authority
## on this table; not re-derived here.
const VARIANT := -3
const STR2 := -4
const NUMSTR := -5
const END := -2
const SENTINEL := 0xfffffffe
## Payload width of a VARIANT tag when its u32 is NOT the sentinel.
##
## THE FULL ENGINE-DERIVED TAG TABLE (finding 1293): widths recovered by
## FOLLOWING CONTROL FLOW from the interpreter jump-table handlers at
## 0x086f3fbc to the shared epilogue -- derived from the interpreter, not
## fitted to the data. The decoder previously carried only the ten tags the
## eight implemented opcodes use, so it REFUSED real hooks containing any of
## the other ~140 (0x52/0x1f/0x0a hit on the first non-tutorial quests).
## Unlisted tags below 0xa2 are ZERO-WIDTH markers (the default handler is
## `inc [esi]; jmp epilogue`); 0xa2+ fails retail's bounds check and ends
## the record.
const VARIANT_FIXED := {0x04: 12, 0x0c: 12, 0x0d: 12, 0x3c: 12, 0x37: 1, 0x4b: 1, 0x71: 0}
const WIDTH := {
	0x00: END, 0x01: STR, 0x02: 4, 0x03: 2, 0x04: VARIANT, 0x05: STR,
	0x09: STR, 0x0a: 2, 0x0b: 4, 0x0c: VARIANT, 0x0d: VARIANT, 0x11: 4,
	0x15: 8, 0x16: STR, 0x17: END, 0x18: END, 0x19: 12, 0x1c: 4, 0x1d: 4,
	0x1e: STR, 0x1f: 4, 0x20: 12, 0x21: END, 0x22: END, 0x28: 1, 0x29: STR,
	0x2a: 12, 0x33: 8, 0x34: 8, 0x35: 12, 0x36: 4, 0x37: VARIANT, 0x38: 4,
	0x3a: STR2, 0x3b: 4, 0x3c: VARIANT, 0x3d: 16, 0x3e: STR, 0x40: STR,
	0x41: STR, 0x47: STR, 0x48: NUMSTR, 0x49: NUMSTR, 0x4a: NUMSTR,
	0x4b: VARIANT, 0x4d: 12, 0x52: STR, 0x53: 4, 0x54: 4, 0x55: 4, 0x56: 4,
	0x57: 4, 0x5d: NUMSTR, 0x5e: NUMSTR, 0x5f: 4, 0x60: STR, 0x63: STR,
	0x67: STR, 0x68: STR, 0x69: STR, 0x6a: STR, 0x6b: 2, 0x6c: 2,
	0x6d: NUMSTR, 0x6e: NUMSTR, 0x6f: STR, 0x71: VARIANT, 0x73: 4, 0x75: 4,
	0x76: END, 0x77: STR, 0x79: 8, 0x7a: NUMSTR, 0x7d: STR, 0x7e: 4,
	0x7f: 4, 0x81: STR, 0x82: STR, 0x83: STR, 0x84: 4, 0x86: 4, 0x87: 8,
	0x88: 8, 0x89: 8, 0x8b: 1, 0x8c: 4, 0x8f: STR, 0x90: 4, 0x92: STR,
	0x93: 2, 0x94: END, 0x95: STR, 0x9b: 2, 0x9c: 2, 0x9d: STR, 0x9f: 3,
}
const END_TAGS := {0x00: true}

const OP_CREATE_NPC := 1        ## CreateNPC(handle, creature, name, task, ?, art)
const OP_SET_NPC_STATE := 3
const OP_CREATE_OBJECT := 8
const OP_OBJECT_STATE := 2
const OP_QUEST_COMPASS := 64    ## QuestKompassObj(handle)
const OP_SET_VAR := 67          ## SetVar(name, value)
const OP_INC_VAR := 75          ## IncVar(name, amount)
const OP_DEC_VAR := 76          ## DecVar(name, amount)
const OP_NPC_GOTO := 72         ## NPC_Goto(handle, cell)
const OP_DEFINE_POSITION := 23
const OP_ADD_POOL_POSITION := 108
const OP_GET_POOL_POSITION := 109
const OP_ADD_REGION_POOL := 112
const OP_GET_REGION_POOL := 113
const OP_QUEST_BOOK := 53       ## QuestBook(quest_id, kind, res_key)
const OP_SET_VAR_BIT := 68      ## SetVarBit(name, value)
const OP_SET_QUEST_INFO := 87   ## SetQuestInfo(value)
const OP_AUTOSAVE := 121        ## AutoSave(value)
const OP_TIMER := 56            ## Calendar timer(id, minutes, function).
const OP_BASE_TRIGGER := 4
const OP_GROUP_GOTO := 74
const OP_TEXT := 26
const OP_IF := 58
const OP_ELSE := 59
const OP_BUTTON := 60
const OP_NOP := 62
const OP_ELSEIF := 66
const OP_START_QUEST := 20
const OP_SETUP_QUEST := 21
const OP_SET_LIFE_PERCENT := 52
const OP_SET_BASE_ATTRIBUTE := 103
const OP_EQUIP_NPC := 7
const OP_CALL := 22             ## CallFunktion(single name); resolved during admission.
const OP_GROUP_DEAD := 24       ## GroupDead may stop only its own procedure.
const OP_END_QUEST := 15
const OP_LOSE_QUEST := 54
const OP_GOLD := 18
const OP_DELETE_NPC := 55
const OP_COMPASS_POS := 63
const OP_DIALOG_STATE := 86
const OP_SOUND := 104
const OP_DIALOG_DEF := 40
const OP_CLEAR_SPEAKER := 44
const OP_DELETE_TRIGGER := 5
const OP_CREATE_TRIGGER := 48
const OP_TRIGGER_STATE := 49
const OP_TRIGGER_PATCH := 50
const OP_FILL_REGION := 35
const OP_FILL_SECTOR := 51
const OP_SPAWN_VALUES := 100
const OP_TELEPORT := 46
const OP_ATTACK := 92
const OP_USE_OBJECT := 93
const OP_RETYPE_NPC := 79
const OP_MOUSEOVER := 94
const OP_GROUP_STATE := 73
const OP_RESET_VAR_BIT := 69
const OP_ANIM_MODE := 88
const OP_ANIM_MODE_INTERRUPT := 134
const OP_PLAY_MODE := 89
const OP_ACTOR_WAIT := 90
const OP_SET_FOCUS := 70
const OP_ACTOR_ANIMATION := 91
const OP_CAST_EFFECT := 99
const OP_DELETE_TIMER := 57
const OP_SCRIPT_MUSIC := 127
const OP_SCRIPT_JINGLE := 128
const OP_MUSIC_CONTROL := 129
const OP_DIALOG := 95
const OP_NPC_DIALOGUE := 71
const OP_GAME_ACTIVE := 131
const OP_INFO_PLAYER := 132
const OP_ACTIVATE_QUEST := 117  ##8296D96: selects main/side compass quest.
const OP_PACIFY_REGION := 124
const OP_PICKUP_COUNTER := 136
const OP_DROP_SELECTOR := 137
const OP_MAKE_GROUP := 115   ## MakeGroup: sector-Enter spawn-group declaration

## Only recovered forms are admitted; an implemented opcode is not blanket
## permission to execute every operand variant.
const IMPLEMENTED := {
	OP_CREATE_NPC: "CreateNPC",
	OP_QUEST_COMPASS: "QuestKompassObj",
	OP_CREATE_OBJECT: "CreateObj",
	OP_SET_VAR: "SetVar",
	OP_INC_VAR: "IncVar",
	OP_DEC_VAR: "DecVar",
	OP_NPC_GOTO: "NPC_Goto",
	OP_DEFINE_POSITION: "DefPos",
	OP_ADD_POOL_POSITION: "AddPoolPos", OP_GET_POOL_POSITION: "GetPoolPos",
	OP_ADD_REGION_POOL: "AddPoolRegion", OP_GET_REGION_POOL: "GetPoolRegion",
	OP_QUEST_BOOK: "QuestBook",
	OP_SET_VAR_BIT: "SetVarBit",
	OP_SET_QUEST_INFO: "SetQuestInfo",
	OP_AUTOSAVE: "AutoSave",
	OP_SET_NPC_STATE: "NPCstate",
	OP_GROUP_DEAD: "GroupDead",
	OP_TEXT: "Text",
	OP_IF: "IF",
	OP_ELSE: "ELSE",
	OP_ELSEIF: "ELSEIF",
	OP_BUTTON: "SetButton",
	OP_NOP: "NOP",
	OP_START_QUEST: "StartQuest",
	OP_SETUP_QUEST: "SetUpQuest",
	OP_SET_LIFE_PERCENT: "SetLifePercent",
	OP_SET_BASE_ATTRIBUTE: "SetBaseAttribute",
	OP_EQUIP_NPC: "EquipNPC",
	OP_END_QUEST: "EndQuest",
	OP_LOSE_QUEST: "LoseQuest",
	OP_GOLD: "GiveGold",
	OP_DELETE_NPC: "DelNPC",
	OP_COMPASS_POS: "QuestKompassPos",
	OP_DIALOG_STATE: "SetDialogState",
	OP_TIMER: "SetTimer",
	OP_SOUND: "PlaySound",
	OP_BASE_TRIGGER: "SetBaseTrigger",
	OP_MOUSEOVER: "Mouseover",
	OP_GROUP_GOTO: "GroupGoto",
	OP_GROUP_STATE: "GroupState",
	OP_DIALOG_DEF: "DialogDefinition",
	OP_DELETE_TRIGGER: "DelBaseTrigger", OP_TELEPORT: "Teleport",
	OP_ATTACK: "Attack",
	OP_USE_OBJECT: "UseObject",
	OP_RETYPE_NPC: "ChangeNPC",
	OP_OBJECT_STATE: "ObjectState",
	OP_CLEAR_SPEAKER: "ClearSpeaker",
	OP_RESET_VAR_BIT: "ResetVarBit", OP_ANIM_MODE: "SetAnimMode",
	OP_ANIM_MODE_INTERRUPT: "SetAnimModeInterrupt",
	OP_ACTOR_WAIT: "ActorWait",
	OP_NPC_DIALOGUE: "NPCDialogue",
	OP_SET_FOCUS: "SetFocus",
	OP_ACTOR_ANIMATION: "ActorAnimation",
	OP_CAST_EFFECT: "CastEffect",
	OP_DELETE_TIMER: "DeleteTimer",
	OP_SCRIPT_MUSIC: "ScriptMusic", OP_SCRIPT_JINGLE: "ScriptJingle",
	OP_MUSIC_CONTROL: "MusicControl",
	OP_PLAY_MODE: "SetPlayMode", OP_DIALOG: "Dialog",
	OP_GAME_ACTIVE: "GameActive", OP_INFO_PLAYER: "InfoPlayer",
	OP_CREATE_TRIGGER: "CreateTrigger", OP_TRIGGER_PATCH: "TriggerPatch",
	OP_TRIGGER_STATE: "SetTriggerState",
	OP_FILL_SECTOR: "FillSector",
	OP_FILL_REGION: "FillRegion",
	OP_SPAWN_VALUES: "SpawnValues",
	OP_ACTIVATE_QUEST: "ActivateQuest",
	OP_PACIFY_REGION: "PacifyRegion",
	OP_PICKUP_COUNTER: "PickupCounter",
	OP_DROP_SELECTOR: "DropSelector",
}

## Opcode -> the host method it calls. Checked BEFORE anything executes, in the
## same pass as IMPLEMENTED, because the two failures are the same failure: a
## hook this VM cannot honestly run. Without it a plain QuestLog -- which
## answers only the first four -- would run half of quest 1 and then crash on
## CreateNPC, having already written the quest book. Refusing whole hooks is
## the invariant; this keeps it true when the HOST is the thing that is narrow.
const HOST_METHOD := {
	OP_QUEST_BOOK: "quest_book",
	OP_SET_VAR_BIT: "set_var",
	OP_SET_QUEST_INFO: "quest_info",
	OP_AUTOSAVE: "autosave",
	OP_SET_VAR: "set_script_var",
	OP_INC_VAR: "inc_script_var",
	OP_DEC_VAR: "dec_script_var",
	OP_CREATE_NPC: "create_npc",
	OP_NPC_GOTO: "npc_goto",
	OP_DEFINE_POSITION: "define_position",
	OP_ADD_POOL_POSITION: "position_pool", OP_GET_POOL_POSITION: "position_pool",
	OP_ADD_REGION_POOL: "region_pool", OP_GET_REGION_POOL: "region_pool",
	OP_CREATE_OBJECT: "create_script_object",
	OP_QUEST_COMPASS: "quest_compass",
	OP_SET_NPC_STATE: "npc_state",
	OP_GROUP_DEAD: "group_dead",
	OP_TEXT: "dialogue_text",
	OP_BUTTON: "dialogue_button",
	OP_START_QUEST: "start_quest",
	OP_SETUP_QUEST: "setup_quest",
	OP_SET_LIFE_PERCENT: "set_life_percent",
	OP_SET_BASE_ATTRIBUTE: "set_script_base_attribute",
	OP_EQUIP_NPC: "equip_script_npc",
	OP_END_QUEST: "end_quest",
	OP_LOSE_QUEST: "lose_quest",
	OP_GOLD: "give_gold",
	OP_DELETE_NPC: "delete_npc",
	OP_COMPASS_POS: "quest_compass_pos",
	OP_DIALOG_STATE: "dialogue_state",
	OP_TIMER: "set_calendar_timer",
	OP_SOUND: "play_sound",
	OP_SCRIPT_MUSIC: "court_audio", OP_SCRIPT_JINGLE: "court_audio",
	OP_MUSIC_CONTROL: "court_audio",
	OP_BASE_TRIGGER: "set_runtime_base_trigger",
	OP_MOUSEOVER: "script_hotspot",
	OP_GROUP_GOTO: "group_goto",
	OP_GROUP_STATE: "name_script_group",
	OP_DIALOG_DEF: "define_dialogue",
	OP_DELETE_TRIGGER: "delete_base_trigger", OP_TELEPORT: "script_teleport",
	OP_ATTACK: "script_attack",
	OP_USE_OBJECT: "queue_region16_door",
	OP_RETYPE_NPC: "retype_region19_actor",
	OP_OBJECT_STATE: "set_script_object_state",
	OP_CLEAR_SPEAKER: "clear_script_speaker",
	OP_RESET_VAR_BIT: "reset_var_bit", OP_ANIM_MODE: "set_anim_mode",
	OP_ANIM_MODE_INTERRUPT: "set_anim_mode",
	OP_ACTOR_WAIT: "queue_actor_wait",
	OP_SET_FOCUS: "set_script_focus",
	OP_ACTOR_ANIMATION: "queue_actor_animation",
	OP_CAST_EFFECT: "queue_ritual_effect",
	OP_DELETE_TIMER: "delete_calendar_timer",
	OP_PLAY_MODE: "set_play_mode", OP_DIALOG: "request_dialogue",
	OP_NPC_DIALOGUE: "daemon_unbound_dialogue",
	OP_GAME_ACTIVE: "game_active", OP_INFO_PLAYER: "info_player",
	OP_CREATE_TRIGGER: "create_trigger", OP_TRIGGER_PATCH: "trigger_patch",
	OP_TRIGGER_STATE: "set_source_trigger_state",
	OP_FILL_SECTOR: "fill_sector",
	OP_FILL_REGION: "fill_sector",
	OP_ACTIVATE_QUEST: "activate_quest",
	OP_SPAWN_VALUES: "spawn_values",
	OP_PACIFY_REGION: "pacify_region",
	OP_PICKUP_COUNTER: "glorb_objective",
	OP_DROP_SELECTOR: "glorb_objective",
}

## QuestBook's second argument. Measured on quests 65 and 74: the log TITLE
## line carries 0 and every other line carries 1. Named rather than passed
## through as a bare int so a caller reading the log knows which line is the
## heading.
const BOOK_TITLE := 0

var executed := 0               ## records run across every run() call
var refused_op := -1            ## the opcode that caused the last refusal
## F1: the quest origin for position-less CreateNPC -- the caller sets it
## to the hero's cell before running quest hooks.
var quest_origin := Vector2i.ZERO


## Executes a preflighted reachable path. Sector-only skip_ops is unchanged;
## dialogue callers never pass it. Host validation includes nested quest hooks.
func run(code: PackedByteArray, offset: int, length: int, host: Object,
		skip_ops: PackedInt32Array = PackedInt32Array()) -> bool:
	var prepared := prepare(code, offset, length, host, skip_ops)
	return prepared["ok"] and run_prepared(prepared["records"], host)

## Decode/reachability/host admission once, without applying a single record.
## The sector owner uses this boundary to run an admitted Exit before Enter.
func prepare(code: PackedByteArray, offset: int, length: int, host: Object,
		skip_ops: PackedInt32Array = PackedInt32Array()) -> Dictionary:
	refused_op = -1
	var recs := decode(code, offset, length)
	if recs.is_empty():
		return {"ok": length == 0, "records": []}
	return prepare_records(recs, host, skip_ops)

## Keep decoded source offsets when admitting multiple real procedure spans
## as one hook. Concatenating their bytes destroys creation provenance.
func prepare_records(recs: Array, host: Object,
		skip_ops: PackedInt32Array = PackedInt32Array(), resolve_call: Callable = Callable(),
		admitted_ops: Dictionary = {}) -> Dictionary:
	refused_op = -1
	if recs.is_empty():
		return {"ok": true, "records": []}
	var selected := reachable(recs, host.named_variables() if host.has_method("named_variables") else {},
		host, resolve_call, true)
	if not selected["ok"]:
		return selected
	var path: Array = selected["records"]
	if host.has_method("begin_script_validation"):
		host.begin_script_validation()
	for index in path.size():
		var r: Dictionary = path[index]
		var op := int(r["op"])
		if op == OP_NOP:
			continue
		if skip_ops.has(op):
			path[index] = {"op": OP_NOP, "args": []}
			continue
		if admitted_ops.has(op):
			## Bounded per-call admission (the sector's opcode-115 name
			## consumer): the host's validator is the whole gate. The record
			## stays in the path but applies as a no-op -- the declaration was
			## staged during validation, in reached order.
			if not host.has_method("validate_script_record") or not host.has_method(str(admitted_ops[op])) \
					or not _visit_record(r, host, true):
				refused_op = op
				if host.has_method("end_script_validation"): host.end_script_validation()
				return {"ok": false, "error": "%s refuses operand for opcode %d at %d" % [r.get("procedure", "hook"), op, r.get("offset",-1)]}
			continue
		if not IMPLEMENTED.has(op) or not HOST_METHOD.has(op) or not host.has_method(HOST_METHOD[op]):
			refused_op = op
			if host.has_method("end_script_validation"): host.end_script_validation()
			return {"ok": false, "error": "%s executes unsupported opcode %d" % [r.get("procedure", "hook"), op]}
		if host.has_method("validate_script_record") and not _visit_record(r, host, true):
			refused_op = op
			if host.has_method("end_script_validation"): host.end_script_validation()
			return {"ok": false, "error": "%s refuses operand for opcode %d at %d" % [r.get("procedure", "hook"), op, r.get("offset",-1)]}
	if host.has_method("end_script_validation"):
		host.end_script_validation()
	return {"ok": true, "records": path}

func run_prepared(path: Array, host: Object) -> bool:
	for r: Dictionary in path:
		if not _visit_record(r, host, false):
			refused_op = int(r["op"])
			return false
		executed += 1
	return true

func _visit_record(record: Dictionary, host: Object, validating: bool) -> bool:
	if not record.has("call_quest"):
		return host.validate_script_record(record) if validating else _apply(record, host)
	var previous: int = host.dialogue.current_quest
	host.dialogue.current_quest = record["call_quest"]
	var ok: bool = host.validate_script_record(record) if validating else _apply(record, host)
	host.dialogue.current_quest = previous
	return ok


## LGP sub_82A77C0: predicates are ANDed and stop on the first false.
## Unknown evaluated predicates return -1, never guessed true/false.
func condition(args: Array, variables: Dictionary, host: Object = null) -> int:
	var i := 0
	while i < args.size():
		var tag := int(args[i][0])
		if tag == 0x91:
			return 0 # IsMultiplayer: zero-payload predicate, single player.
		if tag == 0x52:
			if host == null or not host.has_method("is_hero_type"):
				return -1
			if not host.is_hero_type(str(args[i][1])):
				return 0
			i += 1
			continue
		if tag == 0x40:
			if host == null or not host.has_method("hero_follows") or not args[i][1] is String:
				return -1
			var membership: int = host.hero_follows(args[i][1])
			if membership != 1:
				return membership
			i += 1
			continue
		if tag == 0xa0:
			# IsNotMultiplayer, native !byte_94FE644. Engine single-player only.
			i += 1
			continue
		if tag == 0x47:
			if not args[i][1] is String or args[i][1].is_empty(): return -1
			if int(variables.get(args[i][1].to_lower(), 0)) == 0: return 0
			i += 1
			continue
		if tag not in [0x48, 0x49, 0x4a, 0x6d, 0x6e] or i + 1 >= args.size():
			return -1
		if int(args[i + 1][0]) != tag or not args[i][1] is int or not args[i + 1][1] is String:
			return -1
		# LOC_RG equality reads another native namespace, not named variables.
		if tag == 0x48 and str(args[i + 1][1]).to_lower().begins_with("loc_rg"):
			return -1
		var operand := int(args[i][1])
		var name := str(args[i + 1][1]).to_lower()
		if not variables.has(name):
			return 0
		var value := int(variables[name])
		var success := false
		match tag:
			0x48: success = value == operand
			0x49: success = ((value >> (operand & 31)) & 1) != 0
			0x4a: success = ((value >> (operand & 31)) & 1) == 0
			0x6d: success = value > operand
			0x6e: success = value < operand
		if not success:
			return 0
		i += 2
	return 1


## Native IF false scans to the first successful ELSEIF or ELSE; successful
## branch encountering ELSEIF skips through ELSE AND its next record.
## ELSE encountered normally skips precisely the next record. No invented
## nesting/end-if convention: retail's scanner is flat.
func reachable(recs: Array, variables: Dictionary, host: Object = null,
		resolve_call: Callable = Callable(), executes_records: bool = false) -> Dictionary:
	var out: Array[Dictionary] = []
	var state := {"shadow": variables.duplicate(), "calls": {}, "called": false, "quest_effect": false}
	state["executes_records"] = executes_records
	var problem := _select_records(recs, host, resolve_call, state, out)
	return {"ok": true, "records": out} if problem.is_empty() else {"ok": false, "records": [], "error": problem}


func _select_records(recs: Array, host: Object, resolve_call: Callable, state: Dictionary,
		out: Array[Dictionary], scope: Dictionary = {}) -> String:
	var shadow: Dictionary = state["shadow"]
	var i := 0
	while i < recs.size():
		var r: Dictionary = recs[i]
		var op := int(r["op"])
		if op == OP_IF:
			if not _call_shadow_known(state, r["args"]) \
					and (not host.has_method("stable_quest_predicate") or not host.stable_quest_predicate(r)):
				refused_op = op
				return "named call condition depends on an unshadowed quest callback"
			var result := condition(r["args"], shadow, host)
			if result < 0:
				refused_op = op
				return "unsupported IF predicate"
			if result == 0:
				i += 1
				while i < recs.size():
					var next_op := int(recs[i]["op"])
					if next_op == OP_ELSE:
						break
					if next_op == OP_ELSEIF:
						if not _call_shadow_known(state, recs[i]["args"]):
							refused_op = next_op
							return "named call condition depends on an unshadowed quest callback"
						result = condition(recs[i]["args"], shadow, host)
						if result < 0:
							refused_op = next_op
							return "unsupported ELSEIF predicate"
						if result == 1:
							break
					i += 1
				if i >= recs.size():
					refused_op = op
					return "IF has no branch terminator"
		elif op == OP_ELSEIF:
			while i < recs.size() and int(recs[i]["op"]) != OP_ELSE:
				i += 1
			if i + 1 >= recs.size():
				refused_op = op
				return "ELSEIF has no ELSE/following record"
			i += 1
		elif op == OP_ELSE:
			if i + 1 >= recs.size():
				refused_op = op
				return "ELSE has no following record"
			i += 1
		elif op == OP_CALL and resolve_call.is_valid():
			var args: Array = r["args"]
			if args.size() != 1 or int(args[0][0]) != 1 or not args[0][1] is String or str(args[0][1]).is_empty():
				refused_op = op
				return "unsupported named call operand"
			var name := str(args[0][1]).to_lower()
			var calls: Dictionary = state["calls"]
			if calls.has(name) or calls.size() >= 31:
				refused_op = op
				return "recursive named call: " + name
			var called: Dictionary = resolve_call.call(name)
			if not called.is_empty():
				if not called["ok"]:
					refused_op = op
					return "unadmitted named procedure: " + name
				state["called"] = true
				calls[name] = true
				var problem := _select_records(called["records"], host, resolve_call, state, out, called)
				calls.erase(name)
				if not problem.is_empty():
					return problem
		else:
			if not scope.is_empty() or op == OP_GROUP_DEAD:
				r = r.duplicate()
			if not scope.is_empty():
				r["call_quest"] = scope["quest"]
				r["procedure"] = scope["name"]
			if op == OP_GROUP_DEAD and state["executes_records"] and host.has_method("group_dead"):
				# GroupDead reads the live roster; queued presentation does not change it.
				for previous: Dictionary in out:
					if previous["op"] not in [OP_NOP, OP_SET_VAR, OP_INC_VAR, OP_DEC_VAR,
							OP_SET_VAR_BIT, OP_RESET_VAR_BIT, OP_QUEST_BOOK, OP_SET_QUEST_INFO, OP_INFO_PLAYER]:
						refused_op = op
						return "GroupDead follows an unshadowed world write"
				var stop: int = host.group_dead(r)
				if stop < 0:
					refused_op = op
					return "unqualified GroupDead operand"
				r["group_dead_stop"] = stop
			out.append(r)
			if op == OP_CLEAR_SPEAKER or r.get("group_dead_stop", 0) == 1:
				return ""
			if op in [OP_START_QUEST, OP_END_QUEST, OP_LOSE_QUEST]:
				state["quest_effect"] = true
			var a: Array = r["args"]
			if op == OP_SETUP_QUEST and state["executes_records"] \
					and (not host.has_method("quest_setup_writes") or host.quest_setup_writes(a)):
				state["called"] = true
				state["quest_effect"] = true
			if op in [65, OP_SET_VAR, OP_SET_VAR_BIT, OP_RESET_VAR_BIT, OP_INC_VAR, OP_DEC_VAR] and a.size() == 2 \
					and a[0][1] is String and a[1][1] is int:
				var name := str(a[0][1]).to_lower()
				var value := int(a[1][1])
				if op in [65, OP_SET_VAR]:
					shadow[name] = value
				elif op == OP_INC_VAR:
					shadow[name] = incremented_value(int(shadow.get(name, 0)), value) if shadow.has(name) else value
				elif op == OP_DEC_VAR:
					shadow[name] = decremented_value(int(shadow[name]), value) if shadow.has(name) else value
				elif op == OP_SET_VAR_BIT:
					shadow[name] = int(shadow.get(name, 0)) | (1 << (value & 31))
				elif shadow.has(name):
					var bits := (int(shadow[name]) & ~(1 << (value & 31))) & 0xffffffff
					shadow[name] = bits - 0x100000000 if (bits & 0x80000000) != 0 else bits
		i += 1
	return ""


static func _call_shadow_known(state: Dictionary, predicates: Array) -> bool:
	# Admitted quest hooks do not change the hero's creature type. Continue
	# refusing mutable variable/relationship reads after unshadowed callbacks.
	return not state["called"] or not state["quest_effect"] \
		or predicates.all(func(test: Array) -> bool: return int(test[0]) == 0x52)

## 8283856: no resource operand leaves v191 at -1, exactly like NON_UNIQUE.
static func anonymous_position_birth(args: Array) -> bool:
	var has_position := false
	for arg: Array in args:
		if arg[0] == 1: return false
		if arg[0] in [4, 12, 13] and (arg[1] is Vector3i or arg[1] is String): has_position = true
	return has_position

## LGPCreateNPC case21 overwrites the preceding tuple; -1 records tag absence.
static func dynamic_quest_giver(args: Array) -> Variant:
	var giver := Vector4i(-1, 0, 0, 0)
	for arg: Variant in args:
		if not arg is Array or arg.is_empty() or not arg[0] is int: return null
		if arg[0] != 0x15: continue
		if arg.size() != 2 or not arg[1] is Vector4i: return null
		giver = arg[1]
		if giver.x < 0 or giver.x > 0xffff or giver.y < 0 or giver.y > 0xffff \
				or giver.z < 0 or giver.z > 0xffff or giver.w < 0 or giver.w > 0xffff:
			return null
	return giver


## 8296E50 initializes the recipient to HERO before reading tagged operands.
static func hero_gold_operand(args: Array) -> bool:
	if args.size() == 2 and (args[0][0] != 1 or not args[0][1] is String \
			or args[0][1].nocasecmp_to("hero") != 0):
		return false
	return args.size() in [1, 2] and args[-1][0] == 11 and args[-1][1] is int


## LGP082AE58C / Gold arithmetic handler: addition may not lower the old value.
## The absent-variable insertion copies the supplied amount.
static func incremented_value(previous: int, amount: int) -> int:
	var bits := (previous + amount) & 0xffffffff
	var value := bits - 0x100000000 if (bits & 0x80000000) != 0 else bits
	return value if value >= previous else previous


## LGP082AF516 updates an existing named counter with signed subtraction,
## clamped to zero. Insertion instead copies the operand unchanged.
static func decremented_value(previous: int, amount: int) -> int:
	var bits := (previous - amount) & 0xffffffff
	return 0 if (bits & 0x80000000) != 0 else bits

## The tags a mounted opcode-115 record carries (RECEIPT §2). The pair tags
## 0x87/0x88/0x89 and the 0x8b byte feed FillSector's weapon-pool reader
## (827FC1E); the 0x67 ECS names feed the per-birth ability pick.
const GROUP_TAGS := {0x02: true, 0x16: true, 0x1d: true, 0x1e: true, 0x67: true,
	0x87: true, 0x88: true, 0x89: true, 0x8b: true}

## One MakeGroup record's declaration, or {} when the shape is not the mounted
## contract: 1..20 positive type ids (native cap `cmp $0x13`), every tag
## payload in its true decoder type, at most one of each scalar tag -- a
## repeated pair/name/byte tag (a repeated zero included) is refused rather
## than guessing last-wins -- and the three weapon-pool pairs decoded as
## (pool index, chance %) with a missing pair left at (-1, -1). The reader
## breaks at the first record containing the type, so a nameless first
## declaration shadows later named ones for the same type (RECEIPT §5).
static func make_group_declaration(args: Array) -> Dictionary:
	var types := PackedInt32Array()
	var name_res := 0
	var has_name := false
	var has_symbol := false
	var has_marker := false
	var byte8b := 0
	var ecs := 0
	var has_byte := false
	var pairs := [Vector2i(-1, -1), Vector2i(-1, -1), Vector2i(-1, -1)]
	for arg: Variant in args:
		if not arg is Array or arg.size() != 2 or not arg[0] is int or not GROUP_TAGS.has(arg[0]):
			return {}
		match arg[0]:
			0x02:
				if not arg[1] is int or arg[1] <= 0:
					return {}
				types.append(arg[1])
			0x1d:
				if not arg[1] is int or has_name:
					return {}
				has_name = true
				name_res = arg[1]
			0x1e:
				if not arg[1] is String or has_symbol:
					return {}
				has_symbol = true
			0x16:
				if not arg[1] is String or has_marker:
					return {}
				has_marker = true
			0x67:
				if not arg[1] is String:
					return {}
				ecs += 1
			0x87, 0x88, 0x89:
				var slot: int = int(arg[0]) - 0x87
				if not arg[1] is Vector2i or pairs[slot].x >= 0:
					return {}
				pairs[slot] = arg[1]
			0x8b:
				if not arg[1] is int or has_byte or arg[1] < 0 or arg[1] > 255:
					return {}
				has_byte = true
				byte8b = arg[1]
	if types.is_empty() or types.size() > 20 or (has_name and has_symbol):
		return {}
	return {"types": types, "name_res": name_res, "symbolic": has_symbol,
		"pairs": pairs, "byte8b": byte8b, "ecs": ecs}

## The exact framed byte size a decoded MakeGroup argument list must occupy:
## the four header bytes plus each tag byte with its declared WIDTH payload,
## string payloads being NUL-terminated and zero-free (the decoder terminates
## them at the first NUL). The decoder silently DROPS a truncated trailing
## fixed-width tag, so an argument list whose size falls short of the record's
## declared length is a malformed record, not a complete declaration. The
## mounted corpus carries no trailing end marker (the full-tree sweep tiles
## every record exactly), so none is expected here.
static func make_group_framed_bytes(args: Array) -> int:
	var size := 4
	for arg: Variant in args:
		if not arg is Array or arg.size() != 2 or not arg[0] is int:
			return -1
		match arg[0]:
			0x02, 0x1d:
				size += 5
			0x87, 0x88, 0x89:
				size += 9
			0x8b:
				size += 2
			0x16, 0x1e, 0x67:
				if not arg[1] is String:
					return -1
				size += 2 + str(arg[1]).to_utf8_buffer().size()
			_:
				return -1
	return size


## Splits a span into records without executing anything: [{op, args}], where
## args is [[tag, value], ...]. Empty on a malformed span.
func decode(code: PackedByteArray, offset: int, length: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if offset < 0 or length < 0 or offset + length > code.size():
		push_error("ScriptVM: span %d+%d is outside a %d-byte file" % [offset, length, code.size()])
		return []
	var p := offset
	var end := offset + length
	while p + 4 <= end:
		var op := code.decode_u16(p)
		var l := code.decode_u16(p + 2)
		if l < 4 or p + l > end:
			push_error("ScriptVM: record at %d declares length %d" % [p, l])
			return []
		var args: Variant
		if op == OP_DIALOG_DEF:
			if l != 84:
				push_error("ScriptVM: dialogue definition is not 80 bytes")
				return []
			args = []
		else:
			args = _args(code, p + 4, p + l, op in [OP_IF, OP_ELSEIF, OP_CREATE_NPC, OP_CREATE_TRIGGER,
				OP_FILL_SECTOR, OP_SPAWN_VALUES, OP_CALL, OP_GROUP_GOTO, OP_TIMER, OP_BASE_TRIGGER,
				OP_CREATE_OBJECT, OP_OBJECT_STATE, OP_TRIGGER_STATE, OP_MOUSEOVER] \
				or op == OP_ACTOR_WAIT \
				or (op == OP_NPC_GOTO and p == 1718575) \
				or (op == OP_SET_NPC_STATE and p in [63607, 63644, 68120, 71305, 73250, 75997, 76139, 77770, 79370, 471032, 471091, 1727797]),
				op == OP_CREATE_NPC, op == OP_MAKE_GROUP)
		if args == null:
			return []
		var record := {"op": op, "args": args, "offset": p, "length": l}
		if op == OP_DIALOG_DEF:
			record["definition"] = code.slice(p + 4, p + l)
		out.append(record)
		p += l
	return out if p == end else []


## LGP 82B9510 keeps a positioned event261's point distinct from a creature
## referent. Decode that form without changing the ordinary Attack admission.
static func positioned_attack(args: Array) -> Dictionary:
	if args.size() != 3: return {}
	for operand: Variant in args:
		if not operand is Array or operand.size() != 2: return {}
	var owner: Array = args[0]
	var point: Array = args[1]
	var art: Array = args[2]
	if owner[0] != 1 or not owner[1] is String or owner[1].is_empty() \
			or point[0] != 4 or art[0] != 0x67 or not art[1] is String:
		return {}
	var art_id := 0
	match art[1].to_lower():
		"ecs_teleport": art_id = 1
		"ecs_meteor": art_id = 26
		_: return {}
	if point[1] is String:
		if point[1].is_empty(): return {}
	elif point[1] is Vector3i:
		var p: Vector3i = point[1]
		if not Rect2i(0, 0, 6400, 6400).has_point(Vector2i(p.x, p.y)) or p.z < 0 or p.z > 15:
			return {}
	else:
		return {}
	return {"handle": owner[1], "point": point[1], "art": art_id}


## One record's tagged argument list, or null on an unknown tag.
func _args(code: PackedByteArray, from: int, to: int, keep_markers: bool = false, create_npc: bool = false,
		make_group: bool = false) -> Variant:
	var out: Array = []
	var p := from
	while p < to:
		var tag := code[p]
		p += 1
		if END_TAGS.has(tag):
			break
		if not WIDTH.has(tag):
			if tag >= 0xa2:
				# Fails retail's bounds check: the record ends here, exactly
				# as the interpreter's own cursor does.
				break
			# Unlisted sub-0xa2 tag: the interpreter's default handler is
			# `inc [esi]; jmp epilogue` -- a ZERO-WIDTH marker. The old
			# narrow-table decoder refused here; refusing a marker is what
			# made real hooks undecodable (finding 1293).
			if keep_markers:
				out.append([tag, 0])
			continue
		var w: int = WIDTH[tag]
		# ponytail: named numeric levels require their qualified scoped owner.
		if tag == 31 and p + 5 <= to and code[p] == 0x9f and code.decode_u32(p + 1) == 0xfeedbeef:
			return null
		if w == VARIANT:
			# The u32 decides the shape -- read it ONLY when four bytes
			# remain, exactly like the Python reference: a shorter tail is
			# not an error, it means the fixed payload is all there is.
			if p + 4 <= to and code.decode_u32(p) == SENTINEL:
				p += 4
				w = STR
			else:
				var fixed: int = VARIANT_FIXED.get(tag, 0)
				if p + fixed > to:
					# Python reference: a payload that overruns the record is
					# a silent break, not a failure ("else: break" with ok
					# untouched) -- the engine reads on.
					break
				if fixed == 12:
					# The cell triple (0x04 and siblings): all three
					# components, not just x and y -- a caller that wants a
					# cell takes the first two, and one that drops z silently
					# would make a 12-byte payload look like an 8-byte one.
					out.append([tag, Vector3i(code.decode_s32(p),
						code.decode_s32(p + 4), code.decode_s32(p + 8))])
				else:
					# Python-reference semantics: the fixed payload is ONE
					# little-endian integer of exactly `fixed` bytes (0x4b
					# carries a single byte; 0x71 has none and yields 0).
					var v := 0
					for i in fixed:
						v |= code[p + i] << (8 * i)
					out.append([tag, v])
				p += fixed
				continue
		if w == STR2:
			# The handler calls strcpy TWICE: two NUL-terminated strings with
			# no tag byte between them (0x3a: "HERO" then "res:17562").
			for _i in 2:
				var e2 := p
				while e2 < to and code[e2] != 0:
					e2 += 1
				if e2 >= to:
					push_error("ScriptVM: unterminated STR2 string at %d" % p)
					return null
				out.append([tag, code.slice(p, e2).get_string_from_ascii()])
				p = e2 + 1
			continue
		if w == NUMSTR:
			# Handler 0x0826cb0e: a u32 into the numeric slot array, THEN a
			# NUL-terminated string into the string slots. A SECOND string
			# follows behind two gates the handler applies in order (row 838):
			# the stored u32 must be NEGATIVE ("the operand is the variable
			# named below") and the byte after the first string must be
			# non-zero -- EXCEPT 0x7a, whose handler 0x0826de28 has no second
			# branch at all; it strncasecmps the string against "res:" and
			# strtol's the remainder into a resource id.
			# TRUNCATION IS A SILENT BREAK, not a failure: every `end < 0`
			# here breaks the arg loop with the record still ok -- the engine
			# reads on. Only the STR families treat a missing NUL as invalid.
			if p + 4 > to:
				break
			var num := code.decode_s32(p)
			out.append([tag, num])
			p += 4
			var e3 := p
			while e3 < to and code[e3] != 0:
				e3 += 1
			if e3 >= to:
				break
			out.append([tag, code.slice(p, e3).get_string_from_ascii()])
			p = e3 + 1
			if tag != 0x7a and (num & 0x80000000) != 0 and p < to and code[p] != 0:
				var e4 := p
				while e4 < to and code[e4] != 0:
					e4 += 1
				if e4 >= to:
					break
				out.append([tag, code.slice(p, e4).get_string_from_ascii()])
				p = e4 + 1
			continue
		if w == STR:
			var e := p
			while e < to and code[e] != 0:
				e += 1
			if e >= to:
				push_error("ScriptVM: unterminated string at %d" % p)
				return null
			out.append([tag, code.slice(p, e).get_string_from_ascii()])
			p = e + 1
		else:
			if p + w > to:
				if create_npc and tag == 0x15: return null
				# Fixed-width overruns terminate arguments, like VARIANT/
				# NUMSTR tails in the maintained source decoder.
				break
			# READ THE DECLARED WIDTH, not four bytes every time. Every tag here
			# was 4 wide until 0x6b (2) arrived with CreateNPC, and decode_s32 on
			# a 2-byte payload silently reads the next tag byte into the value
			# while the cursor advances correctly -- a wrong number, not a parse
			# error, which is the failure mode this class exists to avoid.
			if tag == 0x2a:
				out.append([tag, code.slice(p, p + w)])
			elif tag in [0x19, 0x20, 0x35, 0x4d]:
				out.append([tag, Vector3i(code.decode_s32(p), code.decode_s32(p + 4), code.decode_s32(p + 8))])
			elif tag == 0x15:
				out.append([tag, Vector4i(code.decode_u16(p), code.decode_u16(p + 2),
					code.decode_u16(p + 4), code.decode_u16(p + 6))])
			elif make_group and w == 8:
				# 827FC1E reads BOTH i32 operands of the op115 pair tags
				# (pool index, chance %) -- every op115 width-8 tag is one of
				# 0x87/0x88/0x89. The generic width-8 read keeps its first-i32
				# shape for every other opcode's width-8 tags.
				out.append([tag, Vector2i(code.decode_s32(p), code.decode_s32(p + 4))])
			elif tag in [0x33, 0x34]:
				out.append([tag, Vector2i(code.decode_s32(p), code.decode_s32(p + 4))])
			elif w == 0:
				out.append([tag, null])
			elif w == 1:
				out.append([tag, int(code[p])])
			else:
				out.append([tag, code.decode_s16(p) if w == 2 else code.decode_s32(p)])
			p += w
	return out


func _apply(rec: Dictionary, host: Object) -> bool:
	var a: Array = rec["args"]
	match int(rec["op"]):
		OP_DIALOG_DEF:
			return host.define_dialogue(rec["definition"])
		OP_INC_VAR:
			return host.inc_script_var(str(a[0][1]), int(a[1][1]))
		OP_DEC_VAR:
			return host.dec_script_var(str(a[0][1]), int(a[1][1]))
		OP_QUEST_BOOK:
			# (i32 quest id, i32 kind, string res key). The quest id is in the
			# record rather than implied by the hook, which is why it is passed
			# through instead of being assumed to be the running quest.
			if a.size() >= 3:
				host.quest_book(int(a[0][1]), int(a[1][1]), str(a[2][1]))
		OP_SET_VAR_BIT:
			# (string name, i32 value). Quest state lives here: OnEnter writes
			# 1 and OnExit writes 3, with the variable NAMED for the quest id.
			if a.size() >= 2:
				host.set_var(str(a[0][1]), int(a[1][1]))
		OP_SET_QUEST_INFO:
			if a.size() >= 1:
				host.quest_info(int(a[0][1]))
		OP_AUTOSAVE:
			if rec.get("offset") in QuestCast.UNDERWORLD_AUTOSAVES: return host.mine_autosave(rec, true)
			host.autosave(int(a[0][1]) if a.size() >= 1 else 0)
		OP_SET_VAR:
			# (string name, i32 value). NOT SetVarBit: this writes a whole
			# value under a name (`PoolDLG` 0, `atmos10` 1), where SetVarBit
			# writes one BIT INDEX. Routed to a different host method for that
			# reason -- sharing set_var() would write bit 0 of PoolDLG and call
			# it done.
			if a.size() >= 2:
				host.set_script_var(str(a[0][1]), int(a[1][1]))
		OP_CREATE_NPC:
			if rec.get("offset") == 79662: return host.rebind_volcano_percy(rec, true)
			var giver: Variant = dynamic_quest_giver(a)
			if giver == null: return false
			var handle := ""
			var name := ""
			var task := ""
			var art := ""
			var ids: Array[int] = []
			var cell := quest_origin
			var positioned := false
			var dialogue := ""
			for arg in a:
				match int(arg[0]):
					0x01:
						if handle.is_empty(): handle = str(arg[1])
						else: name = str(arg[1])
					0x02: ids.append(int(arg[1]))
					0x04, 0x0c, 0x0d:
						if arg[1] is Vector3i:
							var c: Vector3i = arg[1]
							cell = Vector2i(c.x, c.y)
							positioned = true
						else:
							name = str(arg[1])
							var point: Variant = host.script_defined_position(name) if host.has_method("script_defined_position") else null
							if point is Vector2i and (point.x < 0 or point.y < 0): return false
							if point is Vector4i:
								if point.z > 0 and not rec.get("sample_named_birth", false): return false
								cell = Vector2i(point.x, point.y)
								positioned = true
							elif host.has_method("script_position"):
								var placed: Vector2i = host.script_position(name)
								if placed != Vector2i(-1, -1):
									cell = placed
									positioned = true
							if giver.x >= 0 and giver.x != 0xffff and not positioned: return false
					0x05: task = str(arg[1])
					0x09:
						dialogue = str(arg[1])
					0x67: art = str(arg[1])
			if handle.is_empty() and positioned and anonymous_position_birth(a):
				handle = "NON_UNIQUE"
			if handle.is_empty() or ids.is_empty():
				return false
			if not host.create_npc(handle, ids[0], name, task, art, cell, int(rec.get("offset", -1))):
				return false
			if host.has_method("configure_npc"):
				host.configure_npc(handle, ids[1] if ids.size() > 1 else 0,
					ids[2] if ids.size() > 2 else 0, dialogue)
			if host.has_method("configure_creation"):
				if not host.configure_creation(handle, a, int(rec.get("offset", -1)),
						rec.get("source_birth_plan", {})):
					return false
		OP_CREATE_OBJECT:
			if rec.has("apparition_reference"):
				return host.commit_apparition(rec["apparition_reference"])
			if rec.has("stargate_reference"):
				return host.session.create_stargate(rec["stargate_reference"])
			if rec.has("quest_ground_plan"):
				return host.commit_quest_ground(rec["quest_ground_plan"])
			return host.create_script_object(a, int(rec.get("offset", -1)))
		OP_GROUP_DEAD:
			return host.group_dead(rec, int(rec["group_dead_stop"])) >= 0
		OP_OBJECT_STATE:
			if rec.get("offset") in [64400,71826]: return host.close_chapter_portal(rec, true)
			if rec.get("offset") in [67456,67279,68095,73138]: return host.set_prutuk_door(rec, true)
			if rec.get("offset") == 79476: return host.set_volcano_door(rec, true)
			if rec.get("offset") in [512446, 508861]: return host.set_region22_door_state(rec, true)
			return host.set_script_object_state(a, true)
		OP_TRIGGER_STATE:
			return host.set_source_trigger_state(rec, true)
		OP_DEFINE_POSITION:
			return host.define_position(rec, true)
		OP_ADD_POOL_POSITION, OP_GET_POOL_POSITION:
			return host.position_pool(rec, true)
		OP_ADD_REGION_POOL, OP_GET_REGION_POOL:
			return host.region_pool(rec, true)
		OP_NPC_GOTO:
			if rec.get("offset", -1) == 1718575:
				return host.daemon_empty_goto(rec)
			if rec.get("offset", -1) == 71359: return host.chapter_two_vilya_goto(rec, true)
			# (string handle, VARIANT cell). The cell is the (x, y, z) triple;
			# z is 0 on every record read so far and is dropped HERE rather than
			# in the parser, so the tag's real width stays visible above.
			if a.size() >= 2 and a[1][1] is Vector3i:
				var c: Vector3i = a[1][1]
				host.npc_goto(str(a[0][1]), Vector2i(c.x, c.y))
			elif a.size() == 2 and a[1][0] == 4 and a[1][1] is String:
				if not host.has_method("script_position"):
					return false
				var cell: Vector2i = host.demon_vilya_cell() if a == [[1, "res:17801"], [4, "cpos:res:17790"]] \
					else host.script_position(a[1][1])
				if cell == Vector2i(-1, -1):
					return false
				host.npc_goto(str(a[0][1]), cell)
		OP_QUEST_COMPASS:
			var handle := ""
			var quest: int = host.dialogue.current_quest if host.dialogue != null else -1
			var radius := 1200
			for arg: Array in a:
				if int(arg[0]) == 11: quest = int(arg[1])
				elif int(arg[0]) == 1:
					var text := str(arg[1])
					if text.to_lower().begins_with("rad:"): radius = int(text.substr(4))
					else: handle = text
			if not handle.is_empty(): host.quest_compass(handle,quest,radius)
		OP_NOP:
			pass
		OP_SET_NPC_STATE:
			if rec.get("offset") == 10554: return host.pirate_pawnbroker_state(rec, true)
			if rec.get("offset") in [63607, 63644]:
				return host.quest14_npc_state(rec, true)
			if rec.get("offset") == 68120: return host.prutuk_release_dialogue(rec, true)
			if rec.get("offset") == 77770: return host.vernon_decline_state(rec, true)
			if rec.get("offset") == 79370: return host.volcano_percy_state(rec, true)
			if rec.get("offset") == 79428: return host.close_volcano_percy(rec)
			if rec.get("offset") == 1727797: return host.prepare_court_wilbur(rec, true)
			if rec.get("offset") in [71305,73250,76139]: return host.authored_companion_release(rec, true)
			if rec.has("region19_morph"):
				return host.session.commit_region19_morph(rec["region19_morph"])
			if rec.has("follow_plan"):
				if not host.session._commit_companion_recruitment(rec["follow_plan"]): return false
				return host.npc_state(a.slice(0,2)) if rec.get("offset") in [67817,75997] else true
			if rec.has("stable_plan"):
				return host.commit_scripted_stable(rec["stable_plan"])
			return host.npc_state(a)
		OP_TEXT:
			return host.dialogue_text(a)
		OP_BUTTON:
			return host.dialogue_button(a)
		OP_START_QUEST:
			return host.start_quest(int(a[0][1]))
		OP_EQUIP_NPC:
			return host.equip_script_npc(rec, true)
		OP_SET_LIFE_PERCENT:
			return host.set_life_percent(rec, true)
		OP_SET_BASE_ATTRIBUTE:
			return host.set_script_base_attribute(rec, true)
		OP_SETUP_QUEST:
			return host.setup_quest(rec, true)
		OP_ACTIVATE_QUEST:
			return host.activate_quest(int(a[0][1]))
		OP_END_QUEST:
			return host.end_quest(int(a[0][1]) if not a.is_empty() else host.dialogue.current_quest)
		OP_LOSE_QUEST:
			return host.lose_quest(rec)
		OP_GOLD:
			return hero_gold_operand(a) and host.give_gold("HERO", int(a[-1][1]))
		OP_DELETE_NPC:
			if a.size() == 1 and (a[0][1] == QuestCast.RITUAL_GATE or QuestCast.RITUAL_BARRIERS.has(a[0][1])) \
					and host.delete_ritual_barrier(str(a[0][1])):
				return true
			if rec.get("offset") == 30286:
				return host.delete_stargate(rec, true)
			return host.delete_npc(str(a[0][1]))
		OP_COMPASS_POS:
			if rec.has("compass_named_point"):
				return host.quest_compass_pos(rec["compass_named_point"], int(a[1][1]))
			return host.quest_compass_pos(Vector2i(int(a[0][1]), int(a[1][1])), int(a[2][1]) if a.size() == 3 else host.dialogue.current_quest)
		OP_DIALOG_STATE:
			return host.dialogue_state(str(a[0][1]) if a.size() == 2 else host.dialogue.current_definition, int(a[-1][1]))
		OP_CLEAR_SPEAKER:
			return host.clear_script_speaker(rec, true)
		OP_TIMER:
			return host.set_calendar_timer(int(a[0][1]), int(a[1][1]), str(a[2][1]))
		OP_BASE_TRIGGER:
			if rec["offset"] == 78820: return host.vernon_unnamed_trigger(rec)
			return host.set_runtime_base_trigger(a, int(rec.get("offset", -1)))
		OP_GROUP_GOTO:
			if rec["offset"] in [74525,78796,79639]: return host.pirate_group_transfer(rec, true)
			return host.group_goto(a)
		OP_GROUP_STATE:
			return host.group_state(rec, true)
		OP_MOUSEOVER:
			return host.script_hotspot(rec, true)
		OP_PACIFY_REGION:
			return host.pacify_region(rec, true)
		OP_SCRIPT_MUSIC, OP_SCRIPT_JINGLE, OP_MUSIC_CONTROL:
			return host.court_audio(rec, true)
		OP_SOUND:
			return host.script_sound(a)
		OP_DELETE_TRIGGER:
			return host.delete_base_trigger(a)
		OP_CREATE_TRIGGER:
			return host.create_trigger(a)
		OP_TRIGGER_PATCH:
			return host.trigger_patch(a)
		OP_PICKUP_COUNTER, OP_DROP_SELECTOR:
			return host.glorb_objective(rec, true)
		OP_FILL_SECTOR, OP_FILL_REGION:
			if rec.has("ambient_plan") and host.has_method("fill_sector_prepared"):
				return host.fill_sector_prepared(a, rec["ambient_plan"])
			return host.fill_sector(a)
		OP_TELEPORT:
			if rec.get("offset") == 57855: return host.teleport_ritual_hero(rec, true)
			if rec.get("offset") == 62511: return host.teleport_mine_hero(rec, true)
			if rec.get("offset") in [65151,66444,66582]: return host.teleport_chapter_return(rec, true)
			if rec.get("offset") in [71757,72688]: return host.chapter_two_vilya_warp(rec, true)
			if rec.get("offset") == 66769: return host.teleport_mine_exit(rec, true)
			if rec.get("offset") in [70349,70372,70413,73403]: return host.teleport_chapter_two_party(rec, true)
			if rec.get("offset") == 80801: return host.warp_fingoniel_party(rec,true)
			if rec.get("offset") == 1700648: return host.daemon_opening_warp(rec,true)
			if rec.get("offset") in [30059, 30204]:
				return host.teleport_stargate_hero(rec, true)
			return host.script_teleport(a)
		OP_ATTACK:
			if rec.get("offset") in [66169,66223,66341,71898,73558]: return host.valor_throne_transfer(rec, true)
			if rec.get("offset") == 77809: return host.vernon_decline_attack(rec, true)
			if a == QuestCast.DEMON_METEOR and (host.script_mode & 1) != 0:
				return host.queue_demon_meteor(true)
			if rec.get("offset") == 471116:
				return host.region19_attack(rec, true)
			if rec.get("offset") == QuestCast.FORCED_DUEL_OFFSET:
				if (host.script_mode & 1) == 0 or not host.forced_duel(rec, false): return false
				host.source_commands.append({"handle": QuestCast.FORCED_DUEL_ARGS[0][1], "kind": 4,
					"offset": QuestCast.FORCED_DUEL_OFFSET})
				return true
			if rec.has("group_attack_plan"): return host.group_script_attack(rec, true)
			if rec.has("positioned_packet"):
				return host.script_attack(a, true, rec["positioned_packet"])
			return host.script_attack(a, true)
		OP_USE_OBJECT:
			return host.queue_region16_door(rec, true)
		OP_RETYPE_NPC:
			return host.retype_region19_actor(rec, true)
		OP_RESET_VAR_BIT:
			return host.reset_var_bit(str(a[0][1]), int(a[1][1]))
		OP_ANIM_MODE:
			return host.set_anim_mode()
		OP_ANIM_MODE_INTERRUPT:
			return host.set_anim_mode(true)
		OP_PLAY_MODE:
			return host.set_play_mode(a)
		OP_DELETE_TIMER:
			return host.delete_calendar_timer(int(a[0][1]))
		OP_CAST_EFFECT:
			if rec.get("offset") == 1701014: return host.daemon_opening_pulse(rec,true)
			if QuestCast.is_chapter_pulse(rec.get("offset", -1)):
				return host.chapter_pulse(rec, true)
			if a.size() == 5: return host.ritual_ground_effect(a, true)
			return host.queue_ritual_effect(a, true)
		OP_SET_FOCUS:
			return host.set_script_focus(a, true)
		OP_ACTOR_WAIT:
			return host.queue_actor_wait(a, true)
		OP_ACTOR_ANIMATION:
			if rec.get("offset") == 1700990: return host.daemon_opening_animation(rec,true)
			return host.queue_actor_animation(a, true)
		OP_DIALOG:
			return host.request_dialogue(str(a[0][1]))
		OP_NPC_DIALOGUE:
			return host.daemon_unbound_dialogue(rec)
		OP_SPAWN_VALUES:
			return host.spawn_values(a)
		OP_GAME_ACTIVE:
			return host.game_active(int(a[0][1]) if not a.is_empty() else 1)
		OP_INFO_PLAYER:
			return host.info_player(a)
	return true


## Every opcode a span uses, for a caller deciding whether it can run the hook
## before committing to it.
func opcodes(code: PackedByteArray, offset: int, length: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for r: Dictionary in decode(code, offset, length):
		out.append(int(r["op"]))
	return out


## True when every opcode in the span is implemented.
func can_run(code: PackedByteArray, offset: int, length: int) -> bool:
	if length == 0:
		return true
	var ops := opcodes(code, offset, length)
	if ops.is_empty():
		return false
	for op in ops:
		if not IMPLEMENTED.has(op):
			return false
	return true
