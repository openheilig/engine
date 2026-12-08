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
	if quest <= 0 or quest > 99:
		active_side_quest = quest
	else:
		active_main_quest = quest
	return true
## Parent drains these into its real presentation/audio handlers.
var effects: Array[Dictionary] = []
var cast_input_revision := 0
## Source-authored named base triggers and actor FIFO survive streaming/load.
var base_triggers: Array[Dictionary] = []
var base_trigger_catalog: Array[Dictionary] = []
var _base_trigger_callbacks: Dictionary[String, Array] = {}
var _plain_portals: Dictionary[String, Array] = {}
var _plain_portal_sectors: Dictionary[Vector2i, bool] = {}
var source_commands: Array[Dictionary]:
	get:
		if session != null:
			return session.source_commands
		var empty: Array[Dictionary] = []
		return empty
var script_mode := 0
var hero_definition := ""
var _trigger_admission: Array[Dictionary] = []

const CAGE_SECTOR := Vector2i(44, 49)
const CAGE_CELL := Vector2i(2849, 3183)
const CAGE_TYPE := 5756
const CAGE_HANDLE := "R3_HQ_4.3_Tür1"
const CAGE_KEY := "quest43_cage_door"
const CAGE_TRIGGER := "682"
const CAGE_OFFSET := 3183903
const BELLEVUE_SECTOR := Vector2i(50, 40)
const BELLEVUE_DOOR_TYPE := 5672
const BELLEVUE_DOOR_KEY := "bellevue_inn_door"
const BELLEVUE_DOOR_TRIGGER := "740"
const BELLEVUE_DOOR_RAW := Vector2i(174795, 138368)
const BELLEVUE_DOOR_CELL := Vector2i(3257, 2578)
const BELLEVUE_THRESHOLD := Vector2i(3256, 2578)
const BELLEVUE_DOOR_OFFSET := 2878680
const REGION_CHEST_CELL := Vector2i(5648, 354)
const REGION_CHEST_TRIGGER := "chest701"
const REGION_CHEST_CALLBACK := "fillchest701"
const REGION_CHEST_TYPE := 5201
const REGION_CHEST_OFFSET := 374479
const REGION22_DOOR_OFFSET := 2590883
const REGION22_DOOR_HANDLE := "R22_NQ2_Tür1"
const REGION22_DOOR_STATE := "region22_door_state"
const REGION22_DOOR_TRIGGER := "860"
const REGION22_DOOR_THRESHOLD := Vector2i(4177, 2174)
const REGION22_DOOR_CELL := Vector2i(4177, 2173)
const REGION22_DOOR_RAW := Vector2i(224196, 116667)
const REGION22_DOOR_TYPE := 5756
const REGION16_DOOR_OFFSET := 2014329
const REGION16_DOOR_TRIGGER := "811"
const REGION16_DOOR_HANDLE := "R16NQ02_Tür_1"
const REGION16_DOOR_TYPE := 5703
const REGION16_DOOR_CELL := Vector2i(3802, 606)
const REGION16_DOOR_RAW := Vector2i(204075, 32576)
const REGION16_DOOR_PATCHES := [Vector2i(3802, 607), Vector2i(3802, 608)]
const REGION16_DOOR_COMMAND := 452973

# Sector53039/53040 Enter plus the Sector49043 shop door, in OP8 execution
# order: type, trigger name, cell, raw, trigger patch.
const PORTO_DOORS := {
	2834153: [5710, "770", Vector2i(3432, 2518), Vector2i(184182, 135170), Vector2i(3431, 2518)],
	2834685: [5672, "771", Vector2i(3427, 2554), Vector2i(183918, 137080), Vector2i(3426, 2554)],
	2881123: [5653, "772", Vector2i(3419, 2564), Vector2i(183535, 137644), Vector2i(3419, 2565)],
	2881559: [5733, "773", Vector2i(3454, 2575), Vector2i(185380, 138225), Vector2i(3454, 2576)],
	2881611: [5650, "774", Vector2i(3405, 2577), Vector2i(182724, 138294), Vector2i(3404, 2577)],
	2882239: [5673, "775", Vector2i(3423, 2595), Vector2i(183738, 139160), Vector2i(3423, 2593)],
	2882387: [5655, "776", Vector2i(3406, 2605), Vector2i(182839, 139849), Vector2i(3406, 2606)],
	# Sector49043Enter: the sole threshold (3198,2799) of the registered trader.
	2993952: [5739, "735", Vector2i(3198, 2798), Vector2i(171641, 150193), Vector2i(3198, 2799)],
}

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
		admission["scratch"], admission["environment"], admission["state"],
		admission["groups"], admission.get("births", {}), int(record.get("offset", -1)))
	fill_error = str(plan.get("error", ""))
	if not plan.get("ok", false):
		return false
	_stamp_group_names(plan, int(record.get("offset", -1)))
	_stamp_group_equips(plan, int(record.get("offset", -1)))
	admission["actors"] += plan["prepared"].size()
	if int(admission["actors"]) > ActorRegistry.MAX_ACTORS:
		fill_error = "whole hook exceeds authoritative actor capacity (no retirement or duplicate-handle credit)"
		return false
	admission["state"].commit_context(plan["context"])
	if source_live_births:
		admission["births"]["next_id"] += plan["prepared"].size()
		admission["births"]["next_reference"] += plan["prepared"].size()
		admission["births"]["placements"].append_array(plan["prepared"])
	record["ambient_plan"] = plan
	return true

## The opcode-115 weapon consumer's provenance stamp, in the same admission
## scope as the names: the entered sector's Enter procedure and the owning
## Fill record offset are re-derived from the mount at restore, never
## trusted from the save.
func _stamp_group_equips(plan: Dictionary, fill_offset: int) -> void:
	var procedure := Sacred.SectorScheduler.proc_name(source_sector.x, source_sector.y, "Enter")
	for birth: Dictionary in plan["births"]:
		if birth.has("equip"):
			birth["equip"]["proc"] = procedure
			birth["equip"]["fill"] = fill_offset

## The opcode-115 name consumer's staging point. enterSector clears retail's
## MakeGroup vector per entry (0x0829FB82) and FillSector reads only what the
## same entry declared, so the CURRENT admission scratch -- never a persisted
## session list -- is the declaration scope.
func validate_make_group(record: Dictionary) -> bool:
	if _fill_admission.is_empty() or record.has("procedure"):
		# A 115 reached only through a named call has no source_sector
		# procedure to re-derive its provenance from; refuse, never guess.
		return false
	var decl: Dictionary = ScriptVM.make_group_declaration(record["args"])
	if decl.is_empty() or ScriptVM.make_group_framed_bytes(record["args"]) != int(record.get("length", -1)):
		fill_error = "MakeGroup record at %d is not the mounted name contract" % int(record.get("offset", -1))
		return false
	decl["offset"] = int(record.get("offset", -1))
	_fill_admission[-1]["groups"].append(decl)
	return true

## Fill reader A (0x0827EA38): the FIRST declaration containing the birth
## type wins, even when it carries no name -- a nameless first record shadows
## later named ones for the same type. Only a numeric res id that resolves in
## the mounted text table is staged; symbolic and unresolved names stay at
## the default label (RECEIPT §3/§7). No RNG is consumed.
func _stamp_group_names(plan: Dictionary, fill_offset: int) -> void:
	var groups: Array = _fill_admission[-1]["groups"]
	if groups.is_empty():
		return
	var procedure := Sacred.SectorScheduler.proc_name(source_sector.x, source_sector.y, "Enter")
	for birth: Dictionary in plan["births"]:
		var type := int(birth["type"])
		for group: Dictionary in groups:
			if not (group["types"] as PackedInt32Array).has(type):
				continue
			var name_res := int(group["name_res"])
			if name_res > 0 and session != null and not session.group_name_text(name_res).is_empty():
				birth["name_res"] = name_res
				birth["name_offset"] = int(group["offset"])
				birth["name_proc"] = procedure
				birth["name_fill"] = fill_offset
				birth["name_cell"] = birth["cell"]
			break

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
		_trigger_admission[-1].get_or_add(str(declaration["name"]).to_lower(), -int(declaration["flags"]))
	return true

func create_trigger(args: Array) -> bool:
	var declaration := _trigger_declaration(args)
	var store := _trigger_store()
	return not declaration.is_empty() and store != null and store.create_script_trigger(declaration["name"], declaration["flags"], declaration["state"]) >= 0

const PRINCE_GUARD_SECTOR := Vector2i(45, 51)


## Mount the actual bootstrap guard trigger with its destination sector.
## Do not synthesize a gate from static art, the prince's compass or the rectangle.
func prince_guard_bootstrap(vm: ScriptVM, destination: Vector2i) -> Dictionary:
	if destination != PRINCE_GUARD_SECTOR or session == null or not session.campaign.is_empty() \
			or session.start_class != GameSession.START_CLASS or not is_running(43) \
			or str(quest_targets.get(43, {}).get("handle", "")).nocasecmp_to("Res:18104") != 0:
		return {"ok": true, "records": []}
	var store := _trigger_store()
	if store == null or session._source_bootstrap == null:
		return {"ok": false}
	if store.script_trigger_names().has("wachenprinzvalor"): return {"ok": true, "records": []}
	var code: PackedByteArray = session._source_bootstrap.code
	var records := vm.decode(code, 556245, 165)
	if records.size() != 5: return {"ok": false}
	for i in records.size():
		if records[i]["op"] != (ScriptVM.OP_CREATE_TRIGGER if i == 0 else ScriptVM.OP_TRIGGER_PATCH) \
				or records[i]["args"].is_empty() or records[i]["args"][0] != [1, "WachenPrinzValor"]:
			return {"ok": false}
	return {"ok": true, "records": records}


func set_source_trigger_state(record: Dictionary, apply: bool) -> bool:
	var name: String
	var first: Vector2i
	var step: Vector2i
	var mask: int
	match record.get("offset"):
		1723547:
			name = "WachenPrinzValor"
			first = Vector2i(2910, 3310)
			step = Vector2i.RIGHT
			mask = 1
		1700981:
			if not owns_class_opening("type_npc_vampirelady") or dialogue.current_quest != 10 or record["length"] != 14:
				return false
			name = "nogo01"
			first = Vector2i(3495,2485)
			step = Vector2i.RIGHT
			mask = 0x7fff
		58714:
			if session == null or session.campaign != "underworld" or session.start_class != "type_npc_zwerg":
				return false
			name = "nogo_hq_11"
			first = Vector2i(2309, 1242)
			step = Vector2i.DOWN
			mask = 0x7fff # 82A4B5A: start at -1, tag7 clears the high bit, tag38 sets bit0.
		_: return false
	if record["args"] != [[1, name], [7, 0], [38, 0]]: return false
	var store := _trigger_store()
	if store == null: return false
	var id: int = store.script_trigger_names().get(name.to_lower(), -1)
	if id < 0 or int(store.record(id)["flags"]) != 0x81: return false
	if mask == 0x7fff and int(store.record(id)["ref"]) != 0: return false
	for i in 4:
		if store.script_trigger_at(first + step * i, 0) != id: return false
	return not apply or store.state(id) == mask or (store.reset_bits(id, 0x8000) \
		and store.reset_bits(id, store.state(id)) and store.set_bits(id, mask))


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
	# 082A55A2 never looks up the name or writes a patch when count is zero.
	if args.size() == 1 and args[0][0] == 1 and args[0][1] is String and not args[0][1].is_empty():
		return true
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
	return validate_trigger_patch(args) and (args.size() == 1 \
		or _trigger_store().patch_script_trigger(str(args[0][1]), _trigger_cells(args)))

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

func validate_actor_sound(handle: String) -> bool:
	return session != null and (handle.nocasecmp_to("HERO") == 0 or not entry(handle).is_empty())


func script_sound(args: Array) -> bool:
	var sound := str(args[0][1])
	if args.size() == 1 or (script_mode & 1) == 0: return play_sound(sound)
	var key := str(args[1][1])
	if not validate_actor_sound(key): return false
	if sound_supported(sound):
		var handle := "HERO" if key.nocasecmp_to("HERO") == 0 else str(entry(key)["handle"])
		source_commands.append({"handle": handle, "kind": 14, "sound": sound})
	return true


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

func set_calendar_timer(id: int, minutes: int, procedure: String) -> bool:
	if session == null or not session.native_source_context.has("corpse_environment"):
		return false
	session._schedule_script_timer(id, minutes, procedure)
	return true

func delete_calendar_timer(id: int) -> bool:
	if session == null: return false
	session._delete_script_timer(id)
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


## 82B9510 sends cell/world coordinates in event261 independently of its
## caster reference. Keep signed directions until the spell takes its own arm.
func positioned_source_packet(args: Array) -> Dictionary:
	var spec := ScriptVM.positioned_attack(args)
	if spec.is_empty(): return {}
	var point: Variant = spec["point"]
	var cell: Vector3i
	if point is String and point.nocasecmp_to("CPOS:HERO") == 0:
		if session == null or session.sim.walk == null: return {}
		var hero: ActorState = session.registry.get_actor(session.player_id)
		if not session._native_alive(hero) or not hero.native_movement.positioned or hero.support_ref != 0: return {}
		var raw: Vector2i = hero.native_movement.world_position
		var occupied := Movement.native_cell(raw)
		# 826A014 returns tag32 for the actual hero. 82B9510 rounds
		# native units to a cell before applying the separate +0.5 centre.
		if not session.sim.walk.is_open_at_support(occupied.x, occupied.y, 0, hero.support_layer): return {}
		point = Vector3i(roundi(float(raw.x) * Movement.WORLD_TO_CELL),
			roundi(float(raw.y) * Movement.WORLD_TO_CELL), hero.support_layer)
	if point is String:
		var actual: Variant = script_defined_position(point)
		if actual is Vector4i:
			# DefPos radius and Z/support are separate operands. A randomly
			# positioned declaration needs the original draw owner.
			if actual.w != 0: return {}
			cell = Vector3i(actual.x, actual.y, actual.z)
		else:
			var named: Vector2i = actual if actual is Vector2i else script_position(point)
			if named == NO_CELL: return {}
			cell = Vector3i(named.x, named.y, 0)
	else:
		cell = point
	if not Rect2i(0, 0, 6400, 6400).has_point(Vector2i(abs(cell.x), abs(cell.y))) \
			or cell.z < 0 or cell.z > 15:
		return {}
	var recipient := entry(spec["handle"])
	if recipient.is_empty() or recipient.get("deleted", false): return {}
	var actor_id := int(recipient.get("actor_id", 0))
	if session == null or actor_id == 0: return {}
	var actor: ActorState = session.registry.get_actor(actor_id)
	if not session._native_alive(actor) or actor.native_reference <= 16: return {}
	return {"caster_id": actor.id, "caster_ref": actor.native_reference, "art": spec["art"],
		"raw": Movement.cell_center(Vector2i(cell.x, cell.y)),
		"layer": cell.z}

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


func hero_follows(handle: String) -> int:
	# 82A77C0 tag64 resolves a named reference before searching the hero's +924 vector.
	var resource := handle.substr(4)
	if session == null or not handle.to_lower().begins_with("res:") \
			or not resource.is_valid_int() or int(resource) <= 16:
		return -1
	var named := entry(handle)
	if named.is_empty() or named.get("deleted", false) or int(named["actor_id"]) == 0:
		return 0
	var actor: ActorState = session.registry.get_actor(int(named["actor_id"]))
	var hero: ActorState = session.registry.get_actor(session.player_id)
	if actor == null or actor.native_reference == 0 or hero == null:
		return -1
	var relations: Variant = hero.native_runtime.get("relations924")
	if not relations is PackedInt32Array:
		return -1
	if relations.size() <= 99 and relations.has(actor.native_reference):
		return 1
	# The separate +1384 getter owns horses, not ordinary followers. A riding
	# slot or steering link does not qualify that reference.
	if session._native_creatures.class_of(actor.native_type) == 4:
		return -1
	return 0


func _base_trigger_procedure(name: String) -> Dictionary:
	var registered: Array = _base_trigger_callbacks.get(name.to_lower(), [])
	if registered.size() == 1:
		return dialogue.table.proc_at(registered[0])
	if registered.is_empty():
		return dialogue.table.procedure("OMO-1" + name)
	return {} # Multiple registered callbacks need a shared whole-path admission.

## The original Region21 rectangle is present even though its name has no event vector.
func _unbound_region21_rectangle(name: String, offset: int) -> bool:
	return offset == 502151 and name == "tr_5001_stopper1_fix" and session.campaign.is_empty() \
		and session.start_class == GameSession.START_CLASS and not _base_trigger_callbacks.has(name)


func _base_trigger_record(args: Array, offset: int) -> Dictionary:
	if session == null or dialogue == null or offset < 0: return {}
	var stargate_entry: bool = offset == 486988 and session.campaign.is_empty() \
		and session.start_class == GameSession.START_CLASS \
		and args == [[1, "tpreinSpezial_Alle"], [12, Vector3i(3983, 1810, 0)]] \
		and dialogue.table.procedure("OMO-1tpreinSpezial_Alle").get("offset") == 30059
	var a: Vector3i
	var b: Vector3i
	if offset in [61127,61217,61520] and _owns_glorb_source() and session._source_bootstrap != null:
		var entrance := "neben" if offset == 61127 else "haupt"
		var prefix := "pos_%seingang_bergwerk_" % entrance
		if args != [[1, "trg_%seingang" % entrance], [12, prefix + "ll"], [13, prefix + "ur"]]: return {}
		var places: Dictionary = session._source_bootstrap.places
		if not places.has(prefix + "ll") or not places.has(prefix + "ur"): return {}
		var lower: Vector2i = places[prefix + "ll"]
		var upper: Vector2i = places[prefix + "ur"]
		a = Vector3i(lower.x, lower.y, 0)
		b = Vector3i(upper.x, upper.y, 0)
	elif args.size() == 3 and args[0][1] in ["trg_nuknukwald_eingang", "trg_nuknukwald_ausgang"]:
		var label: String = args[0][1]
		if not _owns_glorb_source() or session._source_bootstrap == null \
				or args != [[1, label], [12, label + "_ll"], [13, label + "_ur"]]: return {}
		var callback := _base_trigger_procedure(label)
		if callback.get("quest") != 24 or callback.get("name") != "OMO24" + label: return {}
		var places: Dictionary = session._source_bootstrap.places
		if not places.has(label + "_ll") or not places.has(label + "_ur"): return {}
		var lower: Vector2i = places[label + "_ll"]
		var upper: Vector2i = places[label + "_ur"]
		a = Vector3i(lower.x, lower.y, 0)
		b = Vector3i(upper.x, upper.y, 0)
	elif offset in [66686,76055]:
		var navigator := offset == 76055
		var label := "trg_hq_33a" if navigator else MINE_EXIT
		a = Vector3i(3039,5148,0) if navigator else Vector3i(1167,4230,0)
		if not _owns_glorb_source() or args != [[1,label],[4,a]] \
				or _base_trigger_procedure(label).get("offset") != (76103 if navigator else 66769): return {}
		b = a
	elif offset in [70450,70639]:
		var name := "tp_dimgate_2a" if offset == 70639 else "tp_dimgate_2b"
		var callback_offset := 70441 if offset == 70639 else 70413
		if not _owns_glorb_source() or args != [[1,name],[12,"pos_dimgate_hq_25"],[13,Vector3i(287,1306,0)]] \
				or _base_trigger_procedure(name).get("offset") != callback_offset: return {}
		var corner := script_position("pos_dimgate_hq_25")
		if corner != Vector2i(288,1307): return {}
		a = Vector3i(corner.x, corner.y, 0)
		b = args[2][1]
	else:
		if not stargate_entry and (args.size() != 3 or args[0][0] != 1 or not args[0][1] is String \
				or args[1][0] != 12 or args[2][0] != 13 or not args[1][1] is Vector3i or not args[2][1] is Vector3i):
			return {}
		a = args[1][1]
		b = a if stargate_entry else args[2][1]
	var first := Vector2i(mini(a.x,b.x), mini(a.y,b.y))
	var last := Vector2i(maxi(a.x,b.x), maxi(a.y,b.y))
	# 080F3FA6 clips the same rectangle into each covered sector. Our
	# world-cell lookup uses the inclusive bounds directly.
	if not Rect2i(0, 0, 6400, 6400).has_point(first) or not Rect2i(0, 0, 6400, 6400).has_point(last) \
			or a.z < 0 or a.z > 15 or a.z != b.z:
		return {}
	var first_sector := first / Sacred.SECT
	var last_sector := last / Sacred.SECT
	if first_sector != last_sector:
		if session.sim.walk == null: return {}
		for sy in range(first_sector.y, last_sector.y + 1):
			for sx in range(first_sector.x, last_sector.x + 1):
				if not session.sim.walk._world.has_sector(sx, sy): return {}
	var name := str(args[0][1])
	if _base_trigger_procedure(name).is_empty():
		if not _unbound_region21_rectangle(name, offset) or a != Vector3i(3556, 2002, 0) \
				or b != Vector3i(3556, 1997, 0): return {}
		# 825E21E tries OMO-1 first, then 824C5AE looks for an OMO name containing the label.
		for index in dialogue.table.procs:
			var symbol: String = dialogue.table.proc_at(index)["name"]
			if symbol.left(3).nocasecmp_to("OMO") == 0 and symbol.contains(name): return {}
	return {"name": name, "cell": first, "end": last, "layer": a.z, "offset": offset}

func set_runtime_base_trigger(args: Array, offset: int) -> bool:
	var entry := _base_trigger_record(args, offset)
	if entry.is_empty(): return false
	var rects: Array = session.native_source_context.get_or_add("runtime_base_triggers", [])
	rects.append(entry)
	return true

func validate_runtime_base_triggers(rects: Variant) -> bool:
	if not rects is Array or dialogue == null: return false
	for row: Variant in rects:
		if not row is Dictionary or not row.get("offset") is int: return false
		var offset: int = row["offset"]
		if offset < 0 or offset + 4 > dialogue.code.size() or dialogue.code.decode_u16(offset) != ScriptVM.OP_BASE_TRIGGER:
			return false
		var length: int = dialogue.code.decode_u16(offset + 2)
		if length < 4 or offset + length > dialogue.code.size(): return false
		var source: Array = dialogue.vm.decode(dialogue.code, offset, length)
		if source.size() != 1 or row != _base_trigger_record(source[0]["args"], offset):
			return false
	return true

func _base_trigger_contains(entry: Dictionary, cell: Vector2i, layer: int) -> bool:
	var lo: Vector2i = entry["cell"]
	var hi: Vector2i = entry["end"]
	return cell.x >= lo.x and cell.y >= lo.y and cell.x <= hi.x and cell.y <= hi.y \
		and (layer if layer > 1 else 0) == (entry["layer"] if entry["layer"] > 1 else 0)


const HERO_AMBUSHES := {
	2960: {"y": Vector2i(2897, 2903), "id": 438, "name": "rg2g1_start", "offset": 317031, "length": 169, "group": 5565},
	2377: {"y": Vector2i(2927, 2935), "id": 439, "name": "rg4g1_start", "offset": 317200, "length": 164, "group": 5566},
	2670: {"y": Vector2i(2593, 2604), "id": 443, "name": "rg15g2_start", "offset": 318529, "length": 165, "group": 5572},
	2079: {"y": Vector2i(3262, 3273), "id": 444, "name": "rg6g1_start", "offset": 318694, "length": 164, "group": 5573},
	2002: {"y": Vector2i(2455, 2464), "id": 445, "name": "rg11g1_start", "offset": 318858, "length": 165, "group": 5574},
}


func named_checkpoint_entry_births(procedure: Dictionary, quest: int) -> bool:
	match int(procedure.get("offset",-1)):
		1727324:
			return session != null and session.campaign.is_empty() and session.start_class == GameSession.START_CLASS \
				and quest == 44 and procedure.get("name") == "Init44" and procedure.get("length") == 595
		74642:
			return quest == 32 and procedure.get("name") == "QIS_OnEnter32" \
				and procedure.get("length") == 689 and _owns_glorb_source()
		80033:
			return quest == 36 and procedure.get("name") == "QIS_OnEnter36" \
				and procedure.get("length") == 267 and _owns_glorb_source()
		80640:
			return quest == 37 and procedure.get("name") == "QIS_OnEnter37" \
				and procedure.get("length") == 297 and _owns_glorb_source()
		78601:
			return quest == 34 and procedure.get("name") == "QIS_OnEnter34" \
				and procedure.get("length") == 363 and _owns_glorb_source()
	return false


func source_event_uses_live_births(procedure: Dictionary) -> bool:
	if _vernon_amulet_death(procedure): return true
	if _owns_glorb_source() and procedure.get("name") == "od_sakkara_hq_36":
		return procedure.get("quest") == 36 and procedure.get("offset") == 79936 and procedure.get("length") == 79
	if _owns_glorb_source():
		return (procedure.get("name") == GameSession.MINE_DEMON_DEATH \
			and procedure.get("offset") == 62948 and procedure.get("length") == 222) \
			or (procedure.get("name") == "od_sakkara_kap1" \
			and procedure.get("offset") == 65184 and procedure.get("length") == 114) \
			or (procedure.get("name") == "OMO-1trg_dimensionstor1" \
			and procedure.get("offset") == 62511 and procedure.get("length") == 42) \
			or (procedure.get("name") == "OMO15start_anim_hq_15" \
			and procedure.get("offset") == 65365 and procedure.get("length") == 68) \
			or (procedure.get("name") == "OMO24trg_barrieren_setzen" and procedure.get("quest") == 24 \
			and procedure.get("offset") == 69491 and procedure.get("length") == 858) \
			or (procedure.get("name") == TUKTUK_DEATH and procedure.get("quest") == 24 \
			and procedure.get("offset") == 68684 and procedure.get("length") == 400) \
			or (procedure.get("name") == CERIRI_DEATH and procedure.get("quest") == 25 \
			and procedure.get("offset") == 70505 and procedure.get("length") == 114) \
			or (procedure.get("name") == "OMO-1tp_dimgate_2a" and procedure.get("quest") == -1 \
			and procedure.get("offset") == 70441 and procedure.get("length") == 64) \
			or (procedure.get("name") == SECOND_SAKKARA_DEATH and procedure.get("quest") == 26 \
			and procedure.get("offset") == 72954 and procedure.get("length") == 79) \
			or (procedure.get("name") == "OMO26start_anim_hq_26" and procedure.get("quest") == 26 \
			and procedure.get("offset") == 73104 and procedure.get("length") == 184) \
			or (procedure.get("name") == "od_3201" and procedure.get("quest") == 32 \
			and procedure.get("offset") == 74484 and procedure.get("length") == 158)
	if session == null or not session.campaign.is_empty() or session.start_class != GameSession.START_CLASS:
		return false
	if procedure.get("name") == "OMO5002Hinterhalt5002":
		return procedure.get("quest") == 5002 and procedure.get("offset") == 130975 and procedure.get("length") == 2602
	if procedure.get("quest") != -1: return false
	if procedure.get("name") == "OMO-1rg2q1_start":
		return procedure.get("offset") == 295875 and procedure.get("length") == 403
	for x: int in HERO_AMBUSHES:
		var ambush: Dictionary = HERO_AMBUSHES[x]
		if procedure.get("offset") == ambush["offset"]:
			return procedure.get("length") == ambush["length"] and procedure.get("name") == "OMO-1" + ambush["name"]
	return false


## Index installed unconditional ground teleports; quest-controlled procedures
## keep their existing whole-event admission.
func _index_plain_portals() -> void:
	for row: Dictionary in base_triggers:
		var name: String = row["name"]
		if not _plain_portals.has(name):
			var proc := _base_trigger_procedure(name)
			if proc.is_empty() or proc["quest"] != -1: continue
			var body: Array = dialogue.vm.decode(dialogue.code, proc["offset"], proc["length"])
			if body.size() != 1 or body[0]["op"] != ScriptVM.OP_TELEPORT: continue
			var args: Array = body[0]["args"]
			if args.size() not in [1, 2] or args[0][0] != 4 or not args[0][1] is String: continue
			if args.size() == 2 and (args[1][0] != 3 or not args[1][1] is int): continue
			if not Rect2i(1, 1, 6399, 6399).has_point(script_position(args[0][1])): continue
			_plain_portals[name] = args
		var first: Vector2i = row["cell"] / Sacred.SECT
		var last: Vector2i = row["end"] / Sacred.SECT
		for x in range(first.x, last.x + 1):
			for y in range(first.y, last.y + 1):
				_plain_portal_sectors[Vector2i(x, y)] = true


