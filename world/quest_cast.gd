class_name QuestCast
extends "res://world/quest_log.gd"
## A QuestLog that can also receive the cast a quest hook creates.
##
## WHY THIS IS NOT JUST QuestLog. That class documents its own scope as holding
## "only what the player has actually done" -- quest state and the quest book.
## An NPC a script spawned is WORLD state: it exists whether or not the player
## ever speaks to it. Rather than widen QuestLog's meaning, this subclass adds
## the source NPC declaration/command host methods without making QuestLog
## itself a world-state owner.
##
## GameSession materializes source bodies and owns their native references,
## statistics, controls and callbacks independently of views. Main only creates
## presentation for already-owned actor identities; world has no scene nodes.
##
## THE HANDLE IS THE IDENTITY. Retail's script refers to an NPC by a `res:`
## string (`res:17095`), created by one record and positioned by another two
## records later, and quest 9 reaches for the SAME handle to walk her onward.
## So handles are matched case-insensitively: quest 1 writes `res:17095` on
## CreateNPC and `Res:17095` on the NPC_Goto that follows it, in the same hook.

## One script-created NPC, in the order the bytecode created it.
##   handle    the `res:` string the script identifies it by, as written
##   creature  items.pak record id -- 679 is NOVIZIN02.GRN
##   name      the script's own name for it, e.g. `novizin1`
##   task      its assignment, e.g. `auftrag10`
##   art       its combat art, e.g. `ECS_HEALING`
##   cell      latest declared cell/destination, not the actor's live position
##   spawn_world integer creation point; Goto never overwrites this origin
##   goto_set  a retained Goto may precede the actor's production binding
##   compass   QuestKompassObj navigation target, independent of NPC sign state
var cast: Array[Dictionary] = []

## A created NPC that no NPC_Goto ever placed. Distinct from cell (0, 0), which
## is a real corner of the world.
const NO_CELL := Vector2i(-1, -1)

## SetVar's writes, by name. Kept out of QuestLog's `_var` on purpose: that one
## is a bit array with a 160-bit ceiling and these are plain values under a
## name. Nothing in the port reads them yet; they are here so a hook that writes
## one is not silently lossy.
var script_vars: Dictionary[String, int] = {}

var _by_handle: Dictionary[String, int] = {}
## The quest origin for position-less CreateNPC (the hero's cell), set by
## the runner before executing quest hooks.
var quest_origin := Vector2i.ZERO
## Canonical session/VM context, supplied by the composition root, never a
## sector-owned host. Runtime references are not serialized.
var _session: WeakRef
var session: Object:
	get:
		return _session.get_ref() if _session != null else null
var dialogue: RefCounted
var positions: Dictionary = {}
var _positioned_layers: Dictionary[String, int] = {}
var quest_targets: Dictionary[int, Dictionary] = {}
##8296D96/82B1538/82B1510 retain one selected quest per compass class.
var active_main_quest := 1
var active_side_quest := -1

func activate_quest(quest: int) -> bool:
	if dialogue != null and not dialogue.table.has_quest(quest): return false
	if quest > 99:
		active_side_quest = quest
	else:
		active_main_quest = quest
	return true
## Parent drains these into its real presentation/audio handlers.
var effects: Array[Dictionary] = []
## Source-authored named base triggers and actor FIFO survive streaming/load.
var base_triggers: Array[Dictionary] = []
var base_trigger_catalog: Array[Dictionary] = []
var source_commands: Array[Dictionary]:
	get:
		if session != null:
			return session.source_commands
		var empty: Array[Dictionary] = []
		return empty
var script_mode := 0
var hero_definition := ""
var _trigger_admission: Array[Dictionary] = []

var source_sector := NO_CELL
var ambient_placed: Array[Dictionary] = []
## Sector execution creates native bodies at the CreateNPC record, after the
## resident-sector preflight. Ordinary quest/bootstrap declaration phases
## retain their existing explicit materialization boundary.
var source_live_births := false
var fill_error := ""
var source_spawn_values := Vector3i.ZERO
var _fill_admission: Array[Dictionary] = []

func _spawn_values(args: Array) -> Variant:
	if args.size() != 3:
		return null
	for field: Variant in args:
		if not field is Array or field.size() != 2 or int(field[0]) != 0x0b or not field[1] is int:
			return null
	return Vector3i(int(args[0][1]), int(args[1][1]), int(args[2][1]))

func validate_spawn_values(args: Array) -> bool:
	var values: Variant = _spawn_values(args)
	if values == null or session == null or source_sector == NO_CELL or _fill_admission.is_empty():
		return false
	_fill_admission[-1]["scratch"] = values
	_fill_admission[-1]["environment"][source_sector] = values
	return true

func spawn_values(args: Array) -> bool:
	var values: Variant = _spawn_values(args)
	if values == null or session == null or source_sector == NO_CELL:
		return false
	source_spawn_values = values
	return session.set_spawn_values(source_sector, values)

func validate_fill_sector(args: Array, record: Dictionary = {}) -> bool:
	if session == null:
		fill_error = "FillSector requires its authoritative session"
		return false
	if _fill_admission.is_empty():
		fill_error = session.validate_ambient(args, source_sector, source_spawn_values)
		return fill_error.is_empty()
	var admission: Dictionary = _fill_admission[-1]
	var plan: Dictionary = session.prepare_ambient(args, source_sector,
		admission["scratch"], admission["environment"], admission["state"])
	fill_error = str(plan.get("error", ""))
	if not plan.get("ok", false):
		return false
	admission["actors"] += plan["prepared"].size()
	if int(admission["actors"]) > ActorRegistry.MAX_ACTORS:
		fill_error = "whole hook exceeds authoritative actor capacity (no retirement or duplicate-handle credit)"
		return false
	admission["state"].commit_context(plan["context"])
	if source_live_births:
		admission["births"]["next_id"] += plan["prepared"].size()
		admission["births"]["next_reference"] += plan["prepared"].size()
	record["ambient_plan"] = plan
	return true

