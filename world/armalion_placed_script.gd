extends RefCounted
## September's already-placed callbacks. World crossings supply the original
## static id and sector; this owns only admitted script consequences.

const Source := preload("res://formats/armalion_source.gd")
const TriggerState := preload("res://formats/triggers.gd")
const Machine := preload("res://world/armalion_acs_vm.gd")
const BirthPlanner := preload("res://world/armalion_bootstrap.gd")
const OK_RPC := {"ok": true}
var triggers: TriggerState
var _source: Source
var _locale: String


func _init(source: Source, locale: String, state: TriggerState) -> void:
	_source = source
	_locale = locale
	triggers = state


func enter(static_id: int, sector_id: int, quest_flags: Dictionary, stats := PackedByteArray(),
		registry: ActorRegistry = null, lookup: Dictionary = {}) -> Dictionary:
	if triggers == null or _locale not in ["us", "de"]:
		return {"ok": false, "error": "placed callbacks require the owned September trigger and locale"}
	var placed := _source.static_script(static_id)
	if placed.get("sector") != sector_id or placed.get("id", 0) == 0:
		return {"ok": false, "error": "static has no authored callback in this sector"}
	return _run(placed["id"], quest_flags, stats, {}, {}, 0, registry, lookup)


func talk(id: int, quest_flags: Dictionary, rng: int, stats: PackedByteArray) -> Dictionary:
	if id <= 0 or triggers == null or _locale not in ["us", "de"]:
		return {"ok": false, "error": "actor has no original September dialogue"}
	return _run(id, quest_flags, stats, {"rng": rng, "rows": [], "choices": {}, "active": false})


func choose(id: int, quest_flags: Dictionary, chat: Dictionary, answer: int, stats: PackedByteArray,
		registry: ActorRegistry, lookup: Dictionary) -> Dictionary:
	if not chat.get("choices", {}).has(answer):
		return {"ok": false, "error": "answer is not one of the original dialogue choices"}
	var next := chat.duplicate(true)
	next["choices"].clear()
	return _run(id, quest_flags, stats, next, chat["suspended"], answer, registry, lookup)


func callback(id: int, quest_flags: Dictionary, stats: PackedByteArray, registry: ActorRegistry,
		lookup: Dictionary) -> Dictionary:
	return _run(id, quest_flags, stats, {}, {}, 0, registry, lookup)


func _run(script_id: int, quest_flags: Dictionary, stats: PackedByteArray,
		chat: Dictionary = {}, suspended: Dictionary = {}, answer: int = 0,
		registry: ActorRegistry = null, lookup: Dictionary = {}) -> Dictionary:
	var world := {"triggers": {}, "flags": quest_flags.duplicate(), "diary": [], "stats": stats,
		"registry": registry, "lookup": lookup}
	var streams: Array[AudioStreamMP3] = []
	var effects: Array[AudioStreamMP3] = []
	var notices: Array[String] = []
	var executed := Machine.run(_source.script_instructions(script_id),
		_rpc.bind(world, streams, effects, notices, chat), suspended, answer)
	if not executed["ok"]: return executed
	if executed.has("suspended") and (not chat.get("active", false) or chat["choices"].is_empty()):
		return {"ok": false, "error": "original dialogue waits without a selectable response"}
	if world.has("planner"):
		var plan: Dictionary = world["planner"].finish_plan(registry)
		if not plan["ok"]: return plan
		world["birth_plan"] = plan
	for id: int in world["triggers"]:
		triggers.replace_state(id, world["triggers"][id])
	var result := {"ok": true, "speech": streams, "effects": effects, "notices": notices}
	if world["flags"] != quest_flags: result["quest_flags"] = world["flags"]
	if not world["diary"].is_empty(): result["diary"] = world["diary"]
	if world["stats"] != stats: result["stats"] = world["stats"]
	if world.has("birth_plan"): result["birth_plan"] = world["birth_plan"]
	if world.has("music"): result["music"] = world["music"]
	for field: String in ["timers", "scene", "actor_changes"]:
		if world.has(field): result[field] = world[field]
	if not chat.is_empty():
		result["rng"] = chat["rng"]
		result["dialogue"] = {}
		if executed.has("suspended"):
			chat["suspended"] = executed["suspended"]
			result["dialogue"] = chat
	return result