func _enter_plain_portal(args: Array, actor_id: int) -> String:
	var hero: ActorState = session.registry.get_actor(actor_id)
	if not session._native_alive(hero): return ""
	var facing := hero.facing
	if args.size() == 2 and int(args[1][1]) >= 0:
		facing = Movement.heading_from_degrees(float(args[1][1])).normalized()
	var destination := script_position(args[0][1])
	if _owns_glorb_source():
		return "" if _warp_underworld_party(hero,destination,facing,true) else "the original portal could not place the current party"
	_warp_script_hero(destination,facing,true)
	return ""


func enter_runtime_base_trigger(cell: Vector2i, layer: int, actor_id: int) -> String:
	var name := ""
	var offset := -1
	for entry: Dictionary in session.native_source_context.get("runtime_base_triggers", []):
		if _base_trigger_contains(entry, cell, layer):
			if entry["offset"] == 70639 and is_done(25): continue
			name = entry["name"]
			offset = entry["offset"]
			break
	var ordinary: bool = session.campaign.is_empty() and session.start_class == GameSession.START_CLASS
	var porto_departure: bool = cell / Sacred.SECT == Vector2i(50, 43) \
		and (ordinary and is_running(22) or owns_class_opening("type_npc_daemonin") and is_running(3))
	var stargate_return: bool = cell == Vector2i(3324, 5481) and ordinary \
		and session.native_source_context.has(NativeStargate.KEY)
	var reciprocal_battle: bool = ordinary and layer <= 1 and cell.x in [3125, 3127] \
		and cell.y >= 2741 and cell.y <= 2751
	var hero_battle: Variant = HERO_AMBUSHES.get(cell.x) if ordinary and layer <= 1 else null
	var hero_battle_here: bool = hero_battle != null and cell.y >= hero_battle["y"].x and cell.y <= hero_battle["y"].y
	var portal_sector := _plain_portal_sectors.has(cell / Sacred.SECT)
	if name.is_empty() and not porto_departure and not stargate_return and not reciprocal_battle \
			and not hero_battle_here and not portal_sector:
		return ""
	# Existing authored rectangles precede runtime inserts in their sector.
	for authored: Dictionary in base_triggers:
		if not _base_trigger_contains(authored, cell, layer):
			continue
		var portal: Array = _plain_portals.get(authored["name"], [])
		if not portal.is_empty() and actor_id == session.player_id and (script_mode & 1) == 0:
			return _enter_plain_portal(portal, actor_id)
		var battle_rect: bool = reciprocal_battle and (authored["id"] == 428 and authored["name"] == "rg2q1_start" \
			or authored["id"] == 429 and authored["name"] == "rg2q1_setvar")
		battle_rect = battle_rect or (hero_battle_here and authored["id"] == hero_battle["id"] \
			and authored["name"] == hero_battle["name"])
		if not name.is_empty() or authored["name"].nocasecmp_to("leave_rg1") == 0 \
				or stargate_return and authored["name"] == "tprausSpezial_Alle" or battle_rect:
			name = authored["name"]
			offset = -1
		break
	if name.is_empty():
		return ""
	if session.campaign == "underworld" and name == "gate_ahnenschmiede_beschworen":
		# The opening cutscene retires both handles before quest11 reuses them.
		for handle in ["res:17801", "res:17790"]:
			if not entry(handle).get("deleted", true): return ""
	var procedure := _base_trigger_procedure(name)
	if procedure.is_empty():
		if _unbound_region21_rectangle(name, offset): return ""
		return "unadmitted overlapping base trigger: " + name
	if not dialogue._run_named_event(procedure, actor_id):
		return "base trigger %s: %s" % [name, dialogue.last_error]
	return ""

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
	var name := str(args[0][1])
	_remove_base_triggers(base_triggers, name, sector)
	if session != null and session.native_source_context.has("runtime_base_triggers"):
		var rects: Array = session.native_source_context["runtime_base_triggers"]
		_remove_base_triggers(rects, name, sector)
		if rects.is_empty(): session.native_source_context.erase("runtime_base_triggers")
	return true

func _remove_base_triggers(records: Array, name: String, sector: Vector2i) -> void:
	for i in range(records.size() - 1, -1, -1):
		var record: Dictionary = records[i]
		var cell: Vector2i = record["cell"]
		var candidate := Vector2i(cell.x / Sacred.SECT, cell.y / Sacred.SECT)
		if str(record["name"]).nocasecmp_to(name) == 0 \
				and (sector == NO_CELL or absi(candidate.x - sector.x) <= 1 and absi(candidate.y - sector.y) <= 1):
			records.remove_at(i)

func set_anim_mode(interrupt := false) -> bool:
	script_mode |= 3 if interrupt else 1
	effects.append({"kind": "ActorTaskMode", "event": 19, "subtype": 3, "value": 1})
	# Gold 0x86 resets the controlled actor only when its task vector is empty.
	if interrupt and session != null:
		var hero: ActorState = session.registry.get_actor(session.player_id)
		if hero != null and not source_commands.any(func(task: Dictionary) -> bool:
				return str(task["handle"]).nocasecmp_to("HERO") == 0):
			if hero.native_movement.state252 != 0: session._stop_talk_movement()
			if int(hero.native_runtime.get("state336", 0)) != 0: session.cancel_attack(hero.id)
	return true


func queue_actor_animation(args: Array, apply: bool) -> bool:
	if args == [[1, "res:17801"], [1, "res:17790"], [11, 255]]:
		if session == null or session.campaign != "underworld" or (apply and (script_mode & 1) == 0):
			return false
		var carrier: ActorState = session.registry.get_actor(int(entry("res:17801").get("actor_id", 0)))
		if not session.toggle_ritual_carry(carrier, false): return false
		if apply: source_commands.append({"handle": "res:17801", "kind": 3, "carry": true})
		return true
	# Native task3 uses the secondary referent only for motion255; 79/80
	# enter the ordinary one-shot branch.
	if session != null and session.campaign == "underworld" \
			and args in [[[1, "res:17801"], [1, "res:17790"], [11, 79]],
				[[1, "res:17801"], [1, "res:17791"], [11, 80]]]:
		args = [args[0], args[2]]
	if session == null or args.size() not in [2, 3] or args[0][0] != 1 \
			or args[1][0] != 11 or not args[1][1] is int or args[1][1] < 1 or args[1][1] > 254 \
			or (args.size() == 3 and (args[2][0] != 11 or not args[2][1] is int)):
		return false
	var owner := entry(str(args[0][1]))
	if owner.is_empty() or owner.get("deleted", true): return false
	var actor: ActorState = session.registry.get_actor(int(owner.get("actor_id", 0)))
	if actor == null or actor.hp <= 0 or actor.native_motion == null: return false
	if actor.native_motion.descriptor(args[1][1]).is_empty() \
			and not is_demon_missing_motion(actor, args[1][1]): return false
	if apply:
		if (script_mode & 1) == 0: return false
		source_commands.append({"handle": str(owner["handle"]), "kind": 3, "motion": args[1][1], "started": false})
	return true


func is_demon_missing_motion(actor: ActorState, motion: int) -> bool:
	return session.campaign == "underworld" and actor.native_type == 185 \
		and actor.native_runtime.get("handle") == "res:17801" and motion == 80 \
		and session.native_models().native_motion_absent(actor.native_motion.model_entry, motion)

func queue_actor_wait(args: Array, apply: bool) -> bool:
	if args == [[1,"HERO"],[95,3]] and _owns_glorb_source() and dialogue.current_quest == 35:
		if not session._native_alive(session.registry.get_actor(session.player_id)): return false
		if apply:
			if (script_mode & 1) == 0: return false
			source_commands.append({"handle":"HERO","kind":2,"deadline":session.sim.native_ring_dispatch_clock + 3.0})
		return true
	var wait := 0.0
	if args == [[1, "res:17801"], [95, -250]]: wait = 2.5
	elif args == [[1, "res:17801"], [1, "res:17801"], [95, -150]]: wait = 1.5
	elif args == [[1, "res:17801"], [1, "res:17801"], [95, -70]]: wait = 0.7
	if session != null and session.campaign == "underworld" and wait > 0.0:
		if not apply and source_live_births and not _fill_admission.is_empty() \
				and not _fill_admission[-1]["declarations"].entry("res:17801").is_empty():
			return true
		var actor := entry("res:17801")
		if actor.get("actor_id", 0) <= 0 or actor.get("deleted", true): return false
		if apply:
			if (script_mode & 1) == 0: return false
			source_commands.append({"handle": "res:17801", "kind": 2,
				"deadline": session.sim.native_ring_dispatch_clock + wait})
		return true
	if session == null or args.size() != 3 or args[0][0] != 1 or args[1][0] != 1 \
			or args[2] != [92, 0]: return false
	if args == [[1,ANDUCAR],[1,"HERO"],[92,0]] and owns_class_opening("type_npc_daemonin"):
		if not session._native_alive(session.registry.get_actor(int(entry(ANDUCAR).get("actor_id",0)))):
			return false
		if apply:
			if (script_mode & 1) == 0: return false
			source_commands.append({"handle":ANDUCAR,"kind":2,"target":"HERO"})
		return true
	var owner := entry(str(args[0][1]))
	var target := entry(str(args[1][1]))
	if owner.is_empty() or target.is_empty() or owner.get("deleted", true) or target.get("deleted", true):
		return false
	if apply:
		if (script_mode & 1) == 0: return false
		source_commands.append({"handle": str(owner["handle"]), "kind": 2, "target": str(target["handle"])})
	return true


func ritual_ground_effect(args: Array, apply: bool) -> bool:
	if session == null or session.campaign != "underworld" or args.size() != 5 \
			or args[0][0] != 11 or args[1][0] != 11:
		return false
	var cell := Vector3i(int(args[0][1]), int(args[1][1]), 0)
	var release := cell == Vector3i(6258, 3871, 0) and args.slice(2) == [[1, ""], [11, 0xd0a527], [11, 3]]
	if not release and (args.slice(2) != [[1, ""], [11, 0xbbee00], [11, 1]] \
			or (cell != Vector3i(6258, 3870, 0) and cell not in RITUAL_BARRIERS.values())): return false
	if apply:
		var rows: Array = session.native_source_context.get_or_add("script_cast_effect791", [])
		rows.append({"ref": session._allocate_native_reference(),
			"raw": Movement.cell_center(Vector2i(cell.x, cell.y)), "support": 0, "layer": 0,
			"age": 0.0, "selector": 3 if release else 0})
	return true


func queue_ritual_effect(args: Array, apply: bool) -> bool:
	if session == null or session.campaign != "underworld" or args.size() != 6 \
			or args[0] != [11, -2] or args[1][0] != 11 or args[1][1] not in [-1, -5, -2, -6, -3, -7] \
			or args.slice(2) != [[1, "res:17791"], [1, "res:17791"], [11, 0xff0000], [11, 1]]:
		return false
	var actor := entry("res:17791")
	if actor.get("actor_id", 0) <= 0 or actor.get("deleted", true): return false
	if apply:
		if (script_mode & 1) == 0: return false
		source_commands.append({"handle": "res:17791", "kind": 13, "selector": args[1][1]})
	return true


func set_script_focus(args: Array, apply: bool) -> bool:
	if session == null or args.size() != 1 or args[0][0] != 1: return false
	var handle := str(args[0][1])
	var id: int = session.player_id if handle.nocasecmp_to("HERO") == 0 else int(entry(handle).get("actor_id", 0))
	if session.registry.get_actor(id) == null:
		return not apply and source_live_births and not _fill_admission.is_empty() \
			and not _fill_admission[-1]["declarations"].entry(handle).is_empty()
	if apply:
		if id == session.player_id: session.native_source_context.erase("script_camera_actor")
		else: session.native_source_context["script_camera_actor"] = id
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

func validate_teleport(args: Array, queued: bool) -> bool:
	if args.size() != 2 or int(args[0][0]) != 1 or int(args[1][0]) not in [4, 12, 13] \
			or not args[1][1] is Vector3i:
		return false
	var cell: Vector3i = args[1][1]
	if entry(str(args[0][1])).is_empty() or cell.x <= 0 or cell.y <= 0 \
			or cell.x >= 6400 or cell.y >= 6400 or cell.z < 0 or cell.z > 15:
		return false
	return queued or _immediate_npc_teleport(args, false)

func script_teleport(args: Array) -> bool:
	if (script_mode & 1) == 0:
		return _immediate_npc_teleport(args, true)
	if not validate_teleport(args, true):
		return false
	var cell: Vector3i = args[1][1]
	source_commands.append({"handle": str(entry(str(args[0][1]))["handle"]),
		"kind": 9, "cell": Vector2i(cell.x, cell.y), "layer": cell.z})
	return true

func _immediate_npc_teleport(args: Array, apply: bool) -> bool:
	if session == null or args.size() != 2 or args[0][0] != 1 or args[1][0] != 4 \
			or not args[1][1] is Vector3i:
		return false
	var actor: ActorState = session.registry.get_actor(int(entry(str(args[0][1])).get("actor_id", 0)))
	if not session._native_alive(actor) or actor.native_reference <= 16 \
			or not actor.native_runtime.get("relations924", []).is_empty():
		return false
	# shortcut: 0829E54A → 081A08EA exact nonhero ground placement only;
	# admit storeys, linked actors or random fallback when their effects are owned.
	var cell: Vector3i = args[1][1]
	if cell.z != 0 or not Rect2i(1, 1, 6399, 6399).has_point(Vector2i(cell.x, cell.y)):
		return false
	var position: Dictionary = session.sim.native_recovery_position(actor, Vector2i(cell.x, cell.y), 0)
	if not position.get("accepted", false): return false
	if not apply: return true
	session.cancel_attack(actor.id)
	actor.native_movement.stop()
	actor.native_movement.bind_native_position(position["world_position"], actor.facing)
	actor.cell = Movement.world_to_cell(actor.native_movement.world_position)
	actor.support_ref = 0
	actor.support_layer = 0
	actor.native_movement.state252 = 0
	actor.native_flags |= 0x40000000
	actor.native_runtime["flags"] = actor.native_flags
	if actor.native_profile.has("flags"):
		actor.native_profile["flags"] = actor.native_flags
	actor.native_runtime["state338"] = 0
	actor.movement_phase = 0
	actor.direct_movement = false
	session._stamp_native_cell(actor)
	return true

const DEMON_METEOR := [[1, "res:17801"], [4, Vector3i(6257, 3862, 0)], [103, "ECS_METEOR"]]


func queue_demon_meteor(apply: bool) -> bool:
	if session == null or session.campaign != "underworld": return false
	var packet := positioned_source_packet(DEMON_METEOR)
	if packet.is_empty(): return false
	if apply:
		if (script_mode & 1) == 0: return false
		source_commands.append({"handle": "res:17801", "kind": 4, "meteor": true})
	return true


func script_attack(args: Array, apply: bool, staged: Dictionary = {}) -> bool:
	if not staged.is_empty():
		if session == null or (script_mode & 1) != 0:
			return false
		var actor: ActorState = session.registry.get_actor(staged["caster_id"])
		if not session._native_alive(actor) or actor.native_reference != staged["caster_ref"]:
			return false
		var listener: int = session.authored_listener8(actor)
		return listener == staged.get("listener", listener) \
			and _dispatch_positioned_attack(actor, staged, listener, apply)
	if args.size() == 3:
		# 82B9510 bypasses event261 only for Teleport and a confirmed absent
		# listener. A running/unknown listener must not become an instant move.
		var packet := positioned_source_packet(args)
		if packet.is_empty() or packet["art"] not in [1, 26]: return false
		var caster: ActorState = session.registry.get_actor(packet["caster_id"])
		var listener: int = session.authored_listener8(caster)
		if listener == 0x80:
			if packet["art"] == 26:
				return GameSession.PositionedMeteor.begin(session, caster, packet, apply)
			return GameSession.PositionedTeleport.begin(session, caster, packet, apply)
		if listener != 0 or packet["art"] != 1: return false
		var raw: Vector2i = packet["raw"]
		var cell := Movement.native_cell(raw.abs())
		return _immediate_npc_teleport([args[0], [4, Vector3i(cell.x, cell.y, packet["layer"])]], apply)
	if session == null or args.size() != 2 or args[0][0] != 1 or args[1][0] != 1:
		return false
	var actor: ActorState = session.registry.get_actor(int(entry(str(args[0][1])).get("actor_id", 0)))
	var named_hero := str(args[1][1]).nocasecmp_to("HERO") == 0
	var target: ActorState = session.registry.get_actor(session.player_id if named_hero \
		else int(entry(str(args[1][1])).get("actor_id", 0)))
	if not session._native_alive(actor) or not session._native_alive(target) or actor.id == target.id \
			or actor.id == session.player_id or actor.native_motion == null \
			or (actor.native_flags & 2) != 0 or int(actor.native_runtime["linked_ref"]) != 0 \
			or (int(actor.native_runtime["flags512"]) & 0x10) != 0:
		return false
	if named_hero:
		if not session.is_hostile(actor.id): return false
	elif target.id == session.player_id or target.native_motion == null \
			or not session.authored_npc_hostility(actor, target):
		return false
	if not apply: return true
	_apply_script_attack(actor, target.id)
	return true


const FORCED_DUEL_OFFSET := 453031
const FORCED_DUEL_ARGS := [[1, "res:17201"], [1, "res:17205"]]


static func is_forced_duel_source(type: int, runtime: Dictionary) -> bool:
	return type == 313 and runtime.get("origin") == "authored" \
		and runtime.get("handle") == "res:17201" and runtime.get("source_offset") == 454727


static func is_forced_duel_victim(type: int, runtime: Dictionary) -> bool:
	return type == 669 and runtime.get("origin") == "authored" \
		and runtime.get("handle") == "res:17205" and runtime.get("source_offset") == 454666


func forced_duel(record: Dictionary, apply: bool) -> bool:
	if session == null or dialogue == null or not session.campaign.is_empty() \
			or session.start_class != GameSession.START_CLASS \
			or record.get("offset") != FORCED_DUEL_OFFSET or record.get("op") != ScriptVM.OP_ATTACK \
			or record.get("length") != 26 or record.get("args") != FORCED_DUEL_ARGS:
		return false
	var source: ActorState = session.registry.get_actor(int(entry("res:17201").get("actor_id", 0)))
	var target: ActorState = session.registry.get_actor(int(entry("res:17205").get("actor_id", 0)))
	var hero: ActorState = session.registry.get_actor(session.player_id)
	if not session._native_alive(source) or not session._native_alive(target) or not session._native_alive(hero) \
			or source.native_motion == null or target.native_motion == null \
			or not is_forced_duel_source(source.native_type, source.native_runtime) \
			or not is_forced_duel_victim(target.native_type, target.native_runtime) \
			or target.native_runtime.get("class") != 14 or source.native_runtime.get("multiplayer") != false \
			or source.native_movement.linked_ref != 0 or target.native_movement.linked_ref != 0:
		return false
	if source.native_runtime.get("class") == 13:
		if source.native_runtime.get("forced_duel_offset") != FORCED_DUEL_OFFSET: return false
	else:
		if source.native_runtime.get("class") != 14 or session._source_event_adapter == null: return false
		# 819A974 combines both directed relations. 82E2CF2 kind4 changes
		# the attacker here because it is an enemy of the hero.
		var relations := [session._source_event_adapter._hostility(source, target),
			session._source_event_adapter._hostility(target, source),
			session._source_event_adapter._hostility(source, hero),
			session._source_event_adapter._hostility(hero, source)]
		if relations[0].get("hostile") != false or relations[1].get("hostile") != false \
				or not relations[2].has("hostile") or not relations[3].has("hostile") \
				or not (relations[2]["hostile"] or relations[3]["hostile"]): return false
		if apply:
			source.native_runtime["class"] = 13
			source.native_profile["class"] = 13
			source.native_runtime["forced_duel_offset"] = FORCED_DUEL_OFFSET
	if apply: _apply_script_attack(source, target.id)
	return true


func _apply_script_attack(actor: ActorState, target_id: int) -> void:
	# 82B9510 sends command256 without resetting an existing primary4/8 target.
	if actor.native_movement.state252 not in [4, 8]:
		actor.native_movement.state252 = 8 if (int(actor.native_runtime["flags512"]) & 0x600000) != 0 \
			else session._source_group_combat_mode(actor)
		actor.native_movement.substate254 = 0
		actor.native_target_id = target_id


const AMBUSH_TIMER_ATTACK := 130961
const AMBUSH_TIMER_BIRTHS := [130783, 130825, 130872, 130919]
const AMBUSH_TIMER_ARGS := [[17, 5002], [17, 5001]]
const AMBUSH_OPENING_ATTACKS := [131247, 131685, 132123, 132561, 132999, 133437]
const AMBUSH_OPENING_ADJUSTMENTS := [0, 47, 89, 131, 173, 215]


static func is_ambush_attacker(type: int, runtime: Dictionary) -> bool:
	if type != 124 or runtime.get("origin") != "authored" or runtime.get("group") != 5002: return false
	var offset := int(runtime.get("source_offset", -1))
	if offset in AMBUSH_TIMER_BIRTHS: return true
	var relative := offset - 130990
	return relative >= 0 and relative < 6 * 438 and relative % 438 in AMBUSH_OPENING_ADJUSTMENTS


static func is_ambush_defender(runtime: Dictionary) -> bool:
	var birth := int(runtime.get("source_offset", -1))
	return runtime.get("origin") == "authored" and runtime.get("group") == 5001 \
		and (birth in [488971, 489050, 489122, 489177, 489232, 489287, 489359] \
			or birth in [501706, 501785, 501857, 501912, 501967, 502022, 502094])


func _plan_ambush_attack(record: Dictionary) -> bool:
	if dialogue == null or dialogue.current_quest != 5002 or not session.campaign.is_empty() \
			or session.start_class != GameSession.START_CLASS or record.get("length") != 14 \
			or record.get("args") != AMBUSH_TIMER_ARGS or session._source_event_adapter == null:
		return false
	var admission: Dictionary = _fill_admission[-1]["births"]
	var live_groups: Dictionary = session.native_source_context["groups29968"]
	var offset: int = record["offset"]
	var opening := offset != AMBUSH_TIMER_ATTACK
	if opening and live_groups.has(5002): return false
	var roster: Array = live_groups.get(5001, [])
	if roster.is_empty() or roster.size() > 1000: return false
	var defenders: Array[ActorState] = []
	for reference: int in roster:
		var target: ActorState = session._actor_by_source_reference(reference)
		if not session._native_alive(target) or target.native_motion == null \
				or target.native_movement.linked_ref != 0 or not is_ambush_defender(target.native_runtime):
			return false
		defenders.append(target)
	var attackers: Array[ActorState] = []
	for reference: int in live_groups.get(5002, []):
		var existing: ActorState = session._actor_by_source_reference(reference)
		if not session._native_alive(existing) or existing.native_motion == null \
				or not is_ambush_attacker(existing.native_type, existing.native_runtime) \
				or existing.native_runtime["source_offset"] in AMBUSH_TIMER_BIRTHS \
				or existing.native_runtime["class"] not in [2, 13] \
				or (existing.native_flags & 2) != 0 or existing.native_movement.linked_ref != 0:
			return false
		for command: Dictionary in source_commands:
			if command["handle"] == existing.native_runtime["handle"]: return false
		attackers.append(existing)
	var carry := attackers.size()
	for actor: ActorState in admission["placements"]:
		if actor.native_runtime.get("group", 0) != 5002: continue
		if not session._native_alive(actor) or actor.native_motion == null \
				or not is_ambush_attacker(actor.native_type, actor.native_runtime) \
				or actor.native_runtime.get("class") != 2 or (actor.native_flags & 2) != 0 \
				or actor.native_movement.linked_ref != 0: return false
		var index := attackers.size() - carry
		var expected := AMBUSH_OPENING_ADJUSTMENTS if opening else AMBUSH_TIMER_BIRTHS
		if index >= expected.size() or int(actor.native_runtime["source_offset"]) \
				!= (offset - 257 + int(expected[index]) if opening else int(expected[index])):
			return false
		attackers.append(actor)
	if attackers.size() - carry != (6 if opening else 4) or attackers.size() > 1000: return false
	var hero: ActorState = session.registry.get_actor(session.player_id)
	if not session._native_alive(hero): return false
	var rng: RefCounted = admission["state"]
	var before: int = rng.rng_state
	var pairs := PackedInt32Array()
	var forced := PackedInt32Array()
	for actor: ActorState in attackers:
		var target := defenders[0] if defenders.size() == 1 else defenders[rng.draw() % defenders.size()]
		var forward: Dictionary = session._source_event_adapter._hostility(actor, target)
		var reverse: Dictionary = session._source_event_adapter._hostility(target, actor)
		if not forward.has("hostile") or not reverse.has("hostile"): return false
		if not forward["hostile"]:
			if reverse["hostile"]: return false
			var to_hero: Dictionary = session._source_event_adapter._hostility(actor, hero)
			var from_hero: Dictionary = session._source_event_adapter._hostility(hero, actor)
			if not to_hero.has("hostile") or not from_hero.has("hostile") \
					or not (to_hero["hostile"] or from_hero["hostile"]):
				return false
			forced.append(actor.id)
		pairs.append(actor.id)
		pairs.append(target.id)
	record["group_attack_plan"] = {"before": before, "after": rng.rng_state, "pairs": pairs, "forced": forced}
	return true

const RECIPROCAL_GUARDS := [295933, 296006, 296063, 296120]


static func _reciprocal_attacker(type: int, runtime: Dictionary) -> bool:
	return type == 42 and runtime.get("origin") == "authored" and runtime.get("group") == 0 \
		and runtime.get("class") == 2 and runtime.get("source_offset") == 296177 \
		and str(runtime.get("handle", "")).nocasecmp_to("res:19000") == 0


static func _reciprocal_defender(slot: int, type: int, runtime: Dictionary) -> bool:
	return slot >= 0 and slot < RECIPROCAL_GUARDS.size() and type == (297 if slot == 0 else 288) \
		and runtime.get("origin") == "authored" and runtime.get("group") == 5558 and runtime.get("class") == 7 \
		and runtime.get("source_offset") == RECIPROCAL_GUARDS[slot] \
		and str(runtime.get("handle", "")).nocasecmp_to("res:%d" % (19001 + slot)) == 0


static func is_reciprocal_battle_pair(a: ActorState, b: ActorState) -> bool:
	return _reciprocal_attacker(a.native_type, a.native_runtime) and _reciprocal_defender(
		RECIPROCAL_GUARDS.find(b.native_runtime.get("source_offset")), b.native_type, b.native_runtime)


func _plan_reciprocal_battle(record: Dictionary) -> bool:
	var to_group: bool = record["offset"] == 296230
	const NAMED := [1, "Res:19000"]
	const GROUP := [17, 5558]
	if not session.campaign.is_empty() or session.start_class != GameSession.START_CLASS \
			or dialogue == null or dialogue.current_quest != -1 or record.get("length") != 20 \
			or record.get("args") != ([NAMED, GROUP] if to_group else [GROUP, NAMED]) \
			or session._source_event_adapter == null or session.native_source_context["groups29968"].has(5558):
		return false
	var admission: Dictionary = _fill_admission[-1]["births"]
	var roster: Array[ActorState] = []
	var named: ActorState
	for actor: ActorState in admission["placements"]:
		var runtime: Dictionary = actor.native_runtime
		if runtime.get("group") == 5558:
			if not _reciprocal_defender(roster.size(), actor.native_type, runtime): return false
			roster.append(actor)
		elif str(runtime.get("handle", "")).nocasecmp_to("res:19000") == 0:
			if named != null or not _reciprocal_attacker(actor.native_type, runtime): return false
			named = actor
		else:
			continue
		if not session._native_alive(actor) or actor.native_motion == null or actor.native_movement.linked_ref != 0 \
				or (actor.native_flags & 2) != 0 or (int(runtime["flags512"]) & 0x10) != 0:
			return false
	if named == null or roster.size() != 4: return false
	var rng: RefCounted = admission["state"]
	var before: int = rng.rng_state
	var pairs := PackedInt32Array()
	# 82B9510: a named attacker draws one target; group→named traverses the
	# original ordered group without a draw. This roster is already hostile.
	for member: ActorState in roster:
		if not session.authored_npc_hostility(named, member) or not session.authored_npc_hostility(member, named):
			return false
		if not to_group:
			pairs.append(member.id)
			pairs.append(named.id)
	if to_group:
		pairs.append(named.id)
		pairs.append(roster[rng.draw() % roster.size()].id)
	record["group_attack_plan"] = {"before": before, "after": rng.rng_state, "pairs": pairs}
	return true