func fill_sector(args: Array) -> bool:
	return fill_sector_prepared(args, {})

func fill_sector_prepared(args: Array, admitted: Dictionary) -> bool:
	if session == null:
		return false
	var result: Dictionary = session.fill_ambient(args, source_sector, source_spawn_values, admitted)
	fill_error = str(result.get("error", ""))
	if not result.get("ok", false):
		return false
	for entry: Dictionary in result["placed"]:
		ambient_placed.append(entry)
	return true
func _trigger_store() -> RefCounted:
	return session.sim.interior.triggers if session != null and session.sim != null and session.sim.interior != null else null

## Only native declaration fields with recovered state consequences are admitted.
## 082A42B4 starts state=-1, first marker starts at0; tag28 selects type1/2.
func _trigger_declaration(args: Array) -> Dictionary:
	if args.is_empty() or int(args[0][0]) != 1 or not args[0][1] is String or args[0][1].is_empty():
		return {}
	var type := -1
	var value := -1
	for i in range(1, args.size()):
		match int(args[i][0]):
			0x28:
				if not args[i][1] is int or int(args[i][1]) < 0 or int(args[i][1]) > 255:
					return {}
				type = int(args[i][1])
			0x26: value = (value if value != -1 else 0) | 1
			0x27: value = (value if value != -1 else 0) & ~1
			0x2c: value = ((value if value != -1 else 0) & ~1) | 0x8000
			0x2d: value = (value if value != -1 else 0) & ~0x8000
			_: return {}
	if value < 0 or type < 0:
		return {}
	return {"name": str(args[0][1]), "flags": 0x82 if type == 1 else 0x81, "state": value}

func validate_create_trigger(args: Array) -> bool:
	var declaration := _trigger_declaration(args)
	var store := _trigger_store()
	if declaration.is_empty() or store == null:
		return false
	if not _trigger_admission.is_empty():
		_trigger_admission[-1][str(declaration["name"]).to_lower()] = true
	return true

func create_trigger(args: Array) -> bool:
	var declaration := _trigger_declaration(args)
	var store := _trigger_store()
	return not declaration.is_empty() and store != null and store.create_script_trigger(declaration["name"], declaration["flags"], declaration["state"]) >= 0

func _trigger_cells(args: Array) -> Array:
	var out: Array = []
	if args.size() < 2 or args.size() > 100 or int(args[0][0]) != 1 or not args[0][1] is String or args[0][1].is_empty():
		return out
	for i in range(1, args.size()):
		if int(args[i][0]) != 0x2a or not args[i][1] is PackedByteArray or args[i][1].size() != 12:
			return []
		var raw: PackedByteArray = args[i][1]
		var cell := Vector3i(raw.decode_s32(0), raw.decode_s32(4), raw.decode_s32(8))
		if cell.x < 0 or cell.x >= 6400 or cell.y < 0 or cell.y >= 6400 or cell.z < 0 or cell.z > 15:
			return []
		out.append(cell)
	return out

func validate_trigger_patch(args: Array) -> bool:
	var cells := _trigger_cells(args)
	var store := _trigger_store()
	if cells.is_empty() or store == null:
		return false
	var names: Dictionary = store.script_trigger_names() if _trigger_admission.is_empty() else _trigger_admission[-1]
	if not names.has(str(args[0][1]).to_lower()):
		return false
	# Resolve the actual support before mutation; unavailable grids are not ground.
	for cell: Vector3i in cells:
		var position := Vector2i(cell.x, cell.y)
		var support: int = session.sim.interior.support_ref_at(position, cell.z)
		if cell.z > 0 and support == 0 or session.sim.interior.cell_data(position, support).is_empty():
			return false
	return true

func trigger_patch(args: Array) -> bool:
	return validate_trigger_patch(args) and _trigger_store().patch_script_trigger(str(args[0][1]), _trigger_cells(args))

func is_hero_type(name: String) -> bool:
	if session == null or session.registry == null:
		return false
	var hero: ActorState = session.registry.get_actor(session.player_id)
	if hero == null:
		return false
	for type: int in Sacred.Hero.TYPE_DIR:
		if str(Sacred.Hero.TYPE_DIR[type]).nocasecmp_to(name) == 0:
			return hero.native_type == type or type == 6 and hero.native_type == 7
	# Native GetItemType also searches mounted model-name records in type
	# order; model-entry indices are not creature types.
	if name.contains(".grn") or name.contains(".GRN"):
		session._open_native_readers()
		for type: int in range(1, Sacred.Items.NATIVE_TYPE_MAX + 1):
			if session._native_items.name_of(type).nocasecmp_to(name) == 0:
				return hero.native_type == type or type == 6 and hero.native_type == 7
	return false

func sound_supported(name: String) -> bool:
	var install: String = session.install if session != null and not session.install.is_empty() else Sacred.find_install()
	var wanted := name.trim_prefix(Sacred.SoundNames.PREFIX)
	for stem: String in Sacred.SoundNames.table(install).values():
		if stem.nocasecmp_to(wanted) == 0:
			return true
	return false

