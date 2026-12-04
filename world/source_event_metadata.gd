class_name SourceEventMetadata
extends RefCounted
## Native event geometry, not pathfinding or a profile-derived permission.
## LGP 8307F80 -> 824560A -> 824565C -> 8230C90. Queries retain no actor
## state and never temporarily overwrite flags500/currenttarget601 as C does.
## Ground cItemBase targets need position/reference/support, NOT a profile.

const SOURCE := "LGP:8307F80/824560A/824565C/8230C90"
## 8799460, eight interleaved signed XY pairs. ELF LOAD2 maps VA-file by
## 0x08049000: private linux1002 binary file+0x750460, not +0x751460.
const RING := [Vector2i(0, -1), Vector2i(1, -1), Vector2i(1, 0), Vector2i(1, 1),
	Vector2i(0, 1), Vector2i(-1, 1), Vector2i(-1, 0), Vector2i(-1, -1)]
const Ambient := preload("res://world/ambient_state.gd")

var _registry: ActorRegistry
var _interior: Interior
var _walk: Walkable
var _items: Sacred.Items
var _creatures: Sacred.Creatures
var _factions: Sacred.Factions
var _statics: Sacred.Statics
var _context: Dictionary
var _ambient: Ambient

func _init(registry: ActorRegistry, interior: Interior, walk: Walkable,
		items: Sacred.Items, creatures: Sacred.Creatures, factions: Sacred.Factions,
		statics: Sacred.Statics, context: Dictionary, ambient: Ambient = null) -> void:
	_registry = registry
	_interior = interior
	_walk = walk
	_items = items
	_creatures = creatures
	_factions = factions
	_statics = statics
	_context = context
	_ambient = ambient

func event(source: ActorState, target: ActorState, allow_attack_privilege: bool = true) -> Dictionary:
	if source == null or target == null or _registry == null or _interior == null \
			or _walk == null or _items == null or _creatures == null or _statics == null:
		return _error("unbound session registry/native readers/interior/walkability")
	if source.native_reference <= 0 or target.native_reference <= 0 \
			or not source.native_movement.positioned or not target.native_movement.positioned:
		return _error("event endpoints lack genuine native reference/accepted position")
	if not _items.has_definition(source.native_type) or not _items.has_definition(target.native_type):
		return _error("event endpoint native definition is unavailable")
	if not _context.get("global_flags") is int:
		return _error("global_flags8906CC8 runtime context is unavailable")
	if (int(_context["global_flags"]) & 4) != 0:
		return _error("global_flags8906CC8 bit4 hero collision privilege is unsupported")
	var reason := _runtime_fields(source, ["flags500", "flags512", "flags695", "state336", "action96"])
	if reason != "": return _error(reason)
	if not source.native_runtime.get("effects") is Array:
		return _error("8230C90 actual mover effect vector is unavailable")
	var bypass := _crowd_bypass(source)
	if bypass.has("error"): return bypass
	var start := Movement.native_cell(source.native_movement.world_position)
	var goal := Movement.native_cell(target.native_movement.world_position)
	# Acquisition (819459A) selects a11=1 for creatures. Ordinary
	# pursuit handoff, swing entry, and item pickup select a11=0.
	var attack := allow_attack_privilege and _items.category_of(target.native_type) in [2, 3, 32]
	var event_flags := int(source.native_runtime["flags500"]) | (0x200000 if attack else 0)
	var result := _traverse(source, target.native_reference, start, goal, bool(bypass["bypass"]), event_flags)
	if result.has("error"): return result
	result.merge({"source": SOURCE, "source_reference": source.native_reference,
		"target_reference": target.native_reference, "source_cell": start,
		"target_cell": goal, "support_layer": source.support_layer, "flags500_operand": event_flags,
		"a11": 1 if attack else 0}, true)
	return result