func _plan_hero_ambush(record: Dictionary) -> bool:
	if not session.campaign.is_empty() or session.start_class != GameSession.START_CLASS \
			or dialogue == null or dialogue.current_quest != -1 or record.get("length") != 15 \
			or session._source_event_adapter == null:
		return false
	var group := 0
	var first := 0
	for x: int in HERO_AMBUSHES:
		var ambush: Dictionary = HERO_AMBUSHES[x]
		if record["offset"] != ambush["offset"] + ambush["length"] - 15: continue
		group = ambush["group"]
		first = int(record["offset"]) - (137 if group == 5565 else 132)
		break
	if group == 0 or record["args"] != [[17, group], [1, "Hero"]] \
			or session.native_source_context["groups29968"].has(group):
		return false
	var hero: ActorState = session.registry.get_actor(session.player_id)
	if not session._native_alive(hero): return false
	var admission: Dictionary = _fill_admission[-1]["births"]
	var pairs := PackedInt32Array()
	const TYPES := [273, 262, 307, 308]
	for actor: ActorState in admission["placements"]:
		var runtime: Dictionary = actor.native_runtime
		if runtime.get("group") != group: continue
		@warning_ignore("integer_division")
		var slot := pairs.size() / 2
		var birth_offset := first + 33 * slot + (5 if group == 5565 and slot >= 2 else 0)
		if slot >= TYPES.size() or actor.native_type != TYPES[slot] or runtime["origin"] != "authored" \
				or runtime["source_offset"] != birth_offset or runtime["class"] != 14 \
				or not session._native_alive(actor) or actor.native_motion == null \
				or actor.native_movement.linked_ref != 0 or (actor.native_flags & 2) != 0 \
				or (int(runtime["flags512"]) & 0x10) != 0:
			return false
		# The source roster is already hostile; group→Hero makes no draws and
		# must never convert the current Hero to class13 on a missing relation.
		if not session._source_event_adapter._hostility(actor, hero).get("hostile", false) \
				or not session._source_event_adapter._hostility(hero, actor).get("hostile", false):
			return false
		pairs.append(actor.id)
		pairs.append(hero.id)
	if pairs.size() != 8: return false
	var state: int = admission["state"].rng_state
	record["group_attack_plan"] = {"before": state, "after": state, "pairs": pairs}
	return true


static func is_valor_guard(actor: ActorState) -> bool:
	return actor.native_type == 197 and actor.native_runtime.get("origin") == "authored" \
		and actor.native_runtime.get("source_offset") in [59333, 59381]

const PRUTUK_GUARD_GROUP := 2301
const PRUTUK_DEATH := "prutuk_befreit"
const TUKTUK_DEATH := "eq_24"
const CERIRI_DEATH := "drop_glyphe_2a"
const SECOND_SAKKARA_DEATH := "drop_glyphe_2b"
const SOURCE_GLYPH_OFFSETS := [63054, 65219, 70540, 72954, 79936]
const PRUTUK_SIGHT := "attack_hero"

func _prutuk_guard_group(record: Dictionary, apply: bool) -> bool:
	if not _owns_glorb_source() or dialogue.current_quest != 23 or not is_running(23) \
			or record["length"] != 15 or record["args"] != [[17,PRUTUK_GUARD_GROUP],[1,"HERO"]]:
		return false
	var hero: ActorState = session.registry.get_actor(session.player_id)
	if not session._native_alive(hero): return false
	var refs: Array = session.native_source_context["groups29968"].get(PRUTUK_GUARD_GROUP, [])
	for reference: int in refs:
		var guard: ActorState = session._actor_by_source_reference(reference)
		if guard == null or not session._is_prutuk_guard(guard.native_type, guard.native_runtime): return false
		if session._native_alive(guard):
			if guard.native_motion == null or guard.native_movement.linked_ref != 0 \
					or (int(guard.native_runtime["flags512"]) & 0x10) != 0: return false
	if apply:
		for reference: int in refs:
			var guard: ActorState = session._actor_by_source_reference(reference)
			if session._native_alive(guard): _apply_script_attack(guard, hero.id)
	else:
		record["group_attack_plan"] = true
	return true

## 8295AD2 prunes dead members and ends the current procedure if any survive.
func _prutuk_group_dead(record: Dictionary, expected_stop: int) -> int:
	if not _owns_glorb_source() or dialogue.current_quest != 23 or not is_running(23) \
			or record["offset"] != 68050 or record["length"] != 9 or record["args"] != [[11,PRUTUK_GUARD_GROUP]]:
		return -1
	var owner: ActorState = session.registry.get_actor(dialogue.owner_id)
	if owner == null or not owner.native_death_consumed or not session._is_prutuk_guard(owner.native_type, owner.native_runtime):
		return -1
	var groups: Dictionary = session.native_source_context["groups29968"]
	var refs: Array = groups.get(PRUTUK_GUARD_GROUP, [])
	if not refs.has(owner.native_reference): return -1
	var alive := 0
	for reference: int in refs:
		var guard: ActorState = session._actor_by_source_reference(reference)
		if guard == null or not session._is_prutuk_guard(guard.native_type, guard.native_runtime): return -1
		if session._native_alive(guard): alive += 1
	var stop := int(alive != 0)
	if expected_stop >= 0:
		if stop != expected_stop: return -1
		owner.native_runtime["group"] = 0
		refs.erase(owner.native_reference)
		if refs.is_empty(): groups.erase(PRUTUK_GUARD_GROUP)
	return stop

func prutuk_release_dialogue(record: Dictionary, apply: bool) -> bool:
	if not _owns_glorb_source() or dialogue.current_quest != 23 or not is_running(23) \
			or record["length"] != 36 or record["args"] != [[1,"res:17807"],[9,"dlg_prutuk_hq_23"],[107,0]]:
		return false
	var definition: int = dialogue.definition_index("dlg_prutuk_hq_23")
	if definition <= 0 or entry("res:17807").is_empty(): return false
	return not apply or dialogue.bind_dialogue("res:17807", definition)


## GroupDead has two mounted consumers. Admission reads only; apply checks
## that the roster still agrees with the selected procedure branch.
func group_dead(record: Dictionary, expected_stop: int = -1) -> int:
	var offset: int = record.get("offset", -1)
	if offset == 68050:
		return _prutuk_group_dead(record, expected_stop)
	if offset in [74484,76208]:
		var quest := 32 if offset == 74484 else 33
		var group := 3201 if quest == 32 else 3301
		if not _owns_glorb_source() or dialogue.current_quest != quest or not is_running(quest) \
				or record["length"] != 9 or record["args"] != [[11,group]]:
			return -1
		var victim: ActorState = session.registry.get_actor(dialogue.owner_id)
		if victim == null or not victim.native_death_consumed or victim.native_runtime.get("origin") != "authored" \
				or pirate_fight_group(victim.native_type,victim.native_runtime.get("source_offset",-1)) != group \
				or not session.native_source_context["groups29968"].get(group,[]).has(victim.native_reference):
			return -1
		return session._valor_group_dead(expected_stop, group)
	if session == null or session.campaign != "underworld" or offset != 58165 \
			or record.get("length") != 9 or record["args"] != [[11, 1101]]:
		return -1
	return session._valor_group_dead(expected_stop)

static func pirate_fight_group(type: int, offset: int) -> int:
	if type == 348 and offset == 76607: return 3301
	return 3201 if type >= 178 and type <= 181 and (offset - 74855 - (type - 178) * 119) in [0,43,81] else 0



## Exact Dwarf guards are already hostile and skip 82B9510's class13 side path.
func _valor_group_attack(record: Dictionary, apply: bool) -> bool:
	if session.campaign != "underworld" or record.get("length") != 15 \
			or record["args"] != [[17, 1101], [1, "HERO"]] or session._source_event_adapter == null:
		return false
	var hero: ActorState = session.registry.get_actor(session.player_id)
	if not session._native_alive(hero): return false
	var dwarf: bool = session.start_class == "type_npc_zwerg"
	var refs: Array = session.native_source_context["groups29968"].get(1101, [])
	var roster: Array[ActorState] = []
	for reference: int in refs:
		var guard: ActorState = session._actor_by_source_reference(reference)
		if not session._native_alive(guard): continue
		if not is_valor_guard(guard) or guard.native_runtime.get("group") != 1101 \
				or guard.native_motion == null or guard.native_movement.linked_ref != 0 \
				or (guard.native_runtime["flags512"] & 0x10) != 0:
			return false
		if dwarf:
			var owner := entry(str(guard.native_runtime.get("handle", "")))
			var declaration: Dictionary = owner.get("creation", {})
			if guard.native_runtime["class"] != 14 or owner.get("actor_id") != guard.id \
					or not session._is_dwarf_valor_constructor(owner, declaration) \
					or guard.native_runtime["source_offset"] != declaration["source_offset"] \
					or guard.native_runtime.get("creation_tags") != declaration["tags"]:
				return false
		var towards: Dictionary = session._source_event_adapter._hostility(guard, hero)
		var from_hero: Dictionary = session._source_event_adapter._hostility(hero, guard)
		if towards.get("hostile") != dwarf or from_hero.get("hostile") != dwarf: return false
		roster.append(guard)
	if apply:
		for guard: ActorState in roster:
			_apply_script_attack(guard, hero.id)
	else:
		record["group_attack_plan"] = true
	return true


func group_script_attack(record: Dictionary, apply: bool) -> bool:
	if session == null or (script_mode & 1) != 0: return false
	if record.get("offset") == 58538: return _valor_group_attack(record, apply)
	if record.get("offset") == 67908: return _prutuk_guard_group(record, apply)
	if record.get("offset") == PERCY_VOLCANO_ATTACK: return volcano_pirate_attack(record, apply)
	if not source_live_births: return false
	if apply:
		var plan: Dictionary = record.get("group_attack_plan", {})
		if plan.is_empty() or session.ambient.rng_state != plan["before"]: return false
		var forced: PackedInt32Array = plan.get("forced", PackedInt32Array())
		for id in forced:
			var actor: ActorState = session.registry.get_actor(id)
			if actor == null or not is_ambush_attacker(actor.native_type, actor.native_runtime):
				return false
		for id in forced:
			var actor: ActorState = session.registry.get_actor(id)
			actor.native_runtime["class"] = 13
			actor.native_profile["class"] = 13
			actor.native_runtime["field1223"] = 1
			actor.native_runtime["forced_ambush_offset"] = record["offset"]
		var pairs: PackedInt32Array = plan["pairs"]
		for i in range(0, pairs.size(), 2):
			_apply_script_attack(session.registry.get_actor(pairs[i]), pairs[i + 1])
		session.ambient.rng_state = plan["after"]
		return true
	var offset := int(record["offset"])
	if offset == AMBUSH_TIMER_ATTACK or offset in AMBUSH_OPENING_ATTACKS:
		return _plan_ambush_attack(record)
	if offset in [296230, 296250]: return _plan_reciprocal_battle(record)
	if record.get("length") == 15: return _plan_hero_ambush(record)
	var group := 6000 if offset == 347040 else (6002 if offset == 347054 else 0)
	if group == 0 or record["length"] != 14 or record["args"] != [[17, group], [17, group + 1]]: return false
	var admission: Dictionary = _fill_admission[-1]["births"]
	var groups: Dictionary = session.native_source_context["groups29968"]
	# The battle records follow their complete constructor lists, not arbitrary groups.
	if groups.has(group) or groups.has(group + 1): return false
	var attackers: Array[ActorState] = []
	var defenders: Array[ActorState] = []
	for actor: ActorState in admission["placements"]:
		if actor.native_runtime["group"] == group: attackers.append(actor)
		elif actor.native_runtime["group"] == group + 1: defenders.append(actor)
	if attackers.size() != 3 or defenders.size() != 4: return false
	for actor: ActorState in attackers:
		if not session._native_alive(actor) or actor.native_motion == null or (actor.native_flags & 2) != 0 \
				or int(actor.native_runtime["linked_ref"]) != 0 or (int(actor.native_runtime["flags512"]) & 0x10) != 0:
			return false
		for target: ActorState in defenders:
			if not session._native_alive(target) or target.native_motion == null \
					or not session.authored_npc_hostility(actor, target): return false
	var rng: RefCounted = admission["state"]
	var before: int = rng.rng_state
	var pairs := PackedInt32Array()
	for actor: ActorState in attackers:
		pairs.append(actor.id)
		pairs.append(defenders[rng.draw() % defenders.size()].id)
	record["group_attack_plan"] = {"before": before, "after": rng.rng_state, "pairs": pairs}
	return true


## 82B2030 clears the dialogue binding for the bare, group-only form.
func group_state(record: Dictionary, apply: bool) -> bool:
	var args: Array = record["args"]
	if args.size() != 1 or args[0][0] != 17:
		return name_script_group(record, apply)
	if session == null or dialogue == null or not args[0][1] is int or args[0][1] <= 0:
		return false
	var members: Array = session.native_source_context["groups29968"].get(args[0][1], [])
	var actors: Array[ActorState] = []
	for reference: int in members:
		var actor: ActorState = session._actor_by_source_reference(reference)
		if actor == null: continue # The native reference may have retired since creation.
		if (actor.native_flags & 0x10) != 0: return false
		var handle: String = actor.native_runtime.get("handle", "")
		if entry(handle).get("actor_id", 0) != actor.id: return false
		actors.append(actor)
	if actors.is_empty(): return false
	if apply:
		for actor: ActorState in actors:
			dialogue.bind_dialogue(actor.native_runtime["handle"], 0)
			actor.native_runtime["dialogue581"] = 0
	return true


func name_script_group(record: Dictionary, apply: bool) -> bool:
	if not source_live_births or session == null: return false
	var offset: int = record["offset"]
	if offset not in [491486, 504273] or record["length"] != 20 \
			or record["args"] != [[17, 5003], [1, "res:17784"]]: return false
	if apply:
		var ids: PackedInt32Array = record.get("group_name_ids", PackedInt32Array())
		if ids.size() != 13: return false
		for id in ids:
			session.registry.get_actor(id).native_runtime["script_name_resource"] = 17784
		return true
	var ids := PackedInt32Array()
	# 82B2030 changes the name only when 8160366 still returns the body type.
	for actor: ActorState in _fill_admission[-1]["births"]["placements"]:
		var runtime := actor.native_runtime
		if int(runtime.get("group", 0)) != 5003 \
				or not valid_goblin_name_birth(int(runtime.get("source_offset", -1)), offset): continue
		if not runtime["handle"].begins_with("NON_UNIQUE") or session._native_items.base_name_reference(actor.native_type) != actor.native_type:
			return false
		ids.append(actor.id)
	if ids.size() != 13: return false
	record["group_name_ids"] = ids
	return true


static func valid_goblin_name_birth(birth: int, command: int) -> bool:
	return (birth == command - 41 or birth == command - 94 \
		or (birth >= command - 567 and birth <= command - 137 and (command - 137 - birth) % 43 == 0))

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
				if proc.is_empty() or dialogue._ordinary_dq_procedure(proc["name"]):
					continue # Native opcode22 ignores WorkFunktion's result.
				var records_in_call: Array = dialogue.vm.decode(dialogue.code, proc["offset"], proc["length"])
				if not records_in_call.any(func(record: Dictionary) -> bool: return int(record["op"]) in [1, 4, 23, 39]):
					continue # Calls without placement/actor declarations stay outside this importer.
				visiting[name] = true
				if not _import_declarations(records_in_call, visiting, true):
					return false
				visiting.erase(name)
			39:
				if args.size() == 2 and args[0][0] == 11 and args[1][0] == 1:
					var idx := int(args[0][1])
					if idx > 0 and not dialogue.table.proc_at(idx).is_empty():
						var callbacks: Array = _base_trigger_callbacks.get_or_add(str(args[1][1]).to_lower(), [])
						callbacks.append(idx)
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
				var end := Vector2i(maxi(first.x, second.x), maxi(first.y, second.y))
				var layer: int = args[1][1].z if args.size() > 1 and args[1][1] is Vector3i else 0
				var declaration := {"name": str(args[0][1]), "cell": cell, "end": end, "layer": layer,
					"id": base_trigger_catalog.size()}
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


func dec_script_var(name: String, amount: int) -> bool:
	var previous := named_variable(name)
	set_script_var(name, ScriptVM.decremented_value(int(previous["value"]), amount) \
		if previous["found"] else amount)
	return true


func create_npc(handle: String, creature: int, name: String, task: String,
		art: String, cell: Vector2i = NO_CELL, source_offset := -1) -> bool:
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
	var index := cast.size()
	if _by_handle.has(key):
		# Retail's sector scripts create every NPC under the placeholder
		# handle "NON_UNIQUE" (the runtime renumbers them); uniquify that
		# shape instead of dropping the placement. Any other duplicate
		# reports rather than guessing which one wins.
		if session != null and session.campaign == "underworld" \
				and key in ["res:17801", "res:17790"] and entry(key).get("deleted", false):
			index = int(_by_handle[key])
		elif key == "res:17792" and source_offset in SAKKARA_PREDECESSOR and creature == 94 \
				and session != null and session.quest_log._owns_glorb_source() \
				and is_consumed_sakkara(session.registry.get_actor(int(entry(key)["actor_id"])), \
					entry(key)["creation"], SAKKARA_PREDECESSOR[source_offset].x):
			# Native CreateNPC binds the name to a new referent and keeps the corpse.
			pass
		elif key != "non_unique":
			push_warning("QuestCast: handle '%s' created twice" % handle)
			return false
		else:
			var n := 2
			while _by_handle.has("%s#%d" % [key, n]):
				n += 1
			key = "%s#%d" % [key, n]
			handle = "%s#%d" % [handle, n]
	_by_handle[key] = index
	var created := {"handle": handle, "creature": creature, "name": name,
		"task": task, "art": art, "cell": cell, "spawn_world": spawn_world,
		"goto_set": false, "compass": false, "main": 0, "off": 0,
		"dialogue": 0, "actor_id": 0, "deleted": false}
	created["creation"] = {"source_offset": -1, "explicit_level": 0,
		"suppress_realization": false, "death_callback": "", "heading": -1,
		"group": 0, "tags": []}
	if index == cast.size(): cast.append(created)
	else: cast[index] = created
	cast_input_revision += 1
	return true


const SAKKARA_PREDECESSOR := {73454: Vector2i(65551,26), 80212: Vector2i(73454,36)}

static func is_consumed_sakkara(actor: ActorState, declaration: Dictionary, offset: int) -> bool:
	return actor != null and actor.native_type == 94 and actor.native_death_consumed \
		and declaration.get("source_offset") == offset


## Goto is a command, not a placement. Preserve the creation point even when
## the script issues it before the production actor has been bound.
func demon_vilya_cell() -> Vector2i:
	if session == null or session.campaign != "underworld": return NO_CELL
	var actor: ActorState = session.registry.get_actor(int(entry("res:17790").get("actor_id", 0)))
	return Movement.native_cell(actor.native_movement.world_position) if session._native_alive(actor) \
		and actor.native_movement.positioned and actor.support_layer == 0 else NO_CELL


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

func _group_goto_cell(args: Array) -> Vector2i:
	if session == null or args.size() != 2 or args[0][0] != 17 or not args[0][1] is int \
			or args[0][1] <= 0 or args[1][0] != 4 or not args[1][1] is Vector3i:
		return NO_CELL
	var cell: Vector3i = args[1][1]
	return Vector2i(cell.x, cell.y) if Rect2i(1, 1, 6398, 6398).has_point(Vector2i(cell.x, cell.y)) and cell.z == 0 else NO_CELL

func group_goto(args: Array) -> bool:
	var cell := _group_goto_cell(args)
	if cell == NO_CELL: return false
	var center := Movement.cell_center(cell)
	var members: Array = session.native_source_context["groups29968"].get(args[0][1], [])
	for ordinal in members.size():
		var actor: ActorState = session._actor_by_source_reference(members[ordinal])
		if actor == null: continue
		var raw := center
		if ordinal != 0:
			var radius := 20.0 if ordinal <= 4 else (40.0 if ordinal <= 12 else 60.0)
			var angle: float = (session.ambient.draw() % 360) * 0.017452778
			var cosine := cos(angle) * radius
			var sine := sin(angle) * radius
			raw = Vector2i(int(center.x + cosine - sine), int(center.y + sine + cosine))
		if not session._native_alive(actor): continue
		var handle := str(actor.native_runtime.get("handle", ""))
		if not source_commands.any(func(task: Dictionary) -> bool: return task["handle"].nocasecmp_to(handle) == 0):
			session.cancel_attack(actor.id)
		source_commands.append({"handle": handle, "kind": 1, "raw": raw, "cell": Movement.native_cell(raw),
			"layer": actor.support_layer, "started": false, "attempts": 0, "origin": null})
	return true

## 82B43EC: selector 123 inserts the group into a 3-wide layout, then
## scans a 5x5 fallback in x/y order. Selector 138 emits after insertion.
const PERCY_BETRAYAL_STATE := 79370
const PERCY_BETRAYAL_ARGS := [[1,"res:17816"],[17,3101],[8,0],[18,0],[107,0],[10,0],[5,"od_pottypercy"]]
const PERCY_VOLCANO_ATTACK := 79413
const PERCY_ATTACK_ARGS := [[17,3101],[1,"HERO"]]
const PERCY_CREW_BIRTHS := [74109,74184,74212,74240,76485]
const PERCY_CREW_TYPES := [171,172,172,172,357]

static func is_volcano_pirate(type: int, runtime: Dictionary) -> bool:
	var i := PERCY_CREW_BIRTHS.find(runtime.get("source_offset"))
	return i >= 0 and PERCY_CREW_TYPES[i] == type and runtime.get("group") == 3101 \
		and runtime.get("origin") == "authored"

func close_volcano_percy(record: Dictionary) -> bool:
	if not _owns_glorb_source() or dialogue.current_quest != 35 or not is_running(35) \
			or record["length"] != 16 or record["args"] != [[1,"res:17816"]]: return false
	var body: ActorState = session.registry.get_actor(dialogue.owner_id)
	# A bare NPCstate leaves bindings and options at their sentinels.
	return body != null and body.native_death_consumed and session._is_percy_betrayal(body.native_type,body.native_runtime)


func volcano_percy_state(record: Dictionary, apply: bool) -> bool:
	if not _owns_glorb_source() or dialogue.current_quest != 35 or not is_running(35) \
			or record["length"] != 43 or record["args"] != PERCY_BETRAYAL_ARGS \
			or dialogue.table.procedure("od_pottypercy").get("offset") != 79428:
		return false
	var percy: ActorState = session.registry.get_actor(int(entry("res:17816").get("actor_id",0)))
	if not session._native_alive(percy) or percy.native_type != 171 or not is_volcano_pirate(171,percy.native_runtime) \
			or percy.id != dialogue.owner_id or percy.native_runtime.has("percy_betrayal_state"): return false
	var hero: ActorState = session.registry.get_actor(session.player_id)
	if not session._native_alive(hero): return false
	if apply:
		if not dialogue.bind_dialogue("res:17816",0): return false
		percy.native_runtime["dialogue581"] = 0
		percy.native_runtime["flags695"] &= ~8
		percy.native_runtime["percy_betrayal_state"] = PERCY_BETRAYAL_STATE
		var flags := int(percy.native_runtime["flags500"])
		percy.native_runtime["flags500"] = (flags & (0x6682304 | 0x2000)) | 1
		percy.native_profile["flags500"] = percy.native_runtime["flags500"] | (int(percy.native_profile["flags500"]) & 0x8000000)
		if not session.is_hostile(percy.id) or percy.native_runtime["class"] == 6:
			var faction := 14 if percy.native_runtime["class"] == 7 or (flags & 0x4000) != 0 else 2
			percy.native_runtime["class"] = faction
			percy.native_profile["class"] = faction
		percy.native_runtime["flags512"] &= ~0x40
		session.native_callbacks.append({"actor_id":percy.id,"source_ref":percy.native_reference,
			"procedure":"od_pottypercy","source_offset":PERCY_BETRAYAL_STATE})
	return true

func volcano_pirate_attack(record: Dictionary, apply: bool) -> bool:
	if not _owns_glorb_source() or dialogue.current_quest != 35 or not is_running(35) \
			or record["length"] != 15 or record["args"] != PERCY_ATTACK_ARGS:
		return false
	var hero: ActorState = session.registry.get_actor(session.player_id)
	if not session._native_alive(hero): return false
	var refs: Array = session.native_source_context["groups29968"].get(3101,[])
	if refs.size() != PERCY_CREW_BIRTHS.size(): return false
	var crew: Array[ActorState] = []
	for i in refs.size():
		var pirate: ActorState = session._actor_by_source_reference(refs[i])
		if not session._native_alive(pirate) or not is_volcano_pirate(pirate.native_type,pirate.native_runtime) \
				or pirate.native_runtime["source_offset"] != PERCY_CREW_BIRTHS[i] \
				or pirate.native_motion == null or pirate.native_flags & 2 or pirate.native_runtime["linked_ref"] != 0:
			return false
		crew.append(pirate)
	if not apply:
		record["group_attack_plan"] = true
		return true
	for pirate in crew:
		if not session.is_hostile(pirate.id):
			pirate.native_runtime["class"] = 13
			pirate.native_profile["class"] = 13
			pirate.native_runtime["field1223"] = 1
			pirate.native_runtime["volcano_attack_offset"] = PERCY_VOLCANO_ATTACK
		_apply_script_attack(pirate,hero.id)
	return true


const PERCY_VOLCANO_POSITION := Vector3i(4780,5971,0)
const PERCY_VOLCANO_BINDING := [[1,"res:17816"],[2,171],[9,"dlg_pottypercy_hq_35"],[107,1],[14,0],
	[4,PERCY_VOLCANO_POSITION],[17,3101]]

func rebind_volcano_percy(record: Dictionary, apply: bool) -> bool:
	if not _owns_glorb_source() or dialogue.current_quest != 35 or record["length"] != 64 \
			or record["args"] != PERCY_VOLCANO_BINDING: return false
	var percy: ActorState = session.registry.get_actor(int(entry("res:17816").get("actor_id",0)))
	var index: int = dialogue.definition_index("dlg_pottypercy_hq_35")
	var teleport := [[1,"res:17816"],[4,PERCY_VOLCANO_POSITION]]
	if not session._native_alive(percy) or percy.native_type != 171 \
			or percy.native_runtime.get("source_offset") != 74109 or percy.native_runtime["group"] != 3101 \
			or not session.native_source_context["groups29968"].get(3101, []).has(percy.native_reference) \
			or session.is_hostile(percy.id) or index <= 0 or not _immediate_npc_teleport(teleport, false):
		return false
	if not apply: return true
	if not _immediate_npc_teleport(teleport, true) or not dialogue.bind_dialogue("res:17816", index):
		return false
	percy.native_runtime["flags695"] |= 8
	percy.native_runtime["flags512"] &= ~0x40
	percy.native_runtime["dialogue581"] = index
	entry("res:17816")["cell"] = Vector2i(PERCY_VOLCANO_POSITION.x,PERCY_VOLCANO_POSITION.y)
	return true


func pirate_group_transfer(record: Dictionary, apply: bool) -> bool:
	var volcano: bool = record["offset"] == 79639
	var shore: bool = record["offset"] == 78796
	var center := PERCY_VOLCANO_POSITION if volcano else (Vector3i(2695,4980,0) if shore else Vector3i(3206,4505,0))
	if not _owns_glorb_source() or dialogue.current_quest != (35 if volcano else (34 if shore else 32)) \
			or record["length"] != (23 if volcano else 24) \
			or record["args"] != ([[17,3101],[4,center],[123,0]] if volcano else [[17,3101],[4,center],[123,0],[138,0]]):
		return false
	if not (is_running(34) or is_done(34) if volcano else is_running(33 if shore else 32)): return false
	var members: Array = session.native_source_context["groups29968"].get(3101,[])
	if members.size() != (5 if shore or volcano else 4): return false
	var landings: Array[Vector2i] = []
	for i in members.size():
		var actor: ActorState = session._actor_by_source_reference(members[i])
		if not session._native_alive(actor) or not is_volcano_pirate(actor.native_type,actor.native_runtime) \
				or actor.native_runtime.get("source_offset") != PERCY_CREW_BIRTHS[i]:
			return false
		var base := Vector2i(center.x + i % 3 - 1, center.y + i / 3 - 1)
		var cell := base
		if not session.sim.native_recovery_position(actor,cell,0).get("accepted",false):
			cell = NO_CELL
			for dx in range(-2,3):
				for dy in range(-2,3):
					var candidate := base + Vector2i(dx,dy)
					if session.sim.native_recovery_position(actor,candidate,0).get("accepted",false):
						cell = candidate
						break
				if cell != NO_CELL: break
		if cell == NO_CELL: return false
		landings.append(cell)
	if not apply:
		if source_live_births and not volcano: _fill_admission[-1]["births"]["next_reference"] += members.size()
		return true
	var effects: Array = [] if volcano else session.native_source_context.get_or_add("script_cast_effect791", [])
	for i in members.size():
		var actor: ActorState = session._actor_by_source_reference(members[i])
		var handle := str(actor.native_runtime["handle"])
		var cell := landings[i]
		if not _immediate_npc_teleport([[1,handle],[4,Vector3i(cell.x,cell.y,0)]], true): return false
		entry(handle)["cell"] = cell
		if not volcano:
			effects.append({"ref":session._allocate_native_reference(),"raw":actor.native_movement.world_position,
				"support":0,"layer":0,"age":0.0,"selector":0,"rgb":33023,"pirate_transfer":true})
	return true