func request_dialogue(name: String) -> bool:
	if dialogue == null or dialogue.definition_index(name) <= 0:
		return false
	if session == null or session.registry.get_actor(session.player_id) == null:
		return true # Native absent-hero branch has no actor transition.
	var previous: int = dialogue.definition_index(hero_definition)
	if previous > 0:
		dialogue.definitions[previous]["actor_id"] = 0
	hero_definition = str(dialogue.definitions[dialogue.definition_index(name)]["name"])
	dialogue.definitions[dialogue.definition_index(name)]["actor_id"] = session.player_id
	session.enqueue_dialogue(hero_definition, session.player_id, "")
	return true

func game_active(value: int) -> bool:
	if session == null:
		return false
	session.game_active = value != 0
	return true

func info_player(args: Array) -> bool:
	if session == null:
		return false
	match int(args[0][1]):
		100: effects.append({"kind": "InfoPlayer", "mode": 100, "movie_mode": 3})
		7: effects.append({"kind": "InfoPlayer", "mode": 7, "event": 19, "subtype": 4, "value": 0, "parameter": 0})
		0, 1:
			var mode := int(args[0][1])
			effects.append({"kind": "InfoPlayer", "mode": mode, "resource_key": str(args[1][1]),
				"audio_event": 9, "audio_subtype": 200 + mode, "audio_value": 1,
				"event": 11, "action": 16, "font": 3, "color": 0})
		_: return false
	return true

func reset_var_bit(name: String, bit: int) -> bool:
	var value := named_variable(name)
	if not value.get("found", false):
		return false
	var bits := (int(value["value"]) & ~(1 << (bit & 31))) & 0xffffffff
	set_script_var(name, bits - 0x100000000 if (bits & 0x80000000) != 0 else bits)
	return true

func _position_operand(arg: Array) -> Vector2i:
	if arg[1] is Vector3i:
		return Vector2i(arg[1].x, arg[1].y)
	return script_position(str(arg[1]))

## Event 261 takes a world point independently of the caster reference.
func positioned_source_packet(args: Array) -> Dictionary:
	var spec := ScriptVM.positioned_attack(args)
	if spec.is_empty() or session == null:
		return {}
	var caster := entry(spec["handle"])
	if caster.is_empty() or caster.get("deleted", false):
		return {}
	var actor: ActorState = session.registry.get_actor(int(caster.get("actor_id", 0)))
	if not session._native_alive(actor) or actor.native_reference <= 16:
		return {}
	var point: Variant = spec["point"]
	var cell: Vector2i
	var layer := 0
	if point is Vector3i:
		cell = Vector2i(point.x, point.y)
		layer = point.z
	elif point.nocasecmp_to("CPOS:HERO") == 0:
		var hero: ActorState = session.registry.get_actor(session.player_id)
		if not session._native_alive(hero) or not hero.native_movement.positioned \
				or hero.support_ref != 0 or session.sim.walk == null:
			return {}
		var raw := hero.native_movement.world_position
		var occupied := Movement.native_cell(raw)
		layer = hero.support_layer
		if not session.sim.walk.is_open_at_support(occupied.x, occupied.y, 0, layer):
			return {}
		cell = Vector2i(roundi(float(raw.x) * Movement.WORLD_TO_CELL),
			roundi(float(raw.y) * Movement.WORLD_TO_CELL))
	else:
		cell = script_position(point)
		if cell == NO_CELL:
			return {}
		layer = _positioned_layers.get(point.to_lower(), 0)
	if absi(cell.x) >= 6400 or absi(cell.y) >= 6400 or layer < 0 or layer > 15:
		return {}
	return {"caster_id": actor.id, "caster_ref": actor.native_reference, "art": spec["art"],
		"raw": Movement.cell_center(cell), "layer": layer}


func validate_positioned_attack(record: Dictionary) -> bool:
	record.erase("positioned_packet")
	var packet := positioned_source_packet(record["args"])
	if packet.is_empty():
		return false
	var actor: ActorState = session.registry.get_actor(packet["caster_id"])
	var listener: int = session.authored_listener8(actor)
	var admission: Dictionary = _fill_admission[-1] if not _fill_admission.is_empty() else {}
	var actors: Dictionary = admission.get_or_add("positioned_actors", {})
	if actors.has(actor.id) or not _dispatch_positioned_attack(actor, packet, listener, false):
		return false
	if listener == 0x80:
		# A second asynchronous cast cannot begin before this one releases its control.
		actors[actor.id] = true
		if packet["art"] == 26 and admission.has("births"):
			admission["births"]["next_reference"] += GameSession.PositionedMeteor.SLOTS
	packet["listener"] = listener
	record["positioned_packet"] = packet
	return true


func script_attack(args: Array, apply: bool, staged: Dictionary = {}) -> bool:
	if session == null or (script_mode & 1) != 0:
		return false
	var packet := positioned_source_packet(args) if staged.is_empty() else staged
	if packet.is_empty():
		return false
	var actor: ActorState = session.registry.get_actor(packet["caster_id"])
	if not session._native_alive(actor) or actor.native_reference != packet["caster_ref"]:
		return false
	var listener: int = session.authored_listener8(actor)
	return listener == packet.get("listener", listener) \
		and _dispatch_positioned_attack(actor, packet, listener, apply)


