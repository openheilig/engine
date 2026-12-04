extends RefCounted
## The initializer produces an atomic birth plan, not an already-playable
## scene. Plan references are local handles, not saved retail object IDs.

const Source := preload("res://formats/armalion_source.gd")
const Machine := preload("res://world/armalion_acs_vm.gd")
const OK_RPC := {"ok": true}
const PLACEMENT_PARTICLE_COUNT := 40
const PLACEMENT_RANDOM_DRAWS := PLACEMENT_PARTICLE_COUNT * 6
var _source: Source
var _actors: Array[Dictionary] = []
var _lookup: Dictionary[int, int] = {}
var _lookup_capacity: int
var _reference_base := 0
var _external_refs: Dictionary[int, bool] = {}
var _retired := PackedInt64Array()
var _quest_flags: Dictionary


func _init(source: Source) -> void:
	_source = source
	_lookup_capacity = 4096 if source.build == "2001-12-11" else 1024


static func prepare(source: Source, registry: ActorRegistry = null, selected: Dictionary = {}) -> Dictionary:
	# Both engines call the name lookup even when it resolves to entry zero.
	return _prepare(source, source.script_id("init"), {}, registry, selected)


## US September 463F1B / base and DE 45F3A6 and December 4797EB.
static func prepare_selected_character(source: Source, type: int) -> Dictionary:
	var september := source.build == "2001-09-20"
	var settings := source.september_character_settings(type) if september else source.december_character_settings(type)
	if settings.is_empty(): return _refuse("not an original Armalion character selection")
	var geometry := source.start_geometry()
	var figure := source.item_definition_by_id(type)
	if geometry.is_empty() or figure.get("category") != 3 or figure["model"].is_empty():
		return _refuse("the selected character lacks its original position or body")
	if geometry["patch"]["flags"] != 0 or not source.armalion_base_floor_open(geometry["patch"]):
		return _refuse("the selected character requires open base ground with no extra support")
	var facing := source.actor_facing_rule(type, figure["raw"])
	if not facing.has("degrees"):
		return _refuse("the selected character lacks its original facing")
	var worn := {}
	var inventory := PackedInt32Array()
	match type:
		1: # 4792F0
			var metal := source.starter_armor(source.item_definition_by_id(262 if september else 3082), type, 1)
			if metal.is_empty():
				return _refuse("the Amazon lacks its original body armor")
			worn[1] = metal
			inventory = PackedInt32Array([171, 182, 188, 384, 385, 386, 387]) if september \
				else PackedInt32Array([1755, 1766, 1772, 1728, 3085, 3086, 3087, 3088])
		2: # 47939F
			inventory = PackedInt32Array([171, 182, 188, 172, 390, 391, 392, 393]) if september \
				else PackedInt32Array([1755, 1712, 1772, 1756, 1715, 1717, 1720, 1726, 1731,
					1732, 1764, 1766, 3145, 3146, 3147, 3148, 4864, 4864, 1754])
		11, 12: # 479547
			inventory = PackedInt32Array([128 if september else 1712])
		# The four staff-only cases do not request inventory insertions.
	var hand := (140 if september else 1724) if type == 2 else (
		(131 if september else 1715) if type >= 3 and type <= 10 else (145 if september else 1729))
	var slot := 9 if september and type in [7, 8] else 10
	var weapon := source.weapon_attachment(source.item_definition_by_id(hand), slot)
	if weapon.is_empty(): return _refuse("the selected character lacks its original hand attachment")
	worn[slot] = weapon
	for id: int in inventory:
		if source.item_definition_by_id(id).is_empty(): return _refuse("missing original starter item")
	return {"ok": true, "type": type, "position": geometry["position"], "model": figure["model"],
		"birth_facing": facing, "character_settings": settings, "support": {"ref": 0, "layer": 0},
		"life": source.initial_actor_life(type), "equipment": worn, "inventory": inventory}


static func prepare_sector(source: Source, coordinates: Vector2i, initial_lookup: Dictionary,
		registry: ActorRegistry = null, entering := true, quest_flags: Dictionary = {}) -> Dictionary:
	if source.build != "2001-12-11" or not source.has_sector(coordinates):
		return _refuse("December sector has no patch directory entry")
	var name := ("onSectorEnter%03d%03d" if entering else "onSectorExit%03d%03d") % [coordinates.x, coordinates.y]
	return _prepare(source, source.script_id(name), initial_lookup, registry, {}, quest_flags)


static func _prepare(source: Source, id: int, initial_lookup: Dictionary,
		registry: ActorRegistry = null, selected: Dictionary = {}, quest_flags: Dictionary = {}) -> Dictionary:
	var admission := stage(source, initial_lookup, registry)
	if not admission["ok"]: return admission
	var staged = admission["planner"]
	staged._quest_flags = quest_flags
	if not selected.is_empty(): staged._actors.append(selected)
	var executed := Machine.run(source.script_instructions(id), staged._rpc)
	return staged.finish_plan(registry) if executed["ok"] else executed