func _apply_goto(entry: Dictionary, preference: int = 0, raw: Vector2i = NO_CELL) -> void:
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
		if raw == NO_CELL or not session.sim.walk.is_open_at_support(entry["cell"].x, entry["cell"].y,
				actor.support_ref, actor.support_layer):
			endpoint = PathWindow.blocked_action_endpoint(origin, entry["cell"], session.sim.walk,
				actor.support_ref, actor.support_layer)
		else:
			endpoint = raw
	var target := Movement.world_to_cell(endpoint)
	actor.local_command_direct = false
	actor.native_movement.local_target = target
	actor.heading = (target - actor.cell).normalized()


func quest_compass(handle: String, quest: int = -1, radius: int = 1200) -> void:
	if quest < 0 and dialogue != null: quest = dialogue.current_quest
	if handle.nocasecmp_to("off") == 0:
		var previous: String = quest_targets.get(quest, {}).get("handle", "")
		quest_targets.erase(quest)
		cast_input_revision += 1
		if not previous.is_empty() and not quest_targets.values().any(func(target: Dictionary) -> bool:
			return str(target.get("handle", "")).nocasecmp_to(previous) == 0):
			var owner := entry(previous)
			if not owner.is_empty(): owner["compass"] = false
		return
	var glyph_offset := -1
	match [quest, handle]:
		[14, "res:17819"]: glyph_offset = 63054
		[15, "res:17820"]: glyph_offset = 65219
		[25, "res:17821"]: glyph_offset = 70540
		[26, "res:17822"]: glyph_offset = 72954
		[36, "res:17823"]: glyph_offset = 79936
	if glyph_offset >= 0 and _owns_glorb_source():
		for item: ItemInstances.Instance in session.items.all_instances():
			if item.location == ItemInstances.Location.GROUND and item.native_state.get("quest_ground_offset") == glyph_offset:
				quest_targets[quest] = {"cell":item.cell, "radius":radius, "handle":handle}
				cast_input_revision += 1
				return
	var i := _index_of(handle, "QuestKompassObj")
	if i >= 0:
		cast[i]["compass"] = true
		if quest >= 0:
			quest_targets[quest] = {"cell":Vector2i(cast[i]["cell"]), "radius":radius, "handle":handle}
			cast_input_revision += 1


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
			4, 12, 13:
				if arg[1] is Vector3i:
					e["layer"] = arg[1].z
				elif arg[1] is String:
					var point: Variant = script_defined_position(arg[1])
					if point is Vector4i and point.w >= 0: e["layer"] = point.w
					if point is Vector4i and point.z > 0: declaration["random_position"] = point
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
	if _vernon_amulet_death(body):
		return "" if dialogue._run_named_event(body, actor_id) else str(dialogue.last_error)
	var victim: ActorState = session.registry.get_actor(actor_id)
	if procedure == "od_pottypercy" and body.get("quest") == 35 and body.get("offset") == 79428 \
			and body.get("length") == 120 and victim != null and session._is_percy_betrayal(victim.native_type,victim.native_runtime):
		return "" if dialogue._run_named_event(body, actor_id) else str(dialogue.last_error)
	if procedure == "od_vernon" and body.get("quest") == 34 and body.get("offset") == 78096 \
			and body.get("length") == 103 and victim != null and session._is_vernon_duel(victim.native_type,victim.native_runtime):
		return "" if dialogue._run_named_event(body, actor_id) else str(dialogue.last_error)
	if procedure == "od_sakkara_hq_36" and source_event_uses_live_births(body):
		return "" if dialogue._run_named_event(body, actor_id) else str(dialogue.last_error)
	if procedure in [GameSession.MINE_DEMON_DEATH, "od_sakkara_kap1", PRUTUK_DEATH,
			TUKTUK_DEATH, CERIRI_DEATH, SECOND_SAKKARA_DEATH, "od_3201", "od_3301"]:
		return "" if dialogue._run_named_event(body, actor_id) else str(dialogue.last_error)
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
		if procedure.is_empty() or dialogue._ordinary_dq_procedure(procedure["name"]):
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
	_index_plain_portals()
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


const DEFINED_POSITIONS := "script_defined_positions"
const POSITION_POOLS := "script_position_pools"
const REGION_POOLS := "script_region_pools"
const QUEST_SETUP := "script_setup_quests"
const DYNAMIC_QUEST_GIVERS := "dynamic_quest_givers"
var _position_preview: Dictionary = {}

## Quest 12 uses only the mounted Dwarf drop/counter records.
const GLORB_DROPS := "lareniar_drop_selectors"
const GLORB_PICKUP := "lareniar_pickup_count"
const GLORB_ITEM := 1359
const GLORB_ROWS := [Vector3i(188, GLORB_ITEM, 50), Vector3i(245, GLORB_ITEM, 50)]
const GLORB_CONTENT := "623e3d9a44eaf823f4af0f6d1ab3989921d60acb9ee4b984d9c4bde45845de3e"


func _owns_glorb_source() -> bool:
	return session != null and session.campaign == "underworld" and session.start_class == "type_npc_zwerg" \
		and session._content_identity.get("sha256") == GLORB_CONTENT and dialogue != null


func glorb_objective(record: Dictionary, apply: bool) -> bool:
	if not _owns_glorb_source() or dialogue.current_quest != 12 or not is_running(12):
		return false
	var context: Dictionary = session.native_source_context
	var offset: int = record.get("offset", -1)
	var length: int = record.get("length", -1)
	var args: Array = record["args"]
	if record["op"] == ScriptVM.OP_PICKUP_COUNTER:
		if offset != 60048 or length != 21 or args != [[2, GLORB_ITEM], [11, 1], [65, "eq_12"]] \
				or context.has(GLORB_PICKUP):
			return false
		if apply: context[GLORB_PICKUP] = 1
		return true
	var cleanup := offset in [60167, 60186]
	if (not cleanup and offset not in [60010, 60029]) or length != 19 \
			or cleanup != context.has(GLORB_PICKUP):
		return false
	var row: Vector3i = GLORB_ROWS[0 if offset in [60010, 60167] else 1]
	if args != [[2, row.x], [11, 0 if cleanup else row.z], [2, row.y]]: return false
	if apply:
		if cleanup:
			var armed: Array = context[GLORB_DROPS]
			armed.erase(row)
			if armed.is_empty(): context.erase(GLORB_DROPS)
		else:
			var armed: Array = context.get_or_add(GLORB_DROPS, [])
			armed.append(row)
	return true


func valid_saved_glorb(context: Dictionary, snap: Dictionary) -> bool:
	if not context.has(GLORB_PICKUP) and not context.has(GLORB_DROPS): return true
	if not _owns_glorb_source() or not context.get(GLORB_PICKUP) is int or context[GLORB_PICKUP] != 1 \
			or context.get(GLORB_DROPS) != GLORB_ROWS or not snap.get("quest_entered") is Array \
			or not snap["quest_entered"].any(func(id): return id == 12 or id == 12.0) \
			or snap["quest_entered"].any(func(id): return id == 13 or id == 13.0) or not snap.get("dialogue") is Dictionary:
		return false
	var fragment: Dictionary = snap["dialogue"]
	var bindings: Variant = fragment.get("cast_bindings")
	if not bindings is Dictionary: return false
	var owner: Variant = bindings.get("res:17795")
	return owner is Dictionary and owner.get("deleted") == false \
		and owner.get("dialogue") == dialogue.definition_index("dlg_lareniar_hq_12b") \
		and fragment.get("completed") is Array \
		and not fragment["completed"].any(func(id): return id == 12 or id == 12.0) \
		and fragment.get("failed", []) is Array \
		and not fragment.get("failed", []).any(func(id): return id == 12 or id == 12.0)


static func valid_defined_position(label: Variant, cell: Variant) -> bool:
	return label is String and not label.is_empty() and label == label.to_lower() \
		and label.length() <= 63 and cell is Vector2i \
		and cell.x >= 0 and cell.y >= 0 and cell.x < 6400 and cell.y < 6400


static func valid_named_position(label: Variant, point: Variant) -> bool:
	if point is Vector2i:
		# Region15's attack/teleport operand carries a signed destination.
		return (label == "pos_teleport15031" and point == Vector2i(-2584, -2602)) \
			or valid_defined_position(label, point)
	return point is Vector4i and point.z >= -1 and point.w >= -1 and point.w <= 15 \
		and valid_defined_position(label, Vector2i(point.x, point.y))


## Native order is x, y, jitter radius, support layer.
func define_position(record: Dictionary, apply: bool) -> bool:
	var args: Array = record["args"]
	if session == null or args.size() < 3 or args.size() > 5 or args[0][0] != 1:
		return false
	for index in range(1, args.size()):
		if args[index][0] != 11: return false
	var label := str(args[0][1]).to_lower()
	var point: Variant = Vector2i(args[1][1], args[2][1]) if args.size() == 3 \
		else Vector4i(args[1][1], args[2][1], args[3][1], args[4][1] if args.size() == 5 else -1)
	if not valid_named_position(label, point) or record.get("length") != 6 + (args.size() - 1) * 5 + args[0][1].length():
		return false
	var positions_by_name: Dictionary = session.native_source_context.get_or_add(DEFINED_POSITIONS, {}) if apply \
		else _fill_admission[-1]["positions"]
	positions_by_name[label] = point
	return true


## 8272BBC appends a kind-2 record; 82733CE with no destination clears its pool.
func position_pool(record: Dictionary, apply: bool) -> bool:
	var args: Array = record["args"]
	var clearing: bool = record["op"] == ScriptVM.OP_GET_POOL_POSITION
	if session == null or (args.size() != 1 if clearing else args.size() not in [3, 4]) or args[0][0] != 1:
		return false
	for index in range(1, args.size()):
		if args[index][0] != 11: return false
	var label := str(args[0][1]).to_lower()
	var cell := Vector2i.ZERO if clearing else Vector2i(args[1][1], args[2][1])
	var layer := int(args[3][1]) if args.size() == 4 else -1
	if not valid_defined_position(label, cell) or layer < -1 or layer > 15 \
			or record.get("length") != 6 + (args.size() - 1) * 5 + args[0][1].length():
		return false
	if apply:
		var context: Dictionary = session.native_source_context
		if clearing:
			if context.has(POSITION_POOLS):
				var pools: Dictionary = context[POSITION_POOLS]
				pools.erase(label)
				if pools.is_empty(): context.erase(POSITION_POOLS)
		else:
			var pools: Dictionary = context.get_or_add(POSITION_POOLS, {})
			var points: Array = pools.get_or_add(label, [])
			points.append(Vector3i(cell.x, cell.y, layer))
	return true


static func valid_region_pool(label: Variant, row: Variant) -> bool:
	if not row is PackedInt32Array or row.size() != 6: return false
	for i in range(0, 6, 2):
		if not valid_defined_position(label, Vector2i(row[i], row[i + 1])): return false
	return true


## 8276EA4 stores two rectangle corners and its destination as six ordered integers.
## 82776A0 with one operand removes only kind-3 entries for that name.
func region_pool(record: Dictionary, apply: bool) -> bool:
	var args: Array = record["args"]
	var clearing: bool = record["op"] == ScriptVM.OP_GET_REGION_POOL
	if session == null or args.size() != (1 if clearing else 7) or args[0][0] != 1: return false
	var label := str(args[0][1]).to_lower()
	if not valid_defined_position(label, Vector2i.ZERO) \
			or record.get("length") != 6 + args[0][1].length() + 5 * (args.size() - 1): return false
	var row := PackedInt32Array()
	for i in range(1, args.size()):
		if args[i][0] != 11: return false
		row.append(args[i][1])
	if not clearing and not valid_region_pool(label, row): return false
	if apply:
		var context: Dictionary = session.native_source_context
		if clearing:
			if context.has(REGION_POOLS):
				var pools: Dictionary = context[REGION_POOLS]
				pools.erase(label)
				if pools.is_empty(): context.erase(REGION_POOLS)
		else:
			var pools: Dictionary = context.get_or_add(REGION_POOLS, {})
			var regions: Array = pools.get_or_add(label, [])
			regions.append(row)
	return true


func script_defined_position(name: String) -> Variant:
	var normalized := name.to_lower()
	if _position_preview.has(normalized): return _position_preview[normalized]
	if not _fill_admission.is_empty() and _fill_admission[-1]["positions"].has(normalized):
		return _fill_admission[-1]["positions"][normalized]
	if session != null and session.native_source_context.has(DEFINED_POSITIONS):
		var declared: Dictionary = session.native_source_context[DEFINED_POSITIONS]
		if declared.has(normalized): return declared[normalized]
	return null


func script_position(name: String) -> Vector2i:
	var point: Variant = script_defined_position(name)
	if point is Vector2i: return point if point.x >= 0 and point.y >= 0 else NO_CELL
	if point is Vector4i:
		return NO_CELL if point.z > 0 or point.w > 0 else Vector2i(point.x, point.y)
	for key: String in positions:
		if key.nocasecmp_to(name) == 0: return positions[key]
	return NO_CELL


## 8283856 appends only after the native object has a reference.
func register_dynamic_quest_giver(reference: int, giver: Vector4i) -> void:
	if giver.x < 0 or giver.x == 0xffff: return
	var regions: Dictionary = session.native_source_context.get_or_add(DYNAMIC_QUEST_GIVERS, {})
	var rows: Array = regions.get_or_add(giver.x, [])
	rows.append(Vector4i(reference, giver.y, giver.z, giver.w))


## 8251E9A replaces the deleted object's slot with the last row, then pops.
func _remove_dynamic_quest_giver(actor: ActorState) -> void:
	if actor == null or not session.native_source_context.has(DYNAMIC_QUEST_GIVERS): return
	var giver: Variant = ScriptVM.dynamic_quest_giver(actor.native_runtime.get("creation_tags", []))
	if giver == null or giver.x < 0 or giver.x == 0xffff: return
	var rows: Array = session.native_source_context[DYNAMIC_QUEST_GIVERS].get(giver.x, [])
	for i in rows.size():
		if rows[i].x != actor.native_reference: continue
		rows[i] = rows[-1]
		rows.pop_back()
		return


func matches_giver_constructor(entry: Dictionary, declaration: Dictionary, giver: Vector4i) -> bool:
	if dialogue == null or not entry.get("bootstrap") is bool or not entry.get("handle") is String \
			or not declaration.get("source_offset") is int: return false
	if entry["bootstrap"] and session._source_bootstrap == null: return false
	var code: PackedByteArray = session._source_bootstrap.code if entry["bootstrap"] else dialogue.code
	var offset: int = declaration["source_offset"]
	if offset < 0 or offset + 4 > code.size() or code.decode_u16(offset) != ScriptVM.OP_CREATE_NPC: return false
	var length := code.decode_u16(offset + 2)
	if length < 4 or offset + length > code.size(): return false
	var records: Array = dialogue.vm.decode(code, offset, length)
	if records.size() != 1: return false
	var args: Array = records[0]["args"]
	if ScriptVM.dynamic_quest_giver(args) != giver: return false
	var source_handle := ""
	for arg: Array in args:
		if arg[0] == 1 and (entry["bootstrap"] or not arg[1].is_empty()):
			source_handle = arg[1]
			break
	if source_handle.is_empty():
		if entry["bootstrap"]:
			source_handle = "startcode:%d" % offset
		elif ScriptVM.anonymous_position_birth(args):
			source_handle = "NON_UNIQUE"
	var handle: String = entry["handle"]
	if not source_handle.is_empty() and handle == source_handle: return true
	# Repeated source NON_UNIQUE births receive a generated #n suffix.
	var suffix := handle.substr(source_handle.length() + 1)
	return source_handle.nocasecmp_to("non_unique") == 0 and handle.begins_with(source_handle + "#") \
		and suffix.is_valid_int() and suffix.to_int() >= 2 and suffix == str(suffix.to_int())


## After one removal only the first surviving row after the deleted birth can move.
## shortcut: multiple removals have no saved timestamps; validate their intact prefix until the save records deletion order.
static func valid_dynamic_quest_givers(regions: Variant, expected: Dictionary, deletions: Dictionary) -> bool:
	if not regions is Dictionary: return false
	var seen := {}
	for region: Variant in regions:
		if not region is int or region < 0 or region >= 0xffff or not regions[region] is Array: return false
		var deleted: Vector2i = deletions.get(region, Vector2i(0x7fffffff, 0))
		var previous_birth := 0
		var suffix := false
		if regions[region].is_empty() and deleted.y == 0: return false
		for row: Variant in regions[region]:
			if not row is Vector4i or seen.has(row.x) or not expected.has(row.x): return false
			var owner: Array = expected[row.x]
			if owner[0] != Vector4i(region, row.y, row.z, row.w): return false
			var birth: int = owner[1]
			if birth < deleted.x:
				if suffix or birth <= previous_birth: return false
				previous_birth = birth
			else:
				if deleted.y == 1 and suffix:
					if birth <= previous_birth: return false
					previous_birth = birth
				suffix = true
			seen[row.x] = true
	for region: int in deletions:
		if not regions.has(region): return false
	return seen.size() == expected.size()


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


func _hero_recovery_cell(args: Array) -> Vector3i:
	if session == null or args.size() != 2 or args[0][0] != 1 \
			or str(args[0][1]).nocasecmp_to("hero") != 0 or args[1][0] != 77 \
			or not args[1][1] is Vector3i or not session._native_alive(session.registry.get_actor(session.player_id)):
		return Vector3i(-1, -1, -1)
	var cell: Vector3i = args[1][1]
	return cell if Rect2i(1, 1, 6398, 6398).has_point(Vector2i(cell.x, cell.y)) \
		and cell.z >= 0 and cell.z <= 15 else Vector3i(-1, -1, -1)


func _main_quest_item_record(args: Array) -> Vector2i:
	# 08288650 -> 0833C978: the 0x62 marker routes to the hero's
	# main-quest list before the ordinary CreateObj placement branch.
	if session == null or not session._native_alive(session.registry.get_actor(session.player_id)):
		return Vector2i.ZERO
	# Region4 uses tag97 without tag142 or Take: 8288650 grants it directly.
	if args == [[1, "res:6029"], [2, 6029], [4, "CPOS:HERO"], [97, 0]] \
			and session.native_items().category_of(6029) == 15:
		return Vector2i(6029, 6029)
	if args.size() != 4 or args[0][0] != 1 or args[1][0] != 2 \
			or args[2][0] != 4 or args[3][0] != 0x62 or not args[2][1] is String:
		return Vector2i.ZERO
	var handle := str(args[0][1]).to_lower()
	var position := str(args[2][1]).to_lower()
	var resource := handle.substr(4)
	if not handle.begins_with("res:") or not resource.is_valid_int() \
			or not position.begins_with("cpos:res:") or entry(position.substr(5)).is_empty():
		return Vector2i.ZERO
	var definition := int(args[1][1])
	var resource_id := resource.to_int()
	return Vector2i(definition, resource_id) if resource_id > 0 and resource_id <= 0x7fffffff \
		and session.native_items().category_of(definition) == 15 else Vector2i.ZERO


## Tag142 keeps a tag97 quest object in the world until a hero takes it.
const COURT_RUNE_OFFSET := 1727868
const COURT_RUNE_CELL := Vector2i(2916,3291)
const COURT_RUNE_TAKE := "TeleporterRune43"

func court_rune_binding(args: Array, length: int) -> Dictionary:
	if session.campaign.is_empty() and session.start_class == GameSession.START_CLASS and length == 51 \
			and args == [[1,"res:17531"],[2,6023],[4,Vector3i(2916,3291,0)],[65,COURT_RUNE_TAKE]] \
			and dialogue.table.procedure(COURT_RUNE_TAKE).get("offset") == 1725030:
		return {"definition":6023,"point":COURT_RUNE_CELL,"take":COURT_RUNE_TAKE}
	return {}


static func ground_quest_binding(args: Array) -> Dictionary:
	if args.size() != 6 or args[0][0] != 1 or args[1][0] != 2 or args[2][0] != 4:
		return {}
	var point: Variant = args[2][1]
	var take: Array
	if point is String and args[3][0] == 142 and args[4][0] == 97 and args[5][0] == 65:
		take = args[5]
	elif point is Vector3i and point.z == 0 and args[3][0] == 65 and args[4][0] == 142 and args[5][0] == 97:
		take = args[3]
		point = Vector2i(point.x, point.y)
	else:
		return {}
	var handle: String = args[0][1]
	var definition := int(args[1][1])
	if handle.to_lower() != "res:%d" % definition or definition <= 0 \
			or not take[1] is String or take[1].is_empty(): return {}
	return {"definition": definition, "point": point, "take": take[1]}

const VERNON_AMULET_IDS := [4773,4792,4754]
const VERNON_AMULETS := {
	77883: [4773,"res:17827","res:17834",170,77443,"ot_amu_teil1",78199,"od_amu_wache1"],
	77954: [4792,"res:17828","res:17835",214,78199,"ot_amu_teil2",78355,"od_amu_wache2"],
	78025: [4754,"res:17829","res:17836",215,78355,"ot_amu_teil3",78511,"od_amu_wache3"],
}

func _vernon_amulet_death(procedure: Dictionary) -> bool:
	var spec: Array = VERNON_AMULETS.get(procedure.get("offset",-1), [])
	return not spec.is_empty() and procedure.get("quest") == 34 and procedure.get("length") == 71 \
		and procedure.get("name") == spec[7] and _owns_glorb_source()

func vernon_amulet_binding(args: Array, offset: int) -> Array:
	var spec: Array = VERNON_AMULETS[offset]
	if not _owns_glorb_source() or dialogue.table.procedure(spec[5]).get("offset") != spec[6] \
			or args != [[1,spec[1]],[4,"CPOS:hero"],[2,spec[0]],[65,spec[5]],[142,0],[97,0]]:
		return []
	return spec


func mine_glyph_binding(args: Array, offset: int) -> Dictionary:
	if not _owns_glorb_source(): return {}
	if offset == 63054 and args == [[1,"res:17819"], [2,4939], [65,"ot_glyphe_hq_14"], [4,"CPOS:res:17801"], [142,0], [98,0]] \
			and dialogue.table.procedure("ot_glyphe_hq_14").get("offset") == 63275:
		return {"definition":4939, "actor":"res:17801", "take":"ot_glyphe_hq_14", "quest":14}
	if offset == 65219 and args == [[1,"res:17820"], [2,4940], [4,"CPOS:res:17792"], [65,"ot_glyphe_hq_15"], [142,0], [98,0]] \
			and dialogue.table.procedure("ot_glyphe_hq_15").get("offset") == 65298:
		return {"definition":4940, "actor":"res:17792", "take":"ot_glyphe_hq_15", "quest":15}
	if offset == 70540 and args == [[1,"res:17821"], [2,4941], [4,"cpos:res:17809"], [65,"ot_glyphe_hq_25"], [142,0], [98,0]] \
			and dialogue.table.procedure("ot_glyphe_hq_25").get("offset") == 70619:
		return {"definition":4941, "actor":"res:17809", "take":"ot_glyphe_hq_25", "quest":25}
	if offset == 72954 and args == [[1,"res:17822"], [2,4942], [4,"CPOS:res:17792"], [142,0], [98,0], [65,"ot_glyphe_hq_26"]] \
			and dialogue.table.procedure("ot_glyphe_hq_26").get("offset") == 73037:
		return {"definition":4942, "actor":"res:17792", "take":"ot_glyphe_hq_26", "quest":26}
	if offset == 79936 and args == [[1,"res:17823"],[2,4943],[4,"CPOS:res:17792"],[65,"ot_glyphe_hq_36"],[98,0],[142,0]] \
			and dialogue.table.procedure("ot_glyphe_hq_36").get("offset") == 80015:
		return {"definition":4943,"actor":"res:17792","take":"ot_glyphe_hq_36","quest":36}
	return {}

const UNDERWORLD_AUTOSAVES := {
	61326: [13,1,30], 61629: [13,1,30], 63353: [14,2,30],
	67187: [22,3,30], 70619: [25,5,30], 74651: [32,6,1], 78631: [34,7,1],
	80042: [36,8,1],
}

func mine_autosave(record: Dictionary, apply: bool) -> bool:
	var spec: Array = UNDERWORLD_AUTOSAVES[record["offset"]]
	var key := "uw_autosave_%02d" % spec[1]
	if not _owns_glorb_source() or dialogue.current_quest != spec[0] \
			or record["length"] != 20 or record["args"] != [[spec[2],key]]:
		return false
	if apply:
		autosave(0)
		effects.append({"kind":"MineAutosave", "slot":key})
	return true


static func whisky_binding(args: Array, offset: int) -> Dictionary:
	const CELLS := [Vector2i(5446, 1438), Vector2i(5449, 1437), Vector2i(5447, 1440),
		Vector2i(5453, 1437), Vector2i(5456, 1443), Vector2i(5457, 1447)]
	var relative := offset - 512646
	if relative < 0 or relative > 165 or relative % 33 != 0: return {}
	var cell: Vector2i = CELLS[relative / 33]
	if args != [[2, 6081], [4, Vector3i(cell.x, cell.y, 0)], [65, "obj2203"], [142, 0], [97, 0]]:
		return {}
	return {"definition": 6081, "point": cell, "take": "obj2203"}


const HOTSPOTS := "script_hotspots"
const APPARITION := "region4_apparition"
const APPARITION_OFFSET := 349411
const APPARITION_RAW := Vector2i(114732, 156875)
const APPARITION_MODEL := "big_demon.grn"
const APPARITION_SKIN := "BIG_DEMON_TEX_FX.TGA"
const NativeStargate := preload("res://world/native_stargate.gd")


func _prepare_stargate(record: Dictionary) -> bool:
	if session == null or not source_live_births or not session.campaign.is_empty() \
			or session.start_class != GameSession.START_CLASS or not NativeStargate.create_record(record) \
			or session.native_source_context.has(NativeStargate.KEY) or not session.stargate_assets_available():
		return false
	var admission: Dictionary = _fill_admission[-1]
	if admission.has(NativeStargate.KEY): return false
	var births: Dictionary = admission["births"]
	if int(births["next_reference"]) >= 0x7fffffff: return false
	record["stargate_reference"] = births["next_reference"]
	births["next_reference"] += 1
	admission[NativeStargate.KEY] = true
	return true


func delete_stargate(record: Dictionary, apply: bool) -> bool:
	if record.get("offset") != NativeStargate.DELETE_OFFSET or record.get("length") != 15 \
			or record.get("args") != [[1, NativeStargate.HANDLE]] or session == null \
			or not session.native_source_context.has(NativeStargate.KEY):
		return false
	if apply: session.native_source_context.erase(NativeStargate.KEY)
	return true


func teleport_stargate_hero(record: Dictionary, apply: bool) -> bool:
	if session == null or dialogue == null or not session.native_source_context.has(NativeStargate.KEY) \
			or not session.campaign.is_empty() or session.start_class != GameSession.START_CLASS \
			or (script_mode & 1) != 0 or record.get("length") != 32:
		return false
	var outward: bool = record["offset"] == 30059
	var destination_name := "tpreinzSpezial_Alle" if outward else "tprauszSpezial_Alle"
	var angle := 135 if outward else 90
	var expected := Vector2i(3432, 5455) if outward else Vector2i(3985, 1812)
	var destination := script_position(destination_name)
	if record["args"] != [[4, destination_name], [3, angle]] or destination != expected:
		return false
	return _warp_script_hero(destination, Movement.heading_from_degrees(float(angle)).normalized(), apply)