## Ordinary boot writes the global explicitly, before loading Balance.txt:
## linux1002 00010:2479. Restored/explicit live flags take precedence.
## A curve is only supplied from a real threshold table, never a guessed zero.
## 8134A18:7297-7334 searches UniqueThreshold then inserts exact IEEE defaults.
static func source_context(readers: Dictionary, runtime: Dictionary) -> Dictionary:
	var out := {"global_flags": 0, "global_flags_source": "LGP:00010:2479 ordinary boot"}
	if runtime.has("global_flags"):
		if not runtime["global_flags"] is int:
			return {"error": "8906CC8 runtime global flags are not an integer"}
		out["global_flags"] = runtime["global_flags"]
		out["global_flags_source"] = "live/restored 8906CC8"
	if runtime.has("query868") and (runtime["query868"] is float or runtime["query868"] is int) \
			and float(runtime["query868"]) == 0.0:
		out["skill868_curve_not_selected"] = true
		out["skill868_curve_source"] = "LGP:query868=0; curve8134A18 has no selected contribution"
		return out
	var thresholds: Variant = readers.get("unique_thresholds")
	if readers.has("balance"):
		var balance: Variant = readers["balance"]
		if not balance is Sacred.Balance:
			return {"error": "8134A18 requires the owned Balance reader"}
		var indexed: Dictionary = balance.unique_thresholds()
		if indexed.has("error"): return indexed
		thresholds = indexed["entries"]
	if not thresholds is Dictionary:
		return {"error": "8134A18 selected query868 requires the actual UniqueThreshold table"}
	var curve: Variant = thresholds.get(868)
	if not thresholds.has(868):
		out["skill868_curve"] = Vector3(100.0, 100.0, 90.0)
		out["skill868_curve_source"] = "LGP:8134A18:7312-7317 absent868 exact bits 42c80000/42c80000/42b40000"
	elif curve is Vector3 and curve.is_finite():
		out["skill868_curve"] = curve
		out["skill868_curve_source"] = "live UniqueThreshold868 via8134A18"
	else:
		return {"error": "8134A18 UniqueThreshold868 record is not a finite native curve"}
	return out

## Source integer error accumulator and its TWO ordered ring scans around a
## blocked cell. This is deliberately not Bresenham-with-corner-veto or AStar.
func _traverse(source: ActorState, target_ref: int, start: Vector2i,
		goal: Vector2i, bypass: bool, flags500: int) -> Dictionary:
	var cursor := start
	var previous := Vector2i.ZERO # 8307F80 v25/v24 initialize to zero.
	var dx := absi(goal.x - start.x)
	var dy := absi(goal.y - start.y)
	var sx := -1 if goal.x < start.x else 1
	var sy := -1 if goal.y < start.y else 1
	var major := maxi(dx, dy)
	var accumulator := major / 2
	var steps := 0
	var admitted := _admit(source, target_ref, cursor, bypass, flags500)
	if admitted.has("error"): return admitted
	var recovering := not bool(admitted["open"])
	if not recovering and major == 0: return {"los": true}
	while true:
		if not recovering:
			previous = cursor
			if accumulator >= dx:
				accumulator -= dx
				cursor.y += sy
			else:
				accumulator += dy
				cursor.x += sx
				if accumulator >= dx:
					accumulator -= dx
					cursor.y += sy
			admitted = _admit(source, target_ref, cursor, bypass, flags500)
			if admitted.has("error"): return admitted
			if bool(admitted["open"]) or cursor == goal:
				steps += 1
				if steps >= major: return {"los": true}
				continue
		# LABEL_19: step past the failed cell before scanning either ring arc.
		var blocked := cursor
		if accumulator >= dx:
			accumulator -= dx
			cursor.y += sy
		else:
			accumulator += dy
			cursor.x += sx
			if accumulator >= dx:
				accumulator -= dx
				cursor.y += sy
		steps += 1
		admitted = _admit(source, target_ref, cursor, bypass, flags500)
		if admitted.has("error"): return admitted
		if not bool(admitted["open"]) and cursor != goal: return {"los": false}
		var direction := RING.find(previous - blocked)
		if direction < 0: return {"los": false}
		var first_arc_clear := true
		for index in 8:
			var corner: Vector2i = blocked + RING[(direction + index) % 8]
			admitted = _admit(source, target_ref, corner, bypass, flags500)
			if admitted.has("error"): return admitted
			if not bool(admitted["open"]) and corner != goal:
				first_arc_clear = false
				break
			if corner == cursor: break
		if not first_arc_clear:
			for index in range(7, -1, -1):
				var corner: Vector2i = blocked + RING[(direction + index) % 8]
				admitted = _admit(source, target_ref, corner, bypass, flags500)
				if admitted.has("error"): return admitted
				if not bool(admitted["open"]) and corner != goal: return {"los": false}
				if corner == cursor: break
		if cursor == goal: return {"los": true}
		recovering = false
	return _error("8307F80 traversal did not reach its native return")