func _stage_live_actor(name: String, operands: Array, world: Dictionary) -> Dictionary:
	var registry: ActorRegistry = world["registry"]
	var actor := registry.get_actor(operands[0]) if registry != null else null
	if actor == null or actor.hp <= 0 or actor.native_runtime.get("armalion_build") != _source.build:
		return {"ok": false, "error": "authored actor change lost its original live referent"}
	var update: Dictionary = world.get_or_add("actor_changes", {}).get_or_add(actor.id, {})
	match name:
		"creature_setDialog":
			update["dialogue"] = _source.script_id(operands[1])
		"creature_morph":
			var figure := _source.item_definition_by_id(operands[1])
			if figure.get("category") != 3 or figure["model"].is_empty():
				return {"ok": false, "error": "morph lacks its original body"}
			update["type"] = operands[1]
			update["model"] = figure["model"]
			update.erase("alliance")
		"creature_setLevel":
			update["life"] = _source.initial_actor_life(update.get("type", actor.native_type), operands[1])
		"creature_setAlliance":
			update.get_or_add("alliance", []).append(operands.slice(1))
	return OK_RPC


func _rpc(name: String, operands: Array, world: Dictionary, streams: Array[AudioStreamMP3],
		effects: Array[AudioStreamMP3], notices: Array[String], chat: Dictionary) -> Dictionary:
	match name:
		"scriptTimed":
			var id := _source.script_id(operands[0])
			var length: int = operands[1]
			if id <= 0 or length < 0 or length > 600000 or operands[2] != 0:
				return {"ok": false, "error": "unowned original timed callback"}
			world.get_or_add("timers", []).append([id, float(length) / 1000.0])
		"view_setLocked":
			if operands[0] not in [0, 1, 2]: return {"ok": false, "error": "invalid original viewport lock"}
			world.get_or_add("scene", {})["lock"] = operands[0]
		"view_setPosition":
			var point := Vector2i(operands[0], operands[1])
			var cell := Vector2i(float(point.x) / 96.0 + float(point.y) / 48.0,
				float(point.y) / 48.0 - float(point.x) / 96.0)
			if operands[2] != 32 or _source.world_patch(cell).is_empty():
				return {"ok": false, "error": "unowned original active viewport center"}
			world.get_or_add("scene", {})["center"] = point
		"engine_setMode":
			if operands[0] != 1 or operands[1] not in [0, 1]:
				return {"ok": false, "error": "unqualified original scene control mode"}
			world.get_or_add("scene", {})["locked"] = operands[1] == 1
		"item_getLookup":
			if operands[0] < 0 or operands[0] >= 1024: return {"ok": false, "error": "unowned original lookup"}
			if world.has("planner"): return world["planner"]._rpc(name, operands)
			return {"ok": true, "r0": int(world["lookup"].get(operands[0], 0))}
		"creature_setDialog", "creature_morph", "creature_setLevel", "creature_setAlliance":
			if world.has("planner") and world["planner"]._owns(operands[0]):
				return world["planner"]._rpc(name, operands)
			return _stage_live_actor(name, operands, world)
		"item_createOnPatch", "item_createOnPatchX", "item_setLookup", "creature_equipItem", "creature_onDeath":
			if world["registry"] == null: return {"ok": false, "error": "authored actor effects have no live registry"}
			if not world.has("planner"):
				var stage := BirthPlanner.stage(_source, world["lookup"], world["registry"])
				if not stage["ok"]: return stage
				world["planner"] = stage["planner"]
			return world["planner"]._rpc(name, operands)
		"playMusic":
			var slot: int = operands[0]
			if slot not in [2, 4]: return {"ok": false, "error": "unqualified September authored music slot"}
			var stream := _source.sound_stream(_locale, slot)
			if stream == null or not stream.resource_name.begins_with("MUSIC_"):
				return {"ok": false, "error": "original music slot is unavailable"}
			world["music"] = {"slot": slot, "stream": stream}
		"randomRange":
			if chat.is_empty() or operands[0] > operands[1] or operands[0] < -32768 or operands[1] > 32767:
				return {"ok": false, "error": "unowned ACS random range"}
			var seed := (214013 * int(chat["rng"]) + 2531011) & 0xffffffff
			chat["rng"] = seed
			return {"ok": true, "r0": int(operands[0]) + ((seed >> 16) & 0x7fff) % (int(operands[1]) + 1 - int(operands[0]))}
		"dialogMgr_setEnable", "dialogMgr_reset":
			if chat.is_empty() or (name == "dialogMgr_setEnable" and (operands[0] not in [0, 1] or operands[1] not in [0, 1])):
				return {"ok": false, "error": "invalid original dialogue state command"}
			chat["rows"].clear()
			chat["choices"].clear()
			if name == "dialogMgr_setEnable": chat["active"] = operands[0] != 0
		"console_getInput":
			if not chat.get("active", false):
				return {"ok": false, "error": "original console input has no open dialogue"}
			return {"ok": true, "wait": true}
		"questCheckFlagAnd", "questSetFlag":
			var word: int = operands[0]
			var mask: int = operands[1]
			if word < 0 or word >= 255: return {"ok": false, "error": "unowned quest flag"}
			var state: int = world["flags"].get(word, 0)
			if name == "questCheckFlagAnd": return {"ok": true, "r0": int((state & mask) == mask)}
			# 45A140 skips completed/failed words and returns one only on reward dispatch.
			if (state & 0x180) != 0: return {"ok": true, "r0": 0}
			if (mask & 0x80) != 0: return {"ok": false, "error": "quest reward dispatch is unqualified"}
			world["flags"][word] = state | mask
			return {"ok": true, "r0": 0}
		"creature_addExperience":
			if operands[0] != 1: return {"ok": false, "error": "original XP referent is not the selected actor"}
			var updated := _source.september_add_experience(world["stats"], operands[1])
			if updated.is_empty(): return {"ok": false, "error": "original experience award lacks the selected class settings"}
			world["stats"] = updated
		"diary_logQuest":
			if operands[0] != 2 or operands[1] not in [0, 1] or operands[2] <= 0 or operands[2] >= 255 \
					or operands[3] != 0 or _source.september_text_resource(operands[4]).is_empty():
				return {"ok": false, "error": "unowned original diary entry"}
			world["diary"].append(operands.duplicate())
		"trigger_chkState", "trigger_setState", "trigger_resetState":
			var id: int = operands[0]
			var mask: int = operands[1]
			if not triggers.has_trigger(id) or mask < 0 or mask > 0xffff:
				return {"ok": false, "error": "unowned trigger or mask"}
			var row := triggers.record(id)
			if row["self"] != id or (int(row["flags"]) & 0x44) != 0:
				return {"ok": false, "error": "special trigger dispatch is unqualified"}
			var state: int = world["triggers"].get(id, row["state"])
			if name == "trigger_chkState":
				return {"ok": true, "r0": int((state & mask) != 0)}
			if name == "trigger_resetState" and (mask & 0x4000) != 0:
				return {"ok": false, "error": "unlocking a timed trigger is unqualified"}
			if (state & 0x4000) == 0:
				world["triggers"][id] = state & ~mask if name == "trigger_resetState" else state | mask
		"playSpeechResource":
			var stream := _source.sound_stream(_locale, operands[0])
			if stream == null: return {"ok": false, "error": "owned speech slot is unavailable"}
			streams.append(stream)
		"playSfx":
			if operands[1] != 1 or operands[2] != 0:
				return {"ok": false, "error": "unqualified placed effect playback flags"}
			var slot := _source.september_sound_id(_locale, operands[0])
			if slot < 0: return {"ok": false, "error": "owned named-sound bank is unavailable"}
			if slot == 0 or slot >= 1107: return OK_RPC
			var stream := _source.sound_stream(_locale, slot)
			if stream == null: return {"ok": false, "error": "owned named-sound slot is unavailable"}
			effects.append(stream)
		"printTextResource":
			var slot: int = operands[2]
			var text := _source.september_text_resource(operands[0])
			if text.is_empty(): return {"ok": false, "error": "original text resource is unavailable"}
			if operands.slice(1) == [2, 0, 0]:
				notices.append(text)
			elif operands[1] == 3 and operands[3] == 0 and slot >= 0 and slot <= 16 and chat.get("active", false):
				if slot == 0: chat["rows"].append(operands[0])
				else: chat["choices"][slot] = operands[0]
			else:
				return {"ok": false, "error": "unqualified original text output mode"}
		_: return {"ok": false, "error": "unqualified placed callback RPC: " + name}
	return OK_RPC