func teleport_ritual_hero(record: Dictionary, apply: bool) -> bool:
	if session == null or session.campaign != "underworld" or record.get("offset") != 57855 \
			or record.get("args") != [[1, "HERO"], [4, "pos_start_uw"]] \
			or not session.native_source_context.get("script_ritual_barriers", {}).has(RITUAL_GATE):
		return false
	var destination := script_position("pos_start_uw")
	var hero: ActorState = session.registry.get_actor(session.player_id)
	return destination == Vector2i(2330, 1245) and hero != null \
		and _warp_script_hero(destination, hero.facing, apply)

func teleport_mine_hero(record: Dictionary, apply: bool) -> bool:
	if not _owns_glorb_source() or script_mode != 0 or not is_running(14) or record.get("length") != 33 \
			or record["args"] != [[1,"HERO"],[4,"pos_dimgate_hq_15"]] \
			or not session.native_source_context.get("script_ritual_barriers", {}).has("res:17803") \
			or not session.native_source_context.get("runtime_base_triggers", []).any(func(row): return row["offset"] == 63275):
		return false
	var hero: ActorState = session.registry.get_actor(session.player_id)
	if hero == null or dialogue.owner_id != hero.id or not hero.native_runtime.get("main_quest_items", {}).has(4939):
		return false
	var destination := script_position("pos_dimgate_hq_15")
	return destination == Vector2i(788,5084) and _warp_script_hero(destination, hero.facing, apply)

func teleport_chapter_return(record: Dictionary, apply: bool) -> bool:
	if not _owns_glorb_source() or not is_done(15): return false
	var args: Array = record["args"]
	var arrival := ChapterOne.ARRIVAL
	if script_position("pos_dimgate_hq_14") != arrival: return false
	var hero: ActorState = session.registry.get_actor(session.player_id)
	if not session._native_alive(hero): return false
	var offset: int = record["offset"]
	if offset == 66582:
		if dialogue.current_quest != 21 or record["length"] != 30 or args != [[1,"res:17793"],[4,"CPOS:HERO"]]:
			return false
		if apply and (hero.support_layer != 0 or hero.native_movement.world_position != Movement.cell_center(arrival)):
			return false
		if not _immediate_npc_teleport([[1,"res:17793"],[4,Vector3i(arrival.x,arrival.y,0)]], apply):
			return false
		if apply: entry("res:17793")["cell"] = arrival
		return true
	if record["length"] != 33 or args != [[1,"HERO"],[4,"pos_dimgate_hq_14"]]: return false
	if offset == 66444 and dialogue.current_quest != 21: return false
	if offset == 65151 and (dialogue.owner_id != hero.id or script_mode != 0): return false
	return _warp_script_hero(arrival, hero.facing, apply)

func teleport_mine_exit(record: Dictionary, apply: bool) -> bool:
	var destination := Vector2i(772, 1358)
	if not _owns_glorb_source() or script_mode != 0 or not is_done(21) \
			or dialogue.owner_id != session.player_id or record["length"] != 23 \
			or record["args"] != [[1,"HERO"],[4,Vector3i(destination.x,destination.y,0)]] \
			or not session.native_source_context.get("script_ritual_barriers", {}).has(MINE_EXIT):
		return false
	var hero: ActorState = session.registry.get_actor(session.player_id)
	if not session._native_alive(hero): return false
	var relations: PackedInt32Array = hero.native_runtime["relations924"]
	var follower: ActorState
	if not relations.is_empty():
		follower = session.registry.get_actor(int(entry("res:17790").get("actor_id", 0)))
		if follower == null or relations != PackedInt32Array([follower.native_reference]) \
				or follower.native_runtime["owner_ref"] != hero.native_reference \
				or (int(follower.native_runtime["flags500"]) & 0x104) != 0x100:
			return false
	if not _warp_script_hero(destination, hero.facing, apply, true): return false
	if apply and session._native_alive(follower):
		follower.native_pursuit.clear()
		var raw: Vector2i = hero.native_movement.world_position
		follower.native_runtime["recovery701"] = raw.x
		follower.native_runtime["recovery705"] = raw.y
		follower.native_runtime["recovery709"] = 0
		follower.native_runtime["recovery_anchors_owned"] = true
		session._companion_catch_up(follower, hero)
	return true


func teleport_chapter_two_party(record: Dictionary, apply: bool) -> bool:
	if not _owns_glorb_source() or script_mode != 0 or dialogue.owner_id != session.player_id: return false
	var hero: ActorState = session.registry.get_actor(session.player_id)
	if not session._native_alive(hero): return false
	var destination := Vector2i(337, 982)
	match int(record["offset"]):
		70349, 70372:
			if not is_running(24) or record["length"] != 23 \
					or record["args"] != [[1,"HERO"],[4,Vector3i(337,982,0)]]: return false
		70413, 73403:
			var first: bool = record["offset"] == 73403
			var rectangle := 70639 if first else 70450
			destination = script_position("pos_start_26")
			if destination != Vector2i(2540,3565) or record["length"] != 28 \
					or record["args"] != [[1,"HERO"],[4,"pos_start_26"]] \
					or (not is_running(25) if first else not is_done(25)) \
					or (first and dialogue.current_quest != 26) \
					or not hero.native_runtime.get("main_quest_items", {}).has(4941) \
					or not session.native_source_context.get("runtime_base_triggers", []).any(func(row): return row["offset"] == rectangle):
				return false
		_: return false
	return _warp_underworld_party(hero,destination,hero.facing,apply)


func _warp_underworld_party(hero: ActorState, destination: Vector2i, facing: Vector2, apply: bool) -> bool:
	var followers: Array[ActorState] = []
	for reference: int in hero.native_runtime["relations924"]:
		var follower: ActorState = session._actor_by_source_reference(reference)
		if not session._native_alive(follower) or follower.native_runtime["owner_ref"] != hero.native_reference:
			return false
		var flags := int(follower.native_runtime["flags500"]) & 0x104
		var navigator: bool = follower.native_type == 357 and follower.native_runtime.get("source_offset") == 76485 \
			and is_running(33)
		if flags != (4 if navigator else 0x100): return false
		followers.append(follower)
	if not _warp_script_hero(destination, facing, apply, true): return false
	if apply:
		var raw: Vector2i = hero.native_movement.world_position
		for follower in followers:
			follower.native_pursuit.clear()
			follower.native_runtime["recovery701"] = raw.x
			follower.native_runtime["recovery705"] = raw.y
			follower.native_runtime["recovery709"] = 0
			follower.native_runtime["recovery_anchors_owned"] = true
			session._companion_catch_up(follower, hero)
	return true


func _warp_script_hero(destination: Vector2i, facing: Vector2, apply: bool, companion_owned := false) -> bool:
	var hero: ActorState = session.registry.get_actor(session.player_id)
	if not session._native_alive(hero) or (not companion_owned and not hero.native_runtime.get("relations924", []).is_empty()): return false
	var position: Dictionary = session.sim.native_recovery_position(hero, destination, 0)
	if not position.get("accepted", false): return false
	if not apply: return true
	session.cancel_attack(hero.id)
	session.cancel_talk()
	session._cancel_loot_approach()
	session._stop_talk_movement()
	session.pending_container = {}
	hero.native_movement.bind_native_position(position["world_position"], facing)
	hero.facing = facing
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	hero.support_ref = 0
	hero.support_layer = 0
	hero.native_movement.state252 = 0
	hero.native_flags |= 0x40000000
	hero.native_runtime["flags"] = hero.native_flags
	if hero.native_profile.has("flags"): hero.native_profile["flags"] = hero.native_flags
	hero.native_runtime["state338"] = 0
	hero.movement_phase = 0
	hero.direct_movement = false
	session._stamp_native_cell(hero)
	return true


func prepare_apparition(record: Dictionary) -> bool:
	if session == null or dialogue == null or dialogue.current_quest != 402 \
			or not session.campaign.is_empty() or session.start_class != GameSession.START_CLASS \
			or not _apparition_record(record) or session.native_source_context.has(APPARITION):
		return false
	var admission: Dictionary = _fill_admission[-1]
	if admission.has(APPARITION) or session.apparition_duration() <= 0.0: return false
	if not admission.has("births"): admission["births"] = session.source_birth_admission(admission["state"])
	var births: Dictionary = admission["births"]
	if int(births["next_reference"]) >= 0x7fffffff: return false
	record["apparition_reference"] = births["next_reference"]
	births["next_reference"] += 1
	admission[APPARITION] = true
	return true


static func _apparition_record(record: Dictionary) -> bool:
	return record.get("offset") == APPARITION_OFFSET and record.get("op") == ScriptVM.OP_CREATE_OBJECT \
		and record.get("length") == 38 and record.get("args") == [[1, "res:17454"], [2, 917],
			[32, Vector3i(APPARITION_RAW.x, APPARITION_RAW.y, 0)], [126, 0]]


func commit_apparition(reference: int) -> bool:
	if session.native_source_context.has(APPARITION) or reference != session.native_next_reference:
		return false
	session.native_source_context[APPARITION] = {"reference": session._allocate_native_reference(),
		"clock_ms": session.ambient.clock_ms}
	return true


func validate_apparition(row: Variant, next_reference: int, clock_ms: int) -> bool:
	if not row is Dictionary or row.size() != 2 or not row.get("clock_ms") is int \
			or row["clock_ms"] < 0 or row["clock_ms"] > 0xffffffff or not row.get("reference") is int \
			or row["reference"] < 17 or row["reference"] >= next_reference or dialogue == null \
			or not session.campaign.is_empty() or session.start_class != GameSession.START_CLASS \
			or session.apparition_age(row, clock_ms) >= session.apparition_duration():
		return false
	var decoded: Array = dialogue.vm.decode(dialogue.code, APPARITION_OFFSET, 38)
	return decoded.size() == 1 and _apparition_record(decoded[0])


static func hotspot_descriptor(record: Dictionary) -> Dictionary:
	if record.get("offset") == 352315 and record.get("op") == ScriptVM.OP_MOUSEOVER \
			and record.get("length") == 32 \
			and record.get("args") == [[4, Vector3i(2142, 2928, 0)], [29, 6029], [65, "take402"], [102, 0]]:
		return {"cell": Vector2i(2142, 2928), "layer": 0, "trigger": "hotspot:352315",
			"caption": 6029, "take": "take402", "offset": 352315}
	if record.get("offset") != 517407 or record.get("op") != ScriptVM.OP_MOUSEOVER \
			or record.get("length") != 39 \
			or record.get("args") != [[4, "pos_busch2301"], [29, 17264], [65, "take2301"], [102, 0]]:
		return {}
	return {"cell": Vector2i(4238, 2244), "layer": 0, "trigger": "hotspot:517407",
		"caption": 17264, "take": "take2301", "offset": 517407}


func script_hotspot(record: Dictionary, apply: bool) -> bool:
	if not source_live_births or session == null or dialogue == null \
			or not session.campaign.is_empty() or session.start_class != GameSession.START_CLASS:
		return false
	var descriptor := hotspot_descriptor(record)
	if descriptor.is_empty() or dialogue.table.procedure(descriptor["take"]).is_empty() \
			or not _hotspot_position_matches(record, descriptor, session.native_source_context, not apply):
		return false
	var context: Dictionary = session.native_source_context
	var cell: Vector2i = descriptor["cell"]
	if apply:
		context.get_or_add(HOTSPOTS, {})[cell] = descriptor
	else:
		if context.has(HOTSPOTS) and context[HOTSPOTS].has(cell): return false
		var reserved: Dictionary = _fill_admission[-1].get_or_add(HOTSPOTS, {})
		if reserved.has(cell): return false
		reserved[cell] = true
	return true


func _hotspot_position_matches(record: Dictionary, descriptor: Dictionary,
		context: Dictionary, staging: bool) -> bool:
	var point: Variant = record["args"][0][1]
	if point is Vector3i:
		return Vector2i(point.x, point.y) == descriptor["cell"] and point.z == descriptor["layer"]
	if staging: return script_position(point) == descriptor["cell"]
	return context.get(DEFINED_POSITIONS, {}).get(point) == descriptor["cell"]


func validate_hotspots(rows: Variant, script_context: Dictionary) -> bool:
	if not rows is Dictionary or rows.is_empty() or dialogue == null \
			or not session.campaign.is_empty() or session.start_class != GameSession.START_CLASS:
		return false
	var lengths := {352315: 32, 517407: 39}
	for cell: Variant in rows:
		var row: Variant = rows[cell]
		if not row is Dictionary or not row.get("offset") is int or not lengths.has(row["offset"]):
			return false
		var decoded: Array = dialogue.vm.decode(dialogue.code, row["offset"], lengths[row["offset"]])
		if decoded.size() != 1 or row != hotspot_descriptor(decoded[0]) or cell != row["cell"] \
				or not _hotspot_position_matches(decoded[0], row, script_context, false) \
				or dialogue.table.procedure(row["take"]).is_empty():
			return false
	return true


static func is_self_bound_elf_item(args: Array, offset: int) -> bool:
	return offset == 513550 and args == [[1, "res:6082"], [2, 6082], [4, "CPOS:HERO"], [65, "take2301"], [97, 0]]


func commit_quest_ground(plan: Dictionary) -> bool:
	if session.native_next_reference != plan["reference"]: return false
	session.items = plan["items"]
	session._allocate_native_reference()
	session.loot_dirty = true
	return true


const RITUAL_GATE := "res:17794"
const RITUAL_GATE_RAW := Vector2i(335867, 207767)
const NAVIGATOR_CAGE := "res:17833"
const MINE_EFFECTS := {"res:17802": 853, "res:17803": 1160, NAVIGATOR_CAGE: 853}
const ChapterOne := preload("res://world/chapter_one.gd")
const SECOND_DOWN_GATE := "hellgate_down2"
const SECOND_DOWN_GATE_CELL := Vector2i(2541, 3564)
const SECOND_DOWN_GATE_RAW := Vector2i(136398, 191299)
const SECOND_DUST_RAW := Vector2i(136156, 191042)
const SECOND_DUST_PREFIX := "chapter26_dust_"
const SECOND_TIMER_OFFSET := 71617
const SECOND_PULSE_CELLS := {
	72084: [Vector2i(2539,3552),Vector2i(2538,3553),Vector2i(2540,3556),Vector2i(2532,3559),Vector2i(2532,3560),
		Vector2i(2534,3561),Vector2i(2533,3562),Vector2i(2541,3555),Vector2i(2544,3558)],
	72366: [Vector2i(2541,3561),Vector2i(2542,3561),Vector2i(2542,3563),Vector2i(2543,3562),
		Vector2i(2540,3566),Vector2i(2539,3566),Vector2i(2538,3564),Vector2i(2537,3563)],
}

static func second_pulse_cell(offset: int) -> Vector2i:
	if offset == 71872: return Vector2i(2540,3575)
	if offset == 72662: return Vector2i(2543,3570)
	if offset >= 72746: offset -= 380
	for first: int in SECOND_PULSE_CELLS:
		var delta := offset - first
		var cells: Array = SECOND_PULSE_CELLS[first]
		if delta >= 0 and delta < cells.size() * 26 and delta % 26 == 0: return cells[delta / 26]
	return Vector2i.ZERO

static func is_chapter_pulse(offset: int) -> bool:
	return offset == 72622 or second_pulse_cell(offset) != Vector2i.ZERO or ChapterOne.pulse_cell(offset) != Vector2i.ZERO


static func second_dust_index(offset: int) -> int:
	var relative := offset - 71437
	return 10 + relative / 30 if relative >= 0 and relative < 180 and relative % 30 == 0 else -1

static func second_dust_handle(label: String) -> bool:
	return label.begins_with(SECOND_DUST_PREFIX) and label.substr(SECOND_DUST_PREFIX.length()) in ["10","11","12","13","14","15"]

static func second_timer_matches(id: int, delay: int, procedure: String) -> bool:
	var index := id - 2601
	return index >= 0 and index < 4 and delay == ChapterOne.TIMER_DELAYS[index] and procedure == "timer_hq_%d" % id

const CHAPTER_PORTALS := {
	ChapterOne.PORTAL_OFFSET: [ChapterOne.PORTAL, ChapterOne.PORTAL_CELL, ChapterOne.PORTAL_RAW],
	1864194: [SECOND_DOWN_GATE, SECOND_DOWN_GATE_CELL, SECOND_DOWN_GATE_RAW],
}
const MINE_EXIT := "minenausgangsteleporter"
const MINE_EXIT_CELL := Vector2i(1167,4230)
# Handle, item type, door cell, raw position, authored span, threshold cells, deferred state key.
const UNDERWORLD_DOORS := {
	"83": ["PRUTUK_DOOR_1",5783,Vector2i(1033,856),Vector2i(55475,46099),54,
		[Vector2i(1033,857),Vector2i(1033,858),Vector2i(1033,859),Vector2i(1033,860)],"prutuk_door_open_pending"],
	"43": ["PRUTUK_GEFAENGNIS",5756,Vector2i(800,897),Vector2i(42967,48190),58,
		[Vector2i(800,898)],"prutuk_prison_lock_pending"],
	"38": ["NON_UNIQUE",5704,Vector2i(654,4086),Vector2i(35126,219321),51,[Vector2i(653,4086)],""],
	"50": ["NON_UNIQUE",5704,Vector2i(778,4076),Vector2i(41781,218785),51,[Vector2i(777,4076)],""],
	"51": ["NON_UNIQUE",5704,Vector2i(778,4086),Vector2i(41781,219321),51,[Vector2i(777,4086)],""],
	"64": ["NON_UNIQUE",5705,Vector2i(865,3995),Vector2i(46405,214371),51,[Vector2i(864,3995)],""],
	"65": ["NON_UNIQUE",5704,Vector2i(857,4002),Vector2i(46021,214814),51,[Vector2i(856,4002)],""],
	"66": ["NON_UNIQUE",5704,Vector2i(890,4078),Vector2i(47792,218892),51,[Vector2i(889,4078)],""],
	"67": ["NON_UNIQUE",5704,Vector2i(890,4089),Vector2i(47792,219482),51,[Vector2i(889,4089)],""],
	"94": ["PRUTUK_DOOR_2",5783,Vector2i(1200,712),Vector2i(64437,38372),54,
		[Vector2i(1200,713),Vector2i(1200,714),Vector2i(1200,715),Vector2i(1200,716)],"prutuk_door_two_pending"],
	"95": ["HQ_MINE_01_ENDRAUM",5704,Vector2i(1199,4288),Vector2i(64374,230162),59,[Vector2i(1198,4288)],""],
	"962": ["VULKAN_DOOR",5709,Vector2i(4753,5979),Vector2i(255082,320879),53,[Vector2i(4753,5980)],""],
}

func _underworld_door_trigger(offset: int) -> String:
	match offset:
		638066: return "83"
		660824: return "43"
		2003122: return "38"
		2005058: return "50"
		2005161: return "51"
		1987737: return "64"
		1987788: return "65"
		2005937: return "66"
		2006040: return "67"
		593363: return "94"
		2067144: return "95"
		2398974: return "962"
	return ""

func set_prutuk_door(record: Dictionary, apply: bool) -> bool:
	var locking: bool = record["offset"] == 67279
	var releasing: bool = record["offset"] == 68095
	var chapter_two: bool = record["offset"] == 73138
	var trigger := "94" if chapter_two else ("43" if locking or releasing else "83")
	var quest := 26 if chapter_two else (23 if releasing else 22)
	var door: Array = UNDERWORLD_DOORS[trigger]
	if not _owns_glorb_source() or dialogue.current_quest != quest \
			or ((locking or releasing or chapter_two) and not is_running(quest)) \
			or record["length"] != (25 if locking or releasing else 21) \
			or record["args"] != [[1,door[0]],[6 if locking else 7,0],[16 if locking else 15,0]]:
		return false
	var store := _trigger_store()
	if store == null: return false
	var id: int = store.script_trigger_names().get(trigger, -1)
	if id >= 0 and store.script_trigger_reference(trigger) > 16:
		return not apply or _apply_prutuk_door(store, id, locking)
	if releasing: return false
	if apply: session.native_source_context.get_or_add(door[6], true)
	return true

func set_volcano_door(record: Dictionary, apply: bool) -> bool:
	if not _owns_glorb_source() or dialogue.current_quest != 35 or not is_running(35) \
			or record["length"] != 19 or record["args"] != [[1,"VULKAN_DOOR"],[7,0],[15,0]]:
		return false
	var percy: ActorState = session.registry.get_actor(dialogue.owner_id)
	if percy == null or not percy.native_death_consumed \
			or not session._is_percy_betrayal(percy.native_type,percy.native_runtime):
		return false
	var store := _trigger_store()
	if store == null or store.script_trigger_reference("962") <= 16: return false
	var id := int(store.script_trigger_names()["962"])
	return not apply or _apply_prutuk_door(store,id,false)


const VOLCANO_GATE := "volcano_gate_source"
const VOLCANO_GATE_CELL := Vector2i(4673,5997)

const FINGONIEL_GATE := "volcano_gate_destination"
const FINGONIEL_GATE_CELL := Vector2i(6244,158)

func _birth_volcano_gate(args: Array, offset: int, apply: bool) -> bool:
	var destination := offset == 80758
	var label := FINGONIEL_GATE if destination else VOLCANO_GATE
	var point := "pos_dimgate_hq_37" if destination else "pos_dimgate_hq_36"
	var cell := FINGONIEL_GATE_CELL if destination else VOLCANO_GATE_CELL
	var type := 1160 if destination else 1161
	if not _owns_glorb_source() or not source_live_births or dialogue.current_quest != (37 if destination else 36) \
			or args != [[1,"res:17803"],[2,type],[4,point]] or script_position(point) != cell \
			or session._native_items.category_of(type) != 12:
		return false
	var barriers: Dictionary = session.native_source_context.get("script_ritual_barriers",{})
	if barriers.has(label) or destination and not barriers.has(VOLCANO_GATE): return false
	if not apply:
		var births: Dictionary = _fill_admission[-1]["births"]
		if int(births["next_reference"]) >= 0x7fffffff: return false
		births["next_reference"] += 1
		return true
	barriers[label] = {"ref":session._allocate_native_reference(),
		"raw":Movement.cell_center(cell),"support":0,"layer":0,"age":0.0}
	session.native_source_context["script_ritual_barriers"] = barriers
	return true


func warp_fingoniel_party(record: Dictionary, apply: bool) -> bool:
	if not _owns_glorb_source() or dialogue.current_quest != 37 or record["length"] != 33 \
			or record["args"] != [[1,"HERO"],[4,"pos_dimgate_hq_37"]] \
			or script_position("pos_dimgate_hq_37") != FINGONIEL_GATE_CELL:
		return false
	var hero: ActorState = session.registry.get_actor(session.player_id)
	if not session._native_alive(hero): return false
	return _warp_underworld_party(hero,FINGONIEL_GATE_CELL,hero.facing,apply)


func _apply_prutuk_door(store: RefCounted, id: int, locking: bool) -> bool:
	if locking:
		return store.close_door(id) and store.set_bits(id, 0x8000)
	return store.reset_bits(id, 0x8000) and store.open_door(id)

func _birth_underworld_door(args: Array, offset: int, apply: bool) -> bool:
	var trigger := _underworld_door_trigger(offset)
	var door: Array = UNDERWORLD_DOORS[trigger]
	var cell: Vector2i = door[2]
	var raw: Vector2i = door[3]
	if not owns_sector_object_record(offset) \
			or args != [[1,door[0]],[2,door[1]],[41,trigger],[4,Vector3i(cell.x,cell.y,0)],[32,Vector3i(raw.x,raw.y,0)]] \
			or session._native_items.native_definition_kind(door[1]) != 10: return false
	var store := _trigger_store()
	if store == null: return false
	var id: int = store.script_trigger_names().get(trigger, -1)
	if id >= 0:
		for threshold: Vector2i in door[5]:
			if store.script_trigger_at(threshold, 0) != id: return false
		if int(store.record(id)["flags"]) != 0x81: return false
		if store.script_trigger_reference(trigger) > 16: return true
	elif apply or _trigger_admission[-1].get(trigger) != -0x81:
		return false
	if not apply:
		var births: Dictionary = _fill_admission[-1]["births"]
		if int(births["next_reference"]) >= 0x7fffffff: return false
		births["next_reference"] += 1
		return true
	if not store.bind_underworld_door(trigger, id, session.native_next_reference): return false
	session._allocate_native_reference()
	if door[6].is_empty() or not session.native_source_context.erase(door[6]): return true
	return _apply_prutuk_door(store, id, trigger == "43")

func _mine_exit_object(args: Array, apply: bool) -> bool:
	if not _owns_glorb_source() or dialogue.current_quest != 21 or not is_running(21) \
			or args != [[2,1180],[4,Vector3i(MINE_EXIT_CELL.x,MINE_EXIT_CELL.y,0)]] \
			or session._native_items.category_of(1180) != 12:
		return false
	var store: Dictionary = session.native_source_context.get("script_ritual_barriers", {})
	if store.has(MINE_EXIT) or session.native_next_reference >= 0x7fffffff: return false
	if apply:
		store[MINE_EXIT] = {"ref":session._allocate_native_reference(),
			"raw":Movement.cell_center(MINE_EXIT_CELL),"support":0,"layer":0,"age":0.0}
		session.native_source_context["script_ritual_barriers"] = store
	return true

func valor_throne_transfer(record: Dictionary, apply: bool) -> bool:
	var arriving: bool = record["offset"] == 71898
	var quest := 26 if arriving or record["offset"] == 73558 else 21
	if not _owns_glorb_source() or dialogue.current_quest != quest or not is_running(quest) \
			or (not arriving and (dialogue.active_definition != "dlg_valor_hq_%d" % quest or script_mode != 0)) \
			or record["length"] != (50 if arriving else 54): return false
	var vilya: bool = record["offset"] == 66169
	var handle := "res:17790" if vilya else "res:17793"
	var name := "pos_valor_hq_26" if arriving else ("pos_vilya_thronsaal" if vilya else "pos_valor_thronsaal")
	var signed_point := Vector2i(-2540,-3575) if arriving else (Vector2i(-2321,-1943) if vilya else Vector2i(-2320,-1942))
	if record["args"] != [[1,handle],[4,name],[103,"ECS_TELEPORT"]] or positions.get(name) != signed_point:
		return false
	var actor: ActorState = session.registry.get_actor(int(entry(handle).get("actor_id", 0)))
	if not session._native_alive(actor): return false
	var listener: int = session.authored_listener8(actor)
	if listener == 0x80:
		return GameSession.PositionedTeleport.begin(session, actor,
			{"raw":Movement.cell_center(signed_point),"layer":0}, apply)
	if listener != 0: return false
	var cell := Movement.native_cell(Movement.cell_center(signed_point).abs())
	if not _immediate_npc_teleport([[1,handle],[4,Vector3i(cell.x,cell.y,0)]], apply): return false
	if apply: entry(handle)["cell"] = cell
	return true

func chapter_effect(args: Array, offset: int, apply: bool) -> bool:
	if not _owns_glorb_source() or not source_live_births: return false
	var label: String
	var raw: Vector2i
	var portal: Array = CHAPTER_PORTALS.get(offset, [])
	if not portal.is_empty():
		label = portal[0]
		var cell: Vector2i = portal[1]
		raw = portal[2]
		if source_sector != cell / Sacred.SECT \
				or args != [[1,label.to_upper()],[2,1181],[4,Vector3i(cell.x,cell.y,0)],
					[32,Vector3i(raw.x,raw.y,0)],[126,0]] or session._native_items.category_of(1181) != 12:
			return false
	else:
		var second := second_dust_index(offset) >= 0
		var index := second_dust_index(offset) if second else ChapterOne.dust_index(offset)
		raw = SECOND_DUST_RAW if second else ChapterOne.DUST_RAW
		if index < 0 or not is_running(26 if second else 15) \
				or args != [[2,918],[3,index],[32,Vector3i(raw.x,raw.y,0)],[126,0]] \
				or session._native_items.category_of(918) != 12:
			return false
		label = SECOND_DUST_PREFIX + str(index) if second else ChapterOne.dust_handle(index)
	var store: Dictionary = session.native_source_context.get("script_ritual_barriers", {})
	if portal.is_empty() and not store.has(SECOND_DOWN_GATE if second_dust_handle(label) else ChapterOne.PORTAL): return false
	if store.has(label): return not portal.is_empty()
	if not apply:
		var births: Dictionary = _fill_admission[-1]["births"]
		if int(births["next_reference"]) >= 0x7fffffff: return false
		births["next_reference"] += 1
		return true
	store = session.native_source_context.get_or_add("script_ritual_barriers", {})
	store[label] = {"ref":session._allocate_native_reference(), "raw":raw, "support":0, "layer":0, "age":0.0}
	return true