## 82454EA: a release on the same parent uses the current support. A
## different parent is selected by the lowest bit of the old trigger word.
func dismount_release(source: ActorState, raw: Vector2i) -> Dictionary:
	if source == null or not source.native_movement.positioned or _interior == null or _walk == null \
			or _statics == null or _items == null or _creatures == null or _registry == null:
		return _error("dismount release lacks its live placement owners")
	var missing := _runtime_fields(source, ["flags500", "flags512", "state336", "action96"])
	if not missing.is_empty():
		return _error(missing)
	var cell := Movement.native_cell(raw)
	var support := source.support_ref
	if support != 0:
		var current := _interior.parent_for_cell(Movement.native_cell(source.native_movement.world_position))
		var target := _interior.parent_for_cell(cell)
		if current.get("id", 0) != target.get("id", 0):
			if current.is_empty():
				var child := _statics.get_object(support)
				current = _statics.get_object(int(child.get("parent", 0)))
			var trigger_id := int(current.get("trigger", -1))
			if _interior.triggers == null or not _interior.triggers.has_trigger(trigger_id):
				return _error("dismount release lacks the current parent trigger")
			var mask := _interior.state(trigger_id)
			var ordinal := 0
			while mask != 0 and (mask & 1) == 0:
				ordinal += 1
				mask >>= 1
			support = _interior.substate(int(target["id"]), ordinal) if not target.is_empty() else 0
	var bypass := _crowd_bypass(source)
	if bypass.has("error"):
		return bypass
	return _admit(source, 0, cell, bool(bypass["bypass"]), int(source.native_runtime["flags500"]), support)


func _admit(source: ActorState, target_ref: int, cell: Vector2i, bypass: bool, flags500: int,
		support_override: int = -1) -> Dictionary:
	var base := _interior.cell_data(cell)
	if base.size() != Sacred.CELL: return {"open": false}
	var special := (int(source.native_runtime["flags512"]) & 8) != 0 or (flags500 & 0xf0) != 0
	var creature := _creature_definition(source.native_type)
	if creature.has("error"): return creature
	special = special or source.native_reference > 16 and int(creature["class"]) == 4
	# 824565C uses the BASE low nibble here, before any child-grid query.
	var cls := int(base[31]) & 15
	if special and (cls == 3 or cls >= 5 and cls <= 8): return {"open": false}
	var support := support_override
	if support < 0:
		support = _interior.support_ref_at(cell, source.support_layer) if source.support_layer != 0 else 0
	var data := _interior.cell_data(cell, support) if (base[30] & 1) != 0 else base
	if data.size() != Sacred.CELL: return {"open": false}
	var category := _items.category_of(source.native_type)
	if source.native_type == 1879 or category == 32:
		return _error("8230C90 type1879/category32 admission privilege is unsupported")
	# 8230C90's selected class2 branch reads the actual four side bytes.
	# A script override is evaluated AFTER that branch, as in native code.
	var open := _walk.is_open_at_support(cell.x, cell.y, support if (base[30] & 1) != 0 else 0, source.support_layer)
	var trigger := _interior.triggers.script_trigger_at(cell, source.support_layer) if _interior.triggers != null else -1
	if support_override >= 0:
		open = (_interior.state(trigger) & 1) != 0 if trigger >= 0 else Walkable._open_flags(data[30], data[31])
	if trigger >= 0:
		if not open and (flags500 & 0x200000) != 0 and source.support_layer == 0:
			var sector := Movement.native_cell(source.native_movement.world_position) / Sacred.SECT
			open = not _interior._world.sector_has_room(sector)
	elif (data[31] & 15) == 2:
		var privilege := (flags500 & 0x200000) != 0
		if not privilege:
			var effect_query := _effect_code(source, 1094)
			if effect_query.has("error"): return effect_query
			privilege = bool(effect_query["selected"])
		if privilege:
			open = data[16] <= 1 or data[17] <= 1 or data[18] <= 1 or data[19] <= 1
	if not open: return {"open": false}
	if bypass: return {"open": true}
	if (base[30] & 1) != 0:
		var parent := _interior.parent_for_cell(cell)
		if parent.is_empty(): return {"open": true} # Native null PAR skips crowd scan.
		for child: Dictionary in _statics.chain(int(parent["child_head"])):
			var child_data := _interior.cell_data(cell, int(child["id"]))
			if child_data.size() != Sacred.CELL: break # 824565C:20011-20012.
			var crowd := _crowd(source, target_ref, cell, int(child["id"]), flags500)
			if crowd.has("error") or not bool(crowd["open"]): return crowd
	else:
		var crowd := _crowd(source, target_ref, cell, 0, flags500)
		if crowd.has("error") or not bool(crowd["open"]): return crowd
	return {"open": true}