func _dispatch_positioned_attack(actor: ActorState, packet: Dictionary, listener: int, apply: bool) -> bool:
	if listener == 0x80:
		if packet["art"] == 26:
			return GameSession.PositionedMeteor.begin(session, actor, packet, apply)
		return GameSession.PositionedTeleport.begin(session, actor, packet, apply)
	# Only confirmed absence of the listener takes the immediate Teleport arm.
	if listener != 0 or packet["art"] != 1 or packet["layer"] != 0 \
			or not actor.native_runtime.get("relations924", []).is_empty() \
			or actor.native_runtime.has(GameSession.PositionedTeleport.ACTION) \
			or actor.native_runtime.has(GameSession.PositionedMeteor.ACTION):
		return false
	var raw: Vector2i = packet["raw"]
	var cell := Movement.native_cell(raw.abs())
	if cell.x == 0 or cell.y == 0:
		return false
	var position: Dictionary = session.sim.native_recovery_position(actor, cell, 0)
	if not position.get("accepted", false):
		return false
	if apply:
		session.cancel_attack(actor.id)
		var landing: Vector2i = position["world_position"]
		actor.native_movement.stop()
		actor.native_movement.bind_native_position(landing, actor.facing)
		actor.native_movement.state252 = 0
		actor.native_movement.substate254 = 0
		actor.cell = Movement.world_to_cell(landing)
		actor.support_ref = 0
		actor.support_layer = 0
		actor.native_flags |= 0x40000000
		actor.native_runtime["flags"] = actor.native_flags
		actor.native_runtime["state338"] = 0
		if actor.native_profile.has("flags"):
			actor.native_profile["flags"] = actor.native_flags
		actor.movement_phase = 0
		actor.direct_movement = false
		session._stamp_native_cell(actor)
	return true

func validate_delete_base_trigger(args: Array) -> bool:
	if args.is_empty() or args.size() > 3 or int(args[0][0]) != 1 or str(args[0][1]).is_empty():
		return false
	for i in range(1, args.size()):
		if int(args[i][0]) not in [4, 12, 13] or not (args[i][1] is Vector3i or args[i][1] is String):
			return false
	return true

func delete_base_trigger(args: Array) -> bool:
	if not validate_delete_base_trigger(args):
		return false
	var sector := NO_CELL
	if args.size() > 1:
		var first := _position_operand(args[1])
		if args.size() > 2:
			var second := _position_operand(args[2])
			first = Vector2i(mini(first.x, second.x), mini(first.y, second.y))
		sector = Vector2i(first.x / Sacred.SECT, first.y / Sacred.SECT)
	for i in range(base_triggers.size() - 1, -1, -1):
		var record: Dictionary = base_triggers[i]
		var cell: Vector2i = record["cell"]
		var candidate := Vector2i(cell.x / Sacred.SECT, cell.y / Sacred.SECT)
		if str(record["name"]).nocasecmp_to(str(args[0][1])) == 0 \
				and (sector == NO_CELL or absi(candidate.x - sector.x) <= 1 and absi(candidate.y - sector.y) <= 1):
			base_triggers.remove_at(i)
	return true

func set_anim_mode(interrupt := false) -> bool:
	script_mode |= 3 if interrupt else 1
	if interrupt and session != null and not source_commands.any(func(task: Dictionary) -> bool:
		return str(task["handle"]).nocasecmp_to("HERO") == 0):
		var hero: ActorState = session.registry.get_actor(session.player_id)
		if hero != null:
			if hero.native_movement.state252 != 0: session._stop_talk_movement()
			if int(hero.native_runtime.get("state336", 0)) != 0: session.cancel_attack(hero.id)
	effects.append({"kind": "ActorTaskMode", "event": 19, "subtype": 3, "value": 1})
	return true

func queue_actor_animation(args: Array, apply: bool) -> bool:
	if session == null or args.size() not in [2, 3] or args[0][0] != 1 \
			or args[1][0] != 11 or not args[1][1] is int or args[1][1] < 1 or args[1][1] > 254 \
			or (args.size() == 3 and (args[2][0] != 11 or not args[2][1] is int)):
		return false
	var owner := entry(str(args[0][1]))
	if owner.is_empty() or owner.get("deleted", true): return false
	var actor: ActorState = session.registry.get_actor(int(owner.get("actor_id", 0)))
	if not session._native_alive(actor) or actor.native_motion == null \
			or actor.native_motion.descriptor(args[1][1]).is_empty(): return false
	if apply:
		if (script_mode & 1) == 0: return false
		source_commands.append({"handle": owner["handle"], "kind": 3, "motion": args[1][1], "started": false})
	return true


func queue_actor_wait(args: Array, apply: bool) -> bool:
	if session == null or args.size() != 3 or args[0][0] != 1 or args[1][0] != 1 or args[2] != [92, 0]:
		return false
	var owner := entry(str(args[0][1]))
	var target := entry(str(args[1][1]))
	if owner.is_empty() or target.is_empty() or owner.get("deleted", true) or target.get("deleted", true):
		return false
	if apply:
		if (script_mode & 1) == 0: return false
		source_commands.append({"handle": owner["handle"], "kind": 2, "target": target["handle"]})
	return true


func set_play_mode(args: Array) -> bool:
	if not args.is_empty() and (script_mode & 1) != 0:
		var entry := entry(str(args[0][1]))
		if entry.is_empty():
			return false
		source_commands.append({"handle": str(entry["handle"]), "kind": 5})
	else:
		script_mode &= ~3
		effects.append({"kind": "ActorTaskMode", "event": 19, "subtype": 3, "value": 0})
	return true

func validate_teleport(args: Array) -> bool:
	if args.size() != 2 or int(args[0][0]) != 1 or int(args[1][0]) not in [4, 12, 13] \
			or not args[1][1] is Vector3i:
		return false
	var cell: Vector3i = args[1][1]
	return not entry(str(args[0][1])).is_empty() and cell.x > 0 and cell.y > 0 \
		and cell.x < 6400 and cell.y < 6400 and cell.z >= 0 and cell.z <= 15

func script_teleport(args: Array) -> bool:
	if not validate_teleport(args) or (script_mode & 1) == 0:
		return false # Immediate relocation requires native admission/search, not a walk shortcut.
	var cell: Vector3i = args[1][1]
	source_commands.append({"handle": str(entry(str(args[0][1]))["handle"]),
		"kind": 9, "cell": Vector2i(cell.x, cell.y), "layer": cell.z})
	return true