static func stage(source: Source, initial_lookup: Dictionary, registry: ActorRegistry) -> Dictionary:
	if not source.error.is_empty(): return _refuse(source.error)
	var staged = new(source)
	if registry != null:
		staged._reference_base = registry.next_id() - 1
	for key: Variant in initial_lookup:
		if not key is int or key < 0 or key >= staged._lookup_capacity or not initial_lookup[key] is int:
			return _refuse("invalid Armalion lookup binding")
		var bound: int = initial_lookup[key]
		if bound in [0, -1]: continue
		var actor := registry.get_actor(bound) if registry != null and bound > 0 else null
		if actor == null or actor.native_runtime.get("armalion_build") != source.build:
			return _refuse("Armalion lookup has no live actor in this content profile")
		staged._external_refs[bound] = true
	staged._lookup.assign(initial_lookup)
	return {"ok": true, "planner": staged}


func finish_plan(registry: ActorRegistry) -> Dictionary:
	if registry != null and _actors.size() > ActorRegistry.MAX_ACTORS - registry.count() + _retired.size():
		return _refuse("original actor effects exceed the live registry capacity")
	for actor: Dictionary in _actors:
		actor["life"] = _source.initial_actor_life(actor["type"], actor.get("level"))
	return {"ok": true, "actors": _actors, "lookup": _lookup, "retired": _retired}


func _rpc(name: String, args: Array) -> Dictionary:
	if name == "item_createOnPatch" or (name == "item_createOnPatchX" and _source.build == "2001-09-20"):
		var type := _source.item_definition(args[0])
		var cell := Vector2i(args[1], args[2])
		var patch := _source.world_patch(cell)
		if type.get("category") != 3 or type["model"].is_empty() or patch.is_empty() or args[3] not in [0, 1, 2]:
			return _refuse("authored birth lacks an original creature, model or patch at %s" % cell)
		var facing := _source.actor_facing_rule(type["type"], type["raw"])
		if facing.is_empty():
			return _refuse("initializer birth has no owned facing rule")
		var support := _source.support_binding(cell, patch, args[3])
		if support.is_empty() or (args[3] > 0 and _source.world_patch(cell, args[3]).is_empty()):
			return _refuse("no original layer %d support at %s" % [args[3], cell])
		_actors.append({"type": type["type"], "position": Movement.cell_center(cell),
			"model": type["model"], "patch": patch, "birth_facing": facing,
			"placement_argument": args[3], "support": support, "equipment": {}})
		if name == "item_createOnPatchX": _actors[-1]["placement_effect"] = 793
		return {"ok": true, "r0": _reference_base + _actors.size()}
	if name == "item_getLookup":
		if args[0] < 0 or args[0] >= _lookup_capacity: return _refuse("lookup is outside this build's table")
		# December clears the table to zero; selected retirements write -1,
		# which the original sector predicate treats differently from zero.
		return {"ok": true, "r0": _lookup.get(args[0], 0)}
	if name == "item_setLookup":
		if args[0] < 0 or args[0] >= _lookup_capacity or not _owns(args[1]):
			return _refuse("initializer lookup does not name an original staged actor")
		# Native 44F770 replaces an existing slot but does not remove its actor.
		_lookup[args[0]] = args[1]
		return OK_RPC
	if name == "item_destroy" and _source.build == "2001-12-11":
		var reference: int = args[0]
		if reference == 0 or reference == -1: return OK_RPC
		if not _external_refs.has(reference):
			return _refuse("sector exit does not own the original actor reference")
		_external_refs.erase(reference)
		_retired.append(reference)
		# 47EF50 -> 461630 -> 4642A0 clears every alias to this actor, not
		# an authored permanent -1 marker or another actor's reference.
		for key: int in _lookup:
			if _lookup[key] == reference: _lookup[key] = 0
		return OK_RPC
	if name == "questCheckFlagAnd" and _source.build == "2001-12-11":
		var index: int = args[0]
		var mask: int = args[1]
		if index < 0 or index >= 255: return _refuse("quest flag is outside the original table")
		# 470FF0 accepts only when every queried bit is present.
		return {"ok": true, "r0": int((int(_quest_flags.get(index, 0)) & mask) == mask)}
	if not _owns(args[0]): return _refuse("initializer RPC lost its register-mode actor")
	var actor := _actors[args[0] - _reference_base - 1]
	match name:
		"creature_setDialog":
			var id := _source.script_id(args[1])
			# Native 47FD30 stores the lookup result, including ID0 on absence.
			actor["dialogue"] = id
		"creature_onDeath":
			# September 46AD2C stores the owned function, not the function-name string.
			actor["on_death"] = _source.script_id(args[1])
		"creature_setLevel": actor["level"] = int(args[1])
		"creature_setFacing": actor["facing_degrees"] = int(args[1])
		"creature_setBehaviour": actor["behaviour_event6"] = args.slice(1)
		"creature_setAlliance": actor.get_or_add("alliance", []).append(args.slice(1))
		"creature_equipItem":
			var definition := _source.item_definition(args[2])
			var slot: int = args[1]
			var item := _source.weapon_attachment(definition, slot)
			if item.is_empty() or actor["equipment"].has(slot):
				return _refuse("initializer equip lacks a qualified prototype weapon or hand slot")
			actor["equipment"][slot] = item
		_: return _refuse("unqualified initializer RPC: " + name)
	return OK_RPC


func _owns(reference: int) -> bool:
	return reference > _reference_base and reference <= _reference_base + _actors.size()


static func _refuse(message: String) -> Dictionary:
	return {"ok": false, "error": message}