func _crowd(source: ActorState, target_ref: int, cell: Vector2i, support: int, flags500: int) -> Dictionary:
	var occupants: Array[ActorState] = []
	for id: int in _registry.ids():
		var actor := _registry.get_actor(id)
		if actor.native_movement.positioned and actor.support_ref == support \
				and Movement.native_cell(actor.native_movement.world_position) == cell \
				and (actor.native_flags & 2) == 0 and not actor.is_attached_rider() \
				and not actor.native_runtime.has("ritual_carrier"):
			occupants.append(actor)
	# 811577A prepends on every actual cell/support entry. The world owner
	# retains that ordinal across saves; registry allocator order is NOT it.
	if occupants.size() > 1:
		var orders: Dictionary = {}
		for actor: ActorState in occupants:
			if not actor.native_runtime.get("cell_entry_order") is int:
				return _error("824565C cell+8 chain lacks native cell_entry_order")
			var order := int(actor.native_runtime["cell_entry_order"])
			if order <= 0 or orders.has(order):
				return _error("824565C cell+8 chain has invalid/duplicate insertion order")
			orders[order] = true
		occupants.sort_custom(func(a: ActorState, b: ActorState) -> bool:
			return int(a.native_runtime["cell_entry_order"]) > int(b.native_runtime["cell_entry_order"]))
	for actor: ActorState in occupants:
		if actor.native_reference <= 0: return _error("cell+8 occupant lacks native source reference")
		var category := _items.category_of(actor.native_type)
		if category not in [2, 3, 32]:
			if source.native_reference > 16 and category == 4: return {"open": false}
			continue
		if actor.native_reference == source.native_reference or target_ref == source.native_reference \
				or actor.native_reference == target_ref:
			continue
		# Queried a2+12 is always the mover's layer, including other child
		# crowd scans; compare the query to the MOVER, not the blocker.
		if cell == Movement.native_cell(source.native_movement.world_position):
			continue
		if (flags500 & 0x200000) != 0: continue
		var reason := _runtime_fields(actor, ["state336", "flags500"])
		if reason != "": return _error(reason)
		if actor.native_movement.state252 == 9 or int(actor.native_runtime["state336"]) == 6 or actor.hp == 0:
			continue # 819AA32 dead/latched exclusions, not definition ALIVE flags.
		var creature := _creature_definition(actor.native_type)
		if creature.has("error"): return creature
		if (int(creature["flags"]) & 2) != 0 or (int(source.native_runtime["flags695"]) & 0x10) != 0:
			continue
		var relations: Variant = source.native_runtime.get("relations924")
		if not relations is Array and not relations is PackedInt32Array and not relations is PackedInt64Array:
			return _error("824565C mover relations924 native reference vector is unavailable")
		var qualifies: bool = not relations.has(actor.native_reference)
		if not qualifies:
			var hostility := _hostility(source, actor)
			if hostility.has("error"): return hostility
			qualifies = bool(hostility["hostile"]) or int(creature["class"]) == 7 \
				or (int(actor.native_runtime["flags500"]) & 0x4000) != 0
		if qualifies:
			var flags := int(actor.native_runtime["flags500"])
			if (flags & 0x01000000) != 0: continue
			if source.native_reference > 16 or (flags & 3) != 0: return {"open": false}
			reason = _runtime_fields(source, ["dialogue581"])
			if reason != "": return _error(reason)
			if int(source.native_runtime["dialogue581"]) > 0: return {"open": false}
	return {"open": true}