## Import selected source declarations through the existing VM decoder.
## Positionenset functions are declaration scopes, not broad execution skips.
func _import_declarations(records: Array, visiting: Dictionary, nested: bool = false) -> bool:
	var selected: Dictionary = dialogue.vm.reachable(records, named_variables(), self)
	if not selected.get("ok", false):
		return false
	for record: Dictionary in selected["records"]:
		var args: Array = record["args"]
		match int(record["op"]):
			1:
				if nested and (not dialogue.validate_record(record) or not dialogue.vm._apply(record, self)):
					return false
			23:
				if args.size() >= 3 and int(args[0][0]) == 1 and int(args[1][0]) == 11 and int(args[2][0]) == 11:
					var label := str(args[0][1])
					positions[label] = Vector2i(int(args[1][1]), int(args[2][1]))
					if args.size() == 3:
						_positioned_layers.erase(label.to_lower())
					elif args.size() <= 5 and args[3][0] == 11 and int(args[3][1]) in [-1, 0] \
							and (args.size() == 4 or args[4][0] == 11 and int(args[4][1]) >= -1):
						_positioned_layers[label.to_lower()] = maxi(0, int(args[4][1])) if args.size() == 5 else 0
					else:
						# Random or unrecognized position operands need their own consumer.
						_positioned_layers[label.to_lower()] = -1
			22:
				if args.size() != 1 or int(args[0][0]) != 1:
					return false
				var name := str(args[0][1]).to_lower()
				if visiting.has(name):
					return false
				var proc: Dictionary = dialogue.table.procedure(name)
				if proc.is_empty():
					continue # Native opcode22 ignores a missing named function.
				var records_in_call: Array = dialogue.vm.decode(dialogue.code, proc["offset"], proc["length"])
				if not records_in_call.any(func(record: Dictionary) -> bool: return int(record["op"]) in [1, 4, 23]):
					continue # Calls without placement/actor declarations stay outside this importer.
				visiting[name] = true
				if not _import_declarations(records_in_call, visiting, true):
					return false
				visiting.erase(name)
			4:
				if not validate_delete_base_trigger(args):
					return false
				var first := _position_operand(args[1]) if args.size() > 1 else NO_CELL
				var second := _position_operand(args[2]) if args.size() > 2 else first
				# LGP 0826A014 resets operand scratch to -1; missing named
				# positions retain it. SetBaseTrigger08282174 tests endpoint A
				# before normalization, so wholly unresolved declarations create
				# nothing (also ENG004819A0/RUS00481D80), not a bootstrap failure.
				if first.x == -1:
					continue
				var cell := Vector2i(mini(first.x, second.x), mini(first.y, second.y))
				var declaration := {"name": str(args[0][1]), "cell": cell, "id": base_trigger_catalog.size()}
				base_trigger_catalog.append(declaration.duplicate())
				base_triggers.append(declaration)
	return true


func bind_runtime(owner: Object) -> void:
	_session = weakref(owner)


func named_variable(name: String) -> Dictionary:
	for key in script_vars:
		if key.nocasecmp_to(name) == 0:
			return {"found": true, "value": int(script_vars[key])}
	return super.named_variable(name)


func named_variables() -> Dictionary:
	var out := super.named_variables()
	for key in script_vars:
		out[key.to_lower()] = int(script_vars[key])
	return out


func set_var(name: String, bit: int) -> void:
	for key in script_vars:
		if key.nocasecmp_to(name) == 0:
			if bit >= 0 and bit < 32:
				script_vars[key] = int(script_vars[key]) | (1 << bit)
			return
	super.set_var(name, bit)


## P1 save/restore: clears the handle index alongside `cast` so a restored
## cast rebuilds its own map. A stale index would route handles at entries
## the snapshot replaced.
func reset_handles() -> void:
	_by_handle.clear()


# --- ScriptVM host interface -------------------------------------------------

## SetVar(name, value). NOT SetVarBit -- see QuestLog.set_var(), which takes a
## BIT INDEX. Routing both to one method would write bit 0 of `PoolDLG` and
## call it done.
func set_script_var(name: String, value: int) -> void:
	for key in script_vars:
		if key.nocasecmp_to(name) == 0:
			script_vars[key] = value
			return
	var bit_key := _variable_key(name)
	if not bit_key.is_empty():
		_var[bit_key] = value
	else:
		script_vars[name] = value

func validate_inc_script_var(args: Array) -> bool:
	return args.size() == 2 and int(args[0][0]) == 1 and args[0][1] is String \
		and not args[0][1].is_empty() and int(args[1][0]) == 11 and args[1][1] is int \
		and int(args[1][1]) >= -2147483648 and int(args[1][1]) <= 2147483647

func inc_script_var(name: String, amount: int) -> bool:
	var previous := named_variable(name)
	set_script_var(name, ScriptVM.incremented_value(int(previous["value"]), amount) \
		if previous["found"] else amount)
	return true