func close_chapter_portal(record: Dictionary, apply: bool) -> bool:
	var second: bool = record["offset"] == 71826
	var label := SECOND_DOWN_GATE if second else ChapterOne.PORTAL
	if not _owns_glorb_source() or (not is_running(26) if second else not is_done(15)) \
			or record["length"] != 33 or record["args"] != [[1,label.to_upper()],[60,Vector3i.ZERO]]:
		return false
	var portal: Dictionary = session.native_source_context.get("script_ritual_barriers", {}).get(label, {})
	if portal.is_empty() or portal.get("closed", false): return false
	if apply:
		portal["closed"] = true
		portal["scale"] = 1.0
		portal["close_age"] = portal["age"]
	return true

func chapter_pulse(record: Dictionary, apply: bool) -> bool:
	var offset: int = record["offset"]
	if offset == 72622 or second_pulse_cell(offset) != Vector2i.ZERO:
		return chapter_two_pulse(record, apply)
	var cell := ChapterOne.pulse_cell(record["offset"])
	if not _owns_glorb_source() or not is_done(15) or cell == Vector2i.ZERO or record["length"] != 26 \
			or record["args"] != [[11,cell.x],[11,cell.y],[1,""],[11,ChapterOne.PULSE_RGB],[11,5]]:
		return false
	if apply:
		var effects: Array = session.native_source_context.get_or_add("script_cast_effect791", [])
		effects.append({"ref":session._allocate_native_reference(), "raw":Movement.cell_center(cell),
			"support":0, "layer":0, "age":0.0, "selector":0, "rgb":ChapterOne.PULSE_RGB})
	return true

func chapter_two_pulse(record: Dictionary, apply: bool) -> bool:
	if not _owns_glorb_source() or dialogue.current_quest != 26 or not is_running(26): return false
	var offset: int = record["offset"]
	var cell := second_pulse_cell(offset)
	var rgb := 255 if offset == 71872 else 0xff0000
	var mode := 2 if offset == 71872 else (1 if offset in [72622,72662] else 5)
	var raw := Movement.cell_center(cell)
	if offset == 72622:
		if record["length"] != 40 or record["args"] != [[11,-1],[11,-1],[1,"cpos:res:17790"],[11,rgb],[11,mode]]:
			return false
		var vilya: ActorState = session.registry.get_actor(int(entry("res:17790").get("actor_id",0)))
		if not session._native_alive(vilya) or not vilya.native_movement.positioned or vilya.support_layer != 0:
			return false
		raw = vilya.native_movement.world_position
	elif cell == Vector2i.ZERO or record["length"] != 26 \
			or record["args"] != [[11,cell.x],[11,cell.y],[1,""],[11,rgb],[11,mode]]:
		return false
	if apply:
		var effects: Array = session.native_source_context.get_or_add("script_cast_effect791", [])
		effects.append({"ref":session._allocate_native_reference(), "raw":raw, "support":0, "layer":0,
			"age":0.0, "selector":0, "rgb":rgb, "chapter_two_pulse":offset})
	return true

func chapter_two_vilya_warp(record: Dictionary, apply: bool) -> bool:
	if not _owns_glorb_source() or dialogue.current_quest != 26 or not is_running(26) or record["length"] != 28:
		return false
	var far: bool = record["offset"] == 71757
	var cell := Vector2i(346,1723) if far else Vector2i(2543,3570)
	var expected: Variant = "vilya_1" if far else Vector3i(cell.x,cell.y,0)
	if record["args"] != [[1,"res:17790"],[4,expected]] or (far and positions.get("vilya_1") != cell):
		return false
	var args := [[1,"res:17790"],[4,Vector3i(cell.x,cell.y,0)]]
	return _immediate_npc_teleport(args, apply)



func mine_effect_cell(handle: String, ceriri_gate := false) -> Vector2i:
	if not _owns_glorb_source() or session._source_bootstrap == null: return NO_CELL
	var source := "pos_dimgate_hq_25" if ceriri_gate else "pos_dimgate_hq_14"
	if handle == "res:17802": source = "pos_vilya_hq_14"
	if handle == NAVIGATOR_CAGE: source = "pos_wilfotony_hq_33"
	var cell: Vector2i = session._source_bootstrap.places.get(source, NO_CELL)
	if cell == NO_CELL: return NO_CELL
	# Quest 14's fixed NPC teleport intentionally converts the negative DefPos into ground XY.
	return cell.abs() if handle == "res:17802" else cell

func mine_effect(args: Array, offset: int, apply: bool) -> bool:
	var ceriri_gate := offset == 70937
	var navigator := offset == 76562
	if not _owns_glorb_source() or dialogue.current_quest != (33 if navigator else (25 if ceriri_gate else 14)): return false
	var prison := offset == 63749
	var handle := NAVIGATOR_CAGE if navigator else ("res:17802" if prison else "res:17803")
	var type: int = MINE_EFFECTS[handle]
	var point := "CPOS:res:17790" if prison else "pos_dimgate_hq_14"
	if ceriri_gate: point = "pos_dimgate_hq_25"
	if navigator: point = "pos_wilfotony_hq_33"
	if args != [[1, handle], [2, type], [4, point]] or session._native_items.category_of(type) != 12:
		return false
	var cell := mine_effect_cell(handle, ceriri_gate)
	if not Rect2i(1,1,6399,6399).has_point(cell): return false
	if navigator and cell != Vector2i(2960,5202): return false
	if prison:
		var teleport: Array = dialogue.vm.decode(dialogue.code, 63721, 28)
		if teleport.size() != 1 or teleport[0]["op"] != ScriptVM.OP_TELEPORT \
				or teleport[0]["args"] != [[1, "res:17790"], [4, Vector3i(cell.x, cell.y, 0)]]:
			return false
	var effects: Dictionary = session.native_source_context.get("script_ritual_barriers", {})
	if effects.has(handle): return false
	if not apply:
		if source_live_births: _fill_admission[-1]["births"]["next_reference"] += 1
		return true
	var raw := Movement.cell_center(cell)
	if prison:
		var vilya: ActorState = session.registry.get_actor(int(entry("res:17790").get("actor_id", 0)))
		if not session._native_alive(vilya) or vilya.support_layer != 0 \
				or vilya.native_movement.world_position != raw: return false
	effects = session.native_source_context.get_or_add("script_ritual_barriers", {})
	effects[handle] = {"ref":session._allocate_native_reference(), "raw":raw, "support":0, "layer":0, "age":0.0}
	return true


func ritual_gate(args: Array, apply: bool) -> bool:
	if session == null or session.campaign != "underworld" \
			or args != [[1, RITUAL_GATE], [2, 1161], [32, Vector3i(RITUAL_GATE_RAW.x, RITUAL_GATE_RAW.y, 0)]]:
		return false
	if apply:
		var objects: Dictionary = session.native_source_context.get_or_add("script_ritual_barriers", {})
		if not objects.has(RITUAL_GATE):
			objects[RITUAL_GATE] = {"ref": session._allocate_native_reference(), "raw": RITUAL_GATE_RAW,
				"support": 0, "layer": 0, "age": 0.0}
	return true


const RITUAL_BARRIERS := {
	"barriere_11_a": Vector3i(6260, 3875, 0),
	"barriere_11_b": Vector3i(6262, 3870, 0),
	"barriere_11_c": Vector3i(6259, 3867, 0),
	"barriere_11_d": Vector3i(6255, 3874, 0),
	"barriere_11_e": Vector3i(6254, 3869, 0),
	"barriere_hq_11a": Vector3i(2309, 1242, 0),
	"barriere_hq_11b": Vector3i(2309, 1243, 0),
	"barriere_hq_11c": Vector3i(2309, 1244, 0),
	"barriere_hq_11d": Vector3i(2309, 1245, 0),
}


func ritual_barrier(args: Array, apply: bool) -> bool:
	if session == null or session.campaign != "underworld" or args.size() not in [3, 4] or args[0][0] != 1:
		return false
	var label: String = str(args[0][1])
	if label.begins_with("barriere_hq_11") and RITUAL_BARRIERS.has(label):
		var cell: Vector3i = RITUAL_BARRIERS[label]
		if args != [[1, label], [2, 854], [4, cell]]: return false
		var objects: Dictionary = session.native_source_context.get("script_ritual_barriers", {})
		if not objects.has(label):
			if apply:
				session.publish_ritual_barrier(label)
			elif source_live_births:
				_fill_admission[-1]["births"]["next_reference"] += 1
		return true
	if not RITUAL_BARRIERS.has(label) or args != [[1, label], [1, "res:17791"], [2, 854], [4, RITUAL_BARRIERS[label]]]:
		return false
	var actor := entry("res:17791")
	if actor.get("actor_id", 0) <= 0 or actor.get("deleted", true): return false
	if apply:
		source_commands.append({"handle": "res:17791", "kind": 11, "barrier": label})
	return true


func delete_ritual_barrier(label: String) -> bool:
	if session == null or session.campaign != "underworld" \
			or (label != RITUAL_GATE and not RITUAL_BARRIERS.has(label)): return false
	var barriers: Dictionary = session.native_source_context.get("script_ritual_barriers", {})
	barriers.erase(label)
	for i in range(source_commands.size() - 1, -1, -1):
		var task: Dictionary = source_commands[i]
		if task["kind"] == 11 and task["barrier"] == label: source_commands.remove_at(i)
	if barriers.is_empty(): session.native_source_context.erase("script_ritual_barriers")
	return true


const DAEMON_CHEST_TRIGGER := "chest_demon4"
const DAEMON_CHEST_CELL := Vector2i(348,1719)
const DAEMON_CHEST_TYPE := 5201
const DAEMON_CHEST_CALLBACK := "fillchest_demon"

const ANDUCAR := "res:Anducar01"
const ANDUCAR_DIALOGUE := "dlg_HQDEMON_Anducar01"
const DAEMON_INNER_CHEST := "chest_demon2"
const DAEMON_INNER_CELL := Vector2i(3544,2472)
const DAEMON_PULSE_RGB := 0xff5500

func daemon_opening_animation(record: Dictionary, apply: bool) -> bool:
	if not owns_class_opening("type_npc_daemonin") or dialogue.current_quest != 1 \
			or record["offset"] != 1700990 or record["length"] != 24 \
			or record["args"] != [[1,ANDUCAR],[11,154]]:
		return false
	var actor: ActorState = session.registry.get_actor(int(entry(ANDUCAR).get("actor_id",0)))
	if not session._native_alive(actor) or actor.native_motion == null or actor.native_motion.descriptor(154).is_empty():
		return false
	if apply:
		session.cancel_talk()
		if not actor.native_motion.start_script_animation(154): return false
		source_commands.append({"handle":ANDUCAR,"kind":3,"motion":154,"started":true})
	return true

func daemon_opening_pulse(record: Dictionary, apply: bool) -> bool:
	if not owns_class_opening("type_npc_daemonin") or dialogue.current_quest != 1 \
			or record["offset"] != 1701014 or record["length"] != 30 \
			or record["args"] != [[11,-1],[11,-1],[1,"HERO"],[11,DAEMON_PULSE_RGB],[11,1]]:
		return false
	var hero: ActorState = session.registry.get_actor(session.player_id)
	if not session._native_alive(hero) or not hero.native_movement.positioned: return false
	if not apply: return _reserve_opening_object()
	# 82C1482 emits selector1 from the live recipient's position.
	var rows: Array = session.native_source_context.get_or_add("script_cast_effect791",[])
	rows.append({"ref":session._allocate_native_reference(),"raw":hero.native_movement.world_position,
		"support":hero.support_ref,"layer":hero.support_layer,"age":0.0,"selector":0,"rgb":DAEMON_PULSE_RGB})
	return true

func daemon_opening_warp(record: Dictionary, apply: bool) -> bool:
	if not owns_class_opening("type_npc_daemonin") or dialogue.current_quest != 1 or not is_running(1) \
			or record["offset"] != 1700648 or record["length"] != 27 \
			or record["args"] != [[4,"pos_HERODEM_start"]]:
		return false
	var dest := script_position("pos_HERODEM_start")
	var hero: ActorState = session.registry.get_actor(session.player_id)
	return dest == Vector2i(3556,2480) and session._native_alive(hero) and _warp_script_hero(dest,hero.facing,apply)


func daemon_empty_goto(record: Dictionary) -> bool:
	# 082B1B74 leaves x=-1 with these operands, so it submits no move.
	return owns_class_opening("type_npc_daemonin") and record["offset"] == 1718575 \
		and record["length"] == 26 and record["args"] == [[1,"HERO"],[1,ANDUCAR],[102,0]]

func daemon_unbound_dialogue(record: Dictionary) -> bool:
	# 082B17DC requires two named actors; this button omits the listener.
	return owns_class_opening("type_npc_daemonin") and record["offset"] == 1718627 \
		and record["length"] == 42 and record["args"] == [[1,ANDUCAR],[9,ANDUCAR_DIALOGUE]]

func owns_class_opening(kind: String) -> bool:
	return session != null and session.campaign.is_empty() and session.start_class == kind \
		and dialogue != null and session._content_identity.get("sha256") == GLORB_CONTENT

const ROMATA := "res:17085"

func prepare_romata_handoff(quest: int) -> bool:
	var daemon := quest == 2
	var source: RefCounted = session._source_bootstrap
	if source == null: return false
	# These StartCode records follow the startup quest declarations. The port
	# imports passive actors before it runs Quest 1, so join the late binding
	# when the real compass target first enters the loaded sector.
	var offset := 550950 if daemon else 551484
	var length := 9 if daemon else 26
	var decoded: Array = dialogue.vm.decode(source.code,offset,length)
	var expected := [[11,3]] if daemon else [[1,ROMATA],[9,"auftrag30"]]
	if decoded.size() != 1 or decoded[0]["args"] != expected \
			or decoded[0]["op"] != (ScriptVM.OP_SETUP_QUEST if daemon else ScriptVM.OP_SET_NPC_STATE):
		return false
	return setup_quest(decoded[0],true) if daemon else npc_state(expected)

func stable_quest_predicate(record: Dictionary) -> bool:
	# Q30's nested exit10 starts the already-active Q30 and closes Q10.
	# Its only exit hook autosaves; neither can change Itaria's escort bit.
	return owns_class_opening("type_npc_vampirelady") and dialogue.current_quest == 30 \
		and record["offset"] == 1702745 and record["args"] == [[74,2],[74,"VL10"]] \
		and (int(named_variable("VL10").get("value",0)) & 4) != 0

func opening_barrier_cell(label: String) -> Vector2i:
	if owns_class_opening("type_npc_vampirelady") and label.begins_with("gitter") and label.ends_with("_01"):
		var index := label.substr(6,1).to_int()
		if index in range(1,5) and label == "gitter%d_01" % index: return Vector2i(3494+index,2485)
	if owns_class_opening("type_npc_daemonin") and label.begins_with("barriere_dem_tut:"):
		var index := label.get_slice(":",1).to_int()
		if index in range(17) and label == "barriere_dem_tut:%d" % index: return Vector2i(344+index,1727)
	return NO_CELL

func _opening_barrier(args: Array, offset: int, apply: bool) -> bool:
	if dialogue.current_quest != 1: return false
	var vamp := offset < 1702040
	var index := (offset - (1701825 if vamp else 1702040)) / (43 if vamp else 40)
	var label := ("gitter%d_01" % (index+1)) if vamp else ("barriere_dem_tut:%d" % index)
	var cell := opening_barrier_cell(label)
	if cell == NO_CELL or session._native_items.category_of(854) != 12: return false
	var point: Variant = Vector3i(cell.x,cell.y,0)
	if vamp:
		point = "vamp_gitter_pos%d" % (index+1)
		if script_position(point) != cell: return false
	if args != [[1,label if vamp else "barriere_dem_tut"],[2,854],[4,point]]: return false
	var store: Dictionary = session.native_source_context.get("script_ritual_barriers",{})
	if store.has(label): return false
	if not apply: return _reserve_opening_object()
	store[label] = {"ref":session._allocate_native_reference(),"raw":Movement.cell_center(cell),
		"support":0,"layer":0,"age":0.0}
	session.native_source_context["script_ritual_barriers"] = store
	return true

func _reserve_opening_object() -> bool:
	var admission: Dictionary = _fill_admission[-1]
	var used := int(admission.get("class_opening_references",0))
	if session.native_next_reference + used >= 0x7fffffff: return false
	admission["class_opening_references"] = used + 1
	return true

func _birth_daemon_chest(args: Array, offset: int, apply: bool) -> bool:
	var trigger := DAEMON_INNER_CHEST if offset == 1700781 else DAEMON_CHEST_TRIGGER
	var cell := DAEMON_INNER_CELL if offset == 1700781 else DAEMON_CHEST_CELL
	if not owns_class_opening("type_npc_daemonin") or dialogue.current_quest != 1 \
			or args != [[2,DAEMON_CHEST_TYPE],[4,Vector3i(cell.x,cell.y,0)],[41,trigger],[65,DAEMON_CHEST_CALLBACK]] \
			or session._native_items.category_of(DAEMON_CHEST_TYPE) != 4:
		return false
	var store := _trigger_store()
	if store == null or dialogue.table.procedure(DAEMON_CHEST_CALLBACK).get("offset") != 1703632: return false
	if not apply:
		if _trigger_admission[-1].get(trigger) != -0x81: return false
		if not source_live_births: return _reserve_opening_object()
		var births: Dictionary = _fill_admission[-1]["births"]
		if int(births["next_reference"]) >= 0x7fffffff: return false
		births["next_reference"] += 1
		return true
	var id: int = store.script_trigger_names().get(trigger,-1)
	if not store.bind_script_chest(trigger,id,session.native_next_reference): return false
	session._allocate_native_reference()
	return true

static func _opening_barrier_offset(offset: int) -> bool:
	return offset in [1701825,1701868,1701911,1701954] \
		or (offset >= 1702040 and offset <= 1702680 and (offset-1702040) % 40 == 0)


static func tuktuk_barrier_cell(label: String) -> Vector3i:
	if not label.begins_with("tp_hq_24") or label.length() != 9: return Vector3i.ZERO
	var index := label.unicode_at(8) - 97
	if index < 0 or index >= 17: return Vector3i.ZERO
	if index >= 10: return Vector3i(417 + index, 1170, 0)
	@warning_ignore("integer_division")
	return Vector3i(818 + index / 5, 1064 + index % 5, 0)


func _tuktuk_barrier(args: Array, apply: bool) -> bool:
	var label: String = args[0][1]
	var cell := tuktuk_barrier_cell(label)
	if cell == Vector3i.ZERO or not _owns_glorb_source() or not is_running(24) \
			or args != [[1, label], [2, 854], [4, cell]]: return false
	var effects: Dictionary = session.native_source_context.get("script_ritual_barriers", {})
	if effects.has(label): return false
	if apply:
		effects[label] = {"ref": session._allocate_native_reference(),
			"raw": Movement.cell_center(Vector2i(cell.x, cell.y)), "support": 0, "layer": 0, "age": 0.0}
		session.native_source_context["script_ritual_barriers"] = effects
	elif source_live_births:
		_fill_admission[-1]["births"]["next_reference"] += 1
	return true


static func _is_tuktuk_barrier(args: Array) -> bool:
	return args.size() == 3 and args[0][0] == 1 and str(args[0][1]).begins_with("tp_hq_24")


func create_script_object(args: Array, offset: int = -1) -> bool:
	if _is_tuktuk_barrier(args): return _tuktuk_barrier(args, true)
	if _opening_barrier_offset(offset): return _opening_barrier(args,offset,true)
	if offset in [1702793,1700781]: return _birth_daemon_chest(args,offset,true)
	if offset == 66664: return _mine_exit_object(args, true)
	if offset in [80169,80758]: return _birth_volcano_gate(args,offset,true)
	if not _underworld_door_trigger(offset).is_empty(): return _birth_underworld_door(args, offset, true)
	if offset in CHAPTER_PORTALS or ChapterOne.dust_index(offset) >= 0 or second_dust_index(offset) >= 0:
		return chapter_effect(args, offset, true)
	if offset in [63749, 63789, 70937, 76562]: return mine_effect(args, offset, true)
	if args.size() == 3 and args[0] == [1, RITUAL_GATE]: return ritual_gate(args, true)
	if args.size() in [3, 4] and args[0][0] == 1 and RITUAL_BARRIERS.has(str(args[0][1])):
		return ritual_barrier(args, true)
	if offset == REGION_CHEST_OFFSET:
		return _birth_region_chest(args, true)
	if offset == REGION22_DOOR_OFFSET:
		return _birth_region22_door(args, true)
	if offset == REGION16_DOOR_OFFSET:
		return _birth_region16_door(args, true)
	if owns_cage_sector_record(offset):
		return _birth_cage_door(args, true)
	if _owns_bellevue_record(offset):
		return _birth_bellevue_door(args, true)
	if _owns_porto_door(offset):
		return _birth_porto_door(offset, args, true)
	var record := _main_quest_item_record(args)
	if record == Vector2i.ZERO:
		return _script_ground_rune(args, true)
	var hero: ActorState = session.registry.get_actor(session.player_id)
	var owned: Dictionary = hero.native_runtime.get_or_add("main_quest_items", {})
	if not owned.has(record.x):
		owned[record.x] = record.y
	return true

func _birth_region_chest(args: Array, apply: bool) -> bool:
	if not source_live_births or session == null or dialogue == null \
			or not session.campaign.is_empty() or session.start_class != GameSession.START_CLASS \
			or args != [[2, REGION_CHEST_TYPE], [4, Vector3i(REGION_CHEST_CELL.x, REGION_CHEST_CELL.y, 0)], \
				[41, REGION_CHEST_TRIGGER], [65, REGION_CHEST_CALLBACK]] \
			or session._native_items.category_of(REGION_CHEST_TYPE) != 4:
		return false
	var callback: Dictionary = dialogue.table.procedure(REGION_CHEST_CALLBACK)
	if callback.get("offset") != 374028 or callback.get("length") != 9 \
			or dialogue.code.decode_u16(374028) != 78: return false
	var store := _trigger_store()
	if store == null or session.sim.interior.cell_data(REGION_CHEST_CELL).size() != Sacred.CELL: return false
	var id: int = store.script_trigger_names().get(REGION_CHEST_TRIGGER, -1)
	if apply:
		if not store.bind_script_chest(REGION_CHEST_TRIGGER,id,session.native_next_reference): return false
		session._allocate_native_reference()
		return true
	if id >= 0 or _trigger_admission[-1].get(REGION_CHEST_TRIGGER) != -0x81: return false
	# The chest takes its identity in constructor order, before later NPC/loot allocations.
	var births: Dictionary = _fill_admission[-1]["births"]
	if int(births["next_reference"]) >= 0x7fffffff: return false
	births["next_reference"] += 1
	return true


func owns_cage_sector_record(offset: int) -> bool:
	return offset == CAGE_OFFSET and source_live_births and source_sector == CAGE_SECTOR \
		and session != null and session.campaign.is_empty() and session.start_class == GameSession.START_CLASS

func owns_sector_object_record(offset: int) -> bool:
	var door := _underworld_door_trigger(offset)
	return (offset in CHAPTER_PORTALS and _owns_glorb_source() \
		and source_live_births and source_sector == Vector2i(CHAPTER_PORTALS[offset][1]) / Sacred.SECT) \
		or (not door.is_empty() and _owns_glorb_source() \
			and source_live_births and source_sector == UNDERWORLD_DOORS[door][2] / Sacred.SECT) \
		or owns_cage_sector_record(offset) or _owns_bellevue_record(offset) or _owns_porto_door(offset) \
		or (offset == REGION16_DOOR_OFFSET and source_live_births and source_sector == REGION16_DOOR_CELL / Sacred.SECT \
			and session != null and session.start_class == GameSession.START_CLASS and session.campaign.is_empty()) \
		or (offset == REGION22_DOOR_OFFSET and source_live_births and source_sector == REGION22_DOOR_CELL / Sacred.SECT \
			and session != null and session.start_class == GameSession.START_CLASS and session.campaign.is_empty())


func _birth_region16_door(args: Array, apply: bool) -> bool:
	if not owns_sector_object_record(REGION16_DOOR_OFFSET) or args != [[1, REGION16_DOOR_HANDLE],
			[2, REGION16_DOOR_TYPE], [41, REGION16_DOOR_TRIGGER],
			[4, Vector3i(REGION16_DOOR_CELL.x, REGION16_DOOR_CELL.y, 0)],
			[32, Vector3i(REGION16_DOOR_RAW.x, REGION16_DOOR_RAW.y, 0)]] \
			or session.native_items().native_definition_kind(REGION16_DOOR_TYPE) != 10: return false
	var store := _trigger_store()
	if store == null: return false
	var id: int = store.script_trigger_names().get(REGION16_DOOR_TRIGGER, -1)
	if id >= 0:
		for cell: Vector2i in REGION16_DOOR_PATCHES:
			if store.script_trigger_at(cell, 0) != id: return false
		if store.script_trigger_reference(REGION16_DOOR_TRIGGER) > 16: return true
	elif apply or _trigger_admission[-1].get(REGION16_DOOR_TRIGGER) != -0x81:
		return false
	if apply:
		if not store.bind_region16_door(id, session.native_next_reference): return false
		session._allocate_native_reference()
	else:
		var births: Dictionary = _fill_admission[-1]["births"]
		if int(births["next_reference"]) >= 0x7fffffff: return false
		births["next_reference"] += 1
	return true


func queue_region16_door(record: Dictionary, apply: bool) -> bool:
	if session == null or record.get("offset") != REGION16_DOOR_COMMAND or record.get("length") != 30 \
			or record.get("args") != [[1, "res:17201"], [1, REGION16_DOOR_HANDLE]] \
			or session.region16_door().is_empty(): return false
	var actor: ActorState = session.registry.get_actor(int(entry("res:17201").get("actor_id", 0)))
	if not session._native_alive(actor) or not is_forced_duel_source(actor.native_type, actor.native_runtime): return false
	if apply:
		if (script_mode & 1) == 0: return false
		source_commands.append({"handle": "res:17201", "kind": 6, "offset": REGION16_DOOR_COMMAND})
	return true


const REGION19_RETYPE_OFFSETS := [471012, 471071]
const REGION19_RETYPE_ARGS := [[1, "res:17236"], [2, 45]]


func retype_region19_actor(record: Dictionary, apply: bool) -> bool:
	if session == null or dialogue == null or not session.campaign.is_empty() \
			or session.start_class != GameSession.START_CLASS or (script_mode & 1) != 0 \
			or record.get("offset") not in REGION19_RETYPE_OFFSETS \
			or record.get("length") != 20 or record.get("args") != REGION19_RETYPE_ARGS:
		return false
	if not apply:
		if not dialogue._admission_modes.is_empty() and (int(dialogue._admission_modes[-1]) & 1) != 0: return false
		var actor_id := int(entry("res:17236").get("actor_id", 0))
		var plan: Dictionary = session.prepare_region19_retype(actor_id, record["offset"])
		if plan.is_empty(): return false
		record["region19_retype_plan"] = plan
		_fill_admission[-1]["region19_retype"] = plan
		return true
	return session.commit_region19_retype(record.get("region19_retype_plan", {}))


static func is_region19_morph_record(record: Dictionary) -> bool:
	return record.get("op") == ScriptVM.OP_SET_NPC_STATE and record.get("offset") in [471032, 471091] \
		and record.get("length") == 25 and record.get("args") == [[1, "res:17236"], [10, 0], [8, 0], [18, 0], [31, 1000]]


func prepare_region19_morph(record: Dictionary) -> bool:
	if not is_region19_morph_record(record) or session == null or dialogue == null \
			or dialogue.current_quest != 1903 or _fill_admission.is_empty(): return false
	var admission: Dictionary = _fill_admission[-1]
	var retype: Dictionary = admission.get("region19_retype", {})
	if retype.is_empty() or retype["runtime"].get("retype_offset") != int(record["offset"]) - 20:
		return false
	var plan: Dictionary = session.prepare_region19_morph(retype, record["offset"], admission["state"])
	if plan.is_empty(): return false
	admission["region19_morph"] = plan
	record["region19_morph"] = plan
	return true