func _crowd_bypass(source: ActorState) -> Dictionary:
	var state := source.native_movement.state252
	var secondary := int(source.native_runtime["state336"])
	if state not in [4, 8, 6] and secondary not in [3, 4, 5] \
			and int(source.native_runtime["action96"]) in [1, 2, 3]:
		return {"bypass": true} # 819BFC0:168-176 exact action-state gate.
	if source.native_type == 4 and state not in [4,8,6,11] and secondary <= 2:
		if source.native_reference > 16 or _ambient == null or _ambient.hero_set_counts.size() <= 26:
			return _error("819BFC0 type4 requires the mounted hero's set context")
		return {"bypass": int(_ambient.hero_set_counts[26]) > 6}
	return {"bypass": false}

func _creature_definition(type: int) -> Dictionary:
	if not _items.has_definition(type): return _error("occupant normalized definition is unavailable")
	var row := _items.creature_row_of(type)
	var id := _creatures.id_at_row(row)
	if id < 0 or not _creatures.has(id): return _error("normalized creature row is unavailable")
	# 8159742 treats creature-row zero specially for native playable aliases.
	var source_class := _creatures.class_of(id) if row != 0 else (1 if type in [2, 8, 9] else 0)
	return {"class": source_class, "flags": _creatures.flags_of(id)}

func _hostility(source: ActorState, target: ActorState) -> Dictionary:
	if _factions == null or not _factions.found: return _error("83A0174 faction reader is unavailable")
	var reason := _runtime_fields(source, ["class", "flags512"])
	if reason != "": return _error(reason)
	reason = _runtime_fields(target, ["class", "flags512"])
	if reason != "": return _error(reason)
	var a := int(source.native_runtime["class"])
	var b := int(target.native_runtime["class"])
	if a < 0 or a > 15 or b < 0 or b > 15: return _error("83A0174 runtime class is outside the native matrix")
	if b == 4 or bool(source.native_runtime.get("multiplayer", false)) \
			or bool(target.native_runtime.get("multiplayer", false)):
		return _error("83A0174 horse/online relation branch is unsupported")
	if source.native_type in [75, 99, 109, 334, 189, 188, 245] \
			or target.native_type in [75, 99, 109, 334, 189, 188, 245] \
			or (int(source.native_runtime["flags512"]) & 0x10000000) != 0 \
			or (int(target.native_runtime["flags512"]) & 0x10000000) != 0:
		return _error("83A0174 selected type/personal-relation override is unsupported")
	var hostile := _factions.hostile(a, b)
	if ((int(source.native_runtime["flags500"]) | int(target.native_runtime["flags500"])) & 0x40000) != 0:
		hostile = not hostile # 83A0174:2212-2219.
	return {"hostile": hostile}

static func _runtime_fields(actor: ActorState, fields: Array) -> String:
	for key: String in fields:
		if not actor.native_runtime.get(key) is int:
			return "actor%d lacks actual native runtime %s" % [actor.native_reference, key]
	return ""

## 821AE4E compares effect RECORD+28, not CalcResults effect kind+0.
## Empty actual constructor vectors prove absence; nonempty records must
## carry their real code28 rather than reinterpret a bonus/effect id.
static func _effect_code(actor: ActorState, code: int) -> Dictionary:
	for effect: Variant in actor.native_runtime["effects"]:
		if not effect is Dictionary or not effect.get("code28") is int:
			return _error("8230C90 effect1094 query requires actual effect record+28")
		if int(effect["code28"]) == code: return {"selected": true}
	return {"selected": false}

static func _error(reason: String) -> Dictionary:
	return {"error": "SourceEventMetadata: " + reason, "source": SOURCE}