func create_npc(handle: String, creature: int, name: String, task: String,
		art: String, cell: Vector2i = NO_CELL) -> bool:
	var spawn_world := NO_CELL
	if cell == NO_CELL and session != null:
		var player: ActorState = session.registry.get_actor(session.player_id)
		if player != null:
			spawn_world = Movement.cell_to_world(player.cell)
			cell = Movement.native_cell(spawn_world)
	if cell == NO_CELL and quest_origin != Vector2i.ZERO:
		cell = quest_origin
	if spawn_world == NO_CELL and cell != NO_CELL:
		spawn_world = Movement.cell_center(cell)
	var key := handle.to_lower()
	if _by_handle.is_empty() and not cast.is_empty():
		entry("") # Restore the full handle index before allocating NON_UNIQUE.
	if _by_handle.has(key):
		# Retail's sector scripts create every NPC under the placeholder
		# handle "NON_UNIQUE" (the runtime renumbers them); uniquify that
		# shape instead of dropping the placement. Any other duplicate
		# reports rather than guessing which one wins.
		if key != "non_unique":
			push_warning("QuestCast: handle '%s' created twice" % handle)
			return false
		var n := 2
		while _by_handle.has("%s#%d" % [key, n]):
			n += 1
		key = "%s#%d" % [key, n]
		handle = "%s#%d" % [handle, n]
	_by_handle[key] = cast.size()
	cast.append({"handle": handle, "creature": creature, "name": name,
		"task": task, "art": art, "cell": cell, "spawn_world": spawn_world,
		"goto_set": false, "compass": false, "main": 0, "off": 0,
		"dialogue": 0, "actor_id": 0, "deleted": false})
	cast[-1]["creation"] = {"source_offset": -1, "explicit_level": 0,
		"suppress_realization": false, "death_callback": "", "heading": -1,
		"group": 0, "tags": []}
	return true


## Goto is a command, not a placement. Preserve the creation point even when
## the script issues it before the production actor has been bound.
func npc_goto(handle: String, cell: Vector2i) -> void:
	var i := _index_of(handle, "NPC_Goto")
	if i >= 0:
		if (script_mode & 1) != 0:
			var actor: ActorState = session.registry.get_actor(int(cast[i]["actor_id"]))
			source_commands.append({"handle": str(cast[i]["handle"]), "kind": 1, "cell": cell,
				"layer": actor.support_layer if actor != null else -1,
				"started": false, "attempts": 0, "origin": null})
		else:
			cast[i]["cell"] = cell
			cast[i]["goto_set"] = true
			_apply_goto(cast[i])

func _apply_goto(entry: Dictionary, preference: int = 0) -> void:
	if session == null or not entry["goto_set"]:
		return
	var actor: ActorState = session.registry.get_actor(int(entry["actor_id"]))
	if actor == null:
		return
	if actor.native_motion != null and actor.native_movement.ready():
		var movement := actor.native_movement
		# Authored startup Goto retains its initialized class mode. A queued
		# task explicitly prepares run2 (walk1 for a stationary retry).
		# Availability may then select WALK without changing native885.
		if preference in [1, 2]:
			var reason := movement.configure(movement.walk_speed, movement.run_speed, movement.percentage,
				movement.actor_multiplier, movement.game_speed, preference)
			if not reason.is_empty():
				session.error = reason
				return
			movement.distance_q16 = 0
			movement.axis_q10 = Vector2i.ZERO
		movement.mode = actor.native_motion.resolve_mode(movement.mode)
	var endpoint := Movement.cell_center(entry["cell"])
	if session.sim != null and session.sim.walk != null and session.sim.interior != null:
		session.sim.walk.interior = session.sim.interior
		var origin: Vector2i = actor.native_movement.world_position if actor.native_movement.positioned \
			else Movement.cell_to_world(actor.cell)
		endpoint = PathWindow.blocked_action_endpoint(origin, entry["cell"], session.sim.walk,
			actor.support_ref, actor.support_layer)
	var target := Movement.world_to_cell(endpoint)
	actor.local_command_direct = false
	actor.native_movement.local_target = target
	actor.heading = (target - actor.cell).normalized()


func quest_compass(handle: String, quest: int = -1, radius: int = 1200) -> void:
	var i := _index_of(handle, "QuestKompassObj")
	if i >= 0:
		cast[i]["compass"] = true
		if quest < 0 and dialogue != null: quest = dialogue.current_quest
		if quest >= 0:
			quest_targets[quest] = {"cell":Vector2i(cast[i]["cell"]), "radius":radius, "handle":handle}


func configure_npc(handle: String, main_hand: int, off_hand: int, dialog_name: String) -> void:
	var e: Dictionary = cast[-1] if handle.to_lower() == "non_unique" and not cast.is_empty() else entry(handle)
	if e.is_empty():
		return
	e["main"] = main_hand
	e["off"] = off_hand
	if not dialog_name.is_empty() and dialogue != null:
		dialogue.bind_dialogue(str(e["handle"]), dialogue.definition_index(dialog_name))

func configure_creation(handle: String, args: Array, source_offset: int,
		prepared: Dictionary = {}) -> bool:
	var e: Dictionary = cast[-1] if handle.to_lower() == "non_unique" and not cast.is_empty() else entry(handle)
	if e.is_empty():
		return false
	var declaration := {"source_offset": source_offset, "explicit_level": 0,
		"suppress_realization": false, "death_callback": "", "heading": -1,
		"group": 0, "tags": args.duplicate(true)}
	for arg: Array in args:
		match int(arg[0]):
			5: declaration["death_callback"] = str(arg[1])
			3: declaration["heading"] = int(arg[1])
			17: declaration["group"] = int(arg[1])
			31: declaration["explicit_level"] = int(arg[1]) & 0xffff
			123: declaration["suppress_realization"] = true
			4:
				if arg[1] is Vector3i:
					e["layer"] = arg[1].z
	e["creation"] = declaration
	if source_live_births:
		fill_error = session._materialize_source_entry(e, session.source_callback_selected(e), {}, prepared)
		return fill_error.is_empty()
	return true