func region19_attack(record: Dictionary, apply: bool) -> bool:
	if record.get("offset") != 471116 or record.get("length") != 26 \
			or record.get("args") != [[1, "res:17236"], [1, "res:17237"]] \
			or dialogue == null or dialogue.current_quest != 1903 or session == null or (script_mode & 1) != 0:
		return false
	var source: ActorState = session.registry.get_actor(int(entry("res:17236").get("actor_id", 0)))
	var target: ActorState = session.registry.get_actor(int(entry("res:17237").get("actor_id", 0)))
	if not session._native_alive(source) or not session._native_alive(target) or target.native_motion == null \
			or target.native_type != 661 or target.native_runtime.get("source_offset") != 472959 \
			or target.native_runtime.get("class") != 3: return false
	if not apply:
		var plan: Dictionary = _fill_admission[-1].get("region19_morph", {})
		return plan.get("actor") == source and plan["runtime"].get("morph_state_offset") == 471091 \
			and session._native_factions.hostile(2, 3)
	if not session.authored_npc_hostility(source, target): return false
	_apply_script_attack(source, target.id)
	return true


func _owns_porto_door(offset: int) -> bool:
	if not source_live_births or session == null or not session.campaign.is_empty() \
			or session.start_class != GameSession.START_CLASS or not PORTO_DOORS.has(offset):
		return false
	var cell: Vector2i = PORTO_DOORS[offset][2]
	return cell / Sacred.SECT == source_sector


func _birth_porto_door(offset: int, args: Array, apply: bool) -> bool:
	var door: Array = PORTO_DOORS[offset]
	var cell: Vector2i = door[2]
	var raw: Vector2i = door[3]
	var name: String = door[1]
	var store := _trigger_store()
	if store == null or args != [[1, "NON_UNIQUE"], [2, door[0]], [41, name],
			[4, Vector3i(cell.x, cell.y, 0)], [32, Vector3i(raw.x, raw.y, 0)]] \
			or session._native_items.native_definition_kind(door[0]) != 10:
		fill_error = "unexpected Porto door source record%d" % offset
		return false
	var trigger: int = store.script_trigger_names().get(name, -1)
	if trigger < 0:
		if apply or _trigger_admission.is_empty() or _trigger_admission[-1].get(name) != -0x81:
			return false
	else:
		var row: Dictionary = store.record(trigger)
		if int(row["flags"]) not in [0x81, 0x2081] or store.script_trigger_at(door[4], 0) != trigger:
			return false
		if int(row["ref"]) > 16:
			return true # 824BC38: another NON_UNIQUE pass does not duplicate a live kind10.
	if apply:
		if not store.bind_porto_door(trigger, session.native_next_reference):
			return false
		session._allocate_native_reference()
		return true
	var admission: Dictionary = _fill_admission[-1]["births"]
	if int(admission["next_reference"]) >= 0x7fffffff:
		return false
	admission["next_reference"] += 1
	return true

func _owns_bellevue_record(offset: int) -> bool:
	return offset == BELLEVUE_DOOR_OFFSET and source_live_births and source_sector == BELLEVUE_SECTOR \
		and session != null and session.campaign.is_empty() and session.start_class == GameSession.START_CLASS

func _birth_bellevue_door(args: Array, apply: bool) -> bool:
	if args != [[1, "NON_UNIQUE"], [2, BELLEVUE_DOOR_TYPE], [41, BELLEVUE_DOOR_TRIGGER],
			[4, Vector3i(BELLEVUE_DOOR_CELL.x, BELLEVUE_DOOR_CELL.y, 0)],
			[32, Vector3i(BELLEVUE_DOOR_RAW.x, BELLEVUE_DOOR_RAW.y, 0)]]:
		fill_error = "unexpected Bellevue door CreateObj operands"
		return false
	var store := _trigger_store()
	if store == null or session._native_items.native_definition_kind(BELLEVUE_DOOR_TYPE) != 10:
		return false
	var trigger: int = store.script_trigger_names().get(BELLEVUE_DOOR_TRIGGER, -1)
	var live: Dictionary = session.native_source_context.get(BELLEVUE_DOOR_KEY, {})
	if not live.is_empty():
		return store.has_trigger(trigger) and live.get("trigger_id", -1) == trigger \
			and store.record(trigger).get("ref", 0) == live["reference"]
	if trigger < 0:
		if apply or _trigger_admission.is_empty() or _trigger_admission[-1].get(BELLEVUE_DOOR_TRIGGER) != -0x81:
			return false
	else:
		var row: Dictionary = store.record(trigger)
		if row.get("flags") != 0x81 or row.get("ref") != 0 \
				or store.script_trigger_at(BELLEVUE_THRESHOLD, 0) != trigger:
			return false
	if not apply:
		# Door and NPC births share the ordered whole-hook reference allocator.
		var admission: Dictionary = _fill_admission[-1]
		var births: Dictionary = admission["births"]
		if not admission.has(BELLEVUE_DOOR_KEY):
			if int(births["next_reference"]) >= 0x7fffffff:
				return false
			admission[BELLEVUE_DOOR_KEY] = births["next_reference"]
			births["next_reference"] += 1
		return true
	if session.native_next_reference >= 0x7fffffff:
		return false
	if apply:
		# NON_UNIQUE still checks for a live kind10 on this cell (824BC38).
		var reference: int = session._allocate_native_reference()
		if not store.bind_bellevue_door(trigger, reference):
			return false
		session.native_source_context[BELLEVUE_DOOR_KEY] = {"reference": reference, "trigger_id": trigger}
	return true

func _birth_cage_door(args: Array, apply: bool) -> bool:
	if args != [[1, CAGE_HANDLE], [2, CAGE_TYPE], [41, CAGE_TRIGGER],
			[4, Vector3i(CAGE_CELL.x, CAGE_CELL.y, 0)], [32, Vector3i(152928, 170869, 0)]]:
		fill_error = "unexpected authored cage CreateObj operands: " + str(args)
		return false
	if not owns_prison_source(): return false
	var store := _trigger_store()
	if store == null or session._native_items.native_definition_kind(CAGE_TYPE) != 10 \
			or session.sim.interior.cell_data(CAGE_CELL).size() != Sacred.CELL:
		return false
	var id: int = store.script_trigger_names().get(CAGE_TRIGGER, -1)
	if id >= 0 and int(store.record(id)["flags"]) != 0x81:
		return false
	var count := 1 if session.native_source_context.has(PRISON_KEY) else 2
	if session.native_next_reference > 0x7fffffff - count: return false
	if not apply:
		return id >= 0 or (not _trigger_admission.is_empty() and _trigger_admission[-1].get(CAGE_TRIGGER) == -0x81)
	if id < 0: return false
	# 08288650 replaces the previous name and reverse Trg682 link.
	session.native_source_context[CAGE_KEY] = {"reference": session._allocate_native_reference(), "trigger_id": id}
	if not session.native_source_context.has(PRISON_KEY):
		session.native_source_context[PRISON_KEY] = session._allocate_native_reference()
	return true

func _birth_region22_door(args: Array, apply: bool) -> bool:
	if not source_live_births or source_sector != Vector2i(65, 33) or session == null \
			or not session.campaign.is_empty() or session.start_class != GameSession.START_CLASS \
			or args != [[1, REGION22_DOOR_HANDLE], [2, 5756], [41, REGION22_DOOR_TRIGGER], \
				[4, Vector3i(4177, 2173, 0)], [32, Vector3i(224196, 116667, 0)]] \
			or session._native_items.native_definition_kind(5756) != 10:
		return false
	var store := _trigger_store()
	if store == null: return false
	var id: int = store.script_trigger_names().get(REGION22_DOOR_TRIGGER, -1)
	if id >= 0 and store.script_trigger_at(REGION22_DOOR_THRESHOLD, 0) == id:
		var row: Dictionary = store.record(id)
		if row["flags"] != 0x81: return false
		if row["ref"] > 16: return true
	if apply:
		if id < 0 or store.script_trigger_at(REGION22_DOOR_THRESHOLD, 0) != id \
				or not store.bind_region22_door(id, session.native_next_reference): return false
		session._allocate_native_reference()
		# 8288650 consumes the named deferred lock once, after binding the door.
		var deferred: Dictionary = session.native_source_context.get(REGION22_DOOR_STATE, {})
		session.native_source_context.erase(REGION22_DOOR_STATE)
		if deferred.get("lock", false): return store.set_bits(id, 0x8000)
		return true
	if id < 0 and _trigger_admission[-1].get(REGION22_DOOR_TRIGGER) != -0x81: return false
	var births: Dictionary = _fill_admission[-1]["births"]
	if int(births["next_reference"]) >= 0x7fffffff: return false
	births["next_reference"] += 1
	return true


func set_region22_door_state(record: Dictionary, apply: bool) -> bool:
	var offset: int = record["offset"]
	var locking := offset == 512446
	if (not locking and offset != 508861) or record["length"] != 19 \
			or record["args"] != [[1, REGION22_DOOR_HANDLE], [6 if locking else 7, 0]] \
			or session == null or not session.campaign.is_empty() or session.start_class != GameSession.START_CLASS:
		return false
	var store := _trigger_store()
	if store == null: return false
	var id: int = store.script_trigger_names().get(REGION22_DOOR_TRIGGER, -1)
	if id >= 0 and int(store.record(id)["ref"]) > 16:
		return not apply or (store.set_bits(id, 0x8000) if locking else store.reset_bits(id, 0x8000))
	# 8292A0C retains the first pending state when the object does not exist.
	if apply: session.native_source_context.get_or_add(REGION22_DOOR_STATE, {"lock": locking})
	return true


func set_script_object_state(args: Array, apply: bool) -> bool:
	if args not in [[[1, CAGE_HANDLE], [6, 0], [16, 0]], [[1, CAGE_HANDLE], [7, 0]], [[1, CAGE_HANDLE], [15, 0]]]:
		return false
	var store := _trigger_store()
	if store == null: return false
	var row: Dictionary = session.native_source_context.get(CAGE_KEY, {})
	var id: int = row.get("trigger_id", -1)
	if id < 0 or store.script_trigger_names().get(CAGE_TRIGGER, -1) != id \
			or not store.has_trigger(id) or int(store.record(id)["flags"]) != 0x81:
		return false
	if not apply: return true
	# 08292A0C applies the lock selector before the ordinary open selector.
	match int(args[1][0]):
		6: return store.set_bits(id, 0x8000)
		7: return store.reset_bits(id, 0x8000)
		15: return store.set_bits(id, 1)
	return false


func _script_ground_rune(args: Array, apply: bool) -> bool:
	if session == null or args.size() != 2 or args[0][0] != 2 or not args[0][1] is int \
			or args[1][0] != 4 or not args[1][1] is String \
			or args[1][1].nocasecmp_to("CPOS:HERO") != 0:
		return false
	return session._script_ground_rune(args[0][1], apply)


func commit_scripted_stable(plan: Dictionary) -> bool:
	return session.commit_scripted_stable(plan)


func pirate_pawnbroker_state(record: Dictionary, apply: bool) -> bool:
	if not _owns_glorb_source() or dialogue.current_quest != 9515 or record["length"] != 36 \
			or record["args"] != [[1,"res:19519"],[9,"dlg_Pfandleiher9515"]]:
		return false
	# 824F354 returns without writing when this setup runs before the pawnbroker's birth.
	var broker: ActorState = session.registry.get_actor(int(entry("res:19519").get("actor_id",0)))
	return not session._native_alive(broker) or not apply or npc_state(record["args"])


func npc_state(args: Array) -> bool:
	if dialogue == null or args.size() != 2 or int(args[0][0]) != 1:
		return false
	if args[1][0] == 3: return set_script_facing(args, true)
	if args[1][0] == 77:
		var cell := _hero_recovery_cell(args)
		if cell.z < 0:
			return false
		# 0824F354 writes the +697 recovery anchor, not the live position.
		var hero: ActorState = session.registry.get_actor(session.player_id)
		var raw := Movement.cell_center(Vector2i(cell.x, cell.y))
		hero.native_runtime["recovery701"] = raw.x
		hero.native_runtime["recovery705"] = raw.y
		hero.native_runtime["recovery709"] = cell.z
		hero.native_runtime["recovery_anchors_owned"] = true
		return true
	var index := -1
	if int(args[1][0]) == 9:
		index = dialogue.definition_index(str(args[1][1]))
	elif int(args[1][0]) == 10:
		index = dialogue.definition_id(int(args[1][1]))
	else:
		return false
	return dialogue.bind_dialogue(str(args[0][1]), index)


const VERNON_DECLINE_STATE := 77770
const VERNON_DECLINE_ARGS := [[1,"res:17811"],[10,0],[107,0],[8,0],[18,0],[31,1000],[5,"od_vernon"]]
const VERNON_ATTACK_ARGS := [[1,"res:17811"],[1,"HERO"]]

static func is_vernon_duel(type: int, runtime: Dictionary) -> bool:
	return type == 356 and runtime.get("source_offset") == 78876 \
		and runtime.get("handle") == "res:17811" and runtime.get("origin") == "authored" \
		and runtime.get("vernon_decline_state") == VERNON_DECLINE_STATE \
		and runtime.get("level") == 1 and (int(runtime.get("flags500",0)) & 0x80000) != 0 \
		and (int(runtime.get("flags695",0)) & 8) == 0


func vernon_decline_state(record: Dictionary, apply: bool) -> bool:
	if not _owns_glorb_source() or dialogue.current_quest != 34 or not is_running(34) \
			or record["length"] != 39 or record["args"] != VERNON_DECLINE_ARGS \
			or dialogue.table.procedure("od_vernon").get("offset") != 78096:
		return false
	var vernon: ActorState = session.registry.get_actor(int(entry("res:17811").get("actor_id",0)))
	if not session._native_alive(vernon) or vernon.native_type != 356 \
			or vernon.native_runtime.get("source_offset") != 78876 \
			or vernon.native_runtime.has("vernon_decline_state"):
		return false
	if not apply:
		var plan: Dictionary = session._prepare_scripted_boss_state(vernon.id, VERNON_DECLINE_STATE)
		if plan.is_empty(): return false
		record["vernon_plan"] = plan
		return true
	return dialogue.bind_dialogue("res:17811", 0) and session._commit_scripted_boss_state(record["vernon_plan"], VERNON_DECLINE_STATE)


func vernon_decline_attack(record: Dictionary, apply: bool) -> bool:
	if not _owns_glorb_source() or dialogue.current_quest != 34 or not is_running(34) \
			or record["length"] != 21 or record["args"] != VERNON_ATTACK_ARGS:
		return false
	var vernon: ActorState = session.registry.get_actor(int(entry("res:17811").get("actor_id",0)))
	var hero: ActorState = session.registry.get_actor(session.player_id)
	if not session._native_alive(vernon) or vernon.native_type != 356 \
			or vernon.native_runtime.get("source_offset") != 78876 or not session._native_alive(hero) \
			or vernon.native_motion == null or vernon.native_flags & 2 or vernon.native_runtime["linked_ref"] != 0:
		return false
	return not apply or session._is_vernon_duel(vernon.native_type, vernon.native_runtime) and script_attack(record["args"], true)


# 8294750 -> 824F354; these are changes to the existing actors, not births.
func quest14_npc_state(record: Dictionary, apply: bool) -> bool:
	if not _owns_glorb_source() or dialogue.current_quest != 14:
		return false
	var args: Array = record["args"]
	match int(record["offset"]):
		63607:
			if record["length"] != 37 or args != [[1, "res:17799"], [9, "dlg_gargaduk_hq_14a"], [57, 0]]:
				return false
			var owner := entry("res:17799")
			var definition: int = dialogue.definition_index("dlg_gargaduk_hq_14a")
			if owner.is_empty() or definition <= 0: return false
			return not apply or dialogue.bind_dialogue("res:17799", definition)
		63644:
			if record["length"] != 49 or args != [[1, "res:17801"], [8, 0], [18, 0], [31, 1000],
					[96, "os_ssskrak"], [5, "od_ssskrak"], [107, 0]] \
					or dialogue.table.procedure("os_ssskrak").get("offset") != 63170 \
					or dialogue.table.procedure("od_ssskrak").get("offset") != 62948:
				return false
			if not apply:
				var plan: Dictionary = session._prepare_scripted_boss_state(
					int(entry("res:17801").get("actor_id", 0)), GameSession.MINE_DEMON_STATE)
				if plan.is_empty(): return false
				record["mine_demon"] = plan
				return true
			return session._commit_scripted_boss_state(record["mine_demon"], GameSession.MINE_DEMON_STATE)
	return false

func set_script_facing(args: Array, apply: bool) -> bool:
	var degrees: Variant = args[1][1]
	if session == null or not degrees is int or degrees < 0 or degrees >= 360: return false
	var actor: ActorState = session.registry.get_actor(int(entry(str(args[0][1])).get("actor_id", 0)))
	if actor == null or actor.hp <= 0: return false
	if apply:
		actor.facing = Vector2.from_angle(deg_to_rad(float(degrees)))
		actor.native_movement.previous_direction = actor.facing
	return true


func clear_script_speaker(record: Dictionary, apply: bool) -> bool:
	if record.get("offset") != 1725550 or not record["args"].is_empty() or dialogue == null \
			or dialogue.current_definition != "DlgWillbur43":
		return false
	var speaker := entry("Res:18103")
	if speaker.is_empty() or int(speaker.get("dialogue", 0)) != dialogue.definition_index("DlgWillbur43") \
			or not session._native_alive(session.registry.get_actor(speaker["actor_id"])):
		return false
	# The native opcode detaches the actor's dialogue; it does not discard
	# the text and callback already delivered to the active presentation.
	return not apply or (dialogue.owner_id == speaker["actor_id"] and dialogue.bind_dialogue(speaker["handle"], 0))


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


func _court_wilbur() -> ActorState:
	if session == null or not session.campaign.is_empty() or session.start_class != GameSession.START_CLASS \
			or dialogue.current_quest != 44: return null
	var wilbur: ActorState = session.registry.get_actor(int(entry("Res:18103").get("actor_id",0)))
	if not session._native_alive(wilbur) or wilbur.native_type != 83 or hero_follows("Res:18103") != 1:
		return null
	return wilbur


func prepare_court_wilbur(record: Dictionary, apply: bool) -> bool:
	if record["length"] != 20 or record["args"] != [[1,"Res:18103"],[75,0],[107,1]]: return false
	var wilbur := _court_wilbur()
	if wilbur == null: return false
	if apply:
		wilbur.native_runtime["flags695"] |= 8
		wilbur.native_runtime["flags500"] = (int(wilbur.native_runtime["flags500"]) & ~0x100) | 4
	return true


## 8282A86 immediate, non-deferred EquipNPC on an authored birth.
func equip_script_npc(record: Dictionary, apply: bool) -> bool:
	var args: Array = record["args"]
	if session == null or not source_live_births or args.size() < 2 or args[0][0] != 1 \
			or record.get("length") != 6 + args[0][1].length() + 5 * (args.size() - 1):
		return false
	for index in range(1, args.size()):
		if args[index][0] != 2: return false
	var handle: String = args[0][1]
	if apply:
		var actor: ActorState = session.registry.get_actor(int(entry(handle).get("actor_id", 0)))
		var plans: Array = record.get("npc_equipment_plans", [])
		if plans.size() != args.size() - 1: return false
		for plan: Dictionary in plans:
			fill_error = session.commit_scripted_equip(actor, plan)
			if not fill_error.is_empty(): return false
		return fill_error.is_empty()
	var admission: Dictionary = _fill_admission[-1]["births"]
	if record["offset"] == 1727817:
		if args != [[1,"Res:18103"],[2,1729]]: return false
		var wilbur := _court_wilbur()
		if wilbur == null: return false
		var equipped: Dictionary = session.prepare_scripted_equip(wilbur,1729,admission)
		fill_error = str(equipped.get("error",""))
		if not fill_error.is_empty(): return false
		record["npc_equipment_plans"] = [equipped]
		return true
	for actor: ActorState in admission["placements"]:
		if str(actor.native_runtime.get("handle", "")).nocasecmp_to(handle) != 0: continue
		var plans: Array[Dictionary] = []
		for index in range(1, args.size()):
			var plan: Dictionary = session.prepare_scripted_equip(actor, int(args[index][1]), admission)
			fill_error = str(plan.get("error", ""))
			if not fill_error.is_empty(): return false
			plans.append(plan)
		record["npc_equipment_plans"] = plans
		return true
	fill_error = "scripted equipment recipient is not an admitted authored birth: " + handle
	return false


## 82972D2 writes the base attribute before recalculating derived values.
func set_script_base_attribute(record: Dictionary, apply: bool) -> bool:
	var args: Array = record["args"]
	if session == null or not source_live_births or args.size() != 3 or args[0][0] != 1 \
			or args[1] != [11, 3] or args[2][0] != 11 or record.get("length") != 16 + args[0][1].length():
		return false
	var handle: String = args[0][1]
	if apply:
		var actor: ActorState = session.registry.get_actor(int(entry(handle).get("actor_id", 0)))
		return session.commit_script_base_attribute(actor, record.get("script_attribute_plan", {}))
	var birth: Dictionary = _fill_admission[-1]["births"]
	for actor: ActorState in birth["placements"]:
		if str(actor.native_runtime.get("handle", "")).nocasecmp_to(handle) != 0: continue
		var plan: Dictionary = session.prepare_script_base_attribute(actor, clampi(int(args[2][1]), 0, 100), birth["items"])
		fill_error = str(plan.get("error", ""))
		if not fill_error.is_empty(): return false
		record["script_attribute_plan"] = plan
		return true
	return false


## 8297720 writes resource slot2 from maximum slot1, not the slot0 cache.
## The admitted idle branch needs neither action cancellation nor resurrection.
## Zero writes only the resource: 8297720 calls no combat death/reward handler.
func set_life_percent(record: Dictionary, apply: bool) -> bool:
	var args: Array = record["args"]
	if session == null or args.size() != 2 or args[0][0] != 1 or args[1][0] != 11 \
			or record.get("length") != 11 + args[0][1].length():
		return false
	var handle: String = args[0][1]
	var id: int = session.player_id if handle.nocasecmp_to("HERO") == 0 else int(entry(handle).get("actor_id", 0))
	var actor: ActorState = session.registry.get_actor(id)
	if actor == null and not apply and source_live_births:
		for planned: ActorState in _fill_admission[-1]["births"]["placements"]:
			if str(planned.native_runtime.get("handle", "")).nocasecmp_to(handle) == 0:
				actor = planned
				break
	if not session._native_alive(actor) or actor.native_movement.state252 != 0 \
			or int(actor.native_runtime["secondary"]) != 0:
		return false
	var product := actor.hp_max * clampi(int(args[1][1]), 0, 100)
	if actor.hp_max <= 0 or product > 2147483647 or (product < 100 and actor.id == session.player_id): return false
	if apply:
		actor.hp = product / 100
		if actor.id == session.player_id: session.player_hp = actor.hp
	return true


func setup_quest(record: Dictionary, apply: bool) -> bool:
	var args: Array = record["args"]
	return dialogue != null and session != null and record.get("length") == 9 \
		and args.size() == 1 and args[0][0] == 11 and dialogue.setup_quest(int(args[0][1]), apply)


func quest_setup_writes(args: Array) -> bool:
	if args.size() != 1 or args[0][0] != 11 or dialogue == null or session == null: return false
	var quest := int(args[0][1])
	if session.native_source_context.has(QUEST_SETUP) and session.native_source_context[QUEST_SETUP].has(quest): return false
	return int(dialogue.table.hook(quest, Sacred.Vectoren.H_ON_SETUP).get("length", 0)) != 0 \
		or int(dialogue.table.hook(quest, Sacred.Vectoren.H_TRIGGER).get("length", 0)) != 0


func end_quest(quest: int) -> bool:
	return dialogue != null and dialogue.end_quest(quest)


func lose_quest(record: Dictionary) -> bool:
	return dialogue != null and dialogue.lose_quest(record)


func give_gold(handle: String, amount: int) -> bool:
	if session == null or handle.nocasecmp_to("hero") != 0:
		return false
	# Linux 82165EC floors debits at zero and saturates credits below INT_MAX.
	if amount < 0:
		session.hero_gold = maxi(0, session.hero_gold + amount)
	elif amount > 0:
		session.hero_gold = mini(0x7ffffffe, session.hero_gold + amount)
	return true


const PRISON_KEY := "quest43_prison_reference"
const PRISON_HANDLE := "res:17572"
const PRISON_TYPE := 853
const PRISON_OFFSET := 557579

func owns_prison_source() -> bool:
	if session == null or session._source_bootstrap == null or not session.campaign.is_empty() \
			or session.start_class != GameSession.START_CLASS \
			or session._native_items.native_definition_kind(PRISON_TYPE) != 12:
		return false
	return session._source_bootstrap.objects.any(func(row: Dictionary) -> bool:
		return row["source_offset"] == PRISON_OFFSET and row["model"] == PRISON_TYPE \
			and str(row["handle"]).nocasecmp_to(PRISON_HANDLE) == 0 and row["place"] == "posWillbur")

func validate_delete_npc(handle: String) -> bool:
	if opening_barrier_cell(handle) != NO_CELL:
		return session.native_source_context.get("script_ritual_barriers",{}).has(handle)
	if tuktuk_barrier_cell(handle) != Vector3i.ZERO and _owns_glorb_source():
		return session.native_source_context.get("script_ritual_barriers", {}).has(handle)
	if MINE_EFFECTS.has(handle) and _owns_glorb_source():
		return session.native_source_context.get("script_ritual_barriers", {}).has(handle)
	if handle.nocasecmp_to(PRISON_HANDLE) == 0 and session != null \
			and session.native_source_context.has(PRISON_KEY):
		return owns_prison_source()
	var e := entry(handle)
	if e.is_empty():
		return false
	if not _fill_admission.is_empty() and int(e.get("actor_id", 0)) != 0:
		_fill_admission[-1].get_or_add("positioned_actors", {})[int(e["actor_id"])] = true
	return true


func delete_npc(handle: String) -> bool:
	if (MINE_EFFECTS.has(handle) or opening_barrier_cell(handle) != NO_CELL \
			or tuktuk_barrier_cell(handle) != Vector3i.ZERO) and validate_delete_npc(handle):
		session.native_source_context["script_ritual_barriers"].erase(handle)
		if session.native_source_context["script_ritual_barriers"].is_empty():
			session.native_source_context.erase("script_ritual_barriers")
		return true
	if handle.nocasecmp_to(PRISON_HANDLE) == 0 and session != null \
			and session.native_source_context.has(PRISON_KEY):
		if not owns_prison_source(): return false
		# 082A6612 retires the named non-creature object.
		session.native_source_context[PRISON_KEY] = -absi(int(session.native_source_context[PRISON_KEY]))
		return true
	var e := entry(handle)
	if e.is_empty():
		return false
	if session != null and int(e.get("actor_id", 0)) != 0:
		_remove_dynamic_quest_giver(session.registry.get_actor(int(e["actor_id"])))
		session.retire_ritual_carry(int(e["actor_id"]))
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
	cast_input_revision += 1
	return true


func play_sound(name: String) -> bool:
	if not sound_supported(name):
		return true # Native082C217C/004A9730/004A9B10: unknown sound has no request.
	effects.append({"kind": "PlaySound", "name": name})
	return true

func authored_companion_release(record: Dictionary, apply: bool) -> bool:
	var navigator: bool = record["offset"] == 76139
	var first: bool = record["offset"] == 71305
	var handle := "res:17818" if navigator else "res:17790"
	var quest := 33 if navigator else 26
	var args := [[1,handle],[57,0],[14,0],[116,0]] if first else [[1,handle],[57,0]]
	if not _owns_glorb_source() or dialogue.current_quest != quest or not is_running(quest) \
			or (navigator and (dialogue.active_definition != "dlg_pottypercy_hq_33b" \
				or dialogue.owner_id != entry("res:17816").get("actor_id",0))) \
			or record["length"] != (18 if first else 16) or record["args"] != args:
		return false
	var hero: ActorState = session.registry.get_actor(session.player_id)
	var companion: ActorState = session.registry.get_actor(int(entry(handle).get("actor_id", 0)))
	if not session._native_alive(companion) or companion.native_type != (357 if navigator else 224) \
			or not session._native_alive(hero): return false
	var owner: int = companion.native_runtime["owner_ref"]
	var party: PackedInt32Array = hero.native_runtime["relations924"]
	var slot := party.find(companion.native_reference)
	if owner not in [0,hero.native_reference] or (slot >= 0) != (owner != 0) or (navigator and slot < 0): return false
	if apply:
		if slot >= 0:
			party.remove_at(slot)
			hero.native_runtime["relations924"] = party
			companion.native_runtime["owner_ref"] = 0
			companion.native_pursuit.clear()
			session.cancel_attack(companion.id)
		var flags := int(companion.native_runtime["flags500"]) & ~0x104
		if first: flags = (flags & 0x06682304) | 0x08000000
		companion.native_runtime["flags500"] = flags
		companion.native_profile["flags500"] = flags
	return true