func invoke_death_callback(procedure: String, actor_id: int) -> String:
	if dialogue == null:
		return "death callback requires the selected-class source runtime"
	var body: Dictionary = dialogue.table.procedure(procedure)
	if body.is_empty():
		return "death callback source procedure is unavailable"
	var previous_owner: int = dialogue.owner_id
	dialogue.owner_id = actor_id
	var ok: bool = dialogue._run(body)
	dialogue.owner_id = previous_owner
	return "" if ok else str(dialogue.last_error)


## Preserves native script handles even when a nearby visual actor is built
## later. The registry identity is independent of sector rendering lifetime.
## A declaration-only startup call may otherwise hide an unimplemented writer.
## Inspect all referenced scopes conservatively before importing any bindings.
func _bootstrap_overrides_clear(records: Array, checked: Dictionary, checking: Dictionary) -> bool:
	for record: Dictionary in records:
		if int(record["op"]) == 96:
			return false
		if int(record["op"]) != 22:
			continue
		var args: Array = record["args"]
		if args.size() != 1 or int(args[0][0]) != 1:
			return false
		var name := str(args[0][1]).to_lower()
		if checked.has(name):
			continue
		if checking.has(name):
			return false
		var procedure: Dictionary = dialogue.table.procedure(name)
		if procedure.is_empty():
			continue #8281D80 result is ignored by826DA00 case22.
		checking[name] = true
		var called: Array = dialogue.vm.decode(dialogue.code, int(procedure["offset"]), int(procedure["length"]))
		if called.is_empty() and int(procedure["length"]) > 0 or not _bootstrap_overrides_clear(called, checked, checking):
			return false
		checking.erase(name)
		checked[name] = true
	return true

func import_bootstrap(start) -> bool:
	if not start.framed_complete or int(start.opcode_counts.get(96, 0)) != 0 \
			or not _bootstrap_overrides_clear(dialogue.vm.decode(start.code, 0, start.code.size()), {}, {}):
		return false
	positions = start.places.duplicate()
	_positioned_layers.clear()
	if not _import_declarations(dialogue.vm.decode(start.code, 0, start.code.size()), {}):
		return false
	for npc: Dictionary in start.npcs:
		var handle := str(npc["handle"])
		if not create_npc(handle, int(npc["body"]), str(npc.get("script_name", "")),
				str(npc.get("task", "")), str(npc.get("art", "")), npc["cell"]):
			return false
		var e: Dictionary = cast[-1]
		handle = str(e["handle"])
		e["bootstrap"] = true
		e["layer"] = int(npc["layer"])
		e["main"] = int(npc["main"])
		e["off"] = int(npc["off"])
		var offset := int(npc["source_offset"])
		var declaration: Array = dialogue.vm.decode(start.code, offset, start.code.decode_u16(offset + 2))
		if declaration.size() != 1:
			return false
		configure_creation(handle, declaration[0]["args"], offset)
		if not str(npc.get("dialogue", "")).is_empty():
			if dialogue == null or not dialogue.bind_dialogue(handle, dialogue.definition_index(npc["dialogue"])):
				return false
	return true


func script_position(name: String) -> Vector2i:
	for key in positions:
		if str(key).nocasecmp_to(name) == 0:
			return positions[key]
	return NO_CELL


func bind_actor(handle: String, actor_id: int) -> bool:
	var e := entry(handle)
	if e.is_empty() or e.get("deleted", false) or session == null or session.registry.get_actor(actor_id) == null:
		return false
	var previous := int(e.get("actor_id", 0))
	if previous != 0 and previous != actor_id:
		return false
	e["actor_id"] = actor_id
	if previous == 0:
		_apply_goto(e)
	if dialogue != null:
		dialogue.bind_dialogue(handle, int(e.get("dialogue", 0)))
	return true


func handle_for_actor(actor_id: int) -> String:
	for e in cast:
		if int(e.get("actor_id", 0)) == actor_id and not e.get("deleted", false):
			return str(e["handle"])
	return ""


func entry(handle: String) -> Dictionary:
	if _by_handle.is_empty() and not cast.is_empty():
		for i in cast.size():
			_by_handle[str(cast[i]["handle"]).to_lower()] = i
	return cast[int(_by_handle[handle.to_lower()])] if _by_handle.has(handle.to_lower()) else {}


func npc_state(args: Array) -> bool:
	if dialogue == null or args.size() != 2 or int(args[0][0]) != 1:
		return false
	var index := -1
	if int(args[1][0]) == 9:
		index = dialogue.definition_index(str(args[1][1]))
	elif int(args[1][0]) == 10:
		index = dialogue.definition_id(int(args[1][1]))
	else:
		return false
	return dialogue.bind_dialogue(str(args[0][1]), index)


func define_dialogue(body: PackedByteArray) -> bool:
	return dialogue != null and dialogue.append_definition(body)


func dialogue_text(args: Array) -> bool:
	return dialogue != null and dialogue.append_text(args)


func dialogue_button(args: Array) -> bool:
	return dialogue != null and dialogue.append_button(args)


func dialogue_state(name: String, value: int) -> bool:
	return dialogue != null and dialogue.set_definition_state(name, value)


func start_quest(quest: int) -> bool:
	return dialogue != null and dialogue.start_quest(quest)


func end_quest(quest: int) -> bool:
	return dialogue != null and dialogue.end_quest(quest)


func give_gold(handle: String, amount: int) -> bool:
	if session == null or handle.nocasecmp_to("hero") != 0:
		return false
	session.hero_gold += amount
	return true


func validate_delete_npc(handle: String) -> bool:
	var e := entry(handle)
	if e.is_empty():
		return false
	if not _fill_admission.is_empty() and int(e.get("actor_id", 0)) != 0:
		_fill_admission[-1].get_or_add("positioned_actors", {})[int(e["actor_id"])] = true
	return true


func delete_npc(handle: String) -> bool:
	var e := entry(handle)
	if e.is_empty():
		return false
	if session != null and int(e.get("actor_id", 0)) != 0:
		session.retire_talk_actor(int(e["actor_id"]))
		session.registry.despawn(int(e["actor_id"]))
	if dialogue != null:
		dialogue.bind_dialogue(handle, 0)
	e["deleted"] = true
	e["compass"] = false
	for i in range(source_commands.size() - 1, -1, -1):
		if str(source_commands[i]["handle"]).nocasecmp_to(handle) == 0:
			source_commands.remove_at(i)
	return true


func quest_compass_pos(cell: Vector2i, quest: int) -> bool:
	quest_targets[quest] = {"cell": cell, "radius": 1200}
	return true


func play_sound(name: String) -> bool:
	if not sound_supported(name):
		return true # Native082C217C/004A9730/004A9B10: unknown sound has no request.
	effects.append({"kind": "PlaySound", "name": name})
	return true


## Every extended handler validates shape/semantic prerequisites, including
## nested quest procedures, before the VM applies any reachable record.
func begin_script_validation() -> void:
	if _fill_admission.is_empty():
		_fill_admission.append({"scratch": source_spawn_values, "environment": {},
			"state": session.ambient.copy() if session != null else null,
			"actors": session.registry.count() if session != null else 0})
		if source_live_births and session != null:
			var admission: Dictionary = _fill_admission[-1]
			admission["births"] = session.source_birth_admission(admission["state"])
			var declarations := QuestCast.new()
			declarations.bind_runtime(session)
			declarations.positions = positions.duplicate()
			declarations.quest_origin = quest_origin
			# Only newly appended entries are configured during admission;
			# duplicate named handles refuse before touching an existing entry.
			declarations.cast = cast.duplicate()
			admission["declarations"] = declarations
	else:
		_fill_admission.append(_fill_admission[-1].duplicate(true))
	var store := _trigger_store()
	_trigger_admission.append(store.script_trigger_names() if _trigger_admission.is_empty() and store != null else (_trigger_admission[-1].duplicate() if not _trigger_admission.is_empty() else {}))
	if dialogue != null: dialogue.begin_validation()

func end_script_validation() -> void:
	var fill: Dictionary = _fill_admission.pop_back()
	if not _fill_admission.is_empty():
		_fill_admission[-1] = fill
	var declarations: Dictionary = _trigger_admission.pop_back()
	if not _trigger_admission.is_empty():
		_trigger_admission[-1].merge(declarations)
	if dialogue != null: dialogue.end_validation()

func validate_script_record(record: Dictionary) -> bool:
	if int(record["op"]) == ScriptVM.OP_INC_VAR:
		return validate_inc_script_var(record["args"])
	# Every authored CreateNPC reserves one body across combined Init/Enter.
	# This explicit port ceiling does not borrow capacity from future deletes/
	# cache retirement or silently omit duplicate declarations.
	if int(record["op"]) == ScriptVM.OP_CREATE_NPC and session != null:
		_fill_admission[-1]["actors"] += 1
		if int(_fill_admission[-1]["actors"]) > ActorRegistry.MAX_ACTORS:
			fill_error = "whole hook exceeds authoritative actor capacity (no retirement or duplicate-handle credit)"
			return false
		if source_live_births:
			var admission: Dictionary = _fill_admission[-1]
			var declarations: QuestCast = admission["declarations"]
			var previous := declarations.cast.size()
			# Reuse the actual VM decoder/constructor; this declaration host has
			# no dialogue or live-birth mode and therefore no live effects.
			var decoder := ScriptVM.new()
			if not decoder._apply(record, declarations) or declarations.cast.size() != previous + 1:
				fill_error = "source birth has an invalid or duplicate script handle"
				return false
			var prepared: Dictionary = {}
			var declaration: Dictionary = declarations.cast[-1]
			fill_error = session._materialize_source_entry(declaration,
				session.source_callback_selected(declaration), admission["births"], prepared)
			if not fill_error.is_empty():
				return false
			record["source_birth_plan"] = prepared
	if int(record["op"]) == ScriptVM.OP_CREATE_TRIGGER:
		return validate_create_trigger(record["args"])
	if int(record["op"]) == ScriptVM.OP_TRIGGER_PATCH:
		return validate_trigger_patch(record["args"])
	if int(record["op"]) == ScriptVM.OP_FILL_SECTOR:
		return validate_fill_sector(record["args"], record)
	if int(record["op"]) == ScriptVM.OP_SPAWN_VALUES:
		return validate_spawn_values(record["args"])
	if int(record["op"]) == ScriptVM.OP_ATTACK and dialogue == null:
		return (script_mode & 1) == 0 and validate_positioned_attack(record)
	return dialogue.validate_record(record) if dialogue != null else int(record["op"]) not in [3, 5, 15, 18, 20, 26, 46, 55, 60, 63, 69, 86, 88, 89, 95, 104, 131, 132]


# --- queries -----------------------------------------------------------------

## Return a caller's new declarations without including passive bootstrap or
## older source lifetimes. Native bodies remain in the one canonical cast.
func placed(first_creation: int = 0) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for index in range(first_creation, cast.size()):
		var e: Dictionary = cast[index]
		if e["cell"] != NO_CELL and not e.get("deleted", false):
			out.append(e)
	out.append_array(ambient_placed)
	return out


func _index_of(handle: String, op: String) -> int:
	var e := entry(handle)
	if e.is_empty():
		push_warning("QuestCast: %s names handle '%s', which nothing created" % [op, handle])
		return -1
	return int(_by_handle[handle.to_lower()])