func vernon_unnamed_trigger(record: Dictionary) -> bool:
	# 8282174 requires a nonempty trigger name before calling 80F3FA6.
	return _owns_glorb_source() and dialogue.current_quest == 34 and record["length"] == 30 \
		and record["args"] == [[12,Vector3i(3217,4462,0)],[13,Vector3i(3217,4462,0)]]



func chapter_two_vilya_goto(record: Dictionary, apply: bool) -> bool:
	if not _owns_glorb_source() or dialogue.current_quest != 26 or not is_running(26) \
			or record["length"] != 30 or record["args"] != [[1,"res:17790"],[4,"cpos:hero"]]:
		return false
	var hero: ActorState = session.registry.get_actor(session.player_id)
	var vilya: ActorState = session.registry.get_actor(int(entry("res:17790").get("actor_id", 0)))
	if not session._native_alive(vilya) or not session._native_alive(hero) or hero.support_layer != 0:
		return false
	if apply: npc_goto("res:17790", Movement.native_cell(hero.native_movement.world_position))
	return true


## 82C989A controls automatic music, not player input.
func court_audio(record: Dictionary, apply: bool) -> bool:
	var effect: Dictionary
	match int(record.get("offset", -1)):
		71323, 71863:
			var value := int(record["offset"] == 71323)
			if not _owns_glorb_source() or dialogue.current_quest != 26 \
					or record["op"] != ScriptVM.OP_MUSIC_CONTROL or record["length"] != 9 or record["args"] != [[11,value]]:
				return false
			effect = {"kind": "MusicControl", "value": value}
		1723494, 1723538:
			var value := int(record["offset"] == 1723494)
			if record["op"] != ScriptVM.OP_MUSIC_CONTROL or record["args"] != [[11, value]]:
				return false
			effect = {"kind": "MusicControl", "value": value}
		1723503:
			if record["op"] != ScriptVM.OP_SCRIPT_MUSIC or record["args"] != [[1, "ATMO_WOOD"], [11, 0]]:
				return false
			effect = {"kind": "CourtMusic", "id": 6503}
		1723523:
			if record["op"] != ScriptVM.OP_SCRIPT_JINGLE or record["args"] != [[1, "MeetValor"]]:
				return false
			effect = {"kind": "CourtJingle", "id": 6556}
		_: return false
	if apply:
		effects.append(effect)
	return true


## Every extended handler validates shape/semantic prerequisites, including
## nested quest procedures, before the VM applies any reachable record.
func begin_script_validation() -> void:
	if _fill_admission.is_empty():
		_fill_admission.append({"scratch": source_spawn_values, "environment": {}, "positions": {},
			"state": session.ambient_admission() if session != null else null,
			"actors": session.registry.count() if session != null else 0, "groups": [] as Array[Dictionary]})
	else:
		_fill_admission.append(_fill_admission[-1].duplicate(true))
	var admission: Dictionary = _fill_admission[-1]
	if source_live_births and session != null and not admission.has("births"):
		admission["births"] = session.source_birth_admission(admission["state"])
		var declarations := QuestCast.new()
		declarations.bind_runtime(session)
		declarations.positions = positions.duplicate()
		declarations.quest_origin = quest_origin
		# Only newly appended entries are configured during admission;
		# duplicate named handles refuse before touching an existing entry.
		declarations.cast = cast.duplicate()
		admission["declarations"] = declarations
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

const PACIFIED_VOICES := ["", "SERA", "GLAD", "MAGE", "DELF", "HELF", "VAMP", "VAMP", "DWARF", "DEMON"]


## 82C71FC sets one authored region's friendly standing to 100.
func pacify_region(record: Dictionary, apply: bool) -> bool:
	var args: Array = record["args"]
	if session == null or record.get("length") != 9 or args.size() != 1 \
			or args[0][0] != 11 or not args[0][1] is int or args[0][1] < 0 or args[0][1] > 255:
		return false
	if apply:
		var regions: Dictionary = session.native_source_context.get_or_add("pacified_trade_regions", {})
		regions[int(args[0][1])] = true
		# 82C71FC routes post-standing category2 to cMSS(9,53,1). It
		# addresses the local hero's voice, not the changed region's residents.
		var hero: ActorState = session.registry.get_actor(session.player_id)
		if hero != null and hero.native_type > 0 and hero.native_type < PACIFIED_VOICES.size():
			play_sound("SOUND_FX_REGIONPACIFIED01_" + PACIFIED_VOICES[hero.native_type])
	return true


func validate_script_record(record: Dictionary) -> bool:
	if int(record["op"]) in [ScriptVM.OP_PICKUP_COUNTER, ScriptVM.OP_DROP_SELECTOR]:
		return glorb_objective(record, false)
	if int(record["op"]) == ScriptVM.OP_EQUIP_NPC:
		return equip_script_npc(record, false)
	if int(record["op"]) == ScriptVM.OP_SET_LIFE_PERCENT:
		return set_life_percent(record, false)
	if int(record["op"]) == ScriptVM.OP_SET_BASE_ATTRIBUTE:
		return set_script_base_attribute(record, false)
	if int(record["op"]) == ScriptVM.OP_SETUP_QUEST:
		return setup_quest(record, false)
	if int(record["op"]) == ScriptVM.OP_GROUP_DEAD:
		return record.has("group_dead_stop")
	if int(record["op"]) == ScriptVM.OP_DEFINE_POSITION:
		return define_position(record, false)
	if int(record["op"]) in [ScriptVM.OP_ADD_POOL_POSITION, ScriptVM.OP_GET_POOL_POSITION]:
		return position_pool(record, false)
	if int(record["op"]) in [ScriptVM.OP_ADD_REGION_POOL, ScriptVM.OP_GET_REGION_POOL]:
		return region_pool(record, false)
	if int(record["op"]) == ScriptVM.OP_PACIFY_REGION:
		return pacify_region(record, false)
	if int(record["op"]) == ScriptVM.OP_MOUSEOVER:
		return script_hotspot(record, false)
	if int(record["op"]) == ScriptVM.OP_GROUP_STATE:
		return group_state(record, false)
	if record["op"] == ScriptVM.OP_SET_NPC_STATE and record["offset"] == VERNON_DECLINE_STATE:
		return vernon_decline_state(record, false)
	if record["op"] == ScriptVM.OP_SET_NPC_STATE and record["offset"] == 79428:
		return close_volcano_percy(record)
	if record["op"] == ScriptVM.OP_SET_NPC_STATE and record["offset"] == PERCY_BETRAYAL_STATE:
		return volcano_percy_state(record, false)
	if int(record["op"]) == ScriptVM.OP_SET_NPC_STATE and record.get("offset") in [471032, 471091]:
		return prepare_region19_morph(record)
	if record["op"] == ScriptVM.OP_SET_NPC_STATE and record["offset"] == 1727797:
		return prepare_court_wilbur(record, false)
	if int(record["op"]) == ScriptVM.OP_ATTACK and record.get("offset") == 471116:
		return region19_attack(record, false)
	if record["op"] == ScriptVM.OP_ATTACK and record.get("offset") in [66169,66223,66341,71898,73558]:
		return valor_throne_transfer(record, false)
	if int(record["op"]) == ScriptVM.OP_ATTACK and record["args"].size() >= 2 \
			and (record["args"][0][0] == 17 or record["args"][1][0] == 17):
		return group_script_attack(record, false)
	if record["op"] == ScriptVM.OP_TELEPORT and record["offset"] == 80801:
		return warp_fingoniel_party(record,false)
	if int(record["op"]) == ScriptVM.OP_TELEPORT and record.get("offset") == 57855:
		return teleport_ritual_hero(record, false)
	if record["op"] == ScriptVM.OP_TELEPORT and record.get("offset") == 62511:
		return teleport_mine_hero(record, false)
	if record["op"] == ScriptVM.OP_TELEPORT and record.get("offset") in [71757,72688]:
		return chapter_two_vilya_warp(record, false)
	if record["op"] == ScriptVM.OP_TELEPORT and record.get("offset") in [65151,66444,66582]:
		return teleport_chapter_return(record, false)
	if int(record["op"]) == ScriptVM.OP_TELEPORT and record.get("offset") in [30059, 30204]:
		return teleport_stargate_hero(record, false)
	if record["op"] == ScriptVM.OP_TELEPORT and record.get("offset") == 66769:
		return teleport_mine_exit(record, false)
	if record["op"] == ScriptVM.OP_TELEPORT and record.get("offset") in [70349,70372,70413,73403]:
		return teleport_chapter_two_party(record, false)
	if record["op"] == ScriptVM.OP_TELEPORT and record["offset"] == 1700648:
		return daemon_opening_warp(record,false)
	if record["op"] == ScriptVM.OP_CAST_EFFECT and record["offset"] == 1701014:
		return daemon_opening_pulse(record,false)
	if record["op"] == ScriptVM.OP_ACTOR_ANIMATION and record["offset"] == 1700990:
		return daemon_opening_animation(record,false)
	if int(record["op"]) == ScriptVM.OP_DELETE_NPC and record.get("offset") == NativeStargate.DELETE_OFFSET:
		return delete_stargate(record, false)
	if int(record["op"]) == ScriptVM.OP_RETYPE_NPC:
		return retype_region19_actor(record, false)
	if record["op"] == ScriptVM.OP_AUTOSAVE and record.get("offset") in UNDERWORLD_AUTOSAVES:
		return mine_autosave(record, false)
	if int(record["op"]) == ScriptVM.OP_CREATE_OBJECT:
		if _opening_barrier_offset(record["offset"]):
			return record["length"] == (43 if record["offset"] < 1702040 else 40) \
				and _opening_barrier(record["args"],record["offset"],false)
		if record["offset"] in [1702793,1700781]:
			return record["length"] == 53 and _birth_daemon_chest(record["args"],record["offset"],false)
		if record.get("offset") == 66664:
			return record["length"] == 22 and _mine_exit_object(record["args"], false)
		if record["offset"] in [80169,80758]:
			return record["length"] == 43 and _birth_volcano_gate(record["args"],record["offset"],false)
		if record.get("offset") in CHAPTER_PORTALS or ChapterOne.dust_index(record.get("offset", -1)) >= 0 \
				or second_dust_index(record.get("offset", -1)) >= 0:
			return record["length"] == (56 if record["offset"] in CHAPTER_PORTALS else 30) \
				and chapter_effect(record["args"], record["offset"], false)
		if record.get("offset") in [63749, 63789, 70937, 76562]:
			if record.get("offset") == 70937 and record["length"] != 43: return false
			if record.get("offset") == 76562 and record["length"] != 45: return false
			return mine_effect(record["args"], record["offset"], false)
		if record["offset"] in VERNON_AMULETS:
			var spec := vernon_amulet_binding(record["args"], record["offset"])
			if not source_live_births or spec.is_empty() or dialogue.current_quest != 34 \
					or record["length"] != 51 or not is_running(34) or session._native_items.category_of(spec[0]) != 20:
				return false
			var keeper: ActorState = session.registry.get_actor(int(entry(spec[2]).get("actor_id",0)))
			if keeper == null or keeper.id != dialogue.owner_id or not keeper.native_death_consumed \
					or keeper.native_type != spec[3] or keeper.native_runtime.get("source_offset") != spec[4]:
				return false
			var result: Dictionary = session.prepare_quest_ground_at_hero(spec[0],record["offset"],_fill_admission[-1]["births"])
			if result.has("error"):
				fill_error = result["error"]
				return false
			record["quest_ground_plan"] = result
			return true
		if record.get("offset") in SOURCE_GLYPH_OFFSETS:
			var glyph := mine_glyph_binding(record["args"], record["offset"])
			if not source_live_births or glyph.is_empty() or dialogue.current_quest != glyph["quest"] or record["length"] != 59:
				return false
			var owner: ActorState = session.registry.get_actor(int(entry(glyph["actor"]).get("actor_id", 0)))
			if owner == null or owner.id != dialogue.owner_id or not owner.native_death_consumed:
				return false
			if glyph["quest"] == 14:
				if not session._is_mine_demon_state(owner.native_type, owner.native_runtime): return false
			elif glyph["quest"] == 15:
				if owner.native_type != 94 or owner.native_runtime.get("source_offset") != 65551: return false
			elif glyph["quest"] == 25:
				if owner.native_type != 252 or owner.native_runtime.get("source_offset") != 70872: return false
			elif glyph["quest"] == 36:
				if not is_consumed_sakkara(owner,entry(glyph["actor"])["creation"],80212): return false
			elif owner.native_type != 94 or owner.native_runtime.get("source_offset") != 73454: return false
			var birth: Dictionary = _fill_admission[-1]["births"]
			var plan: Dictionary = session.prepare_mine_glyph(owner, glyph["definition"], record["offset"], birth)
			if plan.has("error"):
				fill_error = plan["error"]
				return false
			record["quest_ground_plan"] = plan
			return true
		if _is_tuktuk_barrier(record["args"]): return _tuktuk_barrier(record["args"], false)
		if record["args"].size() == 3 and record["args"][0] == [1, RITUAL_GATE]:
			if not ritual_gate(record["args"], false): return false
			if source_live_births and not session.native_source_context.get("script_ritual_barriers", {}).has(RITUAL_GATE):
				_fill_admission[-1]["births"]["next_reference"] += 1
			return true
		if record["args"].size() in [3, 4] and record["args"][0][0] == 1 and RITUAL_BARRIERS.has(str(record["args"][0][1])):
			return ritual_barrier(record["args"], false)
		if record.get("offset") == APPARITION_OFFSET:
			return prepare_apparition(record)
		if record.get("offset") == NativeStargate.CREATE_OFFSET:
			return _prepare_stargate(record)
		if record.get("offset") == REGION_CHEST_OFFSET:
			return _birth_region_chest(record["args"], false)
		if record["offset"] == COURT_RUNE_OFFSET:
			if not source_live_births or _court_wilbur() == null \
					or court_rune_binding(record["args"], record["length"]).is_empty(): return false
			var plan: Dictionary = session.prepare_quest_ground(6023,COURT_RUNE_CELL,COURT_RUNE_OFFSET,_fill_admission[-1]["births"])
			fill_error = str(plan.get("error",""))
			if not fill_error.is_empty(): return false
			record["quest_ground_plan"] = plan
			return true
		var binding := ground_quest_binding(record["args"])
		if binding.is_empty() and session != null and session.campaign.is_empty() and session.start_class == GameSession.START_CLASS:
			binding = whisky_binding(record["args"], record["offset"])
		if not binding.is_empty():
			if not source_live_births or not session or not dialogue or dialogue.table.procedure(binding["take"]).is_empty(): return false
			var cell: Vector2i = binding["point"] if binding["point"] is Vector2i else script_position(binding["point"])
			if cell == NO_CELL: return false
			var birth: Dictionary = _fill_admission[-1]["births"]
			var plan: Dictionary = session.prepare_quest_ground(binding["definition"], cell, record["offset"], birth)
			if plan.has("error"):
				fill_error = plan["error"]
				return false
			record["quest_ground_plan"] = plan
			return true
		if record.get("offset") == 513550:
			# 8288650 does not recursively call a Take procedure from itself.
			if session == null or dialogue == null or dialogue.current_quest != 2301 \
					or not session.campaign.is_empty() or session.start_class != GameSession.START_CLASS \
					or not is_self_bound_elf_item(record["args"], record["offset"]): return false
			var admission: Dictionary = _fill_admission[-1]
			if not admission.has("births"): admission["births"] = session.source_birth_admission(admission["state"])
			var plan: Dictionary = session.prepare_quest_ground_at_hero(6082, record["offset"], admission["births"])
			if plan.has("error"):
				fill_error = plan["error"]
				return false
			record["quest_ground_plan"] = plan
			return true
		if record.get("offset") == REGION22_DOOR_OFFSET:
			return _birth_region22_door(record["args"], false)
		var door := _underworld_door_trigger(record.get("offset",-1))
		if not door.is_empty():
			return record["length"] == UNDERWORLD_DOORS[door][4] and _birth_underworld_door(record["args"], record["offset"], false)
		if record.get("offset") == REGION16_DOOR_OFFSET:
			return _birth_region16_door(record["args"], false)
		if _owns_bellevue_record(record.get("offset", -1)):
			return _birth_bellevue_door(record["args"], false)
		if _owns_porto_door(record.get("offset", -1)):
			return _birth_porto_door(record["offset"], record["args"], false)
		return _birth_cage_door(record["args"], false) if owns_cage_sector_record(record.get("offset", -1)) \
			else _main_quest_item_record(record["args"]) != Vector2i.ZERO or _script_ground_rune(record["args"], false)
	if int(record["op"]) == ScriptVM.OP_OBJECT_STATE:
		if record.get("offset") in [64400,71826]: return close_chapter_portal(record, false)
		if record.get("offset") in [67456,67279,68095,73138]: return set_prutuk_door(record, false)
		if record["offset"] == 79476: return set_volcano_door(record,false)
		if record.get("offset") in [512446, 508861]:
			return set_region22_door_state(record, false)
		return set_script_object_state(record["args"], false)
	if int(record["op"]) == ScriptVM.OP_TRIGGER_STATE:
		return set_source_trigger_state(record, false)
	if int(record["op"]) in [ScriptVM.OP_SCRIPT_MUSIC, ScriptVM.OP_SCRIPT_JINGLE, ScriptVM.OP_MUSIC_CONTROL]:
		return court_audio(record, false)
	if record["op"] == ScriptVM.OP_CAST_EFFECT and is_chapter_pulse(record.get("offset", -1)):
		return chapter_pulse(record, false)
	if int(record["op"]) == ScriptVM.OP_NPC_GOTO:
		if record.get("offset", -1) == 1718575: return daemon_empty_goto(record)
		if record.get("offset", -1) == 71359: return chapter_two_vilya_goto(record, false)
		var args: Array = record["args"]
		if args == [[1, "res:17801"], [4, "cpos:res:17790"]] and session != null and session.campaign == "underworld":
			return demon_vilya_cell() != NO_CELL
		if args.size() >= 2 and args[1][0] == 4 and args[1][1] is String:
			return args.size() == 2 and args[0][0] == 1 and _position_operand(args[1]) != NO_CELL
	if int(record["op"]) == ScriptVM.OP_SET_NPC_STATE:
		var args: Array = record["args"]
		if record.get("offset") == 10554: return pirate_pawnbroker_state(record, false)
		if record.get("offset") in [63607, 63644]: return quest14_npc_state(record, false)
		if record.get("offset") == 68120: return prutuk_release_dialogue(record, false)
		if record.get("offset") in [71305,73250,76139]: return authored_companion_release(record, false)
		if record.get("offset") == 1700964:
			var novice := entry("res:17433")
			if not owns_class_opening("type_npc_vampirelady") or dialogue.current_quest != 10 \
					or record["length"] != 17 or args != [[1,"res:17433"],[55,0]] \
					or novice.get("actor_id",0) != dialogue.owner_id:
				return false
			var plan: Dictionary = session._prepare_companion_recruitment(dialogue.owner_id,679)
			if plan.is_empty(): return false
			record["follow_plan"] = plan
			return true
		if record.get("offset") == 66324:
			if not _owns_glorb_source() or dialogue.current_quest != 21 or not is_running(21) \
					or dialogue.active_definition != "dlg_valor_hq_21" or record["length"] != 17 \
					or args != [[1,"res:17790"],[75,0]] or dialogue.owner_id != entry("res:17793").get("actor_id", 0):
				return false
			var plan: Dictionary = session._prepare_companion_recruitment(int(entry("res:17790").get("actor_id", 0)), 224)
			if plan.is_empty(): return false
			record["follow_plan"] = plan
			return true
		if record.get("offset") in [67817,75997]:
			var navigator: bool = record["offset"] == 75997
			var quest := 33 if navigator else 23
			var handle := "res:17818" if navigator else "res:17807"
			var definition := "dlg_wilfotony_hq_33c" if navigator else "dlg_prutuk_hq_23"
			if not _owns_glorb_source() or dialogue.current_quest != quest or not is_running(quest) \
					or dialogue.active_definition != definition or record["length"] != 20 \
					or args != [[1,handle],[10,0],[55 if navigator else 75,0]] \
					or dialogue.owner_id != entry(handle).get("actor_id",0):
				return false
			var plan: Dictionary = session._prepare_companion_recruitment(dialogue.owner_id, 357 if navigator else 368)
			if plan.is_empty(): return false
			record["follow_plan"] = plan
			return true
		if record.get("offset") in [369047,57769]:
			var pirate: bool = record["offset"] == 57769
			var expected := [[1,"res:19598"],[99,"res:19597"],[31,40]] if pirate \
				else [[1,"res:17452"],[99,"res:17136"],[31,1000]]
			if session == null or not source_live_births or args != expected \
					or (pirate and (not _owns_glorb_source() or not is_running(32) or record["length"] != 31)):
				return false
			var birth: Dictionary = _fill_admission[-1]["births"]
			if birth.has("stable_plan"): return false
			var plan: Dictionary = session.prepare_scripted_stable(birth["placements"],
				GameSession.SCRIPT_PIRATE_STABLE if pirate else GameSession.SCRIPT_STABLE)
			if plan.is_empty(): return false
			birth["stable_plan"] = true
			record["stable_plan"] = plan
			return true
		if args.size() == 2 and args[1][0] == 55:
			var wilbur := entry("Res:18103")
			if record.get("offset") != 1724888 or args != [[1, "Res:18103"], [55, 0]] \
					or session == null or dialogue == null or not session.campaign.is_empty() \
					or session.start_class != GameSession.START_CLASS or dialogue.active_definition != "DlgWillbur43" \
					or not is_running(43) or (int(named_variable("43").get("value", 0)) & 4) == 0 \
					or wilbur.get("actor_id", 0) != dialogue.owner_id:
				return false
			var plan: Dictionary = session._prepare_companion_recruitment(int(wilbur["actor_id"]), 83)
			if plan.is_empty(): return false
			record["follow_plan"] = plan
			return true
		if args.size() == 2 and args[1][0] == 77:
			return _hero_recovery_cell(args).z >= 0
	if int(record["op"]) == ScriptVM.OP_GROUP_GOTO:
		if record["offset"] in [74525,78796,79639]: return pirate_group_transfer(record, false)
		if _group_goto_cell(record["args"]) == NO_CELL: return false
		var members: Array = session.native_source_context["groups29968"].get(record["args"][0][1], [])
		for reference: int in members:
			var actor: ActorState = session._actor_by_source_reference(reference)
			if actor != null and session._native_alive(actor) and handle_for_actor(actor.id).is_empty():
				return false
		return true
	if int(record["op"]) == ScriptVM.OP_BASE_TRIGGER:
		if record["offset"] == 78820: return vernon_unnamed_trigger(record)
		return not _base_trigger_record(record["args"], int(record.get("offset", -1))).is_empty()
	if int(record["op"]) == ScriptVM.OP_TIMER:
		var args: Array = record["args"]
		var offset: int = record.get("offset",-1)
		if offset >= ChapterOne.TIMER_OFFSET and offset < ChapterOne.TIMER_OFFSET + 116:
			var index := (offset - ChapterOne.TIMER_OFFSET) / 29
			var id := ChapterOne.FIRST_TIMER + index
			if not _owns_glorb_source() or not is_running(15) or record["length"] != 29 \
					or (offset - ChapterOne.TIMER_OFFSET) % 29 != 0 \
					or args != [[11,id],[56,ChapterOne.TIMER_DELAYS[index]],[1,"timer_hq_%d" % id]]:
				return false
		if offset >= SECOND_TIMER_OFFSET and offset < SECOND_TIMER_OFFSET + 116:
			var relative := offset - SECOND_TIMER_OFFSET
			var index := relative / 29
			if not _owns_glorb_source() or not is_running(26) or dialogue.current_quest != 26 \
					or record["length"] != 29 or relative % 29 != 0 \
					or args != [[11,2601+index],[56,ChapterOne.TIMER_DELAYS[index]],[1,"timer_hq_%d" % (2601+index)]]:
				return false
		return session != null and dialogue != null and session.native_source_context.has("corpse_environment") \
			and args.size() == 3 and args[0][0] == 11 and args[1][0] == 56 and args[2][0] == 1 \
			and args[0][1] is int and args[0][1] >= 0 and args[0][1] <= 0xfffffff \
			and args[1][1] is int and args[1][1] > 0 and args[1][1] <= 0x7fffffff \
			and args[2][1] is String and (args[2][1] as String).to_utf8_buffer().size() <= 63 \
			and not dialogue.table.procedure(args[2][1]).is_empty()
	if int(record["op"]) in [ScriptVM.OP_INC_VAR, ScriptVM.OP_DEC_VAR]:
		return validate_inc_script_var(record["args"])
	# Every authored CreateNPC reserves one body across combined Init/Enter.
	# This explicit port ceiling does not borrow capacity from future deletes/
	# cache retirement or silently omit duplicate declarations.
	if record["op"] == ScriptVM.OP_CREATE_NPC and record["offset"] == 79662:
		return rebind_volcano_percy(record, false)
	if int(record["op"]) == ScriptVM.OP_CREATE_NPC and ScriptVM.dynamic_quest_giver(record["args"]) == null:
		return false
	if int(record["op"]) == ScriptVM.OP_CREATE_NPC and session != null:
		if record["offset"] == 80212:
			var previous := entry("res:17792")
			if not _owns_glorb_source() or dialogue.current_quest != 36 or record["length"] != 68 \
					or record["args"] != [[1,"res:17792"],[2,94],[4,"pos_sakkara_hq_36"],[5,"od_sakkara_hq_36"],[31,1000],[8,0],[18,0]] \
					or script_position("pos_sakkara_hq_36") != Vector2i(4672,5988) \
					or not is_consumed_sakkara(session.registry.get_actor(int(previous.get("actor_id",0))),previous.get("creation",{}),73454):
				return false
		if record["offset"] == 73454 and (not _owns_glorb_source() or dialogue.current_quest != 26 \
				or record["length"] != 66 or record["args"] != [[1,"res:17792"],[2,94],[31,1000],
					[4,"pos_sakkara_hq_26"],[8,0],[18,0],[5,"drop_glyphe_2b"]] \
				or script_position("pos_sakkara_hq_26") != Vector2i(2540,3575)):
			return false
		for arg: Array in record["args"]:
			if arg[0] not in [4, 12, 13] or not arg[1] is String: continue
			var point: Variant = script_defined_position(arg[1])
			if point is Vector4i and point.z > 0:
				if not source_live_births:
					fill_error = "source position %s requires live birth admission for its radius sampler" % arg[1]
					return false
				record["sample_named_birth"] = true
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
			declarations._position_preview = admission["positions"]
			if not decoder._apply(record, declarations) or declarations.cast.size() != previous + 1:
				fill_error = "source birth at %d has an unqualified position or handle" % int(record["offset"])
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
		var args: Array = record["args"]
		if not validate_trigger_patch(args): return false
		# The decoder discards a truncated trailing operand. Only an exact
		# string-only record has the native zero-count interpretation.
		return args.size() != 1 or record.get("length", -1) == 6 + str(args[0][1]).to_ascii_buffer().size()
	if int(record["op"]) == ScriptVM.OP_MAKE_GROUP:
		return validate_make_group(record)
	if int(record["op"]) == ScriptVM.OP_FILL_REGION:
		# Interpreter entries35 and51 share 827A158. Admit the observed Region20 form only.
		var args: Array = record["args"]
		if not source_live_births or record.get("offset") != 487768 or record.get("length") != 93 \
				or args != [[12, Vector3i(4957, 1502, 0)], [13, Vector3i(4869, 1441, 0)], \
					[53, Vector3i(1, 1, 200)], [51, Vector2i(1, 3)], \
					[25, Vector3i(32, 20, 0)], [25, Vector3i(48, 4, 0)], [25, Vector3i(33, 5, 0)]]:
			return false
		return validate_fill_sector(args, record)
	if int(record["op"]) == ScriptVM.OP_FILL_SECTOR:
		return validate_fill_sector(record["args"], record)
	if int(record["op"]) == ScriptVM.OP_SPAWN_VALUES:
		return validate_spawn_values(record["args"])
	if int(record["op"]) == ScriptVM.OP_ATTACK and dialogue == null:
		return (script_mode & 1) == 0 and validate_positioned_attack(record)
	return dialogue.validate_record(record) if dialogue != null else int(record["op"]) not in [3, 5, 15, 18, 20, 26, 46, ScriptVM.OP_LOSE_QUEST, 55, 60, 63, 69, 86, 88, 89, 95, 104, 131, 132]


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
