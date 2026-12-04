class_name GameSession
extends RefCounted
## Authoritative bounded session owner. Source declarations create bodies here,
## never in render/camera residency. One continued raw draw owner feeds native
## construction, melee, recipient math and natural lethal production.
## References, controls, callback/reward/generation latches, source context,
## ownership and complete derived-stat caches survive composite snapshots.
## Main supplies input/world residency and renders committed state only.

const START_CLASS := "type_npc_seraphim"
## The template file START_CLASS creates from. Same placeholder posture as
## main.gd's own constant: a class-selection UI replaces both. (Types are
## NOT file order -- hero02.ptx is the type-9 template.)
const START_TEMPLATE := "hero01.ptx"
## bin/ tree for the class's script bytecode and start position.
const START_SET := 6
## Composite17/fragment8 retain actor-owned native pursuit routes and controls.
const SCHEMA := 17
const ContentProfile := preload("res://formats/mod_manifest.gd")
const SCHEMA_KEY_ITEMS := "items"
const HandMode := preload("res://world/talk_command.gd")
const Common := preload("res://formats/common.gd")
const AmbientState := preload("res://world/ambient_state.gd")
const AmbientFill := preload("res://world/fill_sector.gd")
const NativeRealization := preload("res://world/item_realization.gd")
const NativeLoot := preload("res://world/loot_roll.gd")
const NativeReward := preload("res://world/kill_reward.gd")
const NativeSourceItems := preload("res://world/source_item_metadata.gd")
const NativeSourceEvents := preload("res://world/source_event_metadata.gd")
const NativeCorpseMetadata := preload("res://world/corpse_source_metadata.gd")
const NativeCorpseEffects := preload("res://world/native_corpse_fx.gd")
const NativeObjectPopulation := preload("res://world/source_object_population.gd")
const AttackArt := preload("res://world/attack_art.gd")
const PositionedTeleport := preload("res://world/native_positioned_teleport.gd")
const PositionedMeteor := preload("res://world/native_positioned_meteor.gd")
signal meteor_fall(id: int, sample: int, gain: float, point: Vector2i)
## Native loadHero slot repair, independently equal in LGP/Gold ENG/RUS.
## Serialized default items can be deliberately absent from C7/C8.
const DEFAULT_WEAR := {Vector2i(1, 0): 4007, Vector2i(2, 2): 4054,
	Vector2i(3, 0): 3219, Vector2i(6, 0): 4028, Vector2i(8, 0): 3018}

var install := ""
var _content_identity: Dictionary = {}
var start_class := START_CLASS
var start_template := START_TEMPLATE
var campaign: String = ""
var explored_map_cells: Array[Vector2i] = []
signal item_picked_up
signal container_opened(trigger: String)
var registry: ActorRegistry
var quest_log: QuestCast
var dialogue_runtime: RefCounted
var sim: Sim
var items: ItemInstances
var player_id: int = ActorRegistry.INVALID_ID
var player_cell := Vector2.ZERO
var player_hp := 0
var player_hp_max := 0
var hero_level: int = 1
var hero_xp: int = 0
var hero_skill_points: int = 0
var hero_gold: int = 0
var hero_base_stk: int = 0
var hero_base_rephy: int = 0
var hero_base_attributes := PackedInt32Array()
var hero_attribute_points := PackedInt32Array()
var hero_skills: Array[Dictionary] = []
var error := ""
var _native_items: Sacred.Items
var _native_creatures: Sacred.Creatures
var _native_balance: Sacred.Balance
var _native_weapons: Sacred.Weapons
var _art_data: CombatArts
var _native_wpmod: Sacred.Wpmod
var _motion_models: Sacred.Models
var _hand_mode: RefCounted
var _hero_items_revision := -1
var _hero_stats_level := -1
var tick := 0
var tick_hz: int = Sim.TICK_HZ
## Music/view residency is transient; script-entry history belongs to the session.
var _sector_current := Vector2i(-1, -1)
var _sector_visited: Dictionary[Vector2i, bool] = {}
var game_active := true
var _talk: RefCounted
var _dialogue_requests: Array[Dictionary] = []
var source_commands: Array[Dictionary] = []
var ambient: RefCounted = AmbientState.new()
var _native_sectors: Sacred.Sectors
var _native_factions: Sacred.Factions
var _native_sets: Sacred.Sets
var _ambient_profiles: Dictionary = {}
var _ambient_actor_ids: Dictionary[int, bool] = {}
var _ambient_overrides_proven_empty := false
## Explicit external native runtime inputs are data-only and durable.
var native_source_context: Dictionary = {"rune_feature_enabled": true, "cell_entry_serial": 0,
	"groups29968": {}}
var native_definition_metadata: Callable
var native_event_metadata: Callable
var native_next_reference: int = 17
var native_encounter_quest: int = -1
var native_callbacks: Array[Dictionary] = []
var native_pending_events: Array[Dictionary] = []
var native_transitions: Array[Dictionary] = []
## Full source identities outlive both spatial membership and object presence.
var native_retired_actors: Array[Dictionary] = []
## Source FX requests remain durable until their real consumer acknowledges.
var native_corpse_effects: Array[Dictionary] = []
## Runtime-only real source implementation: (actor, operation, operand)->{ok:true}
## or {error:String}; never accept a dropped/no-op reached source arm.
var native_corpse_effect_handler: Callable
var native_corpse_fx_owner: RefCounted
var native_corpse_fx_state: Dictionary = {}
var _native_corpse_fx_pending := false
var native_rarity_thresholds: Array = []
var native_last_rune_ref: int = 0
var native_last_accessory_ref: int = 0
var native_currency: Array[Dictionary] = []
var native_pending_currency_ref: int = 0
var loot_dirty: bool = false
var _native_armour: Sacred.Armour
var _source_levels: Sacred.SpawnLevels
var _source_item_adapter: RefCounted
var _source_item_context_pending: Dictionary = {}
var _source_event_adapter: RefCounted
var _source_bootstrap: RefCounted
var _source_adapter_error := ""

func _talk_command() -> RefCounted:
	if not install.is_empty():
		_open_native_readers()
	if _talk == null:
		_talk = HandMode.new(_native_weapons)
	_bind_sim_hooks()
	return _talk

## The per-actor dispatch Sim needs for ANY ordered action -- defence, hostile
## targeting, pursuit and the melee swing all arrive through primary_actor_tick.
## It used to be wired only by _talk_command(), so a session that attacked
## before it talked accepted the order (request_attack returned ok) and nothing
## ever dispatched it: no swing, no defence, no retaliation. Bound from both
## entrances now.
func _bind_sim_hooks() -> void:
	if sim == null:
		return
	sim.primary_actor_tick = _before_actor_tick
	sim.actor_committed = _after_native_actor_step
	sim.destination_command = _talk_destination
	sim.destination_result = _talk_movement_result
	sim.pursuit_draw = ambient.draw
	sim.pursuit_admission = _native_navigation_admission

func enqueue_dialogue(definition: String, owner: int, handle: String) -> void:
	if handle.is_empty():
		var hero := registry.get_actor(owner)
		if owner == player_id and sim != null and sim.tick == 0 and hero != null and hero.native_type == 1 \
				and hero.native_motion != null and hero.native_motion.defer_initial_idle():
			hero.native_movement.state252 = 10
			hero.native_movement.substate254 = 2
			hero.native_runtime["secondary"] = 7
			hero.native_runtime["state336"] = 7
			hero.native_runtime["state338"] = 1
		for i in range(_dialogue_requests.size() - 1, -1, -1):
			if int(_dialogue_requests[i]["owner_id"]) == owner and str(_dialogue_requests[i]["handle"]).is_empty():
				_dialogue_requests.remove_at(i)
	_dialogue_requests.append({"definition": definition, "owner_id": owner, "handle": handle})

func take_dialogue_request() -> Dictionary:
	return {} if _dialogue_requests.is_empty() else _dialogue_requests.pop_front()

func _talk_equipment(entry: Dictionary) -> Array:
	var first := 0
	var second := 0
	for item: ItemInstances.Instance in items.all_instances():
		if item.owner_id == player_id and item.location == ItemInstances.Location.EQUIPPED:
			if item.slot == 13: first = item.definition_id
			if item.slot == 12: second = item.definition_id
	return [first, second, int(entry.get("main", 0)), int(entry.get("off", 0))]

func _bind_talk_equipment(equipment: Array) -> String:
	var talk := _talk_command()
	for type: int in equipment:
		if type == 0:
			continue
		var reason: String = talk.bind_equipment(type, _native_items.weapon_row_of(type), _native_items.category_of(type))
		if reason != "":
			return reason
	return ""

func request_talk(actor_id: int) -> Dictionary:
	var handle := quest_log.handle_for_actor(actor_id)
	var entry := quest_log.entry(handle)
	var hero := registry.get_actor(player_id)
	var actor := registry.get_actor(actor_id)
	# Report the clause that actually failed: the same guard, but a reason a
	# reader can act on instead of one sentence covering six different faults.
	if entry.is_empty():
		return {"ok": false, "error": "talk target has no quest-log entry for its handle"}
	if int(entry.get("dialogue", 0)) <= 0:
		return {"ok": false, "error": "talk target entry declares no source dialogue"}
	if actor == null or hero == null:
		return {"ok": false, "error": "talk target or hero is not a live registry actor"}
	if actor.id == hero.id:
		return {"ok": false, "error": "talk target is the hero"}
	if actor.hp <= 0 or hero.hp <= 0 \
			or (actor.flags & ActorState.FLAG_ALIVE) == 0 or (hero.flags & ActorState.FLAG_ALIVE) == 0:
		return {"ok": false, "error": "talk target or hero is not alive"}
	if actor.native_type <= 0 or actor.native_type > HandMode.MAX_TYPE \
			or hero.native_type <= 0 or hero.native_type > HandMode.MAX_TYPE:
		return {"ok": false, "error": "talk target or hero has no admissible native hand mode"}
	if not hero.native_movement.positioned or not actor.native_movement.positioned:
		return {"ok": false, "error": "talk target or hero has no native position"}
	var equipment := _talk_equipment(entry)
	var reason := _bind_talk_equipment(equipment)
	if reason != "":
		return {"ok": false, "error": reason}
	for pair in [[equipment[0], equipment[1]], [equipment[2], equipment[3]]]:
		var mode: Dictionary = _talk_command().equipped_mode(pair[0], pair[1])
		if not mode["ok"]:
			return {"ok": false, "error": mode["error"]}
	cancel_talk()
	cancel_attack(player_id)
	native_pending_currency_ref = 0
	var result: Dictionary = _talk_command().request(hero, actor, hero.native_type, actor.native_type,
		equipment[0], equipment[1], equipment[2], equipment[3])
	if result.get("outcome") == "error":
		return {"ok": false, "error": result["error"]}
	pending_pickup_id = NO_PICKUP
	_stop_talk_movement()
	_sync_talk_action()
	return {"ok": true, "queued": true}

func _stop_talk_movement() -> void:
	sim.pending_goal_actor_id = ActorRegistry.INVALID_ID
	sim.pending_goal = PathWindow.NO_GOAL
	sim.pending_goal_tick = -1
	if sim.path_window != null:
		sim.path_window.clear_goal()
	var hero := registry.get_actor(player_id)
	if hero != null:
		hero.heading = Vector2.ZERO
		hero.native_movement.local_target = Vector2(INF, INF)
		hero.native_movement.stop()

func cancel_talk() -> void:
	for i in range(_dialogue_requests.size() - 1, -1, -1):
		if not str(_dialogue_requests[i]["handle"]).is_empty():
			_dialogue_requests.remove_at(i)
	if _talk != null and _talk.pending():
		_end_talk_control(registry.get_actor(_talk.hero_id))
		_end_talk_control(registry.get_actor(_talk.target_id))
		_talk.cancel()
		_stop_talk_movement()
	_sync_talk_action()

func retire_talk_actor(actor_id: int) -> void:
	if _talk != null and _talk.pending() and actor_id in [_talk.hero_id, _talk.target_id]:
		cancel_talk()
	for i in range(_dialogue_requests.size() - 1, -1, -1):
		if int(_dialogue_requests[i]["owner_id"]) == actor_id:
			_dialogue_requests.remove_at(i)

## Sim calls this for one admitted actor immediately before its secondary.
## Initial approach admission is consumed by PathWindow in this SAME update.
func _before_talk_tick(actor_id: int) -> void:
	if _talk == null or not _talk.pending() or actor_id != _talk.hero_id:
		return
	var handle := quest_log.handle_for_actor(_talk.target_id)
	var entry := quest_log.entry(handle)
	var hero := registry.get_actor(player_id)
	var actor := registry.get_actor(_talk.target_id)
	var equipment := _talk_equipment(entry)
	var reason := _bind_talk_equipment(equipment)
	if not reason.is_empty():
		error = reason
		cancel_talk()
		return
	var result: Dictionary = _talk.tick(registry, _talk.secondary,
		not entry.is_empty() and int(entry.get("dialogue", 0)) > 0,
		equipment, hero.native_type if hero != null else -1, actor.native_type if actor != null else -1)
	match result["outcome"]:
		"open":
			_stop_talk_movement()
			_begin_talk_control(hero)
			_begin_talk_control(actor)
			var index := int(entry["dialogue"])
			enqueue_dialogue(str(dialogue_runtime.definitions[index]["name"]), actor.id, handle)
		"approach":
			if result.get("move", false):
				if sim.path_window == null or sim.walk == null or not hero.native_movement.ready() \
						or sim.focus_actor_id != hero.id:
					error = "talk approach requires the mounted ordinary focus movement/path primitive"
					cancel_talk()
					return
				_queue_move(Movement.native_cell(result["endpoint"]))
		"error":
			error = str(result["error"])
			_stop_talk_movement()
		"cancelled", "completed":
			_end_talk_control(hero)
			_end_talk_control(actor)
			_stop_talk_movement()
	_sync_talk_action()

func _begin_talk_control(actor: ActorState) -> void:
	if actor.native_motion == null or actor.native_runtime.is_empty():
		return
	var reason := actor.native_motion.enter_native_talk(actor.native_type,
		float(actor.native_runtime["multiplier713"]))
	if not reason.is_empty():
		error = reason
		return
	actor.native_runtime["secondary"] = 7
	actor.native_runtime["state336"] = 7
	actor.native_runtime["state338"] = 1

func _end_talk_control(actor: ActorState) -> void:
	if actor == null or int(actor.native_runtime.get("secondary", 0)) != 7:
		return
	actor.native_runtime["secondary"] = 0
	actor.native_runtime["state336"] = 0
	actor.native_runtime["state338"] = 1
	if actor.native_motion != null:
		var reason := actor.native_motion.enter_native_idle()
		if not reason.is_empty():
			error = reason

func _talk_destination(actor_id: int) -> Dictionary:
	if _talk == null or not _talk.pending() or actor_id != _talk.hero_id:
		return {}
	var command: Dictionary = _talk.destination()
	if command.is_empty():
		return command
	var actor := registry.get_actor(_talk.target_id)
	if actor == null or not actor.native_movement.positioned:
		return {}
	command["live_endpoint"] = actor.native_movement.world_position
	return command

func _talk_movement_result(actor_id: int, state: String) -> void:
	var actor := registry.get_actor(actor_id)
	if actor != null and actor.native_pursuit.live_reference != 0:
		error = state
		return
	if _talk != null and _talk.pending() and actor_id == _talk.hero_id:
		_talk.movement_result(state)

func _sync_talk_action() -> void:
	var hero := registry.get_actor(player_id)
	if hero == null:
		return
	if _talk != null and _talk.pending():
		# Existing Movement fields consume actor action metadata; Talk alone
		# decides these transitions, just as the source task owner does.
		hero.native_movement.state252 = 10
		hero.native_movement.substate254 = _talk.primary
	elif hero.native_movement.state252 == 10:
		hero.native_movement.state252 = 0
		hero.native_movement.substate254 = 0

func _after_talk_tick() -> void:
	if _talk == null or not _talk.pending() or _talk.primary != 2:
		return
	var queued := false
	for request: Dictionary in _dialogue_requests:
		if int(request["owner_id"]) == _talk.target_id and not str(request["handle"]).is_empty():
			queued = true
			break
	var active: bool = dialogue_runtime != null and dialogue_runtime.owner_id == _talk.target_id \
		and not dialogue_runtime.active_definition.is_empty()
	_talk.dialogue_tick(queued, active)
	if _talk.secondary in ["talk_completed", "failed"]:
		_end_talk_control(registry.get_actor(_talk.hero_id))
		_end_talk_control(registry.get_actor(_talk.target_id))

## Composite restore validates FIFO/presentation ownership before replacing
## any live owner. Called after the Talk shape validator has admitted state.
func validate_talk_lifetime(state: Dictionary, requests: Array, dialogue: Variant) -> String:
	if int(state["primary"]) != 2 or str(state["secondary"]) not in ["talk_queued", "talking"]:
		return ""
	var target := int(state["target_id"])
	var presentation: Variant = dialogue.get("presentation") if dialogue is Dictionary else null
	var active: bool = presentation is Dictionary and not presentation.is_empty() \
		and presentation.get("owner_id") == target and not str(presentation.get("handle", "")).is_empty()
	if active:
		return ""
	if str(state["secondary"]) == "talk_queued":
		for request: Variant in requests:
			if request is Dictionary and request.get("owner_id") == target \
					and not str(request.get("handle", "")).is_empty():
				return ""
	return "saved secondary talk has no matching FIFO/presentation owner"

## One actor's tasks retain FIFO order independently of other actors.
func _after_source_tick() -> void:
	var visited := {}
	var i := 0
	while i < quest_log.source_commands.size():
		var command: Dictionary = quest_log.source_commands[i]
		var handle := str(command["handle"])
		if visited.has(handle.to_lower()):
			i += 1
			continue
		visited[handle.to_lower()] = true
		var entry := quest_log.entry(handle)
		var actor := registry.get_actor(int(entry.get("actor_id", 0)))
		if actor == null:
			i += 1
			continue # Production binding may arrive after the script command.
		if actor.native_runtime.has("confusion"):
			i += 1
			continue
		var complete := false
		match int(command["kind"]):
			1:
				if actor.native_movement.state252 in [4, 8]:
					i += 1
					continue # Native combat/mounted action exclusion; no task bypass.
				if sim.walk == null or not actor.native_movement.ready():
					error = "source Goto requires its mounted ordinary movement primitive"
					i += 1
					continue
				if int(command["layer"]) == -1:
					command["layer"] = actor.support_layer
				var current := actor.native_movement.world_position if actor.native_movement.positioned else Movement.cell_to_world(actor.cell)
				var target := Movement.cell_center(command["cell"])
				var active := actor.heading != Vector2.ZERO and actor.native_movement.local_target.is_finite()
				if not active and absi(current.x - target.x) <= 40 and absi(current.y - target.y) <= 40 \
						and actor.support_layer == int(command["layer"]):
					complete = true
				else:
					command["started"] = true
					entry["cell"] = command["cell"]
					entry["goto_set"] = true
					if not active:
						if int(command["attempts"]) == 0:
							command["origin"] = [current.x, current.y, actor.support_layer]
						quest_log._apply_goto(entry, 2 if int(command["attempts"]) == 0 else 1)
						command["attempts"] = int(command["attempts"]) + 1
						if int(command["attempts"]) > 5:
							if command["origin"] == [current.x, current.y, actor.support_layer]:
								complete = true # Native FIFO retires a stationary retry, not a successful walk.
							else:
								command["attempts"] = 0
			2:
				var target := registry.get_actor(int(quest_log.entry(command["target"]).get("actor_id", 0)))
				complete = not _native_alive(target) or (target.native_movement.state252 == 0 \
					and int(target.native_runtime.get("state336", 0)) == 0 \
					and not quest_log.source_commands.any(func(task: Dictionary) -> bool:
						return task["kind"] == 3 and task["started"] and task["handle"] == command["target"]))
			3:
				if not _native_alive(actor):
					complete = true
				elif actor.native_motion == null or actor.native_motion.descriptor(command["motion"]).is_empty():
					error = "source animation lost its authored clip"
				elif not command["started"]:
					command["started"] = actor.native_motion.start_script_animation(command["motion"])
				else:
					complete = actor.native_motion.script_animation_finished(command["motion"])
					if complete and actor.native_motion.active == command["motion"]:
						error = actor.native_motion.enter_native_idle()
			9:
				if sim.interior == null:
					error = "queued source teleport requires mounted authored support"
					i += 1
					continue
				var support: int = sim.interior.initial_support_ref(command["cell"], actor.native_type, command["layer"])
				if not sim.interior.support_is_valid(support, command["layer"]):
					error = "queued source teleport has unresolved authored support"
					i += 1
					continue
				actor.cell = Movement.world_to_cell(Movement.cell_center(command["cell"]))
				actor.support_ref = support
				actor.support_layer = command["layer"]
				actor.heading = Vector2.ZERO
				actor.native_movement.local_target = Vector2(INF, INF)
				actor.native_movement.stop()
				actor.native_movement.bind_position(actor.cell, actor.facing)
				_stamp_native_cell(actor)
				actor.movement_phase = 0
				actor.direct_movement = false
				complete = true
			5:
				quest_log.script_mode &= ~3
				quest_log.effects.append({"kind": "ActorTaskMode", "event": 19, "subtype": 3, "value": 0})
				complete = true
		if complete:
			quest_log.source_commands.remove_at(i)
		else:
			i += 1


## Preflight and execution use the same immutable source context builder.
## No clock/RNG/cache/actor mutation is permitted while validating the hook.
func _ambient_class_of(type: int) -> int:
	var row := _native_items.creature_row_of(type)
	var definition := _native_creatures.id_at_row(row)
	return _native_creatures.class_of(definition) if row > 0 and definition == type else -1

func _ambient_context(args: Array, sector: Vector2i, scratch: Vector3i = Vector3i.ZERO, environment_shadow: Dictionary = {}, state: RefCounted = null) -> Dictionary:
	if state == null:
		state = ambient
	var shape_error := AmbientFill.validate(args)
	if shape_error != "":
		return {"error": shape_error}
	if sim == null or sim.interior == null or sim.interior.triggers == null:
		return {"error": "FillSector requires mounted World/Interior/raw trigger admission"}
	if state.hero_set_counts.size() != 100:
		return {"error": "FillSector requires the derived owned equipment-set cache"}
	if sim.interior._world == null or sim.interior._items == null or sim.interior._creatures == null:
		return {"error": "FillSector admission requires its owned world/type/creature readers"}
	_open_native_readers()
	var hero := registry.get_actor(player_id)
	if hero == null or not _native_factions.found:
		return {"error": "FillSector requires live hero and owned class relation table"}
	var rectangle: Rect2i = AmbientFill.bounds(args, sector)
	if rectangle.size == Vector2i.ZERO:
		return {"error": "FillSector raw rectangle is unavailable"}
	var origin: Vector2i = AmbientFill.source_origin(args, sector)
	var cache_sector := Vector2i(origin.x >> 6, origin.y >> 6)
	var metadata: Dictionary = _native_sectors.ambient_metadata(cache_sector)
	if metadata.is_empty():
		return {"error": "FillSector source sector metadata is unavailable"}
	var dungeon_map := {}
	var cap_map := {}
	var difficulty_index := Sacred.Balance.difficulty_index(ambient.difficulty)
	var level_cap := _native_balance.i32(2448 + difficulty_index * 4, -2147483649)
	if level_cap == -2147483649:
		return {"error": "FillSector final birth requires its owned LevelKap"}
	var end := rectangle.end - Vector2i.ONE
	for y in range(rectangle.position.y >> 6, (end.y >> 6) + 1):
		for x in range(rectangle.position.x >> 6, (end.x >> 6) + 1):
			var coordinates := Vector2i(x, y)
			var descriptor: Dictionary = _native_sectors.ambient_metadata(coordinates)
			if descriptor.is_empty():
				return {"error": "FillSector birth-sector descriptor is unavailable"}
			dungeon_map[coordinates] = bool(descriptor["dungeon_birth"])
			var values := _ambient_environment_values(coordinates, descriptor, environment_shadow, state)
			cap_map[coordinates] = ((level_cap & 0xffffffff) + values.z) & 0xffffffff
	var ordinary: Array[int] = []
	var equipment_none: Array[int] = []
	for type: int in AmbientFill.population_types(args):
		var source_class := _ambient_class_of(type)
		if source_class < 0:
			continue
		# Membership zero changes hostile non-animal classes to native NPC3.
		var creator_class := source_class
		if creator_class != 6 and _native_factions.hostile(ambient.hero_source_class, creator_class):
			creator_class = 3
		if not _native_factions.hostile(creator_class, ambient.hero_source_class):
			ordinary.append(type)
		var model := _motion_models.index_of(_native_items.name_of(type))
		var none := model >= 0
		for motion: int in [139, 114, 84, 89, 119, 94, 104]:
			none = none and _motion_models.native_motion_absent(model, motion)
		if none:
			equipment_none.append(type)
	var region: int = metadata["region_id"]
	var cache: Dictionary = state.sectors.get(cache_sector, {})
	var environment_values := _ambient_environment_values(cache_sector, metadata, environment_shadow, state)
	return {"sector": sector, "cache_sector": cache_sector, "hero_level": hero_level,
		"difficulty": state.difficulty, "detail_level": state.detail_level,
		"cache_present": bool(metadata["present"]),
		"stats_duration_ms": state.stats_duration_ms,
		"hero_source_byte": int(state.hero_set_counts[28]),
		"clock_ms": state.clock_ms, "region_id": region,
		"region_present": bool(metadata["region_present"]), "region_dungeon": bool(metadata["region_dungeon"]),
		"region_timestamp_ms": int(cache.get("environment_timestamp_ms", metadata["initial_timer_ms"])),
		"last_region": state.last_region, "sector_timestamp_ms": int(cache.get("timestamp_ms", 0)),
		"enter_mode": true, "weapon_pool_empty": true, "source_overrides_empty": _ambient_overrides_proven_empty,
		"count_percent_override": scratch.x, "level_override_low": scratch.y, "level_override_high": scratch.z,
		"environment_values": environment_values,
		"ordinary_types": ordinary, "equipment_none_types": equipment_none,
		"dungeon_birth_by_sector": dungeon_map, "level_cap_by_sector": cap_map,
		"dynamic_refs_above_16": true}

func validate_ambient(args: Array, sector: Vector2i, scratch: Vector3i = Vector3i.ZERO, environment_shadow: Dictionary = {}) -> String:
	var context := _ambient_context(args, sector, scratch, environment_shadow)
	if context.has("error"):
		return str(context["error"])
	var reason := AmbientFill.validate_context(args, context, _native_balance, _ambient_class_of)
	if reason != "":
		return reason
	for type: int in AmbientFill.population_types(args):
		var profile := _ambient_profile(type, 0)
		if profile.has("error"):
			return str(profile["error"])
	return ""

func _ambient_environment_values(sector: Vector2i, metadata: Dictionary, shadow: Dictionary = {}, state: RefCounted = null) -> Vector3i:
	if state == null:
		state = ambient
	if shadow.has(sector):
		var values: Vector3i = shadow[sector]
		return Vector3i(values.x & 0xffff, values.y & 0xffff, values.z & 0xffff)
	var cache: Dictionary = state.sectors.get(sector, {})
	return Vector3i(int(cache.get("spawn_count_percent", metadata["spawn_count_percent"])),
		int(cache.get("spawn_level_low", metadata["spawn_level_low"])),
		int(cache.get("spawn_level_high", metadata["spawn_level_high"])))

func set_spawn_values(sector: Vector2i, values: Vector3i) -> bool:
	_open_native_readers()
	var metadata := _native_sectors.ambient_metadata(sector)
	if metadata.is_empty():
		return false
	if metadata["present"]:
		var cache: Dictionary = ambient.sector_state(sector, int(metadata["region_id"]),
			int(metadata["initial_timer_ms"]), _ambient_environment_values(sector, metadata))
		cache["spawn_count_percent"] = values.x & 0xffff
		cache["spawn_level_low"] = values.y & 0xffff
		cache["spawn_level_high"] = values.z & 0xffff
	return true

func _initialize_ambient(hero: Sacred.Hero, difficulty: int) -> String:
	if difficulty < 0 or difficulty > 4 or hero.native_class < 0 or hero.native_class > 15:
		return "ambient source difficulty/hero class is invalid"
	var detail := -1
	var settings := FileAccess.get_file_as_string(Sacred.Pak.resolve(install.path_join("settings.cfg")))
	for line: String in settings.split("\n"):
		var pair := line.split(":", true, 1)
		if pair.size() == 2 and pair[0].strip_edges().to_upper() == "DETAILLEVEL":
			var text := pair[1].strip_edges()
			if not text.is_valid_int():
				return "owned DETAILLEVEL setting is not an integer"
			detail = clampi(text.to_int(), 0, 2)
	if detail < 0:
		return "ambient source requires the owned DETAILLEVEL setting"
	var startup := Sacred.Startcode.new(install.path_join("bin/addon" if campaign == "underworld" else "bin").path_join(hero.class_dir()))
	if not startup.framed_complete or int(startup.opcode_counts.get(96, 0)) != 0:
		return "ambient source requires complete bootstrap framing without unsupported ReplaceSpawn96"
	_ambient_overrides_proven_empty = true
	_source_bootstrap = startup
	var counts := PackedByteArray()
	counts.resize(100)
	var unix_ms := int(Time.get_unix_time_from_system() * 1000.0)
	# The LGP platform clock uses this epoch, or first-observation minus1
	# when the system clock predates it. Persist the supplied port clock.
	var clock := (unix_ms - mini(1219300000000, unix_ms - 1)) & 0xffffffff
	ambient.initialize({"rng_state": int(randi() % (AmbientState.RNG_MODULUS - 1)) + 1,
		"last_region": 0xffffffff, "clock_ms": clock,
		"stats_duration_ms": hero.source_duration_ms, "difficulty": difficulty,
		"detail_level": detail, "hero_set_counts": Array(counts), "last_tick": 0,
		"hero_source_class": hero.native_class, "hero_personal_flags": hero.personal_flags})
	return ""

## CalcResults set cache: only owned equipment and admitted sockets count.
## Inventory copies and visual START_SET garments are not equipment owners.
func _derive_set_counts(container: ItemInstances, owner: int, native_flags: int) -> Dictionary:
	if _native_sets == null or not _native_sets.found:
		return {"error": "derived set cache requires the owned Sets reader"}
	if (native_flags & 2) != 0:
		return {"error": "derived set cache linked-playable slot-1 branch is unsupported"}
	var definitions: Array[int] = []
	var live := container.all_instances()
	for slot in 19:
		for item: ItemInstances.Instance in live:
			if item.owner_id != owner or item.location != ItemInstances.Location.EQUIPPED or item.slot != slot:
				continue
			if (item.definition_id - 1) >= 0 and (item.definition_id - 1) <= 0x7e5e \
					and (_native_items.draw_flags(item.definition_id) & 0x02000000) != 0:
				continue
			if item.native_inline.size() != 130:
				return {"error": "equipped set cache has an unknown native inline payload"}
			for index in range(-1, item.native_modifiers.size()):
				var payload: PackedByteArray = item.native_inline if index < 0 else item.native_modifiers[index]
				if payload.size() != 130:
					return {"error": "equipped set cache has a malformed socket payload"}
				if index >= 0 and (index > 7 or item.native_inline[12 + index] not in [1, 2, 3, 4]):
					continue
				var candidate := payload.decode_u32(0)
				if definitions.size() > 99 or _native_sets.set_of_item(candidate) <= 0 \
						or index < 0 and item.definition_id != candidate and candidate > 999:
					continue
				var identity := candidate if candidate > 999 else item.definition_id
				if not definitions.has(identity):
					definitions.append(identity)
	var counts := PackedByteArray()
	counts.resize(100)
	for definition: int in definitions:
		var index := _native_sets.set_of_item(definition)
		if index > 0 and index < counts.size():
			counts[index] = (int(counts[index]) + 1) & 0xff
	return {"counts": counts}

func _ambient_profile(type: int, level: int, difficulty: int = -1) -> Dictionary:
	var selected: int = ambient.difficulty if difficulty < 0 else difficulty
	var key := Vector3i(type, level, selected)
	if _ambient_profiles.has(key):
		return _ambient_profiles[key]
	var profile := ActorStats.ambient_profile(_native_creatures, type, level, _native_balance, selected)
	if profile.has("error"):
		return profile
	var curve := Vector3(_native_balance.f32(500), _native_balance.f32(504), _native_balance.f32(508))
	var percentages := ActorStats.movement_percentages(type, profile["attributes"],
		profile["skills"], level, [], curve)
	if percentages.has("error"):
		return percentages
	profile["movement"] = int(percentages["movement"])
	var probe := ActorState.new()
	var reason := _configure_native_actor(probe, type, int(profile["movement"]), 1, 0, 0)
	if reason != "":
		return {"error": reason}
	_ambient_profiles[key] = profile
	return profile

## Stage source draws and resolved bodies once for the whole hook's admission.
## Only the small ambient/cache state is shadowed; live ActorStates stay owned.
func prepare_ambient(args: Array, sector: Vector2i, scratch: Vector3i,
		environment: Dictionary, staged: RefCounted) -> Dictionary:
	var context := _ambient_context(args, sector, scratch, environment, staged)
	if context.has("error"):
		return {"ok": false, "error": context["error"]}
	var result := AmbientFill.plan(args, context, _native_balance, _ambient_class_of,
		sim.interior.ambient_admit, staged.draw)
	if not result["ok"]:
		return result
	var prepared: Array[ActorState] = []
	for birth: Dictionary in result["births"]:
		var type := int(birth["type"])
		var profile := _ambient_profile(type, int(birth["level"]))
		if profile.has("error"):
			return {"ok": false, "error": profile["error"], "placed": []}
		var actor := ActorState.new()
		actor.native_type = type
		actor.cell = Movement.world_to_cell(birth["world_position"])
		actor.facing = Vector2.from_angle(deg_to_rad(float(birth["facing_degrees"])))
		actor.hp = int(profile["hp_max"])
		actor.hp_max = actor.hp
		actor.support_layer = 0
		actor.support_ref = sim.interior.initial_support_ref(birth["cell"], type, 0)
		if not sim.interior.support_is_valid(actor.support_ref, actor.support_layer):
			return {"ok": false, "error": "ambient birth has unresolved authored support", "placed": []}
		var reason := _configure_native_actor(actor, type, int(profile["movement"]), 1, 0, 0)
		if reason != "":
			return {"ok": false, "error": reason, "placed": []}
		prepared.append(actor)
	result["prepared"] = prepared
	result["rng_state"] = staged.rng_state
	return result


func fill_ambient(args: Array, sector: Vector2i, scratch: Vector3i = Vector3i.ZERO,
		admitted: Dictionary = {}) -> Dictionary:
	var staged: RefCounted = ambient.copy()
	var result: Dictionary = admitted if not admitted.is_empty() else prepare_ambient(args, sector, scratch, {}, staged)
	if not result["ok"]:
		return {"ok": false, "error": result["error"], "placed": []}
	staged.rng_state = int(result["rng_state"])
	var prepared: Array[ActorState] = result["prepared"]
	var retired: Array[int] = []
	for id: int in staged.commit_context(result["context"]):
		if not ambient_actor_active(id):
			retired.append(id)
	if registry.count() - retired.size() + prepared.size() > ActorRegistry.MAX_ACTORS:
		return {"ok": false, "error": "ambient birth exceeds authoritative actor capacity", "placed": []}
	for id: int in retired:
		registry.despawn(id)
	for index in range(staged.actors.size() - 1, -1, -1):
		if registry.get_actor(int(staged.actors[index]["actor_id"])) == null:
			staged.actors.remove_at(index)
	var placed: Array[Dictionary] = []
	for index in prepared.size():
		var body := prepared[index]
		var birth: Dictionary = result["births"][index]
		var id := registry.spawn(body.native_type, body.cell, body.hp, body.hp_max)
		var actor := registry.get_actor(id)
		actor.native_type = body.native_type
		actor.native_flags = body.native_flags
		actor.native_movement = body.native_movement
		actor.native_motion = body.native_motion
		actor.facing = body.facing
		actor.support_ref = body.support_ref
		actor.support_layer = body.support_layer
		actor.native_reference = _allocate_native_reference()
		actor.native_runtime = _constructor_runtime(actor.native_reference, actor.native_type,
			_ambient_class_of(actor.native_type), actor.native_flags,
			AmbientFill.birth_flags(actor.native_type, _native_creatures.flags_of(actor.native_type)), 0x20)
		actor.native_runtime["origin"] = "ambient"
		actor.native_runtime["level"] = int(birth["level"])
		actor.native_runtime["hp_cache"] = actor.hp
		actor.native_profile = _ambient_profile(actor.native_type, int(birth["level"])).duplicate(true)
		actor.native_profile_revision = items.equipment_revision(id)
		actor.native_profile_level = int(birth["level"])
		_stamp_native_cell(actor, true)
		staged.actors.append({"actor_id": id, "type": actor.native_type,
			"level": int(birth["level"]), "facing_degrees": int(birth["facing_degrees"]),
			"membership": int(birth["membership"]), "alert": int(birth["alert"]),
			"source_flags": int(birth["source_flags"]), "source_class": _ambient_class_of(actor.native_type),
			"script_word": 0x8000,
			"flags500": AmbientFill.birth_flags(actor.native_type, _native_creatures.flags_of(actor.native_type)),
			"personal_flags512": 0x20,
			"state252": 0, "state336": 0, "life1232": actor.hp})
		placed.append(_ambient_placement(actor))
	ambient.commit(staged)
	_rebuild_ambient_actor_ids()
	return {"ok": true, "error": "", "placed": placed}

func _ambient_placement(actor: ActorState) -> Dictionary:
	return {"actor_id": actor.id, "creature": actor.native_type,
		"cell": Movement.native_cell(actor.native_movement.world_position),
		"spawn_world": actor.native_movement.world_position, "layer": actor.support_layer,
		"handle": "ambient:%d" % actor.id, "name": "", "task": "", "art": "",
		"goto_set": false, "compass": false, "main": 0, "off": 0, "dialogue": 0, "deleted": false}

func ambient_actor_active(actor_id: int) -> bool:
	if _ambient_actor_ids.has(actor_id):
		var actor := registry.get_actor(actor_id)
		return actor != null and (actor.flags & ActorState.FLAG_ALIVE) != 0
	return true

func _rebuild_ambient_actor_ids() -> void:
	_ambient_actor_ids.clear()
	for source: Dictionary in ambient.actors:
		_ambient_actor_ids[int(source["actor_id"])] = true

func ambient_placed() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for source: Dictionary in ambient.actors:
		var actor := registry.get_actor(int(source["actor_id"]))
		if actor != null and ambient_actor_active(actor.id):
			out.append(_ambient_placement(actor))
	return out

## Enter restores the retained source snapshot only after the two Fill rolls;
## same-region T suppression keeps V intact, while reroll clearing destroys it.
func _restore_ambient_sector(sector: Vector2i) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var cache: Dictionary = ambient.sectors.get(sector, {})
	if cache.is_empty() or cache["retained"].is_empty() or cache["retained"].size() >= 5000:
		return out
	for id: int in cache["retained"]:
		var actor := registry.get_actor(id)
		if actor != null:
			actor.flags |= ActorState.FLAG_ALIVE
			out.append(_ambient_placement(actor))
	return out

func _exit_ambient_sector(sector: Vector2i, staged: RefCounted = null) -> void:
	var state: RefCounted = ambient if staged == null else staged
	if sector == Vector2i(-1, -1):
		return
	var metadata := _native_sectors.ambient_metadata(sector)
	if metadata.is_empty():
		return
	var cache: Dictionary = state.sector_state(sector, int(metadata["region_id"]), int(metadata["initial_timer_ms"]),
		_ambient_environment_values(sector, metadata, {}, state))
	cache["retained"].clear()
	for index in range(state.actors.size() - 1, -1, -1):
		var source: Dictionary = state.actors[index]
		var actor := registry.get_actor(int(source["actor_id"]))
		if actor == null:
			state.actors.remove_at(index)
			continue
		if actor.sector_key() != sector.y * 100 + sector.x:
			continue
		source["life1232"] = actor.hp
		source["state252"] = actor.native_movement.state252
		# Source slots1/2 are maximum/current life, not equipment refs.
		var eligible := (int(source["script_word"]) & 0x8000) != 0 and actor.hp > 1 \
			and (actor.hp_max == 0 or _ambient_class_of(actor.native_type) != 5) \
			and int(source["state252"]) != 9 and int(source["state336"]) != 6 \
			and (actor.native_flags & 6) == 0
		if eligible:
			# A restored active body can wander while still named by its old
			# V. Its next Exit transfers that one identity's cache ownership;
			# it does not expire any timestamp or unrelated retained body.
			for other_sector: Vector2i in state.sectors:
				if other_sector != sector:
					state.sectors[other_sector]["retained"].erase(actor.id)
			cache["retained"].push_front(actor.id)
			cache["timestamp_ms"] = state.clock_ms
			if staged == null:
				actor.flags &= ~ActorState.FLAG_ALIVE
		else:
			if staged == null:
				registry.despawn(actor.id)
			state.actors.remove_at(index)
	if staged == null:
		_rebuild_ambient_actor_ids()


## 80DB27C: initialize the newly resident slots first, then interleave
## new-window Enter and old-window Exit in native slot order.
func enter_sector(sector: Vector2i, vec: Sacred.Vectoren, code: PackedByteArray,
		world: Sacred.World = null) -> Dictionary:
	if sector.x < 0 or sector.y < 0 or sector.x >= 100 or sector.y >= 100:
		return {"ok": false, "error": "sector coordinate is outside the world grid"}
	if vec == null or not vec.found:
		return {"ok": false, "error": "selected-class sector procedures are unavailable"}
	var previous := _resident_sectors(_sector_current, world)
	var current := _resident_sectors(sector, world)
	for i in previous.size():
		if not _sector_visited.has(previous[i]):
			previous[i] = Vector2i(-1, -1)
	if sector == _sector_current and previous == current:
		return {"ok": true, "entered": false, "ran": false, "placed": []}
	var first := not _sector_visited.has(sector)
	var phases: Array[Dictionary] = []
	for coordinate: Vector2i in current:
		if coordinate.x >= 0 and not _sector_visited.has(coordinate):
			phases.append({"sector": coordinate, "name": "Init"})
	for i in current.size():
		if current[i].x >= 0 and not previous.has(current[i]):
			phases.append({"sector": current[i], "name": "Enter"})
		if previous[i].x >= 0 and not current.has(previous[i]):
			phases.append({"sector": previous[i], "name": "Exit"})
	var cast := quest_log
	var first_creation := cast.cast.size()
	var previous_sector := cast.source_sector
	var previous_birth_mode := cast.source_live_births
	var previous_spawn_values := cast.source_spawn_values
	cast.source_live_births = true
	cast.ambient_placed.clear()
	cast.fill_error = ""
	var vm := ScriptVM.new()
	var result := _run_sector_phases(phases, vec, code, cast, vm)
	cast.source_sector = previous_sector
	cast.source_live_births = previous_birth_mode
	cast.source_spawn_values = previous_spawn_values
	if not result["ok"]:
		cast.ambient_placed.clear()
		return result
	_sector_current = sector
	for coordinate: Vector2i in current:
		if coordinate.x >= 0:
			_sector_visited[coordinate] = true
	var placed := cast.placed(first_creation)
	cast.ambient_placed.clear()
	return {"ok": true, "entered": true, "ran": result["ran"], "first": first, "placed": placed}


const RESIDENT_OFFSETS := [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1),
	Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1), Vector2i(-1, 1),
	Vector2i(-1, 0), Vector2i.ZERO]


static func _resident_sectors(center: Vector2i, world: Sacred.World) -> Array[Vector2i]:
	if world == null:
		return [center]
	var slots: Array[Vector2i] = []
	for offset: Vector2i in RESIDENT_OFFSETS:
		var at := center + offset
		slots.append(at if center.x >= 0 and at.x >= 0 and at.y >= 0 and at.x < 100 and at.y < 100 \
			and world.has_sector(at.x, at.y) else Vector2i(-1, -1))
	return slots


func _run_sector_phases(phases: Array[Dictionary], vec: Sacred.Vectoren, code: PackedByteArray,
		cast: QuestCast, vm: ScriptVM) -> Dictionary:
	cast.begin_script_validation()
	var ran := false
	for phase: Dictionary in phases:
		var coordinate: Vector2i = phase["sector"]
		var name: String = phase["name"]
		cast.source_sector = coordinate
		cast._fill_admission[-1]["scratch"] = Vector3i.ZERO
		var proc := vec.procedure(Sacred.SectorScheduler.proc_name(coordinate.x, coordinate.y, name))
		var records: Array = []
		var admitted := true
		if not proc.is_empty():
			var plan := vm.prepare(code, int(proc["offset"]), int(proc["length"]), cast,
				Sacred.SectorScheduler.SKIP_OPS)
			admitted = plan["ok"]
			records = plan["records"]
			ran = true
		if name == "Exit" and admitted:
			for record: Dictionary in records:
				if int(record["op"]) != ScriptVM.OP_NOP and not Sacred.SectorScheduler.SKIP_OPS.has(int(record["op"])):
					vm.refused_op = int(record["op"])
					admitted = false
					break
			if admitted:
				_exit_ambient_sector(coordinate, cast._fill_admission[-1]["state"])
		if not admitted:
			cast.end_script_validation()
			return {"ok": false, "error": "source sector %s %s refused opcode %d: %s" \
				% [coordinate, name, vm.refused_op, cast.fill_error]}
		phase["records"] = records
	cast.end_script_validation()
	var hero_error := refresh_hero_movement()
	if hero_error != "":
		return {"ok": false, "error": hero_error}
	for phase: Dictionary in phases:
		var coordinate: Vector2i = phase["sector"]
		cast.source_sector = coordinate
		cast.source_spawn_values = Vector3i.ZERO
		if not vm.run_prepared(phase["records"], cast):
			return {"ok": false, "error": "source sector %s %s failed opcode %d: %s" \
				% [coordinate, phase["name"], vm.refused_op, cast.fill_error]}
		if phase["name"] == "Exit":
			_exit_ambient_sector(coordinate)
			_set_authored_sector_listeners(coordinate, false)
			_retire_anonymous_enter_actors(coordinate, vec, cast)
		elif phase["name"] == "Enter":
			_set_authored_sector_listeners(coordinate, true)
			cast.ambient_placed.append_array(_restore_ambient_sector(coordinate))
	return {"ok": true, "ran": ran}


## Retail Exit removes sector-owned births. Limit this to repeatable anonymous
## Enter actors, leaving named, grouped, and quest-owned lifetimes alone.
func _retire_anonymous_enter_actors(sector: Vector2i, vec: Sacred.Vectoren, cast: QuestCast) -> void:
	var proc := vec.procedure(Sacred.SectorScheduler.proc_name(sector.x, sector.y, "Enter"))
	if proc.is_empty(): return
	var first := int(proc["offset"])
	var end := first + int(proc["length"])
	var sector_key := sector.y * 100 + sector.x
	var retiring: Array[int] = []
	for id: int in registry.ids():
		var actor := registry.get_actor(id)
		if not _native_alive(actor) or actor.sector_key() != sector_key or actor.native_movement.linked_ref != 0:
			continue
		var runtime := actor.native_runtime
		var handle := str(runtime.get("handle", ""))
		var offset := int(runtime.get("source_offset", -1))
		if runtime.get("origin") != "authored" or not handle.begins_with("NON_UNIQUE") \
				or runtime.get("group", 0) != 0 or offset < first or offset >= end:
			continue
		var declaration: Dictionary = cast.entry(handle)["creation"]
		if declaration["death_callback"] != "" or declaration["tags"].any(func(tag: Array) -> bool: return tag[0] == 21):
			continue
		retiring.append(id)
	for id in retiring:
		var actor := registry.get_actor(id)
		_clear_retired_actor_references(actor)
		for item: ItemInstances.Instance in items.all_instances():
			if item.owner_id == id and item.location in [ItemInstances.Location.INVENTORY, ItemInstances.Location.EQUIPPED]:
				items.despawn(item.instance_id)
		items.equipment_revisions.erase(id)
		cast.delete_npc(str(actor.native_runtime["handle"]))


func _sector_snapshot() -> Dictionary:
	var coordinates: Array = _sector_visited.keys()
	coordinates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.y < b.y or a.y == b.y and a.x < b.x)
	var visited: Array = []
	for sector: Vector2i in coordinates:
		visited.append([sector.x, sector.y])
	return {"current": null if _sector_current == Vector2i(-1, -1)
		else [_sector_current.x, _sector_current.y], "visited": visited}


static func _sector_pair(value: Variant) -> bool:
	return value is Array and value.size() == 2 \
		and _save_integer(value[0], 0, 99) and _save_integer(value[1], 0, 99)


## Validation creates new typed state only; no live lifecycle mutation.
static func _validate_sector_state(state: Variant) -> Dictionary:
	if not state is Dictionary or state.size() != 2 \
			or not state.has("current") or not state.get("visited") is Array \
			or state["visited"].size() > 10000:
		return {"error": "missing or malformed sector lifecycle"}
	var visited: Dictionary[Vector2i, bool] = {}
	var previous := -1
	for pair: Variant in state["visited"]:
		if not _sector_pair(pair):
			return {"error": "invalid sector visit coordinate"}
		var sector := Vector2i(int(pair[0]), int(pair[1]))
		var key := sector.y * 100 + sector.x
		if key <= previous:
			return {"error": "sector visits are duplicated or noncanonical"}
		visited[sector] = true
		previous = key
	var current := Vector2i(-1, -1)
	if state["current"] == null:
		if not visited.is_empty():
			return {"error": "sector history has no current entry"}
	else:
		if not _sector_pair(state["current"]):
			return {"error": "invalid current sector"}
		current = Vector2i(int(state["current"][0]), int(state["current"][1]))
		if not visited.has(current):
			return {"error": "current sector is absent from visit history"}
	return {"current": current, "visited": visited}


## Bind the fully composed early-boot profile before snapshot/restore. A live
## session cannot change definition identity; switching mods creates a session.
func bind_content_profile(profile: RefCounted) -> String:
	if profile == null or not profile.ok():
		return "session requires a valid resolved content profile"
	if not install.is_empty() and not profile.matches_install(install):
		return "resolved profile belongs to another install root"
	var resolved: Dictionary = profile.identity()
	if not _content_identity.is_empty() and not ContentProfile.same_identity(resolved, _content_identity):
		return "session is already bound to another content profile"
	_content_identity = resolved
	return ""

func content_identity() -> Dictionary:
	return _content_identity.duplicate(true)

## Derives the new-game state at `spawn_cell`. `walk` may be null in
## renderless construction; the hero's own admission is not re-checked here
## because the composition root already resolved the cell against it --
## re-checking with a second Walkable would make the state depend on which
## caller remembered to bind one.
static func new_game(install_path: String, spawn_cell: Vector2,
		hero_path: String = "", template: String = "", difficulty: int = 0,
		selected_campaign: String = "") -> GameSession:
	var candidate: GameSession = _new_game_candidate(install_path, spawn_cell, hero_path, template, difficulty, selected_campaign)
	if candidate.error.is_empty() and selected_campaign == "underworld":
		var environment: Dictionary = preload("res://world/native_corpse_environment.gd").new_game(install_path)
		if environment.has("error"):
			candidate.error = str(environment["error"])
		else:
			candidate.native_source_context["corpse_environment"] = environment["state"]
	if candidate.error.is_empty():
		return candidate
	# Failed creation must not publish the candidate's partially imported actors/items.
	var refused: GameSession = GameSession.new()
	refused.error = candidate.error
	refused.registry = ActorRegistry.new()
	refused.quest_log = QuestCast.new()
	refused.sim = Sim.new(refused.tick_hz)
	refused.items = ItemInstances.new()
	return refused

static func restore_candidate(install_path: String, template: String, selected_campaign: String,
		difficulty: int) -> GameSession:
	# A template supplies definitions only; restore validates and commits the saved hero.
	return _new_game_candidate(install_path, Vector2.ZERO, "", template, difficulty, selected_campaign, true)


static func _new_game_candidate(install_path: String, spawn_cell: Vector2,
		hero_path: String, template: String, difficulty: int, selected_campaign: String, restoring: bool = false) -> GameSession:
	var s := GameSession.new()
	s.install = install_path
	if selected_campaign not in ["", "underworld"]:
		s.error = "Unknown campaign."
		return s
	s.campaign = selected_campaign
	# The boot path mounts before derivation opens hero/item archives.
	s._content_identity = Sacred.Pak.content_identity(install_path)
	s.registry = ActorRegistry.new()
	s.quest_log = QuestCast.new()
	s.sim = Sim.new(s.tick_hz)
	s.sim.actor_admission = s.ambient_actor_active
	s.items = ItemInstances.new()

	s.start_template = template if template != "" else s.start_template
	var hero_path_final := hero_path if hero_path != "" \
			else install_path.path_join("templates/" + s.start_template)
	if not FileAccess.file_exists(Sacred.Pak.resolve(hero_path_final)):
		s.error = "new game requires a readable native hero: file unavailable: %s" % hero_path_final
		return s
	s._open_native_readers()
	var hero := Sacred.Hero.new(hero_path_final, s._native_items)
	if not hero.found or hero.attributes().size() != 6 or hero.level <= 0:
		s.error = "new game requires a readable native hero: %s" % hero.error
		return s
	if selected_campaign == "underworld" and hero.level < 25 and not restoring:
		s.error = "Underworld requires an exported hero of level 25 or higher."
		return s
	s.error = s._initialize_ambient(hero, difficulty)
	if s.error != "":
		return s
	s.start_class = hero.class_dir()
	s._source_levels = Sacred.SpawnLevels.new(install_path.path_join("bin/addon" if s.campaign == "underworld" else "bin").path_join(s.start_class))
	s.hero_base_attributes = hero.attributes_second().duplicate()
	s.hero_attribute_points = hero.attribute_allocations()
	s.hero_skills = hero.skills()
	s.hero_base_stk = hero.attributes()[0]
	s.hero_base_rephy = hero.attributes()[3]
	s.hero_level = hero.level
	s.hero_xp = hero.experience
	s.hero_gold = hero.gold
	var point_source := Sacred.Pax.new(hero_path_final)
	var point_bytes: PackedByteArray = point_source.section(Sacred.Hero.SECTION)
	if point_bytes.size() < Sacred.Hero.O_GOLD:
		s.error = "native hero lacks serialized free skill/learn/attribute counters"
		return s
	s.hero_skill_points = point_bytes.decode_u16(Sacred.Hero.O_GOLD - 4)
	var hero_hp := ActorStats.max_hp(s.hero_base_stk, s.hero_base_rephy,
		s.hero_base_stk, s.hero_base_rephy, s.hero_level)
	s.player_hp = hero_hp
	s.player_hp_max = hero_hp
	s.player_cell = spawn_cell
	s.player_id = s.registry.spawn(_hero_record_id(install_path), spawn_cell, hero_hp, hero_hp)
	var actor := s.registry.get_actor(s.player_id)
	actor.native_type = hero.character_type
	actor.native_flags = hero.native_flags
	actor.native_reference = 1 # Native playable creation slot, not registry.id.
	actor.native_runtime = s._constructor_runtime(actor.native_reference, hero.character_type,
		hero.native_class, hero.native_flags, hero.source_flags, hero.personal_flags)
	var corpse_hero: Dictionary = NativeCorpseMetadata.hero_runtime_fields(point_bytes)
	if corpse_hero.has("error"):
		s.error = str(corpse_hero["error"])
		return s
	actor.native_runtime.merge(corpse_hero, true)
	if hero_path.is_empty():
		s.native_source_context.merge(NativeCorpseMetadata.offline_context(), true)
	actor.native_runtime["origin"] = "hero"
	actor.native_runtime["level"] = hero.level
	actor.native_runtime["hp_cache"] = actor.hp
	actor.native_runtime["learn_points"] = point_bytes.decode_u16(Sacred.Hero.O_GOLD - 2)
	actor.native_runtime["free_attribute_points"] = int(point_bytes[Sacred.Hero.O_SKILL_ID - 1])
	actor.native_runtime["allocated"] = s.hero_attribute_points.duplicate()
	actor.native_runtime["base_attributes"] = s.hero_base_attributes.duplicate()
	actor.native_runtime["skills"] = s.hero_skills.duplicate(true)
	actor.native_runtime["combat_arts"] = []
	for i in hero.combat_arts:
		var record: PackedByteArray = hero._ca.slice(i * Sacred.Hero.CA_STRIDE, (i + 1) * Sacred.Hero.CA_STRIDE)
		actor.native_runtime["combat_arts"].append({"id": record.decode_u16(Sacred.Hero.CA_ID),
			"kind": record.decode_u32(Sacred.Hero.CA_KIND),
			"total": record.decode_float(Sacred.Hero.CA_TOTAL),
			"multiplier": record.decode_float(Sacred.Hero.CA_MULT),
			"remaining": record.decode_float(Sacred.Hero.CA_REMAINING),
			"level": record[Sacred.Hero.CA_PERM], "temp": record[Sacred.Hero.CA_TEMP]})
	actor.native_movement.bind_native_position(Vector2i(
		int(float(spawn_cell.x) * Movement.CELL_TO_WORLD),
		int(float(spawn_cell.y) * Movement.CELL_TO_WORLD)), actor.facing)
	actor.cell = Movement.world_to_cell(actor.native_movement.world_position)
	var worn := hero.worn_references()
	for record: Dictionary in hero.items():
		var slot := worn.find(int(record["source_ref"]))
		var location := ItemInstances.Location.EQUIPPED if slot >= 0 else ItemInstances.Location.INVENTORY
		if s.items.import_record(record, location, s.player_id, slot) <= 0:
			s.error = "native starting item import: %s" % s.items.error
			return s
	for instance: ItemInstances.Instance in s.items.all_instances():
		s.native_next_reference = maxi(s.native_next_reference, instance.source_ref + 1)
		instance.native_state["inventory_owner_ref"] = actor.native_reference if instance.location == ItemInstances.Location.INVENTORY else 0
		if instance.location == ItemInstances.Location.EQUIPPED:
			instance.source_relation = actor.native_reference
	s.error = s._initialize_default_wear(actor.native_type)
	if not s.error.is_empty():
		return s
	s.error = s.refresh_hero_movement()
	s.player_cell = actor.cell
	s._stamp_native_cell(actor, true)
	return s

func _initialize_default_wear(type: int) -> String:
	for key: Vector2i in DEFAULT_WEAR:
		if key.x != type:
			continue
		var occupied := false
		for item: ItemInstances.Instance in items.all_instances():
			if item.owner_id == player_id and item.location == ItemInstances.Location.EQUIPPED \
					and item.slot == key.y:
				occupied = true
				break
		if occupied:
			continue
		var definition: int = DEFAULT_WEAR[key]
		var payload := _native_weapons.native_payload(_native_items.weapon_row_of(definition))
		if payload.size() != ItemInstances.NATIVE_PAYLOAD_SIZE:
			return "native default wear %d lacks its actual descriptor payload" % definition
		var id := items.spawn(definition, Vector2i.ZERO)
		if id == 0:
			return items.error
		var reason := items.set_native_statistics(id, payload, [])
		if reason == "":
			reason = items.transfer(id, ItemInstances.Location.EQUIPPED, player_id, key.y)
		if reason != "":
			return reason
	return ""

func _open_native_readers() -> void:
	if _native_items != null:
		return
	var pak_dir := install.path_join("pak")
	_native_items = Sacred.Items.new(Sacred.Pak.new(pak_dir.path_join("items.pak")))
	_native_creatures = Sacred.Creatures.new(pak_dir)
	_native_items.bind_creatures(_native_creatures)
	_native_balance = Sacred.Balance.new(install)
	_native_weapons = Sacred.Weapons.new(pak_dir.path_join("weapon.pak"))
	_art_data = CombatArts.new(install)
	_native_wpmod = Sacred.Wpmod.new(install)
	_motion_models = Sacred.Models.new(Sacred.Pak.new(pak_dir.path_join("models.pak")))
	_hand_mode = HandMode.new(_native_weapons)
	_native_sectors = Sacred.Sectors.new(install)
	_native_factions = Sacred.Factions.new(install)
	_native_sets = Sacred.Sets.new(install)
	_native_armour = Sacred.Armour.new(install, _native_items)
	_source_levels = Sacred.SpawnLevels.new(install.path_join("bin/" + start_class))
	var source_context := NativeSourceEvents.source_context({"balance": _native_balance}, {"query868": 0})
	if source_context.has("error"):
		_source_adapter_error = str(source_context["error"])
	else:
		native_source_context.merge(source_context, true)
	var corpse_settings: Dictionary = NativeCorpseMetadata.mounted_settings(install)
	if corpse_settings.has("error"):
		_source_adapter_error = str(corpse_settings["error"])
	elif not native_source_context.has("blood_enabled"):
		native_source_context["blood_enabled"] = corpse_settings["blood_enabled"]

func native_models() -> Sacred.Models:
	_open_native_readers()
	return _motion_models

## The hero's equipped weapon definition for the taskbar weapon slot, 0 when
## unarmed. Weapons sit in native slots 12/13 (_native_slot, category 5).
func hero_weapon_definition() -> int:
	for item: ItemInstances.Instance in items.all_instances():
		if item.owner_id == player_id and item.location == ItemInstances.Location.EQUIPPED \
				and item.slot in [13, 12] and _native_items != null and _native_items.category_of(item.definition_id) == 5:
			return item.definition_id
	return 0

func native_items() -> Sacred.Items:
	_open_native_readers()
	return _native_items

func native_weapons() -> Sacred.Weapons:
	_open_native_readers()
	return _native_weapons

func _equipment_mode(first: int, second: int) -> Dictionary:
	for type in [first, second]:
		if type == 0:
			continue
		var reason: String = _hand_mode.bind_equipment(type,
			_native_items.weapon_row_of(type), _native_items.category_of(type))
		if reason != "":
			return {"ok": false, "error": reason}
	return _hand_mode.equipped_mode(first, second)

func _movement_penalty(definition: int) -> int:
	var rows := _native_wpmod.records_for_item(definition)
	return _native_wpmod.field(rows[0], Sacred.Wpmod.F_MOD) if not rows.is_empty() else 0

static func _percentage_attributes_for(base_attributes: PackedInt32Array,
		points: PackedInt32Array, level: int) -> PackedInt32Array:
	var attributes := PackedInt32Array()
	attributes.resize(6)
	for index in 6:
		var base := base_attributes[index]
		var growth := ((base * (level - 1) + 32768) & 0xffff) - 32768
		attributes[index] = (base + growth / 10 + points[index]) & 0xffff
	return attributes

## Recompute from the authoritative instance payloads, only after changes.
## This is not a weapon-definition average or a captured percentage constant.
func refresh_hero_movement() -> String:
	var actor := registry.get_actor(player_id)
	if actor == null or hero_base_attributes.size() != 6 or hero_attribute_points.size() != 6:
		return "hero lacks its native percentage inputs"
	if _hero_items_revision == items.equipment_revision(player_id) and _hero_stats_level == hero_level \
			and actor.native_profile_revision == items.equipment_revision(player_id) and not actor.native_profile.is_empty():
		return ""
	_open_native_readers()
	var profile := _derive_hero_profile(items, player_id, actor.native_type, actor.native_flags,
		hero_base_attributes, hero_attribute_points, hero_skills, hero_level)
	if profile.has("error"):
		return str(profile["error"])
	var first := int(profile["first"])
	var second := int(profile["second"])
	var stats: Dictionary = profile["stats"]
	var mode := actor.native_movement.mode if actor.native_movement.configured else 2
	var reason := _configure_native_actor(actor, actor.native_type, int(stats["movement"]),
		mode, first, second)
	if reason != "":
		return reason
	ambient.hero_set_counts = profile["set_counts"]
	reason = _refresh_actor_profile(actor)
	if reason != "":
		return reason
	_hero_items_revision = items.equipment_revision(player_id)
	_hero_stats_level = hero_level
	return ""

func _derive_hero_profile(container: ItemInstances, owner: int, type: int, flags: int,
		base_attributes: PackedInt32Array, points: PackedInt32Array,
		skills: Array[Dictionary], level: int) -> Dictionary:
	var equipped: Array[Dictionary] = []
	var first := 0
	var second := 0
	var live := container.all_instances()
	for slot in 19:
		for instance: ItemInstances.Instance in live:
			if instance.location != ItemInstances.Location.EQUIPPED \
					or instance.owner_id != owner or instance.slot != slot:
				continue
			if instance.native_inline.size() != 130:
				return {"error": "equipped item has unknown realized native statistics"}
			equipped.append({"native_inline": instance.native_inline,
				"native_modifiers": instance.native_modifiers,
				"category": _native_items.category_of(instance.definition_id),
				"movement_penalty": _movement_penalty(instance.definition_id)})
			if slot == 13:
				first = instance.definition_id
			elif slot == 12:
				second = instance.definition_id
	var curve := Vector3(_native_balance.f32(500), _native_balance.f32(504), _native_balance.f32(508))
	var stats := ActorStats.movement_percentages(type,
		_percentage_attributes_for(base_attributes, points, level), skills, level, equipped, curve, flags)
	if stats.has("error"):
		return stats
	var hand := _equipment_mode(first, second)
	if not bool(hand.get("ok", false)):
		return {"error": str(hand.get("error", "native equipment mode is unavailable"))}
	var counts := _derive_set_counts(container, owner, flags)
	if counts.has("error"):
		return counts
	return {"first": first, "second": second, "stats": stats, "hand_mode": int(hand["mode"]),
		"set_counts": counts["counts"]}

## Script creation supplies actual creature and hand identities. Empty hands
## mean no equipped item, not a synthetic instance with zero rolled bonuses.
func bind_native_actor(actor: ActorState, type: int, first: int = 0, second: int = 0) -> String:
	_open_native_readers()
	if actor == null or not _native_creatures.has(type):
		return "native actor creature definition is unavailable"
	if actor.native_movement.ready() and actor.native_type == type:
		return ""
	var attributes := _native_creatures.base_all(type)
	var curve := Vector3(_native_balance.f32(500), _native_balance.f32(504), _native_balance.f32(508))
	var stats := ActorStats.movement_percentages(type, attributes, [], 1, [], curve, actor.native_flags)
	if stats.has("error"):
		return str(stats["error"])
	return _configure_native_actor(actor, type, int(stats["movement"]),
		2 if _native_creatures.class_of(type) == 1 else 1, first, second)

func _configure_native_actor(actor: ActorState, type: int, percentage: int,
		preference: int, first: int, second: int) -> String:
	if not _native_creatures.has(type):
		return "native actor %d has no creature definition" % type
	if _native_creatures.class_of(type) == 4:
		return "mounted movement needs its actual HorseData selector and linked actor"
	var hand := _equipment_mode(first, second)
	if not bool(hand.get("ok", false)):
		return str(hand.get("error", "native equipment mode unavailable"))
	var body := _motion_models.index_of(_native_items.name_of(type))
	if body < 0:
		return "native actor %d has no authored body" % type
	var game_speed := _native_balance.f32(1792)
	var motion := actor.native_motion
	if motion == null or motion.model_entry != body or motion.weapon_mode != int(hand["mode"]):
		motion = ActorMotion.new()
		var motion_error := motion.configure(_motion_models, body, int(hand["mode"]),
			preference, game_speed, 1.0)
		if motion_error != "":
			return motion_error
	preference = motion.resolve_mode(preference)
	var speeds := _native_creatures.speed(type)
	var reason := actor.native_movement.configure(speeds.x, speeds.y,
		percentage, 1.0, game_speed, preference)
	if reason != "":
		return reason
	reason = actor.native_movement.configure_steering(_native_creatures.flags_of(type), false, 0)
	if reason != "" or not actor.native_movement.ready():
		return reason if reason != "" else "native actor turning context is unavailable"
	actor.native_type = type
	actor.native_motion = motion
	if not actor.native_movement.positioned and not actor.native_corpse.spatial_retired:
		actor.native_movement.bind_position(actor.cell, actor.facing)
		actor.cell = Movement.world_to_cell(actor.native_movement.world_position)
	return ""

func set_hero_rate_mode(mode: int) -> String:
	var actor := registry.get_actor(player_id)
	if actor == null or mode not in [1, 2]:
		return "invalid player movement mode"
	mode = actor.native_motion.resolve_mode(mode) if actor.native_motion != null else mode
	if actor.native_movement.mode == mode:
		return ""
	var movement := actor.native_movement
	return movement.configure(movement.walk_speed, movement.run_speed,
		movement.percentage, movement.actor_multiplier, movement.game_speed, mode)


## Commands enter here -- the one path. v1 carries movement, item
## pickup/drop. Combat/art commands arrive with B1/B2 through the same door.
func move_command(goal: Vector2i) -> void:
	pending_container = {}
	cancel_talk()
	cancel_attack(player_id)
	_queue_move(goal)

func _queue_move(goal: Vector2i) -> void:
	var actor := registry.get_actor(player_id)
	if actor != null:
		actor.heading = Vector2.ZERO
		actor.local_command_direct = false
		actor.native_movement.local_target = Vector2(INF, INF)
	sim.pending_goal_actor_id = player_id
	sim.pending_goal = goal
	sim.pending_goal_tick = -1


## Direct button-lifetime input is local collision-swept steering, not a
## retained destination. Hardware button state belongs to the input owner.
func steer_command(heading: Vector2, target: Vector2 = Vector2(INF, INF)) -> void:
	cancel_talk()
	cancel_attack(player_id)
	sim.pending_goal_actor_id = ActorRegistry.INVALID_ID
	sim.pending_goal = PathWindow.NO_GOAL
	sim.pending_goal_tick = -1
	if sim.path_window != null:
		sim.path_window.clear_goal()
	var actor := registry.get_actor(player_id)
	if actor != null:
		actor.heading = heading
		actor.local_command_direct = true
		actor.native_movement.local_target = target

func end_steering() -> void:
	steer_command(Vector2.ZERO)


## C3: awards XP and checks for level-up. When the accumulated XP crosses
## Native82140EA low-level promotion: imported counters, six owned learning
## thresholds, nonempty permanent skill slots, full81F4118 HP/cache/live reset.
func award_xp(amount: int) -> void:
	if amount < 0: return
	hero_xp = mini((-1708035696 & 0xffffffff) - 1, hero_xp + amount)
	var new_level := hero_level
	while hero_xp >= Progression.xp_threshold(new_level):
		new_level += 1
	if new_level <= hero_level: return
	var actor := registry.get_actor(player_id)
	if actor == null: return
	var previous_level := hero_level
	var thresholds := PackedInt32Array()
	for index in 6:
		var threshold := _native_balance.i32(780 + index * 4, -2147483648)
		if threshold == -2147483648:
			error = "native promotion lacks its owned skill-learning threshold table"
			return
		thresholds.append(threshold)
	var slots := hero_skills.size() #821A654 counts nonzero IDs, not summed ranks.
	var learn_points := int(actor.native_runtime["learn_points"])
	var added_points := 0
	for level in range(previous_level, new_level):
		var value := learn_points + slots
		for threshold: int in thresholds:
			if previous_level < threshold and level + 1 >= threshold: value += 1
		added_points = (added_points + ActorStats._signed16(int(float(value) * 0.5 + 0.5))) & 0xffff
	var new_learn := learn_points
	for threshold: int in thresholds:
		if previous_level < threshold and new_level >= threshold:
			new_learn = (new_learn + 1) & 0xffff
	hero_level = new_level
	error = refresh_hero_movement()
	if error != "":
		hero_level = previous_level
		return
	hero_skill_points = (hero_skill_points + added_points) & 0xffff
	actor.native_runtime["learn_points"] = new_learn
	actor.native_runtime["free_attribute_points"] = (int(actor.native_runtime["free_attribute_points"]) + new_level - previous_level) & 0xff
	actor.hp = actor.hp_max
	actor.native_runtime["hp_cache"] = actor.hp_max
	player_hp = actor.hp
	player_hp_max = actor.hp_max
	native_transitions.append({"kind": "level_up", "previous": previous_level, "level": new_level,
		"free_skill_points": hero_skill_points, "learn_points": new_learn})


## A genuine lethal hero enters the same native corpse owner. Recovery requires
## the source gate, independent anchors and actual reset/event consumers.
var hero_dead := false


## Call after each sim advance (or after combat damage). When the hero's
## HP reaches 0, clears FLAG_ALIVE and sets the death flag.
func check_hero_death() -> void:
	if hero_dead:
		return
	var p := registry.get_actor(player_id)
	if p == null:
		return
	if p.hp <= 0:
		p.hp = 0
		_consume_native_death(p, p)




## Spawns a fresh item instance on the ground at `cell`. Returns the
## instance id (<= 0 on refusal -- items.pak definitions are not validated
## here; the definition reader owns that).
func spawn_item_ground(definition_id: int, cell: Vector2i) -> int:
	return items.spawn(definition_id, cell)


## C2 command: an actor picks up a GROUND instance. Transactional; returns
## "" or the reason.
func pickup_item(instance_id: int, by_actor: int = player_id) -> String:
	var i := items.instance(instance_id)
	if i == null:
		return "no instance %d" % instance_id
	if i.location != ItemInstances.Location.GROUND:
		return "instance %d is not on the ground" % instance_id
	var actor := registry.get_actor(by_actor)
	if actor == null:
		return "actor %d does not exist" % by_actor
	var ready := _pickup_ready(actor, i)
	if ready.has("error"): return str(ready["error"])
	if not ready["ready"]: return "native pickup approach/admission is not complete"
	var translation: Dictionary = _source_item_adapter.class_translation(actor.native_type, i.definition_id)
	if translation.has("error"): return str(translation["error"])
	var acquired_definition := int(translation["translation"])
	if acquired_definition != 0 and acquired_definition != 32352 \
			and _native_items.category_of(i.definition_id) in [5,13] \
			and (i.native_inline.decode_u32(4) & 0x30000000) == 0:
		acquired_definition = 0
	var staged := _stage_items()
	staged.restore_next_id(items.next_id())
	var admitted := _item_admission(actor, i).is_empty()
	var slot := _native_slot(actor, i) if admitted else -1
	var auto_equip := slot >= 0 and (int(actor.native_runtime["flags512"]) & 0x600000) == 0
	if auto_equip:
		for current: ItemInstances.Instance in items.all_instances():
			if current.owner_id == by_actor and current.location == ItemInstances.Location.EQUIPPED and current.slot == slot:
				auto_equip = false
	if auto_equip and _native_items.category_of(i.definition_id) == 5:
		var equipment := _native_equipment(actor)
		auto_equip = int(equipment["first"]) == 0 and int(equipment["second"]) == 0
	staged.transfer(instance_id, ItemInstances.Location.EQUIPPED if auto_equip else ItemInstances.Location.INVENTORY,
		by_actor, slot if auto_equip else -1)
	var incoming := staged.instance(instance_id)
	incoming.source_flags = (incoming.source_flags & ~0x20) | 0x4000
	incoming.source_relation = actor.native_reference if auto_equip else 0
	incoming.native_state["inventory_owner_ref"] = 0 if auto_equip else actor.native_reference
	if acquired_definition != 0 and acquired_definition != 32352:
		staged.remap_definition(instance_id, acquired_definition)
	var problem := _commit_item_container(actor, staged)
	if problem.is_empty() and by_actor == player_id:
		item_picked_up.emit()
	return problem


## C2 command: an actor drops an owned instance onto the ground at `cell`.
## Transactional; returns "" or the reason.
func drop_item(instance_id: int, cell: Vector2i, by_actor: int = player_id) -> String:
	var i := items.instance(instance_id)
	if i == null:
		return "no instance %d" % instance_id
	if i.location != ItemInstances.Location.INVENTORY \
			and i.location != ItemInstances.Location.EQUIPPED:
		return "instance %d is not carried" % instance_id
	if i.owner_id != by_actor:
		return "instance %d is not owned by actor %d" % [instance_id, by_actor]
	var actor := registry.get_actor(by_actor)
	if actor == null or cell != Movement.native_cell(actor.native_movement.world_position):
		return "drop requires the owner's actual native ground position"
	var staged := _stage_items()
	staged.restore_next_id(items.next_id())
	var reason := staged.transfer(instance_id, ItemInstances.Location.GROUND, 0, -1, cell)
	if reason != "": return reason
	var position := actor.native_movement.world_position
	reason = staged.set_ground_source(instance_id, Vector3i(position.x, position.y, 0),
		actor.support_layer, actor.support_ref, {})
	if reason != "": return reason
	return _commit_item_container(actor, staged)


## C2, arrival-based pickup: clicking an item's cell routes a WALK to that
## cell plus a pending pickup that executes when the path completes. The
## goal and the pending id are one command; `after_tick` (called by the
## composition root after each sim advance) completes it.
const NO_PICKUP := 0
var pending_pickup_id: int = NO_PICKUP


func request_pickup(instance_id: int) -> String:
	var i := items.instance(instance_id)
	if i == null:
		return "no instance %d" % instance_id
	if i.location != ItemInstances.Location.GROUND:
		return "instance %d is not on the ground" % instance_id
	if not i.native_state.has("ground"):
		return "pickup needs the source raw ground position/support"
	move_command(Vector2i(i.cell.x, i.cell.y))
	pending_pickup_id = instance_id
	native_pending_currency_ref = 0
	return ""

## Opened authored containers (chests, barrels, coffins) by their startcode
## trigger name: each fills once per game and stays empty after save/load.
var opened_containers: Dictionary = {}
## cCalendarTime (sub_80F5550 / sub_80F55B4 / sub_80F5E62): seconds since
## midnight, starting 08:00, advanced by elapsed * 24.0 (clock+12) times the
## day/night speed factors (clock+16 for 07..19h, +20 otherwise, default 1.0).
## ponytail: the script-set speed factors (sub_80F5DFA/E2E) and calendar date
## are not wired; both stay at retail's 1.0 default.
const CALENDAR_RATE := 24.0
var day_seconds: float = 8.0 * 3600.0
##82BDD56/82BDD8A: user's map waypoint, native world XY (zero clears).
var map_waypoint_world := Vector2i.ZERO

func set_map_waypoint(world: Vector2i) -> void:
	map_waypoint_world = world
const MapVisibility := preload("res://formats/map_visibility.gd")
var _map_visibility: MapVisibility

func map_visibility() -> MapVisibility:
	if _map_visibility == null:
		_map_visibility = MapVisibility.new()
	# A restored map arrives without brushes; reveal needs the owned ones.
	if not _map_visibility.has_brushes() and _map_visibility.error.is_empty():
		_map_visibility.load_brushes(install,native_items())
	return _map_visibility

func _reveal_map() -> void:
	var hero := registry.get_actor(player_id)
	if not _native_alive(hero) or install.is_empty(): return
	var map := map_visibility()
	if not map.error.is_empty():
		error = map.error
		return
	var cell := Movement.native_cell(hero.native_movement.world_position)
	var environment := _native_sectors.native_environment_metadata(Vector2i(cell.x/64,cell.y/64))
	if environment.has("error"):
		error = str(environment["error"])
		return
	var minute := int(day_seconds/60.0)
	# Environment40252 -> mode2; 83AD644 -> mode1 outside200..1340min.
	var mode := 2 if environment["interior40252"] else (1 if minute < 200 or minute > 1340 else 0)
	map.reveal(cell,mode)

func _advance_calendar() -> void:
	if sim != null:
		day_seconds = fmod(day_seconds + sim.last_elapsed * CALENDAR_RATE, 86400.0)

## The taskbar compass targets relative to the hero, native world units.
## Retail (sub_82BCF84): slot 0 is the active MAIN quest (number <= 100),
## slot 1 the active SIDE quest (> 99, excluding 9000..9499), whose marker
## fades out over the last 255 units of its radius (record+32).
## Active quest identities are retained by ActivateQuest117 (8296D96), not
## inferred from the latest compass update. Completed quests do not emit.
func compass_slots() -> Dictionary:
	var out := {"main":null, "side":null, "side_alpha":0.0, "waypoint":null}
	var hero := registry.get_actor(player_id)
	if hero == null or quest_log == null: return out
	if map_waypoint_world != Vector2i.ZERO:
		out["waypoint"] = Vector2(map_waypoint_world-hero.native_movement.world_position)
	for slot: String in ["main","side"]:
		var quest := quest_log.active_main_quest if slot == "main" else quest_log.active_side_quest
		if quest < 0 or quest_log.is_done(quest): continue
		if slot == "main" and quest > 100: continue
		if slot == "side" and (quest <= 99 or quest > 8999 and quest <= 9499): continue
		var entry: Dictionary = quest_log.quest_targets.get(quest,{})
		if entry.is_empty(): continue
		var target := Movement.cell_center(entry["cell"])
		if entry.has("handle"):
			var cast: Dictionary = quest_log.entry(str(entry["handle"]))
			if cast.is_empty() or cast.get("deleted",false): continue
			var actor := registry.get_actor(int(cast.get("actor_id",0)))
			if actor == null: continue
			target = actor.native_movement.world_position
		var delta := Vector2(target-hero.native_movement.world_position)
		out[slot] = delta
		if slot == "side":
			var radius := int(entry["radius"])
			var distance := int(delta.length())
			out["side_alpha"] = clampf(float(255-(radius-distance))/255.0,0.0,1.0)
	return out

## {trigger, type, kind, cell} while the hero walks to a clicked container.
var pending_container: Dictionary = {}
const CONTAINER_REACH := 100

## Walk to an authored container and open it on arrival. `record` is the
## startcode opcode-8 record (model/type, cell, trigger, kind procedure).
func request_open_container(record: Dictionary) -> String:
	var trigger := str(record.get("trigger", ""))
	if trigger.is_empty():
		return "container has no authored identity"
	if opened_containers.has(trigger):
		return "It is empty."
	var cell: Vector2i = record["cell"]
	var hero := registry.get_actor(player_id)
	if hero == null:
		return "no hero"
	# The container blocks its own cell: walk to the open neighbour nearest the hero.
	var best := cell
	var best_distance := INF
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var candidate := cell + Vector2i(dx, dy)
			if candidate == cell or sim == null or sim.walk == null or not sim.walk.is_open(candidate.x, candidate.y):
				continue
			var d := Vector2(candidate).distance_squared_to(hero.cell)
			if d < best_distance:
				best_distance = d
				best = candidate
	move_command(best)
	pending_container = record
	return ""

## Ambient idle wander for unscripted, non-hostile, idle actors (novices,
## poultry, rabbits): a short straight walk within a leash of their birth
## cell, then a pause. Port-local RNG; the native ambient stream is untouched.
## ponytail: stands in for retail's per-creature idle AI (EiMove tasks), which
## is not transcribed; upgrade when that controller is.
const WANDER_LEASH := 4.0
var _wander: Dictionary[int, Dictionary] = {}
var _wander_rng := RandomNumberGenerator.new()

func _wander_tick() -> void:
	if sim == null or sim.walk == null:
		return
	var dt := sim.last_elapsed
	for raw_id in registry.ids():
		var id := int(raw_id)
		var actor := registry.get_actor(id)
		if actor == null or id == player_id or not _native_alive(actor) or actor.native_motion == null \
				or is_hostile(id) or not _wanderable_handle(quest_log.handle_for_actor(id)) \
				or actor.native_pursuit.moving() or actor.native_melee.active():
			_wander.erase(id)
			continue
		var state: Dictionary = _wander.get(id, {})
		if state.is_empty():
			state = {"home": actor.cell, "wait": _wander_rng.randf_range(1.0, 6.0), "walking": false}
			_wander[id] = state
		if state["walking"]:
			state["wait"] -= dt
			# Arrived (heading cleared by the sim) or stuck: pause again.
			if actor.heading == Vector2.ZERO or state["wait"] <= 0.0:
				actor.heading = Vector2.ZERO
				actor.native_movement.local_target = Vector2(INF, INF)
				state["walking"] = false
				state["wait"] = _wander_rng.randf_range(3.0, 9.0)
			continue
		if actor.heading != Vector2.ZERO or actor.movement_phase in [1, 2]:
			continue # something else (a script) is moving it
		state["wait"] -= dt
		if state["wait"] > 0.0:
			continue
		state["wait"] = _wander_rng.randf_range(3.0, 9.0)
		var target := _wander_target(actor, state["home"])
		if not target.is_finite() or not actor.native_movement.ready():
			continue
		var movement := actor.native_movement
		if movement.configure(movement.walk_speed, movement.run_speed, movement.percentage,
				movement.actor_multiplier, movement.game_speed, 1) != "":
			continue
		movement.mode = actor.native_motion.resolve_mode(movement.mode)
		actor.local_command_direct = false
		movement.local_target = target
		actor.heading = (target - actor.cell).normalized()
		state["walking"] = true
		state["wait"] = 8.0

## Sector-script births carry NON_UNIQUE cast handles; named quest/startcode
## actors are positioned by their scripts and never wander.
static func _wanderable_handle(handle: String) -> bool:
	return handle.is_empty() or handle.begins_with("NON_UNIQUE")

## A cell centre 1..3 cells away, inside the leash, reachable in a straight line.
func _wander_target(actor: ActorState, home: Vector2) -> Vector2:
	for attempt in 6:
		var angle := _wander_rng.randf() * TAU
		var distance := _wander_rng.randf_range(1.0, 3.0)
		var goal := (actor.cell + Vector2.from_angle(angle) * distance).floor() + Vector2(0.5, 0.5)
		if goal.distance_to(home) > WANDER_LEASH:
			continue
		var steps := ceili(actor.cell.distance_to(goal) * 3.0)
		var clear := true
		for step in range(1, steps + 1):
			var p := actor.cell.lerp(goal, float(step) / steps)
			if not sim.walk.is_open(floori(p.x), floori(p.y)):
				clear = false
				break
		if clear:
			return goal
	return Vector2(INF, INF)

func _complete_container_open() -> void:
	if pending_container.is_empty():
		return
	var hero := registry.get_actor(player_id)
	if not _native_alive(hero):
		return
	var center := Movement.cell_center(pending_container["cell"])
	if HandMode.raw_distance(hero.native_movement.world_position, center) > CONTAINER_REACH:
		return
	var container := pending_container
	pending_container = {}
	var problem := open_container(container)
	if problem != "":
		error = problem

## FillChest (op78) from the container's own procedure, then the shared loot
## producer. Items land at the hero's feet; coins are credited at once
## (shortcut: no ground coin view exists; drop a coin pile when one does).
## `container` is the startcode opcode-8 record (model, cell, trigger, kind).
func open_container(container: Dictionary) -> String:
	var trigger := str(container["trigger"])
	if opened_containers.has(trigger):
		return ""
	var hero := registry.get_actor(player_id)
	var explicit: Array[int] = []
	var value := 0
	var scrolls := 0
	var procedure: Dictionary = dialogue_runtime.table.procedure(str(container["kind"])) \
		if dialogue_runtime != null and not str(container["kind"]).is_empty() else {}
	if not procedure.is_empty():
		for record: Dictionary in ScriptVM.new().decode(dialogue_runtime.code,
				int(procedure["offset"]), int(procedure["length"])):
			if int(record["op"]) != 78:
				continue
			for arg: Array in record["args"]:
				if int(arg[0]) == 2 and int(arg[1]) > 0:
					explicit.append(int(arg[1]))
				elif int(arg[0]) == 83:
					value += int(arg[1])
				elif int(arg[0]) == 134:
					scrolls += int(arg[1])
	var beneficiary := _death_actor(hero)
	if beneficiary.has("error"):
		return str(beneficiary["error"])
	var readers := _death_readers()
	if readers.has("error"):
		return str(readers["error"])
	var position := hero.native_movement.world_position
	var source := {"ref": _allocate_native_reference(), "type": int(container["model"]), "level": hero_level,
		"runtime_class": 0, "owner_ref": 0, "flags20": 0, "flags177": 0, "flags502": 0,
		"flags696": 0, "class5_state": 0, "is_hero": false,
		"position": Vector3i(position.x, position.y, 0), "support_layer": hero.support_layer}
	var context := {"killer": beneficiary, "difficulty": ambient.difficulty,
		"game_minutes": _native_minutes(), "hostile_to_hero": true, "killer_in_hero_relations": true,
		"last_rune_source_ref": native_last_rune_ref, "last_accessory_source_ref": native_last_accessory_ref,
		"rune_clock_positive": native_source_context["rune_feature_enabled"],
		"rarity_thresholds": native_rarity_thresholds}
	var ledger := NativeLoot.fill_container(source, beneficiary, context, readers, ambient.draw,
		explicit, value, scrolls)
	if ledger.has("error"):
		return str(ledger["error"])
	opened_containers[trigger] = true
	var coins := native_currency.size()
	if not _emit_generation(ledger, hero.support_ref):
		return error
	for index in range(coins, native_currency.size()):
		var coin: Dictionary = native_currency[index]
		coin["consumed"] = true
		hero_gold += int(coin["quantity"])
		native_transitions.append({"kind": "currency_acquire", "reference": coin["reference"], "quantity": coin["quantity"]})
	native_transitions.append({"kind": "container", "trigger": trigger, "ledger": ledger})
	container_opened.emit(trigger)
	return ""


func _self_dialogue_pending() -> bool:
	if dialogue_runtime != null and dialogue_runtime.owner_id == player_id \
			and dialogue_runtime.active_handle.is_empty() and not dialogue_runtime.active_definition.is_empty():
		return true
	for request: Dictionary in _dialogue_requests:
		if request["owner_id"] == player_id and str(request["handle"]).is_empty():
			return true
	return false


## The composition root calls this after each sim advance. Consumes the
## pending pickup when the hero has arrived at the item's cell.
func after_tick() -> void:
	var source_hero := registry.get_actor(player_id)
	if sim != null:
		ambient.advance(sim.tick, sim.last_elapsed, game_active, source_hero != null and source_hero.hp > 0)
	_after_talk_tick()
	if game_active:
		if source_hero != null and source_hero.native_motion != null \
				and source_hero.native_motion.active == 0 and not _self_dialogue_pending():
			_end_talk_control(source_hero)
			_sync_talk_action()
		_after_source_tick()
		if native_encounter_quest >= 0:
			var creation_error := materialize_source_actors(native_encounter_quest)
			if creation_error != "":
				error = creation_error
		_drain_native_events()
		_complete_currency_pickup()
		_complete_container_open()
		_wander_tick()
		_advance_calendar()
		_reveal_map()
	else:
		return
	if pending_pickup_id == NO_PICKUP:
		return
	var i := items.instance(pending_pickup_id)
	if i == null:
		pending_pickup_id = NO_PICKUP
		return
	var hero := registry.get_actor(player_id)
	if hero == null:
		return
	var ready := _pickup_ready(hero, i)
	if ready.has("error"):
		error = str(ready["error"])
		pending_pickup_id = NO_PICKUP
	elif ready["ready"]:
		var id := pending_pickup_id
		pending_pickup_id = NO_PICKUP
		error = pickup_item(id)


func _as_session_dict() -> Dictionary:
	return {"registry": registry, "quest_log": quest_log, "sim": sim,
		"native_motion_factory": _restore_motion,
		"player_id": player_id, "tick": sim.tick if sim != null else tick,
		"tick_hz": sim.tick_hz if sim != null else tick_hz}


func snapshot() -> Dictionary:
	if _content_identity.is_empty():
		push_error("GameSession: cannot snapshot without a resolved content profile")
		return {}
	if player_id != ActorRegistry.INVALID_ID:
		var reason := refresh_hero_movement()
		if reason != "":
			error = reason
			push_error("GameSession: cannot snapshot inconsistent native hero state: %s" % reason)
			return {}
	for actor_id: int in registry.ids():
		var source_actor := registry.get_actor(actor_id)
		if source_actor.native_reference != 0:
			_sync_native_runtime(source_actor)
			_stamp_native_cell(source_actor)
			var source_error := _refresh_actor_profile(source_actor)
			if source_error != "":
				error = source_error
				return {}
	# This JSON inspection is not the native world-save writer's T/V expiry.
	var ambient_snapshot: Dictionary = ambient.snapshot()
	for source: Dictionary in ambient_snapshot["actors"]:
		var actor := registry.get_actor(int(source["actor_id"]))
		if actor != null:
			source["life1232"] = actor.hp
			source["state252"] = actor.native_movement.state252
	var snap := SaveState.snapshot(_as_session_dict())
	snap["content_identity"] = content_identity()
	snap["dialogue"] = dialogue_runtime.snapshot() if dialogue_runtime != null else null
	snap[SCHEMA_KEY_ITEMS] = items.snapshot()
	snap["start_class"] = start_class
	snap["campaign"] = campaign
	var explored: Array = []
	for cell: Vector2i in explored_map_cells:
		explored.append([cell.x, cell.y])
	snap["explored_map_cells"] = explored
	snap["sector_lifecycle"] = _sector_snapshot()
	snap["ambient_source"] = ambient_snapshot
	var native_state := _native_world_snapshot()
	if not ActorState._source_data_only(native_state):
		error = "native source state contains an unserializable runtime adapter/object"
		return {}
	snap["native_world"] = var_to_bytes(native_state).hex_encode()
	snap["script_lifetime"] = {"game_active": game_active, "requests": _dialogue_requests.duplicate(true),
		"talk": _talk_command().snapshot(), "pending_pickup_id": pending_pickup_id}
	snap["hero_level"] = hero_level
	snap["hero_xp"] = hero_xp
	snap["hero_skill_points"] = hero_skill_points
	snap["hero_gold"] = hero_gold
	snap["opened_containers"] = opened_containers.keys()
	snap["day_seconds"] = day_seconds
	snap["map_discovery"] = _map_visibility.snapshot() if _map_visibility != null else {}
	snap["map_waypoint"] = [map_waypoint_world.x,map_waypoint_world.y]
	snap["hero_base_stk"] = hero_base_stk
	snap["hero_base_rephy"] = hero_base_rephy
	snap["hero_base_attributes"] = Array(hero_base_attributes)
	snap["hero_attribute_points"] = Array(hero_attribute_points)
	snap["hero_skills"] = hero_skills.duplicate(true)
	snap["next_item_id"] = items.next_id()
	# W2: trigger states persist -- opened doors and selected storeys
	# survive save/load (retail saves the whole trigger state table).
	if sim != null and sim.interior != null:
		snap["trigger_states"] = sim.interior.triggers.snapshot_states()
		snap["script_triggers"] = sim.interior.triggers.snapshot_script_triggers()
	snap["schema"] = SCHEMA
	return snap


func restore(snap: Dictionary) -> String:
	if snap.get("schema", -1) != SCHEMA:
		return "session schema %s is not %d; unidentified older content cannot be migrated safely" \
			% [str(snap.get("schema")), SCHEMA]
	if _content_identity.is_empty():
		return "session has no resolved content profile; bind it before restoring"
	if not ContentProfile.same_identity(snap.get("content_identity"), _content_identity):
		return "save content/profile identity differs; required=%s active=%s; restore the exact packages/versions and bytes" \
			% [JSON.stringify(snap.get("content_identity")), JSON.stringify(_content_identity)]
	var saved_class := String(snap.get("start_class", ""))
	if saved_class.is_empty():
		return "save does not identify its hero class"
	if saved_class != start_class:
		return "save class %s does not match session class %s" % [saved_class, start_class]
	if snap.get("campaign", "") != campaign:
		return "Save campaign does not match the active campaign."
	var explored: Variant = snap.get("explored_map_cells", [])
	if not explored is Array or explored.size() > 10000:
		return "Saved map exploration is invalid."
	var restored_exploration: Array[Vector2i] = []
	for cell: Variant in explored:
		if not cell is Array or cell.size() != 2 or not _save_integer(cell[0], 0, 99) or not _save_integer(cell[1], 0, 99):
			return "Saved map exploration contains an invalid cell."
		restored_exploration.append(Vector2i(cell[0], cell[1]))
	var raw_map: Variant = snap.get("map_discovery",{})
	if not raw_map is Dictionary: return "Invalid saved map discovery"
	var restored_map := MapVisibility.new()
	var map_error := restored_map.restore(raw_map)
	if not map_error.is_empty(): return map_error
	var raw_waypoint: Variant = snap.get("map_waypoint",[0,0])
	if not raw_waypoint is Array or raw_waypoint.size() != 2 \
			or not _save_integer(raw_waypoint[0],0,0x7fffffff) or not _save_integer(raw_waypoint[1],0,0x7fffffff):
		return "Invalid saved map waypoint"
	var sector_state := _validate_sector_state(snap.get("sector_lifecycle"))
	if sector_state.has("error"):
		return sector_state["error"]
	var ambient_error := AmbientState.validate(snap.get("ambient_source"), snap.get("actors"))
	if ambient_error != "":
		return ambient_error
	var dialogue_state: Variant = snap.get("dialogue")
	var lifetime: Variant = snap.get("script_lifetime")
	if not lifetime is Dictionary or lifetime.size() != 4 or not lifetime.get("game_active") is bool or not lifetime.get("requests") is Array \
			or not lifetime.get("talk") is Dictionary or lifetime["talk"].size() != 10 \
			or not _save_integer(lifetime.get("pending_pickup_id"), 0, 9007199254740991) \
			or not snap.get("actors") is Array:
		return "save is missing source command lifetime state"
	var lifetime_ids := PackedInt64Array()
	for record: Variant in snap["actors"]:
		if not record is Dictionary or not _save_integer(record.get("id"), 1, 9007199254740991):
			return "invalid source command actor identity"
		lifetime_ids.append(int(record["id"]))
	var talk_error: String = _talk_command().validate_snapshot(lifetime["talk"], lifetime_ids)
	if talk_error != "":
		return talk_error
	talk_error = validate_talk_lifetime(lifetime["talk"], lifetime["requests"], dialogue_state)
	if talk_error != "":
		return talk_error
	if int(lifetime["talk"]["target_id"]) != 0 and lifetime["talk"]["hero_id"] != snap.get("player_id"):
		return "pending talk is not owned by the active hero"
	if dialogue_runtime != null:
		if not dialogue_state is Dictionary or not snap.get("cast") is Array \
				or not snap.get("actors") is Array:
			return "save does not carry valid dialogue/NPC binding state"
		var incoming_ids := PackedInt64Array()
		for actor: Variant in snap["actors"]:
			if not actor is Dictionary or not (actor.get("id") is int or actor.get("id") is float):
				return "invalid actor identity in dialogue save"
			var id: Variant = actor["id"]
			if id < 1 or id != int(id):
				return "invalid actor identity in dialogue save"
			incoming_ids.append(int(id))
		var binding_error: String = dialogue_runtime.validate_bindings(
			dialogue_state, snap["cast"], incoming_ids, int(snap["player_id"]))
		if binding_error != "":
			return binding_error
	elif dialogue_state != null:
		return "saved dialogue state requires an initialized selected-class runtime"
	for request: Variant in lifetime["requests"]:
		if not request is Dictionary or request.size() != 3 or not request.get("definition") is String or not request.get("handle") is String \
				or not _save_integer(request.get("owner_id"), 1, 9007199254740991) \
				or not lifetime_ids.has(int(request["owner_id"])) or dialogue_runtime == null \
				or dialogue_runtime.definition_index(request["definition"]) <= 0:
			return "invalid source dialogue request"
		if request["handle"].is_empty():
			if request["owner_id"] != snap.get("player_id"):
				return "self-dialogue request is not owned by active hero"
		else:
			var binding: Variant = dialogue_state.get("cast_bindings", {}).get(request["handle"]) if dialogue_state is Dictionary else null
			if not binding is Dictionary or binding.get("actor_id") != request["owner_id"] or binding.get("deleted", true):
				return "queued talk dialogue has no live source binding"
	var native_input_error := _validate_hero_inputs(snap)
	if native_input_error != "":
		return native_input_error
	var restored_items := ItemInstances.from_snapshot(snap[SCHEMA_KEY_ITEMS])
	if restored_items == null:
		return "invalid native item state"
	var watermark_error := restored_items.restore_next_id(int(snap["next_item_id"]))
	if watermark_error != "":
		return watermark_error
	var world_state: Variant = ActorState.decode_source_data(snap.get("native_world"))
	if not world_state is Dictionary or not world_state.get("equipment_revisions") is Dictionary:
		return "native source equipment revision map is malformed"
	# Retired profiles are validated inside _validate_native_world too. Their
	# staged item owner must already carry the saved revision history; live
	# items are not replaced until the whole candidate is admitted.
	restored_items.equipment_revisions = world_state["equipment_revisions"].duplicate()
	var world_error := _validate_native_world(world_state, snap, restored_items)
	if world_error != "": return world_error
	var staged_source_adapter: RefCounted
	if dialogue_runtime != null:
		var staged_runtime := {"hero_type": _hero_type_for_source, "wpmod": _native_wpmod,
			"bootstrap": _source_bootstrap, "resources": dialogue_runtime.resources}
		for key in ["item_positive_overrides", "rare_translations", "authored_drop_rows"]:
			if world_state["context"].has(key): staged_runtime[key] = world_state["context"][key]
		staged_source_adapter = NativeSourceItems.new(install, _native_items, _native_weapons,
			_native_creatures, _native_armour, _native_balance, dialogue_runtime.table, staged_runtime)
		var source_context: Dictionary = staged_source_adapter.source_context()
		if source_context.has("error"): return str(source_context["error"])
	restored_items.revision = int(world_state["item_revision"])
	if int(lifetime["pending_pickup_id"]) != 0:
		var pickup := restored_items.instance(int(lifetime["pending_pickup_id"]))
		if pickup == null or pickup.location != ItemInstances.Location.GROUND:
			return "pending pickup does not refer to a ground instance"
	var metadata_error := _validate_restored_profile(snap, restored_items)
	if metadata_error != "":
		return metadata_error
	var trigger_states := PackedInt32Array()
	if sim != null and sim.interior != null:
		var raw_states: Variant = snap.get("trigger_states")
		if not sim.interior.triggers.validate_script_triggers(snap.get("script_triggers")):
			return "invalid source-created trigger definitions or coordinate bindings"
		if not (raw_states is Array or raw_states is PackedInt32Array):
			return "trigger_states is not an array"
		if raw_states.size() != sim.interior.triggers.count():
			return "trigger state count does not match the retail world"
		trigger_states.resize(raw_states.size())
		for i in raw_states.size():
			var value: Variant = raw_states[i]
			if not (value is int or value is float):
				return "trigger state %d is not numeric" % i
			if value < 0 or value > 0xffff or value != int(value):
				return "trigger state %d is not a u16 value" % i
			trigger_states[i] = int(value)
	elif snap.has("trigger_states") or snap.has("script_triggers"):
		return "saved raw trigger state requires an initialized world"
	if sim != null and sim.interior != null:
		if not snap.get("actors") is Array:
			return "save has no actor support state"
		for actor: Variant in snap["actors"]:
			if not actor is Dictionary:
				return "save has invalid actor support state"
			var support: Variant = actor.get("support_ref")
			var layer: Variant = actor.get("support_layer")
			if not (support is int or support is float) or not (layer is int or layer is float) \
					or not is_finite(float(support)) or not is_finite(float(layer)) \
					or support != int(support) or layer != int(layer) \
					or not sim.interior.support_is_valid(int(support), int(layer)):
				return "save has an unresolved authored actor support identity"
	# SaveState validates its own fragment contract; the session owns the
	# composite version. Normalize the copy handed down so the fragment
	# validator sees its own version, never the composite's.
	var fragment: Dictionary = snap.duplicate()
	fragment["schema"] = SaveState.SCHEMA
	var session := _as_session_dict()
	var err := SaveState.restore(fragment, session)
	if err != "":
		return err
	items = restored_items
	if staged_source_adapter != null:
		_source_item_adapter = staged_source_adapter
		_source_item_context_pending.clear()
		native_definition_metadata = Callable(_source_item_adapter, "definition")
	player_id = int(session["player_id"])
	_restore_native_world(world_state)
	_sector_current = sector_state["current"]
	_sector_visited = sector_state["visited"]
	ambient.restore(snap["ambient_source"])
	explored_map_cells = restored_exploration
	_rebuild_ambient_actor_ids()
	# C3: hero progression persists with the session.
	hero_level = maxi(1, int(snap.get("hero_level", 1)))
	hero_xp = maxi(0, int(snap.get("hero_xp", 0)))
	hero_skill_points = maxi(0, int(snap.get("hero_skill_points", 0)))
	hero_gold = maxi(0, int(snap.get("hero_gold", 0)))
	opened_containers.clear()
	day_seconds = fposmod(float(snap.get("day_seconds", 8.0 * 3600.0)), 86400.0)
	_map_visibility = restored_map
	map_waypoint_world = Vector2i(int(raw_waypoint[0]),int(raw_waypoint[1]))
	for trigger: Variant in snap.get("opened_containers", []):
		opened_containers[str(trigger)] = true
	hero_base_stk = int(snap.get("hero_base_stk", hero_base_stk))
	hero_base_rephy = int(snap.get("hero_base_rephy", hero_base_rephy))
	hero_base_attributes = PackedInt32Array(snap["hero_base_attributes"])
	hero_attribute_points = PackedInt32Array(snap["hero_attribute_points"])
	hero_skills.clear()
	for skill: Dictionary in snap["hero_skills"]:
		hero_skills.append({"id": int(skill["id"]), "level": int(skill["level"])})
	_hero_items_revision = items.equipment_revision(player_id)
	_hero_stats_level = hero_level
	tick = sim.tick if sim != null else int(snap["tick"])
	tick_hz = sim.tick_hz if sim != null else int(snap["tick_hz"])
	if not trigger_states.is_empty():
		sim.interior.triggers.restore_states(trigger_states)
		sim.interior.triggers.restore_script_triggers(snap["script_triggers"])
	if dialogue_runtime != null:
		var dialogue_error: String = dialogue_runtime.restore(dialogue_state)
		if dialogue_error != "":
			return dialogue_error
	var p := registry.get_actor(player_id)
	game_active = lifetime["game_active"]
	_dialogue_requests.clear()
	for request: Dictionary in lifetime["requests"]:
		_dialogue_requests.append({"definition": str(request["definition"]), "owner_id": int(request["owner_id"]), "handle": str(request["handle"])})
	_talk_command().restore(lifetime["talk"], lifetime_ids)
	pending_pickup_id = int(lifetime["pending_pickup_id"])
	if sim != null and sim.interior != null and p != null:
		if not sim.interior.bind_focus_support(p.support_ref, p.support_layer):
			return "restored focus support could not bind"
		if sim.walk != null:
			sim.walk.interior = sim.interior
			sim.walk.support_ref = p.support_ref
			sim.walk.support_layer = p.support_layer
	# Schema-17 saves predate art recovery timers: their art rows hold only
	# id/level/temp, and the per-frame recovery tick needs kind/total/
	# multiplier/remaining. Rebuild them through the ordinary profile refresh
	# (the same path an equipment change takes); remaining starts at 0, ready.
	for actor_id: int in registry.ids():
		var actor := registry.get_actor(actor_id)
		var arts: Variant = actor.native_runtime.get("combat_arts") if actor != null else null
		if arts is Array and arts.any(func(art: Dictionary) -> bool: return not art.has("remaining")):
			actor.native_profile_revision = -1
			var refresh_error := _refresh_actor_profile(actor)
			if refresh_error != "":
				return refresh_error
	if p != null:
		player_cell = p.cell
		player_hp = p.hp
		player_hp_max = p.hp_max
	return ""

func _validate_hero_inputs(snap: Dictionary) -> String:
	var reason := ItemInstances.validate_snapshot(snap.get(SCHEMA_KEY_ITEMS))
	if not _save_integer(snap.get("player_id"), 0, 9007199254740991):
		return "saved player identity is invalid"
	for field in ["hero_level", "hero_xp", "hero_skill_points", "hero_gold",
			"hero_base_stk", "hero_base_rephy"]:
		var maximum := 65535 if field in ["hero_level", "hero_base_stk", "hero_base_rephy"] \
			else 9007199254740991
		if not _save_integer(snap.get(field), 1 if field == "hero_level" else 0, maximum):
			return "saved hero has an invalid %s" % field
	if reason != "":
		return reason
	for field in ["hero_base_attributes", "hero_attribute_points"]:
		var values: Variant = snap.get(field)
		if not values is Array or values.size() != 6:
			return "saved hero lacks six %s" % field
		for value: Variant in values:
			var maximum := 65535 if field == "hero_base_attributes" else 255
			if not _save_integer(value, 0, maximum):
				return "saved hero has an invalid %s" % field
	var skills: Variant = snap.get("hero_skills")
	if not skills is Array or skills.size() > 8:
		return "saved hero skills are unavailable"
	var seen := {}
	for skill: Variant in skills:
		if not skill is Dictionary or skill.size() != 2 \
				or not _save_integer(skill.get("id"), 1, 255) \
				or not _save_integer(skill.get("level"), 0, 255) \
				or seen.has(int(skill["id"])):
			return "saved hero skills are invalid or duplicated"
		seen[int(skill["id"])] = true
	if not _save_integer(snap.get("next_item_id"), 1, 9007199254740990):
		return "saved item identity watermark is invalid"
	for item: Dictionary in snap[SCHEMA_KEY_ITEMS]:
		if int(item["instance_id"]) >= int(snap["next_item_id"]):
			return "saved item watermark would reuse an existing identity"
	return ""

func _validate_restored_profile(snap: Dictionary, incoming_items: ItemInstances) -> String:
	if not snap.get("actors") is Array or not _save_integer(snap.get("hero_level"), 1, 65535):
		return "saved hero's native actor or level is unavailable"
	# An empty registry has no native actor metadata to mount. Each real actor
	# below still requires its exact mounted creature, balance and equipment.
	if not snap["actors"].is_empty():
		_open_native_readers()
	var actor_ids := {}
	var world: Dictionary = ActorState.decode_source_data(snap["native_world"])
	var all_actors: Array = snap["actors"].duplicate()
	all_actors.append_array(world["retired_actors"])
	for incoming: Variant in all_actors:
		if not incoming is Dictionary or not _save_integer(incoming.get("id"), 1, 9007199254740991):
			return "saved native actor identity is invalid"
		actor_ids[int(incoming["id"])] = true
	for instance: ItemInstances.Instance in incoming_items.all_instances():
		if instance.location in [ItemInstances.Location.INVENTORY, ItemInstances.Location.EQUIPPED] \
				and not actor_ids.has(instance.owner_id):
			return "saved item belongs to an absent actor"
	var npc_hands := {}
	var source_actors := {}
	for source: Dictionary in snap["ambient_source"]["actors"]:
		source_actors[int(source["actor_id"])] = source
	var dialogue: Variant = snap.get("dialogue")
	if dialogue is Dictionary:
		for binding: Dictionary in dialogue["cast_bindings"].values():
			if int(binding["actor_id"]) == 0 or binding["deleted"]:
				continue
			var hands := _equipment_mode(int(binding["main"]), int(binding["off"]))
			if not bool(hands.get("ok", false)):
				return "saved NPC equipment definition is unavailable"
			var id := int(binding["actor_id"])
			if npc_hands.has(id) and npc_hands[id] != int(hands["mode"]):
				return "saved NPC equipment bindings disagree"
			npc_hands[id] = int(hands["mode"])
	for incoming: Variant in all_actors:
		if not incoming is Dictionary:
			return "saved native actor is invalid"
		var type: Variant = incoming.get("native_type")
		var movement: Variant = incoming.get("native_movement")
		var motion: Variant = incoming.get("native_motion")
		if not _save_integer(type, 1, Sacred.Weapons.MAX_TYPE) or not _native_creatures.has(int(type)) \
				or not movement is Dictionary or Movement.validate(movement) != "":
			return "saved actor's native creature/movement inputs are invalid"
		var source_runtime: Variant = ActorState.decode_source_data(incoming.get("native_source", {}).get("runtime"))
		if motion == null and source_runtime is Dictionary and source_runtime.has("motion_admission_error"):
			var source_error := _validate_native_actor_profile(incoming, snap, incoming_items)
			if source_error != "": return source_error
			continue
		var speeds := _native_creatures.speed(int(type))
		if movement["walk_speed"] != speeds.x or movement["run_speed"] != speeds.y \
				or movement["creature_flags"] != _native_creatures.flags_of(int(type)) \
				or movement["game_speed"] != _native_balance.f32(1792) \
				or movement["actor_multiplier"] != 1.0:
			return "saved movement differs from mounted creature/balance metadata"
		if not motion is Dictionary or Common.float64_value(motion.get("multiplier")) != 1.0:
			return "saved qualified actor lacks its actual native control/multiplier"
		var source_profile_error := _validate_native_actor_profile(incoming, snap, incoming_items)
		if source_profile_error != "": return source_profile_error
		if int(incoming.get("id", 0)) == int(snap["player_id"]):
			var skills: Array[Dictionary] = []
			skills.assign(snap["hero_skills"])
			var profile := _derive_hero_profile(incoming_items, int(snap["player_id"]),
				int(type), int(incoming.get("native_flags", 0)),
				PackedInt32Array(snap["hero_base_attributes"]), PackedInt32Array(snap["hero_attribute_points"]),
				skills, int(snap["hero_level"]))
			if profile.has("error"):
				return str(profile["error"])
			if profile["set_counts"] != PackedByteArray(snap["ambient_source"]["hero_set_counts"]):
				return "saved set-count cache disagrees with actual equipped/socketed ownership"
			if movement["percentage"] != int(profile["stats"]["movement"]) \
					or motion.get("weapon_mode") != profile["hand_mode"]:
				return "saved movement/equipment mode disagrees with realized hero inputs"
		elif source_actors.has(int(incoming["id"])):
			var source: Dictionary = source_actors[int(incoming["id"])]
			var profile := _ambient_profile(int(type), int(source["level"]), int(snap["ambient_source"]["difficulty"]))
			if profile.has("error"):
				return str(profile["error"])
			if int(source["source_class"]) != _ambient_class_of(int(type)) \
					or incoming.get("hp_max") != profile["hp_max"] \
					or movement["percentage"] != profile["movement"] \
					or incoming.get("hp") != source["life1232"]:
				return "saved ambient body disagrees with its owned level/life/class profile"
			# Same rule as the hero branch: the hand mode is derived from durable
			# equipment, never taken from saved control metadata. An ambient body
			# is configured with empty hands (_ambient_profile passes 0,0), so a
			# nonzero saved mode can only come from the snapshot itself.
			if int(motion.get("weapon_mode", 0)) != 0:
				return "saved ambient hand mode disagrees with its durable equipment"
		elif npc_hands.has(int(incoming["id"])):
			# A scripted NPC. Its hand mode IS derivable -- from the dialogue cast
			# binding's main/off equipment, collected above. That map was built and
			# then never read, so every save taken while a scripted NPC carried a
			# weapon was refused on load ("no durable equipment"), which made
			# Continue impossible from the opening onward.
			if int(motion.get("weapon_mode", 0)) != int(npc_hands[int(incoming["id"])]):
				return "saved scripted NPC hand mode disagrees with its durable equipment binding"
		else:
			# Neither the hero, an ambient source, nor a scripted NPC: the snapshot
			# carries no durable equipment for this actor, so a nonzero hand mode
			# cannot be derived and must not be trusted.
			if int(motion.get("weapon_mode", 0)) != 0:
				return "saved hand mode has no durable equipment to derive it from"
	return ""

static func _save_integer(value: Variant, minimum: int, maximum: int) -> bool:
	return (value is int or value is float) and is_finite(float(value)) \
		and value >= minimum and value <= maximum and value == int(value)

## The fragment stages NEW controls against mounted metadata before changing
## the registry. It cannot restore a captured pointer or mutate a live control.
func _restore_motion(incoming: Dictionary, state: Dictionary) -> Variant:
	_open_native_readers()
	var type := int(incoming["native_type"])
	var body := _motion_models.index_of(_native_items.name_of(type))
	if body < 0 or state.get("model_entry") != body \
			or Common.float64_value(state.get("game_speed")) != _native_balance.f32(1792):
		return {"error": "saved native motion differs from mounted creature/balance metadata"}
	var motion := ActorMotion.new()
	var reason := motion.configure(_motion_models, body, int(state["weapon_mode"]),
		int(state["mode"]), _native_balance.f32(1792), 1.0)
	return motion if reason == "" else {"error": reason}


## The hero's RecordStore id: the first real static-art definition with
## tiles > 0, the same derivation main.gd's default path uses (transcribed
## here so renderless sessions match the rendered path exactly).
static func _hero_record_id(install_path: String) -> int:
	var items := Sacred.Items.new(Sacred.Pak.new(install_path.path_join("pak/items.pak")))
	var mixed := Sacred.Mixed.new(Sacred.Pak.new(install_path.path_join("pak/mixed.pak")))
	var records := RecordStore.new(items, mixed)
	var source := 1
	while source < records.count():
		var id := RecordStore.make_id(RecordStore.KIND_STATIC_ART, source)
		var d := records.def(id)
		if not d.is_empty() and int(d.get("tiles", 0)) > 0:
			return id
		source += 1
	push_error("GameSession: no mixed.pak entry with tiles > 0 found")
	return 0

func _constructor_runtime(reference: int, type: int, source_class: int,
		flags20: int, flags500: int, flags512: int) -> Dictionary:
	# 816B34C/815F812/81EAA96: ordinary unlinked constructor fields.
	var runtime := {"reference": reference, "class": source_class, "flags": flags20,
		"flags500": flags500, "flags512": flags512, "flags696": 0,
		"flags177": 0, "flags179": 0, "block_flags": 0,
		"linked_ref": 0, "owner_ref": 0, "multiplayer": false,
		"allocated": PackedInt32Array([0,0,0,0,0,0]), "effects": [],
		"combat_arts": [], "weapon_mode": 0, "ranged": false,
		"second_hand": false, "shield": false, "life_owner_matches": true,
		"life_authority": registry.get_actor(player_id).native_reference if player_id != 0 else reference,
		"speed528": 1.0, "multiplier713": 1.0, "action_gate607": 0,
		"group": 0, "secondary": 0, "class5_state": 0, "signed1258": 0,
		"origin": "constructor", "level": 1, "source_type": type, "hp_cache": 0,
		"action96": 0, "dialogue581": 0, "flags695": 0,
		"relations924": PackedInt32Array(), "state336": 0, "state338": 0,
		"primary_interval516": PackedFloat32Array([0.3])[0] if source_class == 1 and reference <= 16 else 5.0,
		"primary_clock520": 0.0}
	runtime.merge(NativeCorpseMetadata.initial_runtime(), true)
	return runtime

func _native_equipment(actor: ActorState, container: ItemInstances = items) -> Dictionary:
	var equipped: Array[Dictionary] = []
	var first := 0
	var second := 0
	for slot in ItemInstances.NATIVE_WORN_SLOTS:
		for instance: ItemInstances.Instance in container.all_instances():
			if instance.owner_id != actor.id or instance.location != ItemInstances.Location.EQUIPPED or instance.slot != slot:
				continue
			var row := _native_items.weapon_row_of(instance.definition_id)
			if row < 0 or instance.native_inline.size() != 130:
				return {"error": "native worn item lacks its descriptor/realized payload"}
			var socket_categories := PackedInt32Array()
			var socket_sets := PackedInt32Array()
			for payload: PackedByteArray in instance.native_modifiers:
				var identity := payload.decode_s32(0)
				var socket_row := _native_items.weapon_row_of(identity)
				if socket_row < 0:
					return {"error": "native socket identity lacks its source descriptor"}
				socket_categories.append(_native_items.category_of(identity))
				socket_sets.append(_native_weapons.source_set(socket_row))
			equipped.append({"native_inline": instance.native_inline,
				"native_modifiers": instance.native_modifiers, "category": _native_items.category_of(instance.definition_id),
				"set_id": _native_weapons.source_set(row), "movement_penalty": _movement_penalty(instance.definition_id),
				"native_modifier_categories": socket_categories, "native_modifier_set_ids": socket_sets})
			if slot == 13: first = instance.definition_id
			if slot == 12: second = instance.definition_id
	var hand := _equipment_mode(first, second)
	if not hand.get("ok", false):
		return {"error": hand.get("error", "native worn mode unavailable")}
	return {"equipped": equipped, "first": first, "second": second, "hand": hand}

func _profile_inputs(actor: ActorState, equipment: Dictionary, container: ItemInstances = items) -> Dictionary:
	var inputs := actor.native_runtime.duplicate(true)
	inputs["reference"] = actor.native_reference
	inputs["flags"] = actor.native_flags
	inputs["weapon_mode"] = int(equipment["hand"]["mode"])
	inputs["ranged"] = int(equipment["hand"]["mode"]) in [1,7]
	inputs["second_hand"] = int(equipment["second"]) != 0
	if inputs["second_hand"]:
		for instance: ItemInstances.Instance in container.all_instances():
			if instance.owner_id == actor.id and instance.location == ItemInstances.Location.EQUIPPED and instance.slot == 12:
				inputs["second_hand_subtype"] = int(instance.native_inline[5])
	inputs["shield"] = int(equipment["second"]) != 0 and _native_items.category_of(int(equipment["second"])) == 13
	inputs["hostile_to_current_hero"] = _hostile_to_hero(actor)
	if _art_data != null and _art_data.found:
		inputs["art_definitions"] = _art_data.profile_definitions()
		inputs["art_skill_targets"] = _art_data.skill_art_targets()
	if actor.id == player_id:
		inputs["allocated"] = hero_attribute_points.duplicate()
		inputs["base_attributes"] = hero_base_attributes.duplicate()
		inputs["skills"] = hero_skills.duplicate(true)
		inputs["level"] = hero_level
	return inputs

func _refresh_actor_profile(actor: ActorState) -> String:
	if actor.native_runtime.is_empty():
		return "actor lacks its creation-origin native runtime"
	var level := hero_level if actor.id == player_id else int(actor.native_runtime["level"])
	if actor.native_profile_revision == items.equipment_revision(actor.id) and actor.native_profile_level == level and not actor.native_profile.is_empty():
		return ""
	if actor.native_runtime.get("origin") == "ambient":
		var profile := _ambient_profile(actor.native_type, level)
		if profile.has("error"): return str(profile["error"])
		actor.native_profile = profile.duplicate(true)
		actor.native_profile_revision = items.equipment_revision(actor.id)
		actor.native_profile_level = level
		return ""
	var equipment := _native_equipment(actor)
	if equipment.has("error"):
		return str(equipment["error"])
	var inputs := _profile_inputs(actor, equipment)
	var profile := ActorStats.native_profile(_native_creatures, actor.native_type, level,
		_native_balance, ambient.difficulty, equipment["equipped"], inputs)
	if profile.has("error"):
		return str(profile["error"])
	var old_max := actor.hp_max
	actor.hp_max = int(profile["hp_max"])
	if old_max == 0:
		actor.hp = actor.hp_max
	else:
		actor.hp = mini(actor.hp, actor.hp_max)
	inputs["hp_cache"] = mini(actor.hp_max, int(inputs["hp_cache"]))
	inputs.erase("art_definitions")
	inputs.erase("art_skill_targets")
	inputs["combat_arts"] = profile["combat_arts"]
	actor.native_runtime = inputs
	actor.native_profile = profile
	actor.native_profile_revision = items.equipment_revision(actor.id)
	actor.native_profile_level = level
	var reason := _configure_native_actor(actor, actor.native_type, int(profile["movement"]),
		actor.native_movement.mode if actor.native_movement.configured else (2 if actor.id == player_id else 1),
		int(equipment["first"]), int(equipment["second"]))
	if actor.id == player_id:
		player_hp = actor.hp
		player_hp_max = actor.hp_max
	return reason

func is_hostile(actor_id: int) -> bool:
	var actor := registry.get_actor(actor_id)
	var hero := registry.get_actor(player_id)
	if actor == null or hero == null or actor.id == hero.id or actor.native_runtime.is_empty():
		return false
	return _native_alive(actor) and _hostile_to_hero(actor)

func _hostile_to_hero(actor: ActorState) -> bool:
	var hero := registry.get_actor(player_id)
	return actor != null and hero != null and actor.id != hero.id \
		and _native_factions != null and _native_factions.found \
		and not actor.native_runtime.is_empty() and not hero.native_runtime.is_empty() \
		and _native_factions.hostile(int(actor.native_runtime["class"]), int(hero.native_runtime["class"]))

func _source_level(entry: Dictionary, draw: Callable) -> Dictionary:
	var creation: Dictionary = entry["creation"]
	var explicit := int(creation["explicit_level"])
	if explicit == 1000:
		# CreateNPC case31: literal1000 sets flags500|0x80000 and calls 819AE9A(actor,1,0).
		# provisional (parity-ledger): level-linkage effect beyond initial level 1.
		return {"level": 1, "default_level": false, "flags500": 0x80000}
	if explicit != 0:
		return {"level": explicit, "default_level": false}
	var level := hero_level
	var band := _source_levels.band_at_cell(entry["cell"])
	var difficulty_index := Sacred.Balance.difficulty_index(ambient.difficulty)
	if band.x > 0 and band.y > 0:
		var lo := band.x + _native_balance.i32(1932 + difficulty_index * 4)
		var hi := band.y + _native_balance.i32(2448 + difficulty_index * 4)
		if level < lo: level = lo
		elif level > hi: level = hi
		else: level += int(draw.call()) % 2
	var extra := int(Combat.skill_rating(0.0, float(_native_minutes()), 120.0, 50.0) * 0.1)
	if ambient.hero_set_counts.size() > 28 and ambient.hero_set_counts[28] > 5:
		extra = int(float(extra) + [1.0,1.34,1.67,2.0,2.3399999][ambient.difficulty])
	var percentage := _native_balance.i32(4540 + difficulty_index * 4)
	var addition := _native_balance.i32(4564 + difficulty_index * 4)
	level = maxi(1, int((1.0 + float((percentage + extra) & 0xffffffff) * 0.0099999998) * level + addition + 0.5))
	return {"level": level, "default_level": true}

func _realization_metadata(ewt: int, stat_type: int) -> Dictionary:
	var reason := _bind_source_adapters(false, false)
	if reason != "": return {"error": reason}
	return _source_item_adapter.realization_metadata(ewt, stat_type)

func _realization_readers(descriptor: PackedByteArray) -> Dictionary:
	var type := descriptor.decode_u32(0)
	var lookup := type
	if (lookup > 6500 and lookup < 7999) or (lookup > 2000 and lookup < 2999):
		lookup = _native_weapons.parent_type(_native_items.weapon_row_of(lookup))
	var records := _native_wpmod.records_for_item(lookup)
	if records.is_empty():
		return {"error": "authored item lacks its first source wpmod record"}
	var ewt := _native_wpmod.field(records[0], 38)
	var metadata := _realization_metadata(ewt, type)
	if metadata.has("error"):
		return metadata
	var thresholds: Array = metadata["rarity_thresholds"] if native_rarity_thresholds.is_empty() else native_rarity_thresholds
	metadata.merge({"items": _native_items, "weapons": _native_weapons,
		"wpmod": _native_wpmod, "balance": _native_balance, "difficulty": ambient.difficulty,
		"rarity_thresholds": thresholds}, true)
	return metadata

func materialize_source_actors(quest_id: int) -> String:
	if quest_log == null or dialogue_runtime == null or sim == null or sim.interior == null:
		return "source actor creation requires the session script/world owners"
	_open_native_readers()
	var adapter_error := _bind_source_adapters()
	if adapter_error != "": return adapter_error
	var group_error := _validate_live_source_groups()
	if group_error != "": return group_error
	var bootstrap_declarations: Dictionary = {}
	var actor_bindings: Dictionary = {}
	var pending_births: Array[Dictionary] = []
	for entry: Dictionary in quest_log.cast:
		if entry.get("deleted", false):
			continue
		var declaration: Dictionary = entry["creation"]
		var callback := str(declaration["death_callback"])
		var procedure: Dictionary = dialogue_runtime.table.procedure(callback) if not callback.is_empty() else {}
		var selected := not procedure.is_empty() and int(procedure.get("quest", -1)) == quest_id
		var executed_creation := not bool(entry.get("bootstrap", false))
		if not selected and not executed_creation:
			continue # Unselected bootstrap declarations are not executed births.
		# Bootstrap imports are declarations of one creation each. An executed
		# NON_UNIQUE sector instruction can legitimately create again on reentry;
		# its source offset is provenance, not a global lifetime identity.
		if bool(entry.get("bootstrap", false)):
			var offset := int(declaration["source_offset"])
			if bootstrap_declarations.has(offset):
				return "source actor declaration duplicates its bootstrap creation-origin record"
			bootstrap_declarations[offset] = true
		var actor_id := int(entry["actor_id"])
		if actor_id != 0:
			var actor := registry.get_actor(actor_id)
			if actor == null or actor_bindings.has(actor_id) \
					or actor.native_runtime.get("handle") != entry["handle"] \
					or actor.native_runtime.get("source_offset") != declaration["source_offset"] \
					or actor.native_runtime.get("creation_tags") != declaration["tags"]:
				return "source actor declaration lost or duplicates its creation-origin binding"
			actor_bindings[actor_id] = true
		var declared_group := _source_creation_group(declaration)
		if declared_group.has("error"): return str(declared_group["error"])
		if int(entry["actor_id"]) == 0:
			pending_births.append({"entry": entry, "selected": selected})
	native_encounter_quest = quest_id
	for birth: Dictionary in pending_births:
		var reason := _materialize_source_entry(birth["entry"], bool(birth["selected"]))
		if reason != "": return reason
	return ""

## Whole-hook admission shadows the same constructor, item allocator and RNG
## as execution. FillSector advances these cursors too, in bytecode order.
func source_birth_admission(state: RefCounted) -> Dictionary:
	return {"state": state, "items": items, "next_id": registry.next_id(),
		"next_reference": native_next_reference, "thresholds": native_rarity_thresholds.duplicate()}

func source_callback_selected(entry: Dictionary) -> bool:
	var callback := str(entry["creation"]["death_callback"])
	var procedure: Dictionary = dialogue_runtime.table.procedure(callback) \
		if dialogue_runtime != null and not callback.is_empty() else {}
	return not procedure.is_empty() and int(procedure.get("quest", -1)) == native_encounter_quest

func _materialize_source_entry(entry: Dictionary, selected: bool,
		admission: Dictionary = {}, prepared: Dictionary = {}) -> String:
	if not prepared.is_empty():
		return _commit_source_entry(entry, selected, prepared)
	if sim == null or sim.interior == null:
		return "source actor creation requires its owned world support"
	_open_native_readers()
	var adapter_error := _bind_source_adapters(false, admission.is_empty())
	if adapter_error != "": return adapter_error
	var declared_group := _source_creation_group(entry["creation"])
	if declared_group.has("error"): return str(declared_group["error"])
	var declaration: Dictionary = entry["creation"]
	var type := int(entry["creature"])
	if native_source_context.has("corpse_object_population"):
		var producer: Dictionary = NativeObjectPopulation.admit_producer(native_source_context,
			"ordinary_creature", type, _native_items)
		if producer.has("error"): return str(producer["error"])
	var source_class := _ambient_class_of(type)
	if source_class < 0: return "source actor lacks its owned creature/class join"
	var layer := int(entry.get("layer", 0))
	var birth_cell := Movement.native_cell(entry["spawn_world"])
	var support := sim.interior.initial_support_ref(birth_cell, type, layer)
	# Native initial placement promotes admitted base1/2 to child1.
	if layer == 0 and support != 0:
		layer = 1
	if not sim.interior.support_is_valid(support, layer):
		return "source actor has unresolved authored support"
	if admission.is_empty() and registry.count() >= ActorRegistry.MAX_ACTORS:
		return "source actor registry capacity refused"
	var random_state: RefCounted = ambient.copy() if admission.is_empty() else admission["state"].copy()
	var heading_draw := int(random_state.draw()) % 361
	var choice := int(random_state.draw()) % 6
	var bias := float(int(random_state.draw()) % 100 - 49) * 0.1
	var source_level := _source_level(entry, random_state.draw)
	if source_level.has("error"): return str(source_level["error"])
	var reference := native_next_reference if admission.is_empty() else int(admission["next_reference"])
	var next_reference := reference + 1
	var actor := ActorState.new()
	actor.id = registry.next_id() if admission.is_empty() else int(admission["next_id"])
	actor.native_type = type
	actor.native_reference = reference
	actor.native_flags = (0x10000000 if entry.get("bootstrap", false) else 0) \
		| (0x400000 if _native_items.category_of(type) in [2,3,32] else 0) \
		| (0x800 if (_native_items.draw_flags(type) & 0x1000000) != 0 else 0)
	var flags500 := _source_creation_flags(declaration["tags"]) | int(source_level.get("flags500", 0))
	actor.native_runtime = _constructor_runtime(reference, type, source_class, actor.native_flags, flags500, 0)
	actor.native_runtime["origin"] = "authored"
	actor.native_runtime["group"] = int(declaration["group"])
	actor.native_runtime["level"] = int(source_level["level"])
	actor.native_runtime["default_level"] = bool(source_level["default_level"])
	actor.native_runtime["source_offset"] = int(declaration["source_offset"])
	actor.native_runtime["creation_tags"] = declaration["tags"].duplicate(true)
	actor.native_runtime["handle"] = str(entry["handle"])
	actor.native_runtime["constructor_choice1388"] = choice
	actor.native_runtime["constructor_bias520"] = bias
	actor.native_runtime["primary_clock520"] = PackedFloat32Array([bias])[0]
	actor.cell = Movement.world_to_cell(entry["spawn_world"])
	actor.support_ref = support
	actor.support_layer = layer
	var heading := int(declaration["heading"])
	actor.facing = Vector2.from_angle(deg_to_rad(float(heading_draw if heading < 0 else heading)))
	actor.native_movement.bind_native_position(entry["spawn_world"], actor.facing)
	var staged := _stage_items(items if admission.is_empty() else admission["items"])
	var thresholds: Array = native_rarity_thresholds.duplicate() if admission.is_empty() else admission["thresholds"].duplicate()
	for definition: int in [int(entry["main"]), int(entry["off"])]:
		if definition == 0: continue
		var descriptor := _native_weapons.native_payload(_native_items.weapon_row_of(definition))
		if descriptor.size() != 130: return "authored hand has no native constructor payload"
		var realization := {"native_inline": descriptor, "native_modifiers": [], "instance_flags": 2}
		if not declaration["suppress_realization"] and source_class != 1:
			var readers := _realization_readers(descriptor)
			if readers.has("error"): return str(readers["error"])
			if thresholds.is_empty(): thresholds = readers["rarity_thresholds"].duplicate()
			readers["rarity_thresholds"] = thresholds
			var variant := int(random_state.draw()) % 4
			var rarity := int(random_state.draw()) % 4
			realization = NativeRealization.realize(int(source_level["level"]), rarity,
				descriptor.decode_u32(0), variant, descriptor, false, 2, false, 0, readers, random_state.draw)
			if realization.has("error"): return str(realization["error"])
			thresholds = realization["rarity_thresholds"]
		var item_id := staged.import_record({"definition_id": definition, "source_type": definition,
			"source_ref": next_reference, "source_flags": int(realization["instance_flags"]),
			"source_relation": reference, "native_inline": realization["native_inline"],
			"native_modifiers": realization["native_modifiers"], "native_state": {"realization": realization}},
			ItemInstances.Location.INVENTORY, actor.id)
		next_reference += 1
		if item_id == 0: return staged.error
		var slot := _native_slot(actor, staged.instance(item_id), staged)
		if slot < 0: return "authored hand failed native slot admission"
		var equip_error := staged.transfer(item_id, ItemInstances.Location.EQUIPPED, actor.id, slot)
		if equip_error != "": return equip_error
		staged.instance(item_id).source_relation = reference
	var equipment := _native_equipment(actor, staged)
	if equipment.has("error"): return str(equipment["error"])
	var inputs := _profile_inputs(actor, equipment, staged)
	inputs["hostile_to_current_hero"] = _native_factions.hostile(source_class, ambient.hero_source_class)
	var profile := ActorStats.native_profile(_native_creatures, type, int(source_level["level"]),
		_native_balance, ambient.difficulty, equipment["equipped"], inputs)
	if profile.has("error"): return str(profile["error"])
	var reason := _configure_native_actor(actor, type, int(profile["movement"]), 1,
		int(equipment["first"]), int(equipment["second"]))
	if reason != "":
		inputs["motion_admission_error"] = reason
		actor.native_motion = null
	actor.native_runtime = inputs
	actor.native_profile = profile
	actor.native_profile_revision = staged.equipment_revision(actor.id)
	actor.native_profile_level = int(source_level["level"])
	actor.hp_max = int(profile["hp_max"])
	actor.hp = actor.hp_max
	actor.native_runtime["hp_cache"] = actor.hp
	actor.flags = ActorState.FLAG_ALIVE
	var plan := {"actor": actor, "items": staged, "rng_state": random_state.rng_state,
		"next_reference": next_reference, "thresholds": thresholds,
		"start_reference": reference, "start_rng_state": ambient.rng_state if admission.is_empty() else admission["state"].rng_state}
	if not admission.is_empty():
		admission["state"].rng_state = random_state.rng_state
		admission["items"] = staged
		admission["next_id"] = actor.id + 1
		admission["next_reference"] = next_reference
		admission["thresholds"] = thresholds
		prepared.merge(plan)
		return ""
	return _commit_source_entry(entry, selected, plan)

func _commit_source_entry(entry: Dictionary, selected: bool, plan: Dictionary) -> String:
	var actor: ActorState = plan["actor"]
	var declaration: Dictionary = entry["creation"]
	if int(entry["actor_id"]) != 0 or registry.next_id() != actor.id \
			or native_next_reference != int(plan["start_reference"]) \
			or ambient.rng_state != int(plan["start_rng_state"]) \
			or actor.native_runtime["handle"] != entry["handle"] \
			or actor.native_runtime["creation_tags"] != declaration["tags"] \
			or actor.native_runtime["source_offset"] != declaration["source_offset"]:
		return "source birth lost its admitted declaration/allocator/RNG order"
	var adapter_error := _bind_source_adapters()
	if adapter_error != "": return adapter_error
	registry._by_id[actor.id] = actor
	registry._ids.append(actor.id)
	registry._next_id = actor.id + 1
	_register_source_group(int(declaration["group"]), actor.native_reference)
	items = plan["items"]
	ambient.rng_state = int(plan["rng_state"])
	native_next_reference = int(plan["next_reference"])
	native_rarity_thresholds = plan["thresholds"]
	if (_source_creation_flags(declaration["tags"]) & 1) != 0:
		_wake_source_group_member(actor)
		# LGPCreateNPC:4634-4635 changes516 AFTER WakeUp copied the old516.
		actor.native_runtime["primary_interval516"] = 2.5
	quest_log.bind_actor(str(entry["handle"]), actor.id)
	_stamp_native_cell(actor, true)
	if selected:
		native_callbacks.append({"actor_id": actor.id, "source_ref": actor.native_reference,
			"procedure": str(declaration["death_callback"]), "source_offset": int(declaration["source_offset"])})
	return ""

static func _source_creation_group(declaration: Dictionary) -> Dictionary:
	if not declaration.get("group") is int or declaration["group"] < 0 \
			or declaration["group"] > 0xffffffff or not declaration.get("tags") is Array:
		return {"error": "source creation lacks its owned integer tag17 group"}
	var group := 0
	for tag: Variant in declaration["tags"]:
		if not tag is Array or tag.is_empty() or not tag[0] is int:
			return {"error": "source creation group has malformed argument framing"}
		if int(tag[0]) == 17:
			if tag.size() != 2 or not tag[1] is int or tag[1] < 0 or tag[1] > 0xffffffff:
				return {"error": "source creation tag17 is not an actual DWORD group"}
			group = int(tag[1])
	return {"group": group} if declaration["group"] == group else \
		{"error": "source creation group differs from its original tag17"}

## LGPCreateNPC v184 is authored flags500, and replaces the constructor value.
## Low-word options replace, rather than OR, previous low-word options.
static func _source_creation_flags(tags: Array) -> int:
	var flags := 0
	var see_callback := false
	for tag: Array in tags:
		match int(tag[0]):
			18: flags = (flags & 0xffff0000) | 1
			19: flags = (flags & 0xffff0000) | 2
			20: flags &= 0xffff0000
			43: flags = (flags & 0xffff0000) | 8
			46: flags = (flags & 0xffff0000) | 0x10
			47, 49: flags = (flags & 0xffff0000) | 0x40
			48: flags = (flags & 0xffff0000) | 0x20
			50: flags = (flags & 0xffff0000) | 0x80
			66: flags = (flags & 0xffff0000) | 0x400
			67: flags = (flags & 0xffff0000) | 0x800
			68: flags = (flags & 0xffff0000) | 0x1000
			69: flags |= 0x2000
			70: flags = (flags & 0xffff0000) | 0x4000
			76: flags = (flags & 0xffff0000) | 0x8000
			80: flags |= 0x10000
			96: see_callback = true
			116: flags |= 0x8000000
			133: flags = (flags & 0xfdff0000) | 0x2000000
			138: flags = (flags & 0xefff0000) | 0x10000000
	return flags | (0x400000 if see_callback else 0)

## 82EC3CE: source WakeUp, not an implicit per-frame hostile wake.
func _wake_source_group_member(actor: ActorState) -> void:
	if (int(actor.native_runtime["flags512"]) & 0x40000) != 0: return
	if actor.native_movement.state252 == 0 and actor.native_movement.substate254 == 0:
		actor.native_runtime["primary_clock520"] = actor.native_runtime["primary_interval516"]
		actor.native_movement.substate254 = 1

## 82C296C: script+29968 owns vectors of native references, never registry IDs.
## The bounded lane has no group reassignment/removal; native creation references
## are monotonic, so source append order is also the ascending reference order.
func _register_source_group(group: int, reference: int) -> void:
	if group == 0: return
	var groups: Dictionary = native_source_context["groups29968"]
	if not groups.has(group): groups[group] = []
	var members: Array = groups[group]
	if not members.has(reference): members.append(reference)

static func _validate_source_groups(groups: Variant, expected: Dictionary) -> String:
	if not groups is Dictionary or groups.size() != expected.size():
		return "native script29968 group map differs from source actor memberships"
	var seen: Dictionary = {}
	for group: Variant in groups:
		if not group is int or group <= 0 or group > 0xffffffff \
				or not expected.has(group) or not groups[group] is Array:
			return "native script29968 group key/vector is malformed"
		var members: Array = groups[group]
		if members.size() > 1000 or members.is_empty():
			return "native script29968 group vector exceeds its reachable source framing"
		for reference: Variant in members:
			if not reference is int or reference <= 0 or seen.has(reference):
				return "native script29968 membership reference is malformed/duplicated"
			seen[reference] = true
		var ordered: Array = expected[group]
		ordered.sort()
		if members != ordered:
			return "native script29968 lost original source-reference membership/order"
	return ""

func _validate_live_source_groups() -> String:
	var expected: Dictionary = {}
	for actor_id: int in registry.ids():
		var actor := registry.get_actor(actor_id)
		if actor.native_reference == 0: continue
		var group: Variant = actor.native_runtime.get("group")
		if not group is int or group < 0 or group > 0xffffffff:
			return "source actor lacks its actual integer group585"
		if group == 0: continue
		if not expected.has(group): expected[group] = []
		expected[group].append(actor.native_reference)
	return _validate_source_groups(native_source_context.get("groups29968"), expected)

func _actor_by_source_reference(reference: int) -> ActorState:
	for actor_id: int in registry.ids():
		var actor := registry.get_actor(actor_id)
		if actor.native_reference == reference: return actor
	return null

## 825D1AC/825CB68 read primary+260 before secondary+344. Engine identities
## are resolved explicitly at this boundary; no source-reference/ID alias.
func _source_group_target(actor: ActorState) -> Dictionary:
	var target_id := 0
	if actor.native_movement.state252 in [4, 8]:
		target_id = actor.native_target_id
	elif int(actor.native_runtime["state336"]) in [3, 5]:
		if int(actor.native_runtime["state336"]) == 5:
			return {"error": "825D1AC secondary5 requires the source ranged action344 owner"}
		target_id = actor.native_melee.target_id
	elif actor.native_movement.state252 in [6, 11]:
		return {"error": "825D1AC primary6/11 requires its source action344 owner"}
	if target_id == 0: return {"reference": 0}
	var target := registry.get_actor(target_id)
	return {"reference": target.native_reference} if target != null and target.native_reference > 0 else \
		{"error": "native group target lost its genuine source-reference join"}

func _choose_source_group_target(group: int, caller_reference: int) -> Dictionary:
	var members: Array = native_source_context["groups29968"].get(group, [])
	for reference: int in members:
		if reference == caller_reference: continue
		var member := _actor_by_source_reference(reference)
		if member == null: return {"error": "825D1AC group vector names an absent source actor"}
		var target := _source_group_target(member)
		if target.has("error") or int(target["reference"]) != 0: return target
	return {"reference": 0}

func _source_group_combat_mode(actor: ActorState) -> int:
	# 819BA46 is the actual ranged descriptor decision retained by profile inputs.
	return 8 if actor.native_runtime["ranged"] else 4

## 825CB68(group,0,sourceRef), in vector order. Native command256 does not
## replace an already retained primary4/8 target with substate zero.
func _alert_source_group(group: int, caller_reference: int) -> String:
	var caller := _actor_by_source_reference(caller_reference)
	var hero := registry.get_actor(player_id)
	if caller == null or hero == null: return "825CB68 lacks its caller/current hero source reference"
	var retained := _source_group_target(caller)
	if retained.has("error"): return str(retained["error"])
	var target_reference := int(retained["reference"])
	var members: Array = native_source_context["groups29968"].get(group, [])
	for reference: int in members:
		if reference == caller_reference: continue
		var member := _actor_by_source_reference(reference)
		if member == null: return "825CB68 group vector names an absent source actor"
		if int(member.native_runtime["life_authority"]) != hero.native_reference \
				or member.native_movement.state252 != 0:
			continue
		if target_reference == 0 and _native_alive(caller):
			_wake_source_group_member(member)
			continue
		if (int(member.native_runtime["flags512"]) & 0x10) != 0: continue
		if (member.native_flags & 2) == 0 and int(member.native_runtime["linked_ref"]) != 0:
			return "native group command256 requires its source linked-owner controllability guard"
		var target := _actor_by_source_reference(target_reference if target_reference != 0 else hero.native_reference)
		if target == null: return "native group command256 lost its source target reference"
		member.native_movement.state252 = 8 if (int(member.native_runtime["flags512"]) & 0x600000) != 0 else _source_group_combat_mode(member)
		member.native_movement.substate254 = 0
		member.native_target_id = target.id
	return ""

## cCreature update00015:21175-21373 advances the native516/520 timer AFTER
## primary/secondary dispatch. Only source flags activate idle decisions.
func _advance_source_group_scheduler(actor: ActorState, elapsed: float) -> void:
	if int(actor.native_runtime["group"]) == 0: return
	var runtime := actor.native_runtime
	var interval := float(runtime["primary_interval516"])
	var clock := float(runtime["primary_clock520"])
	if (actor.native_flags & 0x100000) == 0:
		if clock < -150.0: clock = 0.0
		if interval > 150.0: interval = 5.0
		clock = PackedFloat32Array([clock + elapsed])[0]
	if clock > interval:
		while clock > interval:
			clock = PackedFloat32Array([clock - interval])[0]
			if clock > 10.0 * interval: clock = 0.0
		if actor.native_reference != registry.get_actor(player_id).native_reference \
				and actor.native_movement.state252 == 0 and actor.native_movement.substate254 == 0:
			for mask: int in [3, 0x408]:
				if (int(runtime["flags500"]) & mask) != 0:
					actor.native_movement.substate254 = 1
					clock = PackedFloat32Array([float(ambient.draw() % 31) * -0.1 + clock + 1.5])[0]
					break
	runtime["primary_interval516"] = interval
	runtime["primary_clock520"] = clock

## 81A7CF8 plus819459A:27342-27368. Balance offsets include the binary
## header DWORD: flt_8B89DC8/8B89DD0 are UnterExpAnteil/UnterExpVoll.
func _source_group_confidence(actor: ActorState, target: ActorState) -> bool:
	var index := Sacred.Balance.difficulty_index(ambient.difficulty)
	var native_level := int(actor.native_runtime["level"])
	var addition := _native_balance.i32(4564 + index * 4) & 0xffffffff
	var effective := 1.1
	if native_level > addition:
		effective = float(native_level - addition) \
			/ (float(_native_balance.i32(4540 + index * 4)) * 0.0099999998 + 1.0) + 0.5
	var level := int(1.1 if effective < 1.0 else effective)
	var target_level := hero_level if target.id == player_id else int(target.native_runtime["level"])
	var ratio := float(level + 9) / float(target_level + 9)
	var lower := float(target_level + 6) / float(target_level + 9)
	if target_level > 10:
		lower = _native_balance.f32(2476) if target_level <= 91 else \
			float(target_level - 6) / float(target_level + 9)
	var upper := _native_balance.f32(2484)
	return not (ratio <= lower or (ratio - lower) / (upper - lower) <= 0.04)

## Idle primary819459A admission, not the bare port hostility/LOS shortcut.
## Selected authored bodies begin flags500=0 and therefore consume no group
## decision draws until a real source command/recipient changes their state.
func _tick_source_group_primary(actor: ActorState) -> String:
	if int(actor.native_runtime["group"]) == 0 or actor.native_movement.state252 != 0:
		return ""
	var runtime := actor.native_runtime
	var hero := registry.get_actor(player_id)
	if hero == null or int(runtime["life_authority"]) not in [0, hero.native_reference] \
			or (actor.native_flags & 0x100000) != 0 or (int(runtime["flags512"]) & 0x40000) != 0:
		return ""
	if int(runtime["state338"]) > 99 or actor.native_movement.substate254 != 1 \
			or (int(runtime["flags500"]) & 0x1006dcfb) == 0:
		actor.native_movement.substate254 = 0
		return ""
	var delta := actor.native_movement.world_position - hero.native_movement.world_position
	if absi(delta.x) > 1500 or absi(delta.y) > 1000:
		runtime["primary_clock520"] = -3.0
		actor.native_movement.substate254 = 0
		return ""
	var flags := int(runtime["flags500"])
	if (flags & 1) == 0 or int(runtime["state336"]) in [3, 5]:
		if (flags & 2) != 0:
			var chosen := _choose_source_group_target(int(runtime["group"]), actor.native_reference)
			if chosen.has("error"): return str(chosen["error"])
			var reference := int(chosen["reference"])
			if reference != 0:
				if ambient.draw() % 3 == 2: reference = hero.native_reference
				var target := _actor_by_source_reference(reference)
				if target == null: return "819459A group selector lost its chosen native target"
				actor.native_movement.state252 = _source_group_combat_mode(actor)
				actor.native_movement.substate254 = 0
				actor.native_target_id = target.id
		elif (flags & 0x1006dcf8) != 0:
			return "819459A noncombat primary2 decision is outside selected ordinary group combat"
		actor.native_movement.substate254 = 0
		return ""
	# The approved actors have no relation924, linked target or class-specific
	# alternate population. Do not fabricate those native candidate/flee arms.
	if (flags & ~1) != 0 or not runtime["relations924"].is_empty():
		return "819459A alternate group candidate flags/relations are outside selected source actors"
	var distance := HandMode.raw_distance(actor.native_movement.world_position, hero.native_movement.world_position)
	var candidate_scan: bool = ambient.draw() % 3 == 2 # 00015:27174, only this branch.
	if candidate_scan:
		var source_sector := Movement.native_cell(actor.native_movement.world_position) / Sacred.SECT
		var hero_sector := Movement.native_cell(hero.native_movement.world_position) / Sacred.SECT
		var hero_target := _source_group_target(hero)
		if hero_target.has("error"): return str(hero_target["error"])
		if source_sector == hero_sector and distance <= 799 and int(hero_target["reference"]) != 0 \
				and _native_alive(hero) and _hostile_to_hero(actor):
			ambient.draw() # 27222 rand%3 chooses the already retained current hero.
	var radius := (HandMode.body_radius(actor.native_type, int(runtime["weapon_mode"])) \
		+ HandMode.body_radius(hero.native_type, int(hero.native_runtime["weapon_mode"]))) / 2
	if not _source_group_confidence(actor, hero) and distance > radius:
		actor.native_movement.substate254 = 0
		if ambient.draw() % 3 == 2:
			return "819459A selected81A2336 flee requires its source noncombat route/task owner"
		return ""
	if distance > 799 or not _native_alive(hero) or not _hostile_to_hero(actor):
		actor.native_movement.substate254 = 0
		return ""
	var visibility := _native_los(actor, hero)
	if visibility.has("error"): return str(visibility["error"])
	actor.native_movement.substate254 = 0
	if not visibility["los"]: return ""
	actor.native_movement.state252 = _source_group_combat_mode(actor)
	actor.native_target_id = hero.id
	if ambient.draw() % 2 != 0:
		return _alert_source_group(int(runtime["group"]), actor.native_reference)
	return ""

func _allocate_native_reference() -> int:
	var reference := native_next_reference
	native_next_reference += 1
	return reference


func cancel_attack(actor_id: int) -> void:
	var actor := registry.get_actor(actor_id)
	if actor == null or actor.native_death_consumed:
		return
	if actor.native_runtime.has("stationary_attack"):
		var control := int(actor.native_runtime["stationary_attack"]["control"])
		if control != 0 and actor.native_motion != null:
			actor.native_motion.interrupt_control(control)
		actor.native_runtime.erase("stationary_attack")
	if actor.native_runtime.has("art_action"): AttackArt.finish(actor)
	actor.native_melee.cancel()
	actor.native_runtime["secondary"] = 0
	actor.native_runtime["state336"] = 0
	if actor.native_motion != null and int(actor.native_runtime.get("defence_control", 0)) != 0:
		actor.native_motion.interrupt_control(int(actor.native_runtime["defence_control"]))
		actor.native_runtime["defence_control"] = 0
	actor.native_target_id = 0
	actor.native_pursuit.clear()
	actor.native_runtime["state338"] = 1
	if actor.native_movement.state252 in [4, 8]:
		actor.native_movement.state252 = 0
		actor.native_movement.substate254 = 0
	actor.heading = Vector2.ZERO
	actor.native_movement.local_target = Vector2(INF, INF)

func request_attack(target_id: int) -> Dictionary:
	var target := registry.get_actor(target_id)
	var source := registry.get_actor(player_id)
	if source == null or target == null or not _native_alive(source) or not _native_alive(target) or not is_hostile(target_id):
		return {"ok": false, "error": "attack needs live source-hostile actor identities"}
	_bind_sim_hooks()
	var reason := _refresh_actor_profile(source)
	if reason == "": reason = _refresh_actor_profile(target)
	if reason != "": return {"ok": false, "error": reason}
	cancel_talk()
	pending_pickup_id = NO_PICKUP
	_stop_talk_movement()
	cancel_attack(player_id)
	source.native_target_id = target_id
	source.native_movement.state252 = 4
	return {"ok": true}

## CTRL+left mouse attacks from the current position (retail help9904).
## A ground swing owns a real attack control but no fictitious recipient.
func request_stationary_attack(target_id: int, aim: Vector2) -> Dictionary:
	var actor := registry.get_actor(player_id)
	if not _native_alive(actor) or actor.native_motion == null:
		return {"ok":false,"error":"Attacking requires a living active hero."}
	var current: Dictionary = actor.native_runtime.get("stationary_attack", {})
	if not current.is_empty() and int(current["target"]) == target_id:
		current["held"] = true
		current["aim"] = Movement.cell_to_world(aim)
		return {"ok":true}
	if target_id > 0:
		var admitted := request_attack(target_id)
		if not admitted.get("ok",false): return admitted
	else:
		var reason := _refresh_actor_profile(actor)
		if not reason.is_empty(): return {"ok":false,"error":reason}
		cancel_talk()
		cancel_attack(player_id)
		_stop_talk_movement()
	_bind_sim_hooks()
	pending_container.clear()
	pending_pickup_id = NO_PICKUP
	actor.native_pursuit.clear()
	actor.native_movement.stop()
	actor.heading = Vector2.ZERO
	actor.native_runtime["stationary_attack"] = {"target":target_id,"held":true,
		"aim":Movement.cell_to_world(aim),"control":0}
	return {"ok":true}

func release_stationary_attack() -> void:
	var actor := registry.get_actor(player_id)
	if actor != null and actor.native_runtime.has("stationary_attack"):
		actor.native_runtime["stationary_attack"]["held"] = false

func _tick_stationary_attack(actor: ActorState) -> void:
	var command: Dictionary = actor.native_runtime["stationary_attack"]
	actor.heading = Vector2.ZERO
	actor.native_movement.stop()
	actor.native_pursuit.clear()
	var target := registry.get_actor(int(command["target"]))
	if target != null and _native_alive(target):
		var context := _melee_context(actor,target)
		if context.has("error"):
			error = str(context["error"])
			cancel_attack(actor.id)
			return
		context["continuation"] = bool(command["held"])
		var result := actor.native_melee.step(context) if actor.native_melee.active() else actor.native_melee.request(context)
		_apply_melee_result(actor,result)
		if result.get("outcome") in ["reposition","refused","finished","idle","cancelled","interrupted"] and not command["held"]:
			cancel_attack(actor.id)
		return
	if int(command["target"]) > 0:
		cancel_attack(actor.id)
		return
	var motion := actor.native_motion
	var identity := int(command["control"])
	if identity != 0:
		var window := motion.control_window()
		if motion.owns_control(identity) and float(window["remaining"]) > 0.01:
			return
		motion.finish_attack(identity,int(actor.native_profile["attack"]))
		if not command["held"]:
			cancel_attack(actor.id)
			return
	var heading := Vector2(command["aim"] - actor.native_movement.world_position)
	if heading != Vector2.ZERO: actor.facing = heading.normalized()
	var selected := motion.select_attack(actor.native_type,actor.native_flags,
		int(actor.native_runtime["flags500"]),int(actor.native_runtime["flags512"]),ambient.draw)
	if selected == 0:
		error = motion.error
		cancel_attack(actor.id)
		return
	command["control"] = motion.start_attack(selected,int(actor.native_profile["attack"]),
		float(actor.native_runtime["speed528"]),float(actor.native_runtime["multiplier713"]))

func _native_alive(actor: ActorState) -> bool:
	return actor != null and actor.hp > 0 and (actor.flags & ActorState.FLAG_ALIVE) != 0 \
		and actor.native_movement.state252 != 9 and int(actor.native_runtime.get("secondary", 0)) != 6

func _native_los(source: ActorState, target: ActorState) -> Dictionary:
	if not native_event_metadata.is_valid():
		return {"error": "native LOS requires the qualified824560A source-cell admission adapter"}
	var metadata: Variant = native_event_metadata.call(source, target)
	if not metadata is Dictionary or metadata.has("error"):
		return metadata if metadata is Dictionary else {"error": "native event metadata is not a Dictionary"}
	if not metadata.get("los") is bool:
		return {"error": "native event metadata lacks the actual8307F80 LOS result"}
	return metadata

func _melee_context(source: ActorState, target: ActorState) -> Dictionary:
	var metadata := _native_los(source, target)
	if metadata.has("error"):
		return metadata
	var reason := _refresh_actor_profile(source)
	if reason == "": reason = _refresh_actor_profile(target)
	if reason != "": return {"error": reason}
	if source.native_motion == null or target.native_motion == null:
		return {"error": "native melee requires both actors' actual authored motion metadata"}
	var equipment := _native_equipment(source)
	var held: Dictionary = {}
	for instance: ItemInstances.Instance in items.all_instances():
		if instance.owner_id == source.id and instance.location == ItemInstances.Location.EQUIPPED and instance.slot == 13:
			held = {"definition": instance.definition_id, "reference": instance.source_ref}
	if held.is_empty():
		for instance: ItemInstances.Instance in items.all_instances():
			if instance.owner_id == source.id and instance.location == ItemInstances.Location.EQUIPPED and instance.slot == 12:
				held = {"definition": instance.definition_id, "reference": instance.source_ref}
	return {"source_id": source.id, "target_id": target.id, "source_reference": source.native_reference,
		"source_body": source.native_type, "target_body": target.native_type,
		"source_model_entry": source.native_motion.model_entry,
		"source_flags": source.native_flags, "target_flags": target.native_flags,
		"flags500": int(source.native_profile["flags500"]), "flags512": int(source.native_runtime["flags512"]),
		"weapon_mode": source.native_motion.weapon_mode, "target_weapon_mode": target.native_motion.weapon_mode,
		"source_layer": source.support_layer, "target_layer": target.support_layer,
		"source_support": source.support_ref, "target_support": target.support_ref,
		"action_gate607": int(source.native_runtime["action_gate607"]), "global_flags": int(native_source_context["global_flags"]),
		"target_mode504": target.native_movement.state252,
		"target_mode672": int(target.native_runtime["secondary"]), "source_alive": _native_alive(source),
		"target_alive": _native_alive(target), "target_creature": true,
		"hostile": is_hostile(source.id) if target.id == player_id else is_hostile(target.id),
		"los": bool(metadata["los"]), "continuation": source.native_target_id == target.id,
		"source_controllable": _native_creatures.class_of(source.native_type) == 1,
		"reduced_reach": (_native_creatures.flags_of(source.native_type) & 2) != 0,
		"target_untargetable": (target.native_flags & 0x30) != 0,
		"source_xy": source.native_movement.world_position, "target_xy": target.native_movement.world_position,
		"motion": source.native_motion, "profile": source.native_profile,
		"speed528": source.native_runtime["speed528"], "multiplier713": source.native_runtime["multiplier713"],
		"event_operands": {"held": held, "second_hand": int(equipment["second"]),
			"effect49": _has_effect(source, 49), "metadata": metadata},
		"draw": ambient.draw}

func _has_effect(actor: ActorState, id: int) -> bool:
	for effect: Dictionary in actor.native_runtime["effects"]:
		if int(effect["id"]) == id: return true
	return false

func observe_authored_listener(actor: ActorState) -> void:
	if _native_alive(actor) and actor.native_runtime.get("origin") == "authored" and (actor.native_flags & 0x10) == 0:
		actor.native_runtime["source_listener8"] = 0x80


func _set_authored_sector_listeners(sector: Vector2i, active: bool) -> void:
	var key := sector.y * 100 + sector.x
	for id: int in registry.ids():
		var actor := registry.get_actor(id)
		if _native_alive(actor) and actor.native_runtime.get("origin") == "authored" \
				and actor.native_movement.positioned and actor.sector_key() == key:
			if active:
				observe_authored_listener(actor)
			else:
				actor.native_runtime["source_listener8"] = 0


func authored_listener8(actor: ActorState) -> int:
	return int(actor.native_runtime.get("source_listener8", -1)) if _native_alive(actor) \
		and actor.native_runtime.get("origin") == "authored" else -1


func positioned_source_rank(actor: ActorState, art: int) -> int:
	if authored_listener8(actor) != 0x80 or art not in [1, 26]: return -1
	var runtime := actor.native_runtime
	for learned: Dictionary in runtime["combat_arts"]:
		if learned.get("id") == art:
			return int(learned["level"]) + int(learned["temp"])
	return _native_balance.npc_spell_rank(runtime["level"], runtime["flags500"], runtime["flags696"])


func _before_actor_tick(actor_id: int) -> void:
	if game_active and not native_pending_events.is_empty():
		_drain_native_events()
	if game_active and actor_id == player_id and native_source_context.has(PositionedMeteor.FLIGHTS):
		PositionedMeteor.flight(self, sim.last_elapsed)
	var actor := registry.get_actor(actor_id)
	if actor != null and not actor.native_runtime.is_empty():
		_sync_native_runtime(actor)
	if game_active and actor != null and actor.native_death_consumed:
		_tick_native_corpse(actor)
		return
	if not game_active or actor == null or actor.native_runtime.is_empty() or not _native_alive(actor):
		return
	if actor.native_runtime.has(PositionedTeleport.ACTION):
		PositionedTeleport.tick(self, actor, sim.last_elapsed)
		if (int(actor.native_runtime["flags512"]) & 0x10) != 0: return
	if actor.native_runtime.has(PositionedMeteor.ACTION):
		PositionedMeteor.windup(self, actor)
		return
	if actor_id == player_id:
		_tick_hero_recovery(sim.last_elapsed)
	if _tick_confusion(actor, sim.last_elapsed): return
	if actor.native_runtime.has("art_action"):
		var art_error := AttackArt.tick(self, actor)
		if not art_error.is_empty():
			error = art_error
			AttackArt.finish(actor)
		return
	if _tick_native_defence(actor):
		actor.heading = Vector2.ZERO
		actor.native_movement.stop()
		return
	if actor.native_runtime.has("stationary_attack"):
		_tick_stationary_attack(actor)
		return
	var group_reason := _tick_source_group_primary(actor)
	if group_reason != "":
		error = group_reason
		return
	if int(actor.native_runtime["group"]) == 0 and is_hostile(actor_id) and actor.native_target_id == 0:
		var hero := registry.get_actor(player_id)
		if _native_alive(hero):
			var visibility := _native_los(actor, hero)
			if visibility.has("error"):
				error = str(visibility["error"])
			elif visibility["los"]:
				actor.native_target_id = player_id
				actor.native_movement.state252 = 4
	var action_target := actor.native_melee.target_id if actor.native_melee.active() else actor.native_target_id
	if action_target != 0:
		var target := registry.get_actor(action_target)
		if not _native_alive(target):
			cancel_attack(actor.id)
		else:
			var context := _melee_context(actor, target)
			if context.has("error"):
				error = str(context["error"])
			else:
				var radius := (HandMode.body_radius(actor.native_type, actor.native_motion.weapon_mode)
					+ HandMode.body_radius(target.native_type, target.native_motion.weapon_mode)) / 2
				var handoff := actor.native_melee.active() or _tick_native_pursuit(actor, target, radius, context)
				if handoff:
					actor.heading = Vector2.ZERO
					actor.native_movement.stop()
					var result := actor.native_melee.step(context) if actor.native_melee.active() else actor.native_melee.request(context)
					_apply_melee_result(actor, result)
					if result.get("outcome") == "reposition":
						actor.native_melee.cancel()
						actor.native_runtime["secondary"] = 0
						actor.native_runtime["state336"] = 0
						actor.native_movement.state252 = 4
						actor.native_movement.substate254 = 1
						actor.native_pursuit.approach(actor, target, radius, false)
						actor.native_movement.substate254 = 2
	_before_talk_tick(actor_id)

## Primary9/secondary6 run after Sim's one advance and before alive dispatch.
func _tick_native_corpse(actor: ActorState) -> void:
	if not _drain_native_corpse_effects():
		return
	if actor.native_corpse.spatial_retired:
		actor.native_movement.positioned = false
	var context: Dictionary = NativeCorpseMetadata.context(self, actor)
	if context.has("error"):
		error = str(context["error"])
		return
	var result: Dictionary
	if actor.native_corpse.requested and not actor.native_corpse.recovery_emitted:
		result = actor.native_corpse.step(context)
	else:
		actor.native_runtime["corpse_nearby869"] = context["nearby869"]
		result = actor.native_corpse.request(context)
	_apply_native_corpse_operations(actor, result)

func _apply_native_corpse_operations(actor: ActorState, result: Dictionary) -> void:
	if result.has("error"):
		error = str(result["error"])
		return
	var operations := ["outcome", "source_id", "source_reference", "generation", "primary",
		"primary_substate", "secondary", "secondary_substate", "zero_resource2",
		"clear_primary_target256", "flags176_set", "flags500_clear", "flags20_set",
		"flags20_clear", "flags512_set", "flags512_clear", "death_time", "primary_enter",
		"stop_movement", "post_animation288", "unregister_spatial", "remove_identity",
		"remove_source_reference", "cancel_transformation", "source_reset_event",
		"body_effect_request", "body_effect_dead_argument", "death_effect789",
		"post_animation_effect907", "retirement_effect"]
	if result.get("outcome") == "hero_recovery":
		operations.append_array(["restore_resource2", "restore_resource0", "penalty_delta",
			"reset_recovery_attributes", "clear_field92", "recovery_xy", "recovery_layer",
			"recovery_position_argument", "hero_event265", "hero_owner_event1"])
	for key: String in result:
		if key not in operations:
			error = "reached native corpse operation %s requires its actual source recovery/state consumer" % key
			return
	if result.get("outcome") == "hero_recovery":
		if result.get("source_id") != actor.id or result.get("source_reference") != actor.native_reference \
				or result.get("generation") != actor.native_corpse.generation:
			error = "native hero recovery packet lost its actual source generation"
			return
		_complete_native_hero_recovery(actor, result)
		return
	for prefix: String in ["flags20", "flags176", "flags500", "flags512"]:
		var current := actor.native_flags if prefix == "flags20" else int(actor.native_runtime[prefix])
		current &= ~int(result.get(prefix + "_clear", 0))
		current |= int(result.get(prefix + "_set", 0))
		if prefix == "flags20":
			actor.native_flags = current
			actor.native_runtime["flags"] = current
		else:
			actor.native_runtime[prefix] = current
	actor.native_runtime["flags177"] = (int(actor.native_runtime["flags176"]) >> 8) & 0xff
	actor.native_runtime["flags179"] = (int(actor.native_runtime["flags176"]) >> 24) & 0xff
	actor.native_runtime["flags696"] = (int(actor.native_runtime["flags695"]) >> 8) & 0xff
	actor.native_movement.state252 = int(result["primary"])
	actor.native_movement.substate254 = int(result["primary_substate"])
	actor.native_runtime["primary_substate"] = int(result["primary_substate"])
	actor.native_runtime["secondary"] = int(result["secondary"])
	actor.native_runtime["state336"] = int(result["secondary"])
	actor.native_runtime["state338"] = int(result["secondary_substate"])
	actor.native_runtime["death_time"] = actor.native_corpse.death_time
	if result.get("zero_resource2", false):
		actor.native_runtime["hp_cache"] = 0
	if result.get("clear_primary_target256", false):
		actor.native_target_id = 0
	if result.get("stop_movement", false):
		actor.native_movement.stop()
		actor.heading = Vector2.ZERO
		actor.direct_movement = false
		actor.movement_phase = 0
	if result.has("post_animation288"):
		actor.native_runtime["field288"] = int(result["post_animation288"])
	for key: String in ["cancel_transformation", "source_reset_event", "body_effect_request",
			"death_effect789", "post_animation_effect907", "retirement_effect"]:
		if not result.has(key): continue
		var operand: Variant = result[key]
		if key == "body_effect_request":
			operand = {"effect": int(operand), "dead_argument": int(result["body_effect_dead_argument"])}
		native_corpse_effects.append({"actor_id": actor.id, "source_reference": actor.native_reference,
			"generation": actor.native_corpse.generation, "operation": key, "operand": operand})
	if not _drain_native_corpse_effects():
		return
	if result.get("unregister_spatial", false):
		# Actual source cell-chain membership. Raw position/control remain for
		# render sampling and the subsequent secondary3 object lifetime.
		actor.native_movement.positioned = false
	if result.has("remove_identity"):
		if result["remove_identity"] != actor.id or result["remove_source_reference"] != actor.native_reference:
			error = "native corpse removal lost its actor/source identity"
			return
		_retire_native_corpse(actor)

## Reached ordinary offline recovery: Linux818B37A -> 81A08EA -> 818A60C,
## independently Gold53E460. Preparation never spends the recovery latch.
func _complete_native_hero_recovery(actor: ActorState, result: Dictionary) -> void:
	if actor.id != player_id or not actor.native_death_consumed \
			or not actor.native_corpse.requested or actor.native_corpse.recovery_emitted \
			or actor.native_runtime.get("multiplayer") != false \
			or native_source_context.get("hero_recovery_blocked") != false \
			or not actor.native_runtime.get("relations924") is PackedInt32Array \
			or not actor.native_runtime["relations924"].is_empty():
		error = "hero recovery requires its actual offline empty-dependent lethal owner"
		return
	var position: Dictionary = sim.native_recovery_position(actor, result["recovery_xy"], int(result["recovery_layer"]))
	if position.has("error"):
		error = str(position["error"])
		return
	#821AE84(0): remove only effects23/30/31 using source swap-tail ordering.
	var runtime: Dictionary = actor.native_runtime.duplicate(true)
	runtime["flags"] = (actor.native_flags & ~int(result.get("flags20_clear", 0))) \
		| int(result.get("flags20_set", 0)) | (0x40000000 if position["accepted"] else 0) \
		| (0x200 if position["accepted"] and int(position["support_layer"]) != 0 else 0)
	var effects: Array = runtime["effects"]
	var index := 0
	while index < effects.size():
		var effect := int(effects[index]["id"])
		if effect in [23, 30, 31]:
			if effect == 31:
				runtime["flags695"] = int(runtime["flags695"]) & ~0x2000
			else:
				runtime["flags500"] = int(runtime["flags500"]) & ~0x04000000
			effects[index] = effects.back()
			effects.pop_back()
			index = 0
		else:
			index += 1
	runtime["flags696"] = (int(runtime["flags695"]) >> 8) & 0xff
	var equipment := _native_equipment(actor)
	if equipment.has("error"):
		error = str(equipment["error"])
		return
	#820E04C(0,1) recomputes the actual profile before either HP-slot write.
	var profile := ActorStats.native_profile(_native_creatures, actor.native_type, hero_level,
		_native_balance, ambient.difficulty, equipment["equipped"], runtime)
	if profile.has("error"):
		error = str(profile["error"])
		return
	var maximum := int(profile["hp_max"])
	if maximum <= 0:
		error = "native hero recovery recomputed a nonpositive slot1 maximum"
		return
	#Secondary2 can finish the body effect in the same invocation as recovery.
	#Deliver that actual bone/floor request while its corpse pose still exists.
	if result.has("post_animation_effect907"):
		native_corpse_effects.append({"actor_id": actor.id, "source_reference": actor.native_reference,
			"generation": actor.native_corpse.generation, "operation": "post_animation_effect907",
			"operand": result["post_animation_effect907"]})
		if not _drain_native_corpse_effects():
			return
	actor.native_flags &= ~int(result.get("flags20_clear", 0))
	actor.native_flags |= int(result.get("flags20_set", 0))
	runtime["flags176"] = int(runtime["flags176"]) | int(result.get("flags176_set", 0))
	if result.has("post_animation288"):
		runtime["field288"] = int(result["post_animation288"])
	var history: Array = runtime.get("corpse_history", []).duplicate(true)
	history.append({"corpse": actor.native_corpse.snapshot(), "flags176": int(runtime["flags176"])})
	runtime["corpse_history"] = history
	var gold_before := hero_gold
	var flags_before := int(runtime["flags512"])
	#The actual positioning callee returns0 on rejection, but caller continues
	#818A60C. Never invent a fallback anchor, nor heal repeatedly on rejection.
	if position["accepted"]:
		actor.native_movement.bind_native_position(position["world_position"], actor.facing)
		actor.cell = Movement.world_to_cell(actor.native_movement.world_position)
		actor.support_ref = int(position["support_ref"])
		actor.support_layer = int(position["support_layer"])
		if actor.support_layer != 0:
			#81A08EA updates the controlled actor's destination raw trigger;
			#80F1B76 may reject that visual switch without rejecting position.
			if position["select_cutaway"]:
				var parent := int(position["parent_id"])
				var layer := actor.support_layer
				if layer in [1, 2]:
					sim.interior.select_storey(parent, layer)
				else:
					var record := sim.interior._statics.get_object(parent)
					sim.interior.reset_bits(int(record["trigger"]), 0xffff)
					sim.interior.set_bits(int(record["trigger"]), 1)
			actor.native_flags |= 0x200
		actor.native_flags |= 0x40000000
		runtime["flags176"] = int(runtime["flags176"]) & ~4
	hero_gold = maxi(0, hero_gold + int(result["penalty_delta"]))
	runtime["flags512"] = (flags_before & ~0x8000) | 0x100000
	runtime["flags"] = actor.native_flags
	runtime["flags177"] = (int(runtime["flags176"]) >> 8) & 0xff
	runtime["flags179"] = (int(runtime["flags176"]) >> 24) & 0xff
	runtime["flags696"] = (int(runtime["flags695"]) >> 8) & 0xff
	runtime["hp_cache"] = maximum #resource slot0; live currentHP is slot2.
	runtime["field92"] = 0
	runtime["action96"] = 4 #Actual event265 receiver81846D0.
	runtime["action104"] = 5.0
	runtime["action108"] = 0
	runtime["secondary"] = 0
	runtime["state336"] = 0
	runtime["state338"] = 0
	runtime["primary_substate"] = 0
	actor.native_runtime = runtime
	actor.native_profile = profile
	actor.native_profile_revision = items.equipment_revision(actor.id)
	actor.native_profile_level = hero_level
	var movement_reason := _configure_native_actor(actor, actor.native_type, int(profile["movement"]),
		actor.native_movement.mode, int(equipment["first"]), int(equipment["second"]))
	if not movement_reason.is_empty():
		error = movement_reason
		return
	actor.hp_max = maximum
	actor.hp = maximum
	actor.flags |= ActorState.FLAG_ALIVE
	actor.native_movement.state252 = 0
	actor.native_movement.substate254 = 0
	actor.native_movement.stop()
	actor.heading = Vector2.ZERO
	actor.direct_movement = false
	actor.movement_phase = 0
	#Primary/secondary0 revoke the old EiMove command. PathWindow is the
	#port's command adapter, not permission to keep executing a dead task.
	if sim.pending_goal_actor_id == actor.id:
		sim.pending_goal_actor_id = ActorRegistry.INVALID_ID
		sim.pending_goal = PathWindow.NO_GOAL
		sim.pending_goal_tick = -1
	if sim.path_window != null and sim.focus_actor_id == actor.id:
		sim.path_window.clear_goal()
	actor.native_motion.release_native_death_control()
	actor.native_corpse.commit_hero_recovery()
	actor.native_death_consumed = false
	actor.native_reward_consumed = false
	actor.native_generation_consumed = false
	hero_dead = false
	player_hp = maximum
	player_hp_max = maximum
	player_cell = actor.cell
	#Owner event1 binds cEngine+316 to the real controllable source reference.
	sim.focus_actor_id = actor.id
	native_source_context["engine_focus_reference"] = actor.native_reference
	_stamp_native_cell(actor, true)
	#80F7FB8(context,0) does NOT clear context bits or user pause. 81A0124(361)
	#is entirely multiplayer-gated; this offline call has no transport packet.
	native_transitions.append({"kind": "hero_recovery", "actor_id": actor.id,
		"source_reference": actor.native_reference, "generation": actor.native_corpse.generation,
		"gold_before": gold_before, "gold_after": hero_gold, "difficulty": int(ambient.difficulty),
		"hp_max": maximum, "hp_cache": maximum, "flags512_before": flags_before,
		"flags512_after": int(runtime["flags512"]), "positioned": bool(position["accepted"]),
		"world_position": [actor.native_movement.world_position.x, actor.native_movement.world_position.y],
		"support_layer": actor.support_layer, "support_ref": actor.support_ref, "field92": 0,
		"event265": result["hero_event265"].duplicate(), "owner_event1": actor.native_reference,
		"source_reset_event": 361, "reset_event361_transport": false})

## Main binds the real effect owner after its actual actor/model surfaces exist.
## Cold restore retains validated data before any renderer lifetime is admitted.
func bind_native_corpse_fx(owner: RefCounted, handler: Callable) -> String:
	if owner == null or not handler.is_valid():
		return "native corpse FX binding requires its actual consumer and handler"
	if _native_corpse_fx_pending:
		var restored: Variant = owner.restore(native_corpse_fx_state, float(ambient.clock_ms) * 0.001)
		if not restored is Dictionary or not restored.get("ok", false):
			return str(restored.get("error", "native corpse FX restore refused")) if restored is Dictionary else "native corpse FX restore returned non-Dictionary"
	native_corpse_fx_owner = owner
	native_corpse_effect_handler = handler
	_native_corpse_fx_pending = false
	return ""

func _drain_native_corpse_effects() -> bool:
	if _native_corpse_fx_pending and not native_corpse_effects.is_empty():
		error = "restored native corpse effects require their actual FX consumer binding"
		return false
	while not native_corpse_effects.is_empty():
		var request: Dictionary = native_corpse_effects[0]
		var actor := registry.get_actor(int(request["actor_id"]))
		if actor == null or actor.native_reference != request["source_reference"]:
			error = "pending native corpse effect lost its actual actor/source owner"
			return false
		if not native_corpse_effect_handler.is_valid():
			error = "reached native corpse %s requires its actual source effect consumer" % request["operation"]
			return false
		var admitted: Variant = native_corpse_effect_handler.call(actor, str(request["operation"]), request["operand"])
		if not admitted is Dictionary or not admitted.get("ok", false):
			error = str(admitted.get("error", "native corpse effect consumer did not admit " + str(request["operation"]))) \
				if admitted is Dictionary else "native corpse effect consumer returned a non-Dictionary"
			return false
		native_corpse_effects.pop_front()
	return true

func _retire_native_corpse(actor: ActorState) -> void:
	native_retired_actors.append(SaveState.actor_snapshot(actor))
	native_retired_actors.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["id"]) < int(b["id"]))
	var group := int(actor.native_runtime["group"])
	if group != 0:
		var members: Array = native_source_context["groups29968"][group]
		members.erase(actor.native_reference)
		if members.is_empty(): native_source_context["groups29968"].erase(group)
	_clear_retired_actor_references(actor)
	var handle := str(actor.native_runtime["handle"])
	if not quest_log.delete_npc(handle):
		registry.despawn(actor.id)


func _clear_retired_actor_references(actor: ActorState) -> void:
	retire_talk_actor(actor.id)
	for other_id: int in registry.ids():
		var other := registry.get_actor(other_id)
		if other.id != actor.id and (other.native_target_id == actor.id \
				or other.native_melee.target_id == actor.id or other.native_pursuit.live_reference == actor.native_reference):
			cancel_attack(other.id)
	for index in range(native_pending_events.size() - 1, -1, -1):
		if actor.id in [int(native_pending_events[index]["source_id"]), int(native_pending_events[index]["target_id"])]:
			native_pending_events.remove_at(index)
	for index in range(source_commands.size() - 1, -1, -1):
		if int(source_commands[index].get("actor_id", 0)) == actor.id:
			source_commands.remove_at(index)

func _apply_melee_result(actor: ActorState, result: Dictionary) -> void:
	if result.has("error"):
		error = str(result["error"])
		return
	if result.has("clear_flags500"):
		actor.native_runtime["flags500"] = int(actor.native_runtime["flags500"]) & ~int(result["clear_flags500"])
		if int(result["clear_flags500"]) != 0 and (int(actor.native_profile["flags500"]) & int(result["clear_flags500"])) != 0:
			actor.native_profile_revision = -1
	if int(result.get("remove_effect", 0)) != 0:
		var effects: Array = actor.native_runtime["effects"]
		for i in range(effects.size() - 1, -1, -1):
			if int(effects[i]["id"]) == int(result["remove_effect"]):
				effects.remove_at(i)
				actor.native_profile_revision = -1
	if result.get("reset_speed528", false):
		actor.native_runtime["speed528"] = 1.0
	if result.has("face_raw_delta"):
		var delta: Array = result["face_raw_delta"]
		actor.facing = Vector2(float(delta[0]), float(delta[1])).normalized()
	while not actor.native_melee.pending_events.is_empty():
		var event: Dictionary = actor.native_melee.pending_events[0].duplicate(true)
		event["attack_payload"] = _build_native_attack_payload(event, actor)
		native_pending_events.append(event)
		actor.native_melee.acknowledge(int(event["serial"]))
	_drain_native_events()
	actor.native_runtime["secondary"] = actor.native_melee.phase
	actor.native_runtime["state336"] = actor.native_melee.phase
	actor.native_runtime["state338"] = actor.native_melee.substate
	if result.get("outcome") == "defend":
		actor.native_runtime["secondary"] = 0
		actor.native_runtime["state336"] = 0
		actor.native_runtime["defence_substate"] = 101
		actor.native_runtime["defence_operand344"] = 1
		var multiplier := float(actor.native_runtime["multiplier713"])
		# EiMotion101 applies713 to the getter argument, then82D81DE applies it
		# again to playback/blend. +344 is one repetition, NOT a target.
		var identity := actor.native_motion.start_attack(int(result["motion"]),
			mini(220, int(actor.native_profile["attack"])), multiplier, multiplier)
		if identity == 0:
			error = actor.native_motion.error
			return
		actor.native_runtime["defence_control"] = identity
		actor.native_runtime["defence_motion"] = int(result["motion"])
		actor.native_runtime["defence_substate"] = 102

func _event_hitvalues(actor: ActorState, target: ActorState) -> Dictionary:
	var profile := actor.native_profile
	var fields: Dictionary = profile["native_fields"].duplicate()
	var equipment := _native_equipment(actor)
	if equipment.has("error"): return equipment
	for item: Dictionary in equipment["equipped"]:
		var blocks: Array = [item["native_inline"]]
		for index in item["native_modifiers"].size():
			if item["native_inline"][12 + index] in [1,2,3,4]:
				blocks.append(item["native_modifiers"][index])
		for block: PackedByteArray in blocks:
			for slot in 8:
				var eligibility := block.decode_u16(58 + slot * 2)
				var receiver_class := eligibility & 0xff
				if receiver_class in [0,13] or not ActorStats._instance_bonus_admitted(eligibility, actor.native_type):
					continue
				if receiver_class != int(target.native_runtime["class"]):
					if receiver_class == 128:
						if not target.native_runtime["ranged"] and (int(target.native_runtime["action_gate607"]) & 0xfff) != 8: continue
					elif receiver_class == 129:
						if int(target.native_runtime["linked_ref"]) == 0: continue
					else: continue
				var id := block.decode_u16(74 + slot * 4)
				var amount := ActorStats._native_bonus_amount(block, slot, profile["attributes"])
				if id in [801,802,803,804]:
					var channel := id - 801
					if (eligibility & 0x8000) != 0:
						ActorStats._native_add(fields, 102 + channel * 4, amount)
					else:
						ActorStats._native_add(fields, 118 + channel * 4, amount)
						ActorStats._native_add(fields, 134 + channel * 4, amount)
				elif id in [805,806,807,808]:
					var base := 214 if (eligibility & 0x8000) != 0 else \
						(166 if (eligibility & 0x4000) != 0 else (182 if (eligibility & 0x2000) != 0 else 150))
					ActorStats._native_add(fields, base + (id - 805) * 4, amount * 0.0099999998)
				elif id in [809,810]:
					ActorStats._native_add(fields, 230 if id == 809 else 234, amount * 0.0099999998)
	# Source class-filtered creature bonuses run after worn blocks.
	for bonus: Dictionary in _native_creatures.bonuses(actor.native_type):
		if int(bonus["class"]) != int(target.native_runtime["class"]): continue
		var kind := int(bonus["kind"])
		var selector := int(bonus["target"])
		var amount := float(bonus["value"]) * 0.0099999998
		if kind == 0 and selector >= 1 and selector <= 8:
			ActorStats._native_add(fields, (150 if selector <= 4 else 214) + ((selector - 1) % 4) * 4, amount)
		elif kind >= 8 and kind <= 14 and not actor.native_runtime["ranged"] and selector in [1,2,3,4,5,6,7,8]:
			var values: PackedInt32Array = profile["attributes"]
			var factor := float(profile["level"]) if kind == 14 else float(values[[0,1,3,4,2,5][kind - 8]])
			ActorStats._native_add(fields, (150 if selector <= 4 else 214) + ((selector - 1) % 4) * 4, amount * factor * 0.01)
		elif kind == 15 and actor.native_runtime["ranged"]:
			for channel in 4: ActorStats._native_add(fields, 150 + channel * 4, amount)
	#00016:37959-38044: potion33:4 adds against class5 undead; the opposing
	# potion divides outgoing damage and armour multipliers before sampling.
	if _native_creatures.class_of(target.native_type) == 5:
		for effect: Dictionary in actor.native_runtime["effects"]:
			if int(effect["id"]) == 33 and int(effect["arg4"]) == 4:
				for channel in 4:
					ActorStats._native_add(fields, 150 + channel * 4, float(effect["value20"]))
					ActorStats._native_add(fields, 214 + channel * 4, float(effect["value20"]))
	if _native_creatures.class_of(actor.native_type) == 5:
		for effect: Dictionary in target.native_runtime["effects"]:
			if int(effect["id"]) == 33 and int(effect["arg4"]) == 4 and float(effect["value20"]) > 0:
				for channel in 4:
					fields[150 + channel * 4] = float(fields[150 + channel * 4]) / float(effect["value20"])
					fields[214 + channel * 4] = float(fields[214 + channel * 4]) / float(effect["value20"])
	var lower := PackedFloat32Array()
	var upper := PackedFloat32Array()
	var armour := PackedFloat32Array()
	for channel in 4:
		var multiplier := maxf(0.0, fields[150 + channel * 4]) + maxf(0.0, fields[166 + channel * 4])
		lower.append(maxf(0.0, fields[134 + channel * 4]) * multiplier)
		upper.append(maxf(0.0, fields[118 + channel * 4]) * multiplier)
		armour.append(maxf(0.0, fields[102 + channel * 4]) * maxf(0.0, fields[214 + channel * 4]))
	var sampled := PackedFloat32Array()
	var scale := 100.0 if upper[0] < 100.0 else (10.0 if upper[0] < 1000.0 else 1.0)
	for channel in 4:
		if upper[0] >= 10000.0:
			sampled.append(lower[channel] + float(ambient.draw() % 101) * (upper[channel] - lower[channel]) * 0.0099999998)
		else:
			var lo := maxi(0, int(lower[channel] * scale))
			var hi := int(upper[channel] * scale)
			if hi < 0: hi = 1
			if hi < lo:
				var swap := hi
				hi = lo
				lo = swap
			sampled.append(float(lo if hi == lo else lo + ambient.draw() % (hi - lo + 1)) / scale)
	if sampled[0] < 1.0 and sampled[1] < 1.0 and sampled[2] < 1.0 and sampled[3] < 1.0:
		sampled[0] = 15.0 # Source38339-38340 readable four-channel floor.
	if actor.id == player_id:
		var adjustment := Combat.skill_rating(0.0, float(_native_minutes()), 120.0, 50.0) * _native_balance.f32(4644) + 100.0
		if ambient.hero_set_counts[28] > 5:
			adjustment += [1.0,1.34,1.67,2.0,2.3399999][ambient.difficulty] * 10.0
		for channel in 4: sampled[channel] *= adjustment * 0.0099999998
	var attack_rating := maxf(0.0, fields[90])
	var defence_rating := maxf(0.0, fields[94])
	if fields[230] != 1.0: attack_rating = float(int(attack_rating * maxf(0.0, fields[230])))
	if fields[234] != 1.0: defence_rating = float(int(defence_rating * maxf(0.0, fields[234])))
	return {"sampled": sampled, "armour": armour, "attack": attack_rating, "defence": defence_rating}

func _drain_native_events() -> void:
	while not native_pending_events.is_empty():
		# Consumption precedes any hit, death callback, award or construction.
		var event: Dictionary = native_pending_events.pop_front()
		var source := registry.get_actor(int(event["source_id"]))
		var target := registry.get_actor(int(event["target_id"]))
		if not _native_alive(source) or not _native_alive(target):
			continue
		var reason := _refresh_actor_profile(source)
		if reason == "": reason = _refresh_actor_profile(target)
		if reason != "":
			error = reason
			continue
		var repeats := 2 if event["source_operands"]["effect49"] else 1
		for repeat in repeats:
			_receive_attack(event, source, target)
		var source_rank := _skill_total(source, 23)
		var target_rank := _skill_total(target, 2)
		var disarm := mini(9999, int(float(source_rank) * 1.1 / (target_rank + 1.0) * 100.0))
		if ambient.draw() % 10000 < disarm:
			var slot := 12 if ambient.draw() % 2 == 0 else 13
			_release_native_hand(target, slot)

## cCreature receipt: surviving zero-damage/miss packets still reach the
## owner-qualified retaliation/group arm (15955,16477-16609). Lethal packets
## instead reach the separate no-random-draw death alert (17086-17087).
func _receive_source_group_retaliation(source: ActorState, target: ActorState) -> void:
	var hero := registry.get_actor(player_id)
	if target.hp <= 0 or int(target.native_runtime["group"]) == 0 or hero == null \
			or int(target.native_runtime["life_authority"]) != hero.native_reference \
			or (int(target.native_runtime["flags512"]) & 0x10) != 0 \
			or _native_creatures.class_of(target.native_type) == 1 or not _hostile_to_hero(target):
		return
	if (int(target.native_runtime["flags512"]) & 0x40) == 0:
		target.native_runtime["flags500"] = int(target.native_runtime["flags500"]) | 1
		target.native_profile_revision = -1
	var secondary := int(target.native_runtime["state336"])
	var gate := int(source.native_runtime["action_gate607"]) & 0xff
	if secondary not in [3, 5] or gate >= 128:
		if (target.native_flags & 0x100000) == 0 \
				and (int(target.native_runtime["flags512"]) & 0x40000) == 0 \
				and target.native_movement.state252 != 1:
			if target.native_movement.state252 not in [6, 11] and secondary not in [4, 5]:
				target.native_target_id = source.id
				if target.native_movement.state252 not in [4, 8]:
					target.native_movement.state252 = _source_group_combat_mode(target)
					target.native_movement.substate254 = 0
		elif (int(target.native_runtime["flags512"]) & 0x40000) != 0:
			target.native_runtime["flags500"] = int(target.native_runtime["flags500"]) | 1
			target.native_profile_revision = -1
	if ambient.draw() % 3 > 1:
		var group_error := _alert_source_group(int(target.native_runtime["group"]), target.native_reference)
		if group_error != "": error = group_error

func _receive_attack(event: Dictionary, source: ActorState, target: ActorState) -> void:
	var meteor: Variant = event.get(PositionedMeteor.ACTION)
	if not _native_alive(target) or target.native_movement.state252 in [9,10] \
			or (target.native_flags & 0x10) != 0 or int(target.native_runtime["secondary"]) in [6,7] \
			or (meteor == null and (HandMode.raw_distance(source.native_movement.world_position, target.native_movement.world_position) > 1500 \
				or not (is_hostile(source.id) if target.id == player_id else is_hostile(target.id)))):
		return
	var defence := _event_hitvalues(target, source) # Native recipient consumes this sampler FIRST.
	var attack := _event_hitvalues(source, target)
	if defence.has("error") or attack.has("error"):
		error = str(defence.get("error", attack.get("error", "")))
		return
	var raw: PackedFloat32Array = attack["sampled"]
	var armour: PackedFloat32Array = defence["armour"]
	var at := float(attack["attack"])
	var pa := float(defence["defence"])
	if target.native_motion.active >= 53 and target.native_motion.active <= 65:
		pa *= 2.0
		if (int(target.native_runtime["flags512"]) & 0x40) != 0:
			pa *= 4.0
			for channel in 4: armour[channel] *= 2.0
	if source.native_reference > 16 and target.native_reference <= 16:
		at *= float(source.native_profile["proz_aw"])
		for channel in 4: raw[channel] *= float(source.native_profile["proz_damage"])
	elif source.native_reference <= 16 and target.native_reference > 16:
		pa *= float(target.native_profile["proz_aw"])
		for channel in 4: armour[channel] *= float(target.native_profile["proz_resistance"])
	var chance := PackedFloat32Array([Combat.hit_chance(at, pa)])[0]
	var roll := float(ambient.draw() % 1001) * 0.001
	# Native40049 compares greater-than; equality is admitted by this recipient.
	if roll > chance:
		_receive_source_group_retaliation(source, target)
		if meteor == null:
			native_transitions.append({"kind": "miss", "source": source.id, "target": target.id, "serial": event["serial"]})
		return
	var damage := 0.0
	var term := Combat.level_term(int(source.native_profile["level"]), int(target.native_profile["level"])) if source.native_reference > 16 else 1.0
	for channel in 4:
		var lane: float = meteor[channel] if meteor != null else raw[channel]
		if meteor != null and source.native_reference > 16 and target.native_reference <= 16:
			lane *= float(source.native_profile["proz_damage"])
		var raw_channel := lane * _native_balance.f32(4)
		var armour_channel := armour[channel] * _native_balance.f32(8)
		var mitigated := PackedFloat32Array([raw_channel * Combat.curve_fraction(raw_channel, armour_channel, 1.0, 0.5 * term)])[0]
		damage += PackedFloat32Array([float(100 - target.native_profile["resistance"][channel]) * mitigated * 0.0099999998])[0]
	damage = PackedFloat32Array([damage])[0]
	var factor := _native_damage_factor(source, target)
	if not is_finite(factor):
		error = "selected native damage-factor source branch is nonfinite"
		return
	damage *= factor
	if meteor == null:
		var payload: PackedByteArray = event["attack_payload"]
		var scale := payload.decode_float(28)
		if scale > 0.0 and scale < 500.0: damage *= scale
	damage = maxf(1.0, PackedFloat32Array([damage])[0])
	if meteor == null:
		var stun_query := _source_item_query(source, 862)
		var held: Dictionary = event["source_operands"]["held"]
		if not held.is_empty() and _native_items.category_of(int(held["definition"])) == 5:
			ambient.draw()
			if stun_query > 0.00000011920929:
				error = "selected query862 stun transition requires its native status-task producer"
				return
	var gold_shield := _source_item_query(target, 866)
	if gold_shield > 0.0:
		gold_shield = minf(gold_shield, [40.0,50.0,60.0,70.0,80.0][ambient.difficulty])
		if float(ambient.draw() % 101) < gold_shield and target.id == player_id and hero_gold > 0:
			var absorbed := mini(hero_gold, int(damage))
			hero_gold -= absorbed
			damage = maxf(0.0, damage - absorbed)
	var loss := int(PackedFloat32Array([damage + 0.5])[0])
	target.native_runtime["hp_cache"] = mini(int(target.native_runtime["hp_cache"]), target.hp)
	target.hp = maxi(0, target.hp - loss)
	target.native_target_id = source.id
	_receive_source_group_retaliation(source, target)
	if meteor == null:
		native_transitions.append({"kind": "hit", "source": source.id, "target": target.id,
			"serial": event["serial"], "loss": loss, "hp": target.hp})
	if target.id == player_id:
		player_hp = target.hp
	if target.hp == 0:
		_consume_native_death(target, source)

func _receive_meteor(source: ActorState, target: ActorState, raw: Vector4i) -> void:
	if not _source_event_adapter._hostility(source, target).get("hostile", false): return
	if _source_item_query(target, 858) != 0.0 or _has_effect(target, 26) or _has_effect(target, 56): return
	_receive_attack({PositionedMeteor.ACTION: raw}, source, target)


func _skill_total(actor: ActorState, id: int) -> int:
	for skill: Dictionary in actor.native_profile["skills"]:
		if int(skill["id"]) == id: return int(skill["total"])
	return 0

func _release_native_hand(actor: ActorState, slot: int) -> void:
	for instance: ItemInstances.Instance in items.all_instances():
		if instance.owner_id == actor.id and instance.location == ItemInstances.Location.EQUIPPED and instance.slot == slot:
			items.transfer(instance.instance_id, ItemInstances.Location.GROUND, 0, -1, Movement.native_cell(actor.native_movement.world_position))
			items.set_ground_source(instance.instance_id, Vector3i(actor.native_movement.world_position.x, actor.native_movement.world_position.y, 0), actor.support_layer, actor.support_ref, {})
			actor.native_profile_revision = -1
			error = _refresh_actor_profile(actor)
			loot_dirty = true
			return

func _death_actor(actor: ActorState) -> Dictionary:
	var runtime := actor.native_runtime
	var effects33_5: Array[float] = []
	var effect42 := 0.0
	for effect: Dictionary in runtime["effects"]:
		if int(effect["id"]) == 33 and int(effect["arg4"]) == 5:
			effects33_5.append(float(effect["value20"]))
		if int(effect["id"]) == 42:
			if not effect.has("table55_entry1"):
				return {"error": "death producer effect42 requires its actual source table55 entry1"}
			effect42 = float(effect["table55_entry1"])
	var position := actor.native_movement.world_position
	var attributes: PackedInt32Array = actor.native_profile["attributes"]
	var ranks := {}
	for skill: Dictionary in actor.native_profile["skills"]:
		ranks[int(skill["id"])] = int(skill["total"])
	var rune_total := 0
	for art: Dictionary in runtime["combat_arts"]:
		rune_total += int(art["level"]) + int(art["temp"])
	var rune_inventory := 0
	for item: ItemInstances.Instance in items.all_instances():
		if item.owner_id == actor.id and item.location == ItemInstances.Location.INVENTORY and _native_items.category_of(item.definition_id) == 28:
			rune_inventory += 1
	return {"ref": actor.native_reference, "type": actor.native_type,
		"level": int(actor.native_profile["level"]), "runtime_class": int(runtime["class"]),
		"owner_ref": int(runtime["owner_ref"]), "flags20": actor.native_flags,
		"flags177": int(runtime["flags177"]), "flags502": (int(runtime["flags500"]) >> 16) & 0xff,
		"flags696": int(runtime["flags696"]), "class5_state": int(runtime["class5_state"]),
		"is_hero": actor.native_reference <= 16, "position": Vector3i(position.x, position.y, 0),
		"support_layer": actor.support_layer, "context_bytes": ambient.hero_set_counts.duplicate(),
		"query840": float(actor.native_profile["queries"][840]),
		"query843": float(actor.native_profile["queries"][843]),
		"query868": float(actor.native_profile["queries"][868]),
		"signed1258": int(runtime["signed1258"]), "flags179": int(runtime["flags179"]),
		"effects33_5": effects33_5, "party_count": 0, "effect42_contribution": effect42,
		"rune_skill_total": rune_total, "rune_inventory_count": rune_inventory,
		"admission_attributes": PackedInt32Array([attributes[0], attributes[1], attributes[5], attributes[2]]),
		"skill_ranks": ranks}

func _death_readers() -> Dictionary:
	var pools := NativeLoot.read_native_pools(install, _native_items)
	if pools.has("error"): return pools
	if not native_definition_metadata.is_valid():
		return {"error": "natural generation requires the qualified runtime definition-predicate adapter"}
	pools.merge({"items": _native_items, "weapons": _native_weapons,
		"wpmod": _native_wpmod, "creatures": _native_creatures, "balance": _native_balance,
		"definition_metadata": native_definition_metadata, "item_realization_metadata": _realization_metadata}, true)
	pools["rare_translations"] = native_source_context["rare_translations"]
	var source_sets: Array = [[]]
	for index: int in _native_sets.set_indices():
		while source_sets.size() <= index: source_sets.append([])
		source_sets[index] = Array(_native_sets.members_of(index))
	pools["sets"] = source_sets
	pools["set_member_worn"] = Callable(_source_item_adapter, "set_member_worn")
	var worn: Array[PackedByteArray] = []
	for instance: ItemInstances.Instance in items.all_instances():
		if instance.owner_id == player_id and instance.location == ItemInstances.Location.EQUIPPED:
			worn.append(instance.native_inline)
	pools["worn_inline"] = worn
	return pools

func _consume_native_death(victim: ActorState, killer: ActorState) -> void:
	if victim.native_death_consumed:
		return
	if victim.native_runtime.has("art_action"): AttackArt.finish(victim)
	if victim.native_runtime.has(PositionedTeleport.ACTION): PositionedTeleport._clear(victim)
	if victim.native_runtime.has(PositionedMeteor.ACTION): PositionedMeteor.clear(victim)
	victim.native_runtime.erase("confusion")
	victim.native_death_consumed = true
	victim.flags &= ~ActorState.FLAG_ALIVE
	victim.native_movement.state252 = 9
	victim.native_movement.substate254 = 0
	victim.native_runtime["flags176"] = int(victim.native_runtime["flags176"]) | 2
	victim.native_runtime["secondary"] = 6
	victim.native_runtime["state336"] = 6
	victim.native_target_id = killer.id
	victim.native_melee.cancel()
	victim.native_pursuit.clear()
	victim.heading = Vector2.ZERO
	victim.native_movement.stop()
	victim.direct_movement = false
	victim.movement_phase = 0
	victim.native_runtime["defence_control"] = 0
	retire_talk_actor(victim.id)
	if victim.id == player_id:
		hero_dead = true
		return
	var hero := registry.get_actor(player_id)
	if hero != null and int(victim.native_runtime["group"]) != 0 \
			and int(victim.native_runtime["life_authority"]) == hero.native_reference \
			and (int(victim.native_runtime["flags512"]) & 0x40) == 0:
		var group_error := _alert_source_group(int(victim.native_runtime["group"]), victim.native_reference)
		if group_error != "": error = group_error
	for index in range(native_callbacks.size() - 1, -1, -1):
		var row: Dictionary = native_callbacks[index]
		if int(row["actor_id"]) != victim.id or int(row["source_ref"]) != victim.native_reference:
			continue
		native_callbacks.remove_at(index)
		var callback_error := quest_log.invoke_death_callback(str(row["procedure"]), victim.id)
		native_transitions.append({"kind": "callback", "victim": victim.id,
			"source_ref": victim.native_reference, "procedure": str(row["procedure"]), "error": callback_error})
		if callback_error != "": error = callback_error
	var source := _death_actor(victim)
	var beneficiary := _death_actor(hero)
	var killer_state := _death_actor(killer)
	if source.has("error") or beneficiary.has("error") or killer_state.has("error"):
		error = str(source.get("error", beneficiary.get("error", killer_state.get("error", ""))))
		return
	var context := {"killer": killer_state, "difficulty": ambient.difficulty,
		"game_minutes": _native_minutes(), "hostile_to_hero": _hostile_to_hero(victim),
		"killer_in_hero_relations": killer.id == hero.id,
		"last_rune_source_ref": native_last_rune_ref, "last_accessory_source_ref": native_last_accessory_ref,
		"rune_clock_positive": native_source_context["rune_feature_enabled"],
		"rarity_thresholds": native_rarity_thresholds}
	var source_context := NativeSourceEvents.source_context({"balance": _native_balance},
		{"global_flags": native_source_context["global_flags"], "query868": killer_state["query868"]})
	if source_context.has("error"):
		error = str(source_context["error"])
		return
	if source_context.has("skill868_curve"):
		context["skill868_curve"] = source_context["skill868_curve"]
	if not victim.native_reward_consumed:
		victim.native_reward_consumed = true
		var reward := NativeReward.calculate(source, killer_state, context,
			{"items": _native_items, "creatures": _native_creatures, "balance": _native_balance})
		if reward.has("error"):
			error = str(reward["error"])
		elif killer.native_reference <= 16 and int(killer_state["owner_ref"]) == 0 \
				and not (int(source["runtime_class"]) == 5 and int(source["class5_state"]) != 0):
			var amount := 0 if (int(source["flags502"]) & 0x10) != 0 else int(reward["amount"])
			var award := {"action": 269, "source_ref": victim.native_reference, "receiver_ref": killer.native_reference,
				"word2": victim.native_reference, "word3": hero.native_reference, "word5": killer.native_reference,
				"word6": victim.native_reference, "word7": 1, "word8": amount, "amount": amount}
			_consume_reward269(award)
	if victim.native_generation_consumed:
		return
	victim.native_generation_consumed = true
	var readers := _death_readers()
	if readers.has("error"):
		error = str(readers["error"])
		native_transitions.append({"kind": "generation_refused", "victim": victim.id, "error": error})
		return
	var ledger := NativeLoot.process_death(source, beneficiary, context, readers, ambient.draw)
	if ledger.has("error"):
		error = str(ledger["error"])
		native_transitions.append({"kind": "generation_refused", "victim": victim.id, "error": error})
		return
	if not _emit_generation(ledger, victim.support_ref):
		return
	native_transitions.append({"kind": "generation", "victim": victim.id, "ledger": ledger})

## Materializes a loot-producer ledger: references, currency and ground items.
func _emit_generation(ledger: Dictionary, support_ref: int) -> bool:
	native_last_rune_ref = int(ledger["last_rune_source_ref"])
	native_last_accessory_ref = int(ledger["last_accessory_source_ref"])
	native_rarity_thresholds = ledger["rarity_thresholds"]
	for allocation: Dictionary in ledger["allocation_events"]:
		var reference := _allocate_native_reference()
		if allocation["kind"] == "construction":
			ledger["construction_requests"][int(allocation["index"])]["source_reference"] = reference
	var retained: Array[int] = []
	for construction: Dictionary in ledger["construction_requests"]:
		if construction.get("retained", false): retained.append(int(construction["source_reference"]))
	for emitted: Dictionary in ledger["produced"]:
		var position: Vector3i = emitted["position"]
		var placement: Dictionary = emitted.get("native_generated_placement", {})
		var layer := int(emitted["support_layer"])
		if emitted["kind"] == "currency":
			var coin := emitted.duplicate(true)
			coin["reference"] = retained.pop_front() if not retained.is_empty() else _allocate_native_reference()
			coin["consumed"] = false
			coin["support_ref"] = support_ref
			native_currency.append(coin)
			continue
		var realization: Dictionary = emitted["realization"]
		var reference: int = retained.pop_front() if not retained.is_empty() else _allocate_native_reference()
		var id := items.import_record({"definition_id": int(emitted["definition"]),
			"source_type": int(emitted["definition"]), "source_ref": reference,
			"source_flags": int(realization["instance_flags"]), "source_relation": support_ref,
			"native_inline": realization["native_inline"], "native_modifiers": realization["native_modifiers"],
			"native_state": {"realization": realization.duplicate(true)}}, ItemInstances.Location.GROUND, 0)
		if id == 0:
			error = items.error
			return false
		items.set_ground_source(id, position, layer, support_ref, placement)
		emitted["instance_id"] = id
		emitted["reference"] = reference
	loot_dirty = true
	return true

func _consume_reward269(event: Dictionary) -> void:
	var hero := registry.get_actor(player_id)
	if hero == null or int(event["receiver_ref"]) != hero.native_reference:
		error = "event269 recipient is outside the ordinary current-hero reward lane"
		return
	native_transitions.append({"kind": "reward", "event": event.duplicate(true)})
	award_xp(int(event["amount"]))

func _native_slot(actor: ActorState, item: ItemInstances.Instance, container: ItemInstances = items) -> int:
	var category := _native_items.category_of(item.definition_id)
	var slot := int({6:1,17:0,25:17,18:3,24:4,22:5,21:15,19:2,23:16,29:1,33:14,13:12}.get(category, -1))
	if category == 5:
		var descriptor := _native_weapons.native_payload(_native_items.weapon_row_of(item.definition_id))
		if descriptor.size() != 130: return -1
		slot = 12 if descriptor[30] in [7,12] else 13
	if category in [8,20]:
		for candidate: int in ([8,9,10,11] if category == 8 else [6,7]):
			if not _slot_admitted(actor, candidate): continue
			var occupied := false
			for current: ItemInstances.Instance in container.all_instances():
				if current.owner_id == actor.id and current.location == ItemInstances.Location.EQUIPPED and current.slot == candidate:
					occupied = true
			if not occupied: return candidate
		return -1
	return slot if _slot_admitted(actor, slot) else -1

func _slot_admitted(actor: ActorState, slot: int) -> bool:
	if actor.native_reference > 16: return slot >= 0 and slot <= 17
	if actor.native_type == 1: return slot in [0,5,17,1,15,3,8,6,2,9,12,13]
	return false

func _item_admission(actor: ActorState, item: ItemInstances.Instance) -> String:
	if item.native_inline.size() != 130:
		return "item has no complete native acquire requirement payload"
	var bytes := item.native_inline
	var adapter_error := _bind_source_adapters()
	if adapter_error != "": return adapter_error
	var translation: Dictionary = _source_item_adapter.class_translation(actor.native_type, item.definition_id)
	if translation.has("error"): return str(translation["error"])
	var virtual: Dictionary = _source_item_adapter._virtual_admission(item.definition_id,
		_native_items.category_of(item.definition_id), bytes, actor.native_type, int(translation["translation"]))
	if virtual.has("error"): return str(virtual["error"])
	if not virtual["admitted"]: return "native item virtual class admission excludes this hero"
	var reason := _refresh_actor_profile(actor)
	if reason != "": return reason
	if bytes[20] > int(actor.native_profile["level"]):
		return "native item level requirement is not met"
	var attributes: PackedInt32Array = actor.native_profile["attributes"]
	for index in 4:
		if bytes[21 + index] > attributes[[0,1,5,2][index]]:
			return "native item attribute requirement is not met"
	if bytes[26] != 0 and bytes[27] != 0 and _skill_total(actor, bytes[26]) < bytes[27]:
		return "native item skill requirement is not met"
	return ""

func equip_item(instance_id: int) -> String:
	var actor := registry.get_actor(player_id)
	var item := items.instance(instance_id)
	if actor == null or item == null or item.owner_id != player_id or item.location not in [ItemInstances.Location.INVENTORY, ItemInstances.Location.EQUIPPED]:
		return "equip requires this hero's carried instance"
	if item.location == ItemInstances.Location.EQUIPPED:
		return ""
	var reason := _item_admission(actor, item)
	if reason != "": return reason
	var slot := _native_slot(actor, item)
	if slot < 0: return "item has no compatible native worn slot"
	var staged := _stage_items()
	staged.restore_next_id(items.next_id())
	var staged_item := staged.instance(instance_id)
	for current: ItemInstances.Instance in staged.all_instances():
		if current.owner_id == player_id and current.location == ItemInstances.Location.EQUIPPED and current.slot == slot:
			staged.transfer(current.instance_id, ItemInstances.Location.INVENTORY, player_id)
	var translation: Dictionary = _source_item_adapter.class_translation(actor.native_type, item.definition_id)
	if translation.has("error"): return str(translation["error"])
	var remapped := int(translation["translation"])
	if remapped == 0 or remapped == 32352: remapped = item.definition_id
	staged.remap_definition(instance_id, remapped)
	staged.transfer(instance_id, ItemInstances.Location.EQUIPPED, player_id, slot)
	staged_item.source_relation = actor.native_reference
	staged_item.native_state["inventory_owner_ref"] = 0
	return _commit_item_container(actor, staged)

## Removal is never gated by _item_admission: a wear-permission rule that stops
## holding would otherwise trap the hero in gear they cannot take off. transfer()
## bumps the owner's equipment revision as the item leaves EQUIPPED, and
## _commit_item_container sets the global revision and invalidates both profile
## caches, so nothing here touches a counter by hand.
func unequip_item(instance_id: int) -> String:
	var actor := registry.get_actor(player_id)
	var item := items.instance(instance_id)
	if actor == null or item == null or item.owner_id != player_id \
			or item.location not in [ItemInstances.Location.INVENTORY, ItemInstances.Location.EQUIPPED]:
		return "unequip requires this hero's carried instance"
	if item.location == ItemInstances.Location.INVENTORY:
		return ""
	var staged := _stage_items()
	staged.restore_next_id(items.next_id())
	var reason := staged.transfer(instance_id, ItemInstances.Location.INVENTORY, player_id)
	if not reason.is_empty():
		return reason
	return _commit_item_container(actor, staged)


func inventory_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for item: ItemInstances.Instance in items.all_instances():
		if item.owner_id != player_id or item.location not in [ItemInstances.Location.INVENTORY, ItemInstances.Location.EQUIPPED]:
			continue
		var actor := registry.get_actor(player_id)
		var admission := _item_admission(actor, item)
		var slot := _native_slot(actor, item)
		var details := "Native instance %d · definition %d" % [item.source_ref, item.definition_id]
		if item.native_inline.size() == 130:
			details += "\nLevel requirement %d · damage %d–%d · mitigation %d" % [
				item.native_inline[20], item.native_inline.decode_s16(28),
				item.native_inline.decode_s16(36), item.native_inline.decode_s16(50)]
		var name := _native_items.native_source_name(item.definition_id, install)
		rows.append({"instance_id": item.instance_id, "definition_id": item.definition_id,
			"owner_id": item.owner_id, "location": item.location, "slot": item.slot,
			"name": str(name["name"]) if name.has("name") else _native_items.name_of(item.definition_id),
			"details": details if admission.is_empty() else details + "\n" + admission,
			"can_equip": item.location == ItemInstances.Location.INVENTORY and admission.is_empty() and slot >= 0,
			"usable": admission.is_empty(), "can_drop": true})
	return rows

func request_collect_nearest() -> Dictionary:
	var actor := registry.get_actor(player_id)
	if not _native_alive(actor): return {"ok": false, "error": "collect requires a live hero"}
	var nearest := 0
	var currency_ref := 0
	var distance := 2147483647
	for item: ItemInstances.Instance in items.all_instances():
		if item.location != ItemInstances.Location.GROUND or not item.native_state.has("ground"): continue
		var ground: Dictionary = item.native_state["ground"]
		if int(ground["layer"]) != actor.support_layer: continue
		var position: Vector3i = ground["position"]
		var candidate := HandMode.raw_distance(actor.native_movement.world_position, Vector2i(position.x, position.y))
		if candidate < distance:
			distance = candidate
			nearest = item.instance_id
	for currency: Dictionary in native_currency:
		if currency["consumed"] or int(currency["support_layer"]) != actor.support_layer: continue
		var position: Vector3i = currency["position"]
		var candidate := HandMode.raw_distance(actor.native_movement.world_position, Vector2i(position.x, position.y))
		if candidate < distance:
			distance = candidate
			nearest = 0
			currency_ref = int(currency["reference"])
	if nearest != 0:
		var reason := request_pickup(nearest)
		return {"ok": reason.is_empty(), "error": reason, "instance_id": nearest}
	if currency_ref != 0:
		native_pending_currency_ref = currency_ref
		for currency: Dictionary in native_currency:
			if int(currency["reference"]) == currency_ref:
				var position: Vector3i = currency["position"]
				move_command(Movement.native_cell(Vector2i(position.x, position.y)))
				return {"ok": true, "instance_id": 0}
	return {"ok": false, "error": "no native ground item or currency is available"}

func _pickup_ready(actor: ActorState, item: ItemInstances.Instance) -> Dictionary:
	if not _native_alive(actor) or item.location != ItemInstances.Location.GROUND or not item.native_state.has("ground"):
		return {"error": "pickup requires a live body and genuine ground instance"}
	var ground: Dictionary = item.native_state["ground"]
	var position: Vector3i = ground["position"]
	if int(ground["layer"]) != actor.support_layer:
		return {"ready": false}
	var distance := HandMode.raw_distance(actor.native_movement.world_position, Vector2i(position.x, position.y))
	if distance > (100 if actor.native_reference <= 16 else 200):
		return {"ready": false}
	var recipient := ActorState.new()
	recipient.native_type = item.definition_id
	recipient.native_reference = item.source_ref
	recipient.native_flags = item.source_flags
	recipient.native_movement.bind_native_position(Vector2i(position.x, position.y))
	recipient.support_layer = int(ground["layer"])
	recipient.support_ref = int(ground["support"])
	var visibility := _native_los(actor, recipient)
	if visibility.has("error"): return visibility
	return {"ready": bool(visibility["los"]) and (item.source_flags & (0x10 | 0x1000 | 2)) == 0}

func _commit_item_container(actor: ActorState, staged: ItemInstances) -> String:
	var equipment := _native_equipment(actor, staged)
	if equipment.has("error"): return str(equipment["error"])
	var profile := ActorStats.native_profile(_native_creatures, actor.native_type,
		hero_level if actor.id == player_id else int(actor.native_runtime["level"]),
		_native_balance, ambient.difficulty, equipment["equipped"], _profile_inputs(actor, equipment, staged))
	if profile.has("error"): return str(profile["error"])
	var probe := ActorState.new()
	var reason := _configure_native_actor(probe, actor.native_type, int(profile["movement"]),
		actor.native_movement.mode, int(equipment["first"]), int(equipment["second"]))
	if reason != "": return reason
	var revision := items.revision
	items = staged
	items.revision = revision + 1
	cancel_attack(actor.id)
	actor.native_profile_revision = -1
	if actor.id == player_id:
		_hero_items_revision = -1
		reason = refresh_hero_movement()
	else:
		reason = _refresh_actor_profile(actor)
	loot_dirty = true
	return reason

func _complete_currency_pickup() -> void:
	if native_pending_currency_ref == 0: return
	var actor := registry.get_actor(player_id)
	if not _native_alive(actor): return
	for currency: Dictionary in native_currency:
		if int(currency["reference"]) != native_pending_currency_ref: continue
		if currency["consumed"]:
			native_pending_currency_ref = 0
			return
		var position: Vector3i = currency["position"]
		if int(currency["support_layer"]) == actor.support_layer \
				and HandMode.raw_distance(actor.native_movement.world_position, Vector2i(position.x, position.y)) <= 100:
			var target := ActorState.new()
			target.native_type = int(currency["definition"])
			target.native_reference = int(currency["reference"])
			target.native_movement.bind_native_position(Vector2i(position.x, position.y))
			target.support_ref = int(currency["support_ref"])
			target.support_layer = int(currency["support_layer"])
			var visibility := _native_los(actor, target)
			if visibility.has("error"):
				error = str(visibility["error"])
				native_pending_currency_ref = 0
				return
			if not visibility["los"]: return
			currency["consumed"] = true
			native_pending_currency_ref = 0
			hero_gold += int(currency["quantity"])
			native_transitions.append({"kind": "currency_acquire", "reference": currency["reference"], "quantity": currency["quantity"]})
			loot_dirty = true
		return

func _stage_items(container: ItemInstances = items) -> ItemInstances:
	var staged := ItemInstances.from_snapshot(container.snapshot())
	staged.restore_next_id(container.next_id())
	staged.revision = container.revision
	staged.equipment_revisions = container.equipment_revisions.duplicate()
	return staged

func _native_world_snapshot() -> Dictionary:
	return {"next_reference": native_next_reference, "encounter_quest": native_encounter_quest,
		"callbacks": native_callbacks.duplicate(true), "pending_events": native_pending_events.duplicate(true),
		"transitions": native_transitions.duplicate(true), "rarity_thresholds": native_rarity_thresholds.duplicate(),
		"last_rune_ref": native_last_rune_ref, "last_accessory_ref": native_last_accessory_ref,
		"currency": native_currency.duplicate(true), "pending_currency_ref": native_pending_currency_ref,
		"context": native_source_context.duplicate(true), "item_revision": items.revision,
		"retired_actors": native_retired_actors.duplicate(true), "corpse_effects": native_corpse_effects.duplicate(true),
		"corpse_fx": native_corpse_fx_owner.snapshot() if native_corpse_fx_owner != null and not _native_corpse_fx_pending else native_corpse_fx_state.duplicate(true),
		"equipment_revisions": items.equipment_revisions.duplicate(), "hero_dead": hero_dead}

func _restore_native_world(state: Dictionary) -> void:
	native_next_reference = int(state["next_reference"])
	native_encounter_quest = int(state["encounter_quest"])
	native_callbacks.assign(state["callbacks"])
	native_pending_events.assign(state["pending_events"])
	native_transitions.assign(state["transitions"])
	native_rarity_thresholds = state["rarity_thresholds"].duplicate()
	native_last_rune_ref = int(state["last_rune_ref"])
	native_last_accessory_ref = int(state["last_accessory_ref"])
	native_currency.assign(state["currency"])
	native_pending_currency_ref = int(state["pending_currency_ref"])
	native_source_context = state["context"].duplicate(true)
	hero_dead = bool(state["hero_dead"])
	native_retired_actors.assign(state["retired_actors"])
	native_corpse_effects.assign(state["corpse_effects"])
	native_corpse_fx_state = state["corpse_fx"].duplicate(true)
	_native_corpse_fx_pending = true
	native_corpse_fx_owner = null
	native_corpse_effect_handler = Callable()
	loot_dirty = true
	if sim != null and sim.interior != null and sim.walk != null:
		_source_event_adapter = NativeSourceEvents.new(registry, sim.interior, sim.walk,
			_native_items, _native_creatures, _native_factions, sim.interior._statics, native_source_context)
		native_event_metadata = Callable(_source_event_adapter, "event")

func _validate_native_world(state: Variant, snap: Dictionary, container: ItemInstances) -> String:
	if not SaveState._keys(state, ["next_reference", "encounter_quest", "callbacks", "pending_events",
			"transitions", "rarity_thresholds", "last_rune_ref", "last_accessory_ref", "currency",
			"pending_currency_ref", "context", "item_revision", "equipment_revisions", "hero_dead",
			"retired_actors", "corpse_effects", "corpse_fx"]):
		return "save lacks the complete native world/action/lethal continuation"
	for key: String in ["next_reference", "encounter_quest", "last_rune_ref", "last_accessory_ref", "pending_currency_ref", "item_revision"]:
		if not _save_integer(state[key], -1 if key == "encounter_quest" else 0, 2147483647):
			return "invalid native world " + key
	if state["next_reference"] < 17 or not state["context"] is Dictionary or not state["equipment_revisions"] is Dictionary or not state["hero_dead"] is bool:
		return "native source continuation/context differs"
	if not state["context"].get("rune_feature_enabled") is bool \
			or not _save_integer(state["context"].get("cell_entry_serial"), 0, 2147483647) \
			or not _save_integer(state["context"].get("global_flags"), 0, 0xffffffff):
		return "native source feature/engine/occupancy context is malformed"
	for key: String in ["callbacks", "pending_events", "transitions", "rarity_thresholds", "currency", "retired_actors", "corpse_effects"]:
		if not state[key] is Array: return "native world ledger is not an array: " + key
	var fx_reason: String = NativeCorpseEffects.validate_snapshot(state["corpse_fx"],
		float(snap["ambient_source"]["clock_ms"]) * 0.001)
	if fx_reason != "": return fx_reason
	var population_reason: String = NativeObjectPopulation.validate_context(state["context"])
	if population_reason != "": return population_reason
	if state["context"].has("corpse_environment"):
		var environment_reason: String = preload("res://world/native_corpse_environment.gd").validate_snapshot(
			state["context"]["corpse_environment"])
		if environment_reason != "":
			return environment_reason
	elif not state["corpse_fx"].is_empty():
		return "saved configured corpse effects lost their source environment owner"
	if state["context"].has(NativeObjectPopulation.CONTEXT_KEY):
		if dialogue_runtime == null or _source_bootstrap == null or sim == null or sim.interior == null:
			return "restored corpse producer census requires its actual script/static owners"
		population_reason = NativeObjectPopulation.validate_bindings(state["context"],
			_source_bootstrap, dialogue_runtime.code, sim.interior._statics, _native_items)
		if population_reason != "":
			return population_reason
	var actors := {}
	var references := {}
	var occupancy_orders := {}
	var actor_runtime: Dictionary = {}
	var expected_groups: Dictionary = {}
	var retired_ids := {}
	var previous_retired := 0
	for retired: Variant in state["retired_actors"]:
		var reason := _validate_retired_corpse(retired, snap, container)
		if reason != "": return reason
		var retired_id := int(retired["id"])
		if retired_id <= previous_retired:
			return "retired source identities are duplicated/not sorted"
		previous_retired = retired_id
		retired_ids[retired_id] = true
	var all_actors: Array = snap["actors"].duplicate()
	all_actors.append_array(state["retired_actors"])
	for incoming: Variant in all_actors:
		if not incoming is Dictionary or not incoming.get("native_source") is Dictionary:
			return "native source actor state unavailable"
		if not _save_integer(incoming.get("id"), 1, 2147483647) \
				or not incoming.get("native_movement") is Dictionary \
				or Movement.validate(incoming["native_movement"]) != "" \
				or not _save_integer(incoming.get("support_ref"), 0, 0xffffffff) \
				or not _save_integer(incoming.get("support_layer"), 0, 15):
			return "native source actor position/support record is malformed"
		if actors.has(int(incoming["id"])) or int(incoming["id"]) >= int(snap["next_actor_id"]):
			return "live/retired source actor identity duplicates/would be reissued"
		var actor_state: Dictionary = incoming["native_source"]
		if not _save_integer(actor_state.get("reference"), 0, 2147483647):
			return "native actor reference is malformed"
		var ref := int(actor_state["reference"])
		if ref != 0:
			if references.has(ref) or ref >= int(state["next_reference"]):
				return "native actor reference duplicates/would be reissued"
			references[ref] = true
			var runtime: Variant = ActorState.decode_source_data(actor_state.get("runtime"))
			if not runtime is Dictionary or not _save_integer(runtime.get("cell_entry_order"), 1, int(state["context"]["cell_entry_serial"])) \
					or occupancy_orders.has(int(runtime["cell_entry_order"])):
				return "native cell-head entry order is malformed/duplicated"
			if not PositionedTeleport.valid(runtime, incoming["native_movement"], incoming.get("native_motion")) \
					or not PositionedMeteor.valid_action(runtime, incoming["native_movement"], incoming.get("native_motion"), int(state["next_reference"])) \
					or (runtime.has(PositionedTeleport.ACTION) and runtime.has(PositionedMeteor.ACTION)):
				return "saved positioned spell lost its cast or effect owner"
			if runtime.has("source_listener8") and (runtime.get("origin") != "authored" \
					or not runtime["source_listener8"] is int or runtime["source_listener8"] not in [0, 0x80]):
				return "saved listener byte lacks its authored actor"
			if not runtime.get("group") is int or runtime["group"] < 0 or runtime["group"] > 0xffffffff \
					or runtime.get("origin") != "authored" and runtime["group"] != 0:
				return "native actor group585 is malformed or invented outside authored creation"
			actor_runtime[int(incoming["id"])] = runtime
			var group := int(runtime["group"])
			if group != 0 and not retired_ids.has(int(incoming["id"])):
				if not expected_groups.has(group): expected_groups[group] = []
				expected_groups[group].append(ref)
			occupancy_orders[int(runtime["cell_entry_order"])] = true
			var position := Vector2i(int(incoming["native_movement"]["world_position"][0]), int(incoming["native_movement"]["world_position"][1]))
			if runtime.get("occupancy_cell") != Movement.native_cell(position) \
					or runtime.get("occupancy_support") != int(incoming["support_ref"]) \
					or runtime.get("occupancy_layer") != int(incoming["support_layer"]):
				return "native cell-head entry lost its accepted position/support"
		actors[int(incoming["id"])] = incoming
	for actor_id: int in actor_runtime:
		var runtime: Dictionary = actor_runtime[actor_id]
		if not runtime.has("art_action"): continue
		var art_error := AttackArt.validate(runtime["art_action"])
		if not art_error.is_empty(): return art_error
		var action: Dictionary = runtime["art_action"]
		var target_id := int(action["target"])
		if actor_id != int(snap["player_id"]) or not actors.has(target_id) \
				or retired_ids.has(target_id) or action["target_ref"] != actors[target_id]["native_source"]["reference"]:
			return "Saved Attack lost its current target/reference lifetime."
	var groups_error := _validate_source_groups(state["context"].get("groups29968"), expected_groups)
	if groups_error != "": return groups_error
	if state["context"].has(PositionedMeteor.FLIGHTS) and not PositionedMeteor.valid_flights( \
			state["context"][PositionedMeteor.FLIGHTS], actors, references, int(state["next_reference"])):
		return "saved positioned Meteor lost its source or independent world drops"
	for effect: Variant in state["corpse_effects"]:
		if not SaveState._keys(effect, ["actor_id", "source_reference", "generation", "operation", "operand"]) \
				or not _save_integer(effect["actor_id"], 1, 2147483647) \
				or not actors.has(int(effect["actor_id"])) or retired_ids.has(int(effect["actor_id"])) \
				or effect["source_reference"] != actors[int(effect["actor_id"])]["native_source"]["reference"] \
				or effect["generation"] != actors[int(effect["actor_id"])]["native_source"]["corpse"]["generation"] \
				or effect["operation"] not in ["cancel_transformation", "source_reset_event", "body_effect_request",
					"death_effect789", "post_animation_effect907", "retirement_effect"] \
				or not ActorState._source_data_only(effect["operand"]):
			return "pending source corpse effect lost its actual actor/generation/operation"
	for item: ItemInstances.Instance in container.all_instances():
		if item.source_ref == 0: continue
		if references.has(item.source_ref) or item.source_ref >= int(state["next_reference"]):
			return "native item reference duplicates/would be reissued"
		if item.location == ItemInstances.Location.GROUND and not item.native_state.has("ground"):
			return "native ground item lacks raw source placement/support"
		references[item.source_ref] = item
	var population: Dictionary = state["context"].get("corpse_object_population", {})
	for execution: Dictionary in population.get("executions", []):
		var reference := int(execution["source_reference"])
		if reference >= int(state["next_reference"]):
			return "native cObject execution reference would be reissued"
		if references.has(reference):
			var existing: Variant = references[reference]
			if not existing is ItemInstances.Instance or existing.definition_id != int(execution["type"]):
				return "native cObject execution duplicates an unrelated source identity"
		else:
			references[reference] = true
	var expected_fx_owner := "native-corpse:" + str(snap["start_class"]) + ":" \
		+ str(snap["content_identity"].get("sha256", ""))
	fx_reason = NativeCorpseEffects.validate_bindings(state["corpse_fx"], actors, retired_ids,
		state["context"], state["corpse_effects"], int(state["next_reference"]), expected_fx_owner)
	if fx_reason != "":
		return fx_reason
	for owner: Variant in state["equipment_revisions"]:
		if not owner is int or not actors.has(owner) or not _save_integer(state["equipment_revisions"][owner], 0, 2147483647):
			return "saved equipment cache revision owner/value differs"
	var callback_actors := {}
	for row: Variant in state["callbacks"]:
		if not SaveState._keys(row, ["actor_id", "source_ref", "procedure", "source_offset"]) \
				or not _save_integer(row["actor_id"], 1, 2147483647) or not actors.has(int(row["actor_id"])) \
				or not row["procedure"] is String or not _save_integer(row["source_offset"], -1, 2147483647):
			return "native callback registration is malformed"
		var incoming: Dictionary = actors[int(row["actor_id"])]
		if incoming["native_source"]["reference"] != row["source_ref"] or incoming["native_source"]["death_consumed"] \
				or callback_actors.has(int(row["actor_id"])) or dialogue_runtime == null:
			return "native callback duplicates/targets a consumed or unidentified actor"
		var procedure: Dictionary = dialogue_runtime.table.procedure(row["procedure"])
		if procedure.is_empty() or int(procedure.get("quest", -1)) != int(state["encounter_quest"]):
			return "native callback lies outside the selected source quest association"
		callback_actors[int(row["actor_id"])] = row
	var authored_ids: Dictionary = {}
	var creation_identities: Dictionary = {}
	for entry: Variant in snap["cast"]:
		if not entry is Dictionary: return "native cast is malformed"
		var declaration: Variant = ActorState.decode_source_data(entry.get("creation"))
		if not declaration is Dictionary: return "native creation metadata is malformed"
		var actor_id := int(entry["actor_id"])
		if actor_id == 0 or not actors.has(actor_id): continue
		if retired_ids.has(actor_id) and not entry.get("deleted", false):
			return "retired source actor retained a live cast binding"
		if actor_runtime.has(actor_id) and actor_runtime[actor_id].get("origin") == "authored":
			var runtime: Dictionary = actor_runtime[actor_id]
			var declared_group := _source_creation_group(declaration)
			if declared_group.has("error"): return str(declared_group["error"])
			if authored_ids.has(actor_id) or runtime["group"] != declared_group["group"] \
					or runtime.get("creation_tags") != declaration["tags"] \
					or runtime.get("source_offset") != declaration["source_offset"] \
					or runtime.get("handle") != entry.get("handle"):
				return "saved authored group lost its original declaration/reference binding"
			# Only passive bootstrap provenance denotes a single birth. Live
			# sector reentry may execute the same record into another native ref.
			if bool(entry.get("bootstrap", false)):
				var offset := int(declaration["source_offset"])
				if creation_identities.has(offset):
					return "saved authored group duplicates its bootstrap creation record"
				creation_identities[offset] = true
			authored_ids[actor_id] = true
		var callback := str(declaration.get("death_callback", ""))
		if callback.is_empty(): continue
		var procedure: Dictionary = dialogue_runtime.table.procedure(callback) if dialogue_runtime != null else {}
		if procedure.is_empty() or int(procedure.get("quest", -1)) != int(state["encounter_quest"]): continue
		var consumed: Variant = actors[actor_id]["native_source"]["death_consumed"]
		if consumed == callback_actors.has(actor_id):
			return "selected source callback consumption/registration differs"
		if not consumed and (callback_actors[actor_id]["source_offset"] != declaration["source_offset"]
				or callback_actors[actor_id]["procedure"] != callback):
			return "selected source callback registration lost its original identity"
		var deliveries := 0
		for transition: Variant in state["transitions"]:
			if not transition is Dictionary:
				return "native callback consumption ledger is malformed"
			if transition.get("kind") != "callback" or transition.get("victim") != actor_id:
				continue
			if transition.get("source_ref") != actors[actor_id]["native_source"]["reference"] \
					or transition.get("procedure") != callback or not transition.get("error") is String:
				return "consumed callback lost its original actor/source/procedure"
			deliveries += 1
		if deliveries != (1 if consumed else 0):
			return "native callback was lost or delivered more than once for its source identity"
	for actor_id: int in actor_runtime:
		if actor_runtime[actor_id].get("origin") == "authored" and not authored_ids.has(actor_id):
			return "saved authored group actor has no original cast declaration"
	var previous_threshold := -1
	for threshold: Variant in state["rarity_thresholds"]:
		if not threshold is Vector2i or threshold.x <= previous_threshold or threshold.y < 0:
			return "native rarity-map lost ordered positive integer framing"
		previous_threshold = threshold.x
	for event: Variant in state["pending_events"]:
		if not event is Dictionary or event.get("event_kind") != 5 \
				or not actors.has(int(event.get("source_id", 0))) or not actors.has(int(event.get("target_id", 0))) \
				or retired_ids.has(int(event.get("source_id", 0))) or retired_ids.has(int(event.get("target_id", 0))) \
				or event.get("source_reference") != actors[int(event["source_id"])]["native_source"]["reference"] \
				or not event.get("profile") is Dictionary or not event.get("source_operands") is Dictionary \
				or not _save_integer(event.get("serial"), 1, 2147483647) or event.get("marker") not in [1,2]:
			return "pending native impact identity/payload differs"
		var payload: Variant = event.get("attack_payload")
		if not payload is PackedByteArray or payload.size() != 32 \
				or payload.decode_u32(8) != int(event["source_reference"]) \
				or not is_finite(payload.decode_float(28)) \
				or not event["source_operands"].get("held") is Dictionary \
				or not event["source_operands"].get("effect49") is bool \
				or not _save_integer(event["source_operands"].get("second_hand"), 0, Sacred.Weapons.MAX_TYPE):
			return "pending native kind5 attack packet/operands are malformed"
		var held: Dictionary = event["source_operands"]["held"]
		if payload.decode_u32(0) != int(held.get("definition", 0)) \
				or payload.decode_u32(4) != int(held.get("reference", 0)):
			return "pending native kind5 packet lost its retained actual hand"
	var generation_deliveries := {}
	var reward_deliveries := {}
	var victim_refs := {}
	for actor_id: int in actors:
		var reference := int(actors[actor_id]["native_source"]["reference"])
		if reference != 0:
			victim_refs[reference] = actor_id
	for transition: Variant in state["transitions"]:
		if not transition is Dictionary or not transition.get("kind") is String:
			return "consumed native transition ledger differs"
		if transition["kind"] in ["generation", "generation_refused"]:
			var victim: Variant = transition.get("victim")
			if not victim is int or not actors.has(victim) \
					or not actors[victim]["native_source"]["generation_consumed"]:
				return "native generation ledger lost its consumed victim"
			generation_deliveries[victim] = int(generation_deliveries.get(victim, 0)) + 1
		elif transition["kind"] == "reward":
			var event: Variant = transition.get("event")
			if not event is Dictionary or not event.get("source_ref") is int \
					or not victim_refs.has(event["source_ref"]):
				return "native reward ledger lost its actual victim source reference"
			var victim: int = victim_refs[event["source_ref"]]
			if not actors[victim]["native_source"]["reward_consumed"]:
				return "native reward ledger precedes its consumed source latch"
			reward_deliveries[victim] = int(reward_deliveries.get(victim, 0)) + 1
	for actor_id: int in actors:
		var source: Dictionary = actors[actor_id]["native_source"]
		if source["reference"] == 0:
			continue
		if (source["reward_consumed"] or source["generation_consumed"]) and not source["death_consumed"] \
				or int(generation_deliveries.get(actor_id, 0)) != (1 if source["generation_consumed"] else 0) \
				or int(reward_deliveries.get(actor_id, 0)) > (1 if source["reward_consumed"] else 0):
			return "native lethal generation/reward ledgers were lost or consumed more than once"
	var recovery_reason := _validate_hero_recovery_history(state, actors, actor_runtime, int(snap["player_id"]))
	if not recovery_reason.is_empty():
		return recovery_reason
	if actors.has(int(snap["player_id"])) \
			and state["hero_dead"] != actors[int(snap["player_id"])]["native_source"]["death_consumed"]:
		return "saved hero death fact disagrees with its current native lethal owner"
	var pending_currency_found := int(state["pending_currency_ref"]) == 0
	for currency: Variant in state["currency"]:
		if not currency is Dictionary or not _save_integer(currency.get("reference"), 17, 2147483647) \
				or references.has(int(currency["reference"])) or currency["reference"] >= state["next_reference"] \
				or not currency.get("position") is Vector3i or not currency.get("consumed") is bool \
				or not _save_integer(currency.get("quantity"), 0, 2147483647) \
				or not _save_integer(currency.get("support_layer"), 0, 15) \
				or not _save_integer(currency.get("support_ref"), 0, 0xffffffff):
			return "native currency construction/ownership ledger differs"
		references[int(currency["reference"])] = true
		if int(currency["reference"]) == int(state["pending_currency_ref"]) and not currency["consumed"]:
			pending_currency_found = true
	if not pending_currency_found: return "pending currency refers to a consumed/absent construction"
	return ""

## Episode receipts own spent healing/gold/events after the actor is live again.
## They do not reserve new identities and never stand in for source FX receipts.
func _validate_hero_recovery_history(state: Dictionary, actors: Dictionary,
		runtimes: Dictionary, hero_id: int) -> String:
	var receipts := {}
	for row: Dictionary in state["transitions"]:
		if row["kind"] != "hero_recovery":
			continue
		if not SaveState._keys(row, ["kind", "actor_id", "source_reference", "generation",
				"gold_before", "gold_after", "difficulty", "hp_max", "hp_cache", "flags512_before",
				"flags512_after", "positioned", "world_position", "support_layer", "support_ref",
				"field92", "event265", "owner_event1", "source_reset_event", "reset_event361_transport"]) \
				or row["actor_id"] != hero_id or not actors.has(hero_id) \
				or row["source_reference"] != actors[hero_id]["native_source"]["reference"] \
				or not _save_integer(row["generation"], 1, 0xffffffff) \
				or receipts.has(int(row["generation"])):
			return "hero recovery receipt duplicates/lost its actual source generation"
		for key: String in ["gold_before", "gold_after", "hp_max", "hp_cache", "flags512_before", "flags512_after", "support_ref"]:
			if not _save_integer(row[key], 0, 0xffffffff):
				return "hero recovery receipt has invalid " + key
		if not _save_integer(row["difficulty"], 0, 4) \
				or not _save_integer(row["support_layer"], 0, 15) \
				or row["hp_max"] <= 0 or row["hp_cache"] != row["hp_max"] \
				or row["field92"] != 0 or row["event265"] != {"argument1": 4, "argument2": 5} \
				or row["owner_event1"] != row["source_reference"] or row["source_reset_event"] != 361 \
				or row["reset_event361_transport"] != false or not row["positioned"] is bool \
				or not row["world_position"] is Array or row["world_position"].size() != 2 \
				or not _save_integer(row["world_position"][0], -2147483648, 2147483647) \
				or not _save_integer(row["world_position"][1], -2147483648, 2147483647):
			return "hero recovery receipt lost its actual resources/position/event operands"
		var gold := int(row["gold_before"])
		var penalty: int = gold >> 1 if int(row["difficulty"]) == 4 else \
			gold / [20, 10, 7, 5][int(row["difficulty"])]
		if row["gold_after"] != gold - penalty \
				or row["flags512_after"] != ((int(row["flags512_before"]) & ~0x8000) | 0x100000):
			return "hero recovery receipt disagrees with native gold/flags arithmetic"
		receipts[int(row["generation"])] = row
	var completed := 0
	for actor_id: int in runtimes:
		var history: Variant = runtimes[actor_id].get("corpse_history", [])
		if not history is Array or not history.is_empty() and actor_id != hero_id:
			return "recovery history exists outside its source hero owner"
		for episode: Variant in history:
			if not episode is Dictionary or not episode.get("corpse") is Dictionary \
					or not _save_integer(episode["corpse"].get("generation"), 1, 0xffffffff):
				return "hero recovery history packet is malformed"
			var generation := int(episode["corpse"]["generation"])
			if not receipts.has(generation):
				return "completed hero generation lost its once-only recovery receipt"
			completed += 1
	if completed != receipts.size():
		return "hero recovery receipt has no retained native corpse generation"
	return ""

## Tombstones keep complete source/control/latch evidence, never live objects.
func _validate_retired_corpse(incoming: Variant, snap: Dictionary, container: ItemInstances) -> String:
	if not SaveState._keys(incoming, SaveState.ACTOR_FIELDS):
		return "retired corpse lacks its full actor identity packet"
	for key: String in ["id", "record_id", "native_type", "native_flags", "support_layer", "support_ref",
			"hp", "hp_max", "flags", "ticks", "movement_phase"]:
		if not _save_integer(incoming[key], 0, 0xffffffff):
			return "retired corpse has invalid integer " + key
	for key: String in ["cell_x", "cell_y", "facing_x", "facing_y", "heading_x", "heading_y"]:
		if not SaveState._number(incoming[key]):
			return "retired corpse has invalid coordinate " + key
	if incoming["id"] <= 0 or incoming["id"] == snap["player_id"] or incoming["hp"] != 0 \
			or incoming["hp_max"] <= 0 or incoming["support_layer"] > 15 \
			or (int(incoming["flags"]) & ActorState.FLAG_ALIVE) != 0 \
			or incoming["movement_phase"] != 0 or incoming["direct_movement"] != false \
			or not incoming["local_command_direct"] is bool:
		return "retired corpse retained live hero/body/movement state"
	var actor := ActorState.new()
	actor.id = int(incoming["id"])
	actor.native_type = int(incoming["native_type"])
	actor.native_flags = int(incoming["native_flags"])
	actor.hp = 0
	actor.flags = int(incoming["flags"])
	var reason := actor.native_movement.restore(incoming["native_movement"])
	if reason != "": return reason
	reason = SaveState._validate_motion_fields(incoming["native_motion"])
	if reason != "": return reason
	var built: Variant = _restore_motion(incoming, incoming["native_motion"])
	if not built is ActorMotion:
		return str(built.get("error", "retired native motion factory failed")) if built is Dictionary else "retired native motion unavailable"
	actor.native_motion = built
	reason = actor.native_motion.restore(incoming["native_motion"])
	if reason != "": return reason
	reason = actor.restore_native(incoming["native_source"], true)
	if reason != "": return reason
	if actor.native_runtime.get("origin") != "authored" or not actor.native_corpse.spatial_retired \
			or not actor.native_corpse.removed or not actor.native_death_consumed \
			or not actor.native_reward_consumed or not actor.native_generation_consumed:
		return "retired source corpse lost its completed once-only lethal ledgers"
	var world: Dictionary = ActorState.decode_source_data(snap["native_world"])
	var generation_attempts := 0
	var reward_deliveries := 0
	for transition: Variant in world["transitions"]:
		if not transition is Dictionary:
			return "retired source lethal ledger is malformed"
		if transition.get("kind") in ["generation", "generation_refused"] and transition.get("victim") == actor.id:
			generation_attempts += 1
		if transition.get("kind") == "reward" and transition.get("event") is Dictionary \
				and transition["event"].get("source_ref") == actor.native_reference:
			reward_deliveries += 1
	if generation_attempts != 1 or reward_deliveries > 1:
		return "retired source generation/reward ledgers were lost or consumed more than once"
	return _validate_native_actor_profile(incoming, snap, container)

func _validate_native_actor_profile(incoming: Dictionary, snap: Dictionary, container: ItemInstances) -> String:
	var state: Variant = incoming.get("native_source")
	if not state is Dictionary: return "saved source actor state missing"
	var runtime: Variant = ActorState.decode_source_data(state.get("runtime"))
	var cached: Variant = ActorState.decode_source_data(state.get("profile"))
	if not runtime is Dictionary or not cached is Dictionary: return "saved native runtime/profile malformed"
	if int(state.get("reference", 0)) == 0:
		return "" if runtime.is_empty() and cached.is_empty() else "unmapped actor acquired invented native runtime"
	var actor := ActorState.new()
	actor.id = int(incoming["id"])
	actor.native_type = int(incoming["native_type"])
	actor.native_flags = int(incoming["native_flags"])
	actor.native_reference = int(state["reference"])
	actor.native_runtime = runtime
	if runtime.has("confusion"):
		var confusion: Variant = runtime["confusion"]
		if not SaveState._keys(confusion, ["remaining", "turn_clock", "caster_ref"]) \
				or not SaveState._number(confusion["remaining"]) or float(confusion["remaining"]) <= 0 \
				or float(confusion["remaining"]) > float(_art_data.presentation(18)["status_cap"]) \
				or not SaveState._number(confusion["turn_clock"]) or float(confusion["turn_clock"]) < 0 \
				or not _save_integer(confusion["caster_ref"], 1, 2147483647) or int(incoming["hp"]) <= 0:
			return "Saved confusion has invalid status lifetime."
	if runtime.has("art_action"):
		var art_error := AttackArt.validate(runtime["art_action"])
		if not art_error.is_empty(): return art_error
		var action: Dictionary = runtime["art_action"]
		var motion: Variant = incoming.get("native_motion")
		if not motion is Dictionary or actor.native_type != 1 or int(incoming["hp"]) <= 0 \
				or runtime.get("secondary") != (4 if action["id"] == 18 else 9) \
				or runtime.get("state336") != runtime.get("secondary") \
				or state.get("target_id") != action["target"]:
			return "Saved Attack lost its living actor/action owner."
		var owned := false
		for pair: Array in [["active_identity", "active"], ["queued_identity", "queued"], ["request_identity", "request_motion"]]:
			if not _save_integer(motion.get(pair[0]), 0, 2147483647) or not _save_integer(motion.get(pair[1]), 0, 65535):
				return "Saved Attack lost its control metadata."
			owned = owned or (int(motion[pair[0]]) == action["control"] and int(motion[pair[1]]) == action["motion"])
		var markers: Array = [1.0 - 0.5600000000000001] if action["id"] == 18 else \
			_motion_models.native_art_impacts(int(motion.get("model_entry", -1)), int(action["motion"]))
		if not owned or markers.is_empty() or int(action["strike"]) > markers.size():
			return "Saved Attack lost its owned marker/control identity."
		var restored_control: Variant = _restore_motion(incoming, motion)
		if not restored_control is ActorMotion: return str(restored_control.get("error", "Saved Attack control metadata is unavailable."))
		var control_error: String = restored_control.restore(motion)
		if not control_error.is_empty(): return control_error
		if int(action["strike"]) > 0:
			var window: Dictionary = restored_control.control_window(true)
			var duration := float(window["duration"])
			if window["identity"] != action["control"] or duration <= 0:
				return "Saved Attack consumed a marker before owning its control."
			for index in int(action["strike"]):
				if float(window["remaining"]) / duration >= 1.0 - markers[index]:
					return "Saved Attack consumed a future impact marker."
	for key: String in ["action96", "dialogue581", "flags695", "state336", "state338", "group",
			"class", "flags500", "flags512", "flags696", "hp_cache", "cell_entry_order"]:
		if not runtime.get(key) is int: return "native actor runtime lacks integer " + key
	for key: String in ["flags176", "field288", "field92", "action108",
			"recovery701", "recovery705", "recovery709"]:
		if not runtime.get(key) is int:
			return "native corpse constructor/runtime lacks integer " + key
	if not SaveState._number(runtime.get("action104")) or float(runtime["action104"]) < 0.0:
		return "native corpse runtime lacks its finite nonnegative action104 timer"
	if int(runtime["flags176"]) < 0 or int(runtime["flags176"]) > 0xffffffff \
			or runtime.get("flags177") != ((int(runtime["flags176"]) >> 8) & 0xff) \
			or runtime.get("flags179") != ((int(runtime["flags176"]) >> 24) & 0xff):
		return "native corpse full flags176 and its byte lanes disagree"
	var corpse_state: Variant = state.get("corpse")
	if not corpse_state is Dictionary:
		return "native actor lacks mandatory corpse owner"
	var corpse := CorpseAction.new()
	var corpse_reason := corpse.validate_snapshot(corpse_state)
	if corpse_reason != "": return corpse_reason
	if corpse_state["requested"] and not runtime.get("corpse_nearby869") is bool:
		return "native corpse lost its actual primary-entry neighborhood query"
	for key: String in ["primary_interval516", "primary_clock520"]:
		if not (runtime.get(key) is float or runtime.get(key) is int) or not is_finite(float(runtime[key])):
			return "native actor group scheduler lacks finite " + key
	var interval := PackedFloat32Array([0.3])[0] if int(runtime["class"]) == 1 and actor.native_reference <= 16 else 5.0
	if runtime.get("origin") == "authored":
		if not runtime.get("creation_tags") is Array:
			return "saved native group scheduler lacks its original authored tags"
		if (_source_creation_flags(runtime["creation_tags"]) & 1) != 0: interval = 2.5
	if float(runtime["primary_interval516"]) != interval or runtime["state338"] < 0 or runtime["state338"] > 65535:
		return "saved native group scheduler interval/substate differs from source"
	if runtime["hp_cache"] < 0 or runtime["hp_cache"] > int(incoming["hp_max"]) \
			or runtime["state336"] != runtime["secondary"] \
			or not runtime.get("relations924") is PackedInt32Array \
			or runtime["cell_entry_order"] <= 0:
		return "native actor life/action/relations/occupancy runtime differs"
	if runtime.get("origin") == "ambient":
		var profile := _ambient_profile(actor.native_type, int(runtime["level"]), int(snap["ambient_source"]["difficulty"]))
		if profile.has("error"): return str(profile["error"])
		return "" if cached == profile and incoming["hp_max"] == profile["hp_max"] else "ambient native profile differs from source birth"
	var equipment := _native_equipment(actor, container)
	if equipment.has("error"): return str(equipment["error"])
	var hero_id := int(snap["player_id"])
	var level := int(snap["hero_level"]) if actor.id == hero_id else int(runtime.get("level", 0))
	if actor.id == hero_id and (runtime.get("base_attributes") != PackedInt32Array(snap["hero_base_attributes"])
			or runtime.get("allocated") != PackedInt32Array(snap["hero_attribute_points"])):
		return "saved hero runtime disagrees with permanent native inputs"
	if runtime.get("reference") != actor.native_reference or runtime.get("flags") != actor.native_flags \
			or runtime.get("weapon_mode") != int(equipment["hand"]["mode"]):
		return "saved native runtime/reference/equipment join differs"
	var profile_runtime: Dictionary = runtime.duplicate()
	if _art_data != null and _art_data.found:
		profile_runtime["art_definitions"] = _art_data.profile_definitions()
		profile_runtime["art_skill_targets"] = _art_data.skill_art_targets()
	var profile := ActorStats.native_profile(_native_creatures, actor.native_type, level,
		_native_balance, int(snap["ambient_source"]["difficulty"]), equipment["equipped"], profile_runtime)
	if profile.has("error"): return str(profile["error"])
	var comparison := profile.duplicate()
	if not cached.has("combat_arts"):
		comparison.erase("combat_arts") # Legacy schema17 caches predate this derived art field.
	if cached != comparison or incoming["hp_max"] != profile["hp_max"]:
		return "saved actor profile differs from its owned source inputs"
	if incoming["native_motion"] == null:
		if not runtime.get("motion_admission_error") is String:
			return "saved actor lacks motion metadata without a source refusal"
		var probe := ActorState.new()
		var reason := _configure_native_actor(probe, actor.native_type, int(profile["movement"]), 1,
			int(equipment["first"]), int(equipment["second"]))
		if reason == "" or reason != runtime["motion_admission_error"]:
			return "saved motion metadata refusal differs from mounted source"
	elif incoming["native_movement"]["percentage"] != profile["movement"] \
			or incoming["native_motion"]["weapon_mode"] != equipment["hand"]["mode"]:
		return "saved actor movement/control differs from owned source inputs"
	if state["profile_revision"] != container.equipment_revision(actor.id) or state["profile_level"] != level:
		return "saved actor stat cache is stale"
	return ""

func _native_minutes() -> int:
	# 83A3CEE reads cStatsManager+22284/1000;8283856 then divides by60.
	# This is the persisted gated source duration, not Sim elapsed/wall time.
	return int(ambient.stats_duration_ms / 1000) / 60

func invalidate_actor_profile(actor_id: int) -> void:
	var actor := registry.get_actor(actor_id)
	if actor != null:
		actor.native_profile_revision = -1

func _build_native_attack_payload(event: Dictionary, source: ActorState) -> PackedByteArray:
	var payload := PackedByteArray()
	payload.resize(32)
	var held: Dictionary = event["source_operands"]["held"]
	payload.encode_u32(0, int(held.get("definition", 0)))
	payload.encode_u32(4, int(held.get("reference", 0)))
	payload.encode_u32(8, source.native_reference)
	var kind := int(event["payload_kind"])
	var scale := 1.0
	if int(event["skill_mode"]) == 1:
		payload.encode_u16(12, mini(65534, int(event["skill_id"])))
	elif kind == 15:
		kind = 1
		scale = float(event["scale"])
	payload.encode_u32(20, kind)
	var second := int(event["source_operands"]["second_hand"])
	if int(event["weapon_mode"]) == 8 or second != 0 and not held.is_empty() and _native_items.category_of(second) != 13:
		scale = 0.5 if scale <= 0.0 else scale * 0.5
	payload.encode_float(28, scale)
	return payload

func _native_damage_factor(source: ActorState, target: ActorState) -> float:
	if source.native_reference <= 16 or target.native_reference > 16 \
			or ((int(source.native_runtime["flags500"]) >> 16) & 8) != 0 \
			or (int(source.native_runtime["flags177"]) & 4) != 0:
		return 1.0
	var level := int(source.native_profile["level"])
	for index in 4:
		var lo := _native_balance.i32(2048 + index * 4)
		var hi := _native_balance.i32(2052 + index * 4)
		if index != 3 and (level < lo or level > hi): continue
		var low := _native_balance.f32(1968 + index * 4, NAN)
		var high := _native_balance.f32(1972 + index * 4, NAN)
		if not is_finite(low) or not is_finite(high) or level == lo: return NAN
		var factor := (high - low) / float(level - lo) + low
		return factor if factor > 0.0 else 1.0
	return NAN

func _source_item_query(actor: ActorState, id: int) -> float:
	if not actor.native_profile["query_enabled"]: return 0.0
	var equipment := _native_equipment(actor)
	if equipment.has("error"): return NAN
	var result := 0.0
	for item: Dictionary in equipment["equipped"]:
		var blocks: Array = [item["native_inline"]]
		for index in item["native_modifiers"].size():
			if item["native_inline"][12 + index] in [1,2,3,4]:
				blocks.append(item["native_modifiers"][index])
		for block: PackedByteArray in blocks:
			for slot in 8:
				if block.decode_u16(74 + slot * 4) == id:
					result = PackedFloat32Array([result + ActorStats._native_bonus_amount(block, slot, actor.native_profile["attributes"])])[0]
	return result

func _hero_type_for_source() -> int:
	var hero := registry.get_actor(player_id)
	return hero.native_type if hero != null else 0

func _bind_source_adapters(force: bool = false, publish_context: bool = true) -> String:
	if _source_adapter_error != "": return _source_adapter_error
	if dialogue_runtime == null or _source_bootstrap == null:
		return "source adapters require selected-class script/bootstrap/resources bindings"
	if _source_item_adapter == null or force:
		var runtime := {"hero_type": _hero_type_for_source, "wpmod": _native_wpmod,
			"bootstrap": _source_bootstrap, "resources": dialogue_runtime.resources}
		for key in ["item_positive_overrides", "rare_translations", "authored_drop_rows"]:
			if native_source_context.has(key): runtime[key] = native_source_context[key]
		_source_item_adapter = NativeSourceItems.new(install, _native_items, _native_weapons,
			_native_creatures, _native_armour, _native_balance, dialogue_runtime.table, runtime)
		var context: Dictionary = _source_item_adapter.source_context()
		if context.has("error"): return str(context["error"])
		_source_item_context_pending = context.duplicate()
		native_definition_metadata = Callable(_source_item_adapter, "definition")
	# Pure constructor admission can mount adapters without changing persisted
	# source context. Publish only once execution actually commits a birth.
	if publish_context and not _source_item_context_pending.is_empty():
		native_source_context.merge(_source_item_context_pending, true)
		_source_item_context_pending.clear()
	if publish_context and sim != null and sim.interior != null and sim.walk != null:
		if _source_event_adapter == null or force:
			_source_event_adapter = NativeSourceEvents.new(registry, sim.interior, sim.walk,
				_native_items, _native_creatures, _native_factions, sim.interior._statics, native_source_context)
			native_event_metadata = Callable(_source_event_adapter, "event")
	return ""

func _stamp_native_cell(actor: ActorState, force: bool = false) -> void:
	if actor.native_runtime.is_empty() or not actor.native_movement.positioned: return
	var cell := Movement.native_cell(actor.native_movement.world_position)
	var runtime := actor.native_runtime
	if not force and runtime.get("occupancy_cell") == cell \
			and runtime.get("occupancy_support") == actor.support_ref \
			and runtime.get("occupancy_layer") == actor.support_layer:
		return
	native_source_context["cell_entry_serial"] = int(native_source_context["cell_entry_serial"]) + 1
	runtime["cell_entry_order"] = int(native_source_context["cell_entry_serial"])
	runtime["occupancy_cell"] = cell
	runtime["occupancy_support"] = actor.support_ref
	runtime["occupancy_layer"] = actor.support_layer

func _after_native_actor_step(actor_id: int) -> void:
	var actor := registry.get_actor(actor_id)
	if actor != null and not actor.native_runtime.is_empty():
		_stamp_native_cell(actor)
		_sync_native_runtime(actor)
		if game_active and not actor.native_runtime.is_empty() and _native_alive(actor):
			_advance_source_group_scheduler(actor, sim.last_elapsed)

func _sync_native_runtime(actor: ActorState) -> void:
	var runtime := actor.native_runtime
	runtime["state336"] = int(runtime["secondary"])
	runtime["state338"] = actor.native_corpse.secondary_substate if actor.native_corpse.requested and not actor.native_corpse.recovery_emitted else \
		actor.native_melee.substate if actor.native_melee.active() else \
		actor.native_pursuit.substate if actor.native_pursuit.live_reference != 0 else \
		int(runtime.get("defence_substate", 0)) if int(runtime.get("defence_control", 0)) != 0 else int(runtime.get("state338", 0))
	if actor.native_pursuit.moving():
		runtime["flags512"] = (int(runtime["flags512"]) & ~0x800) | (0x800 if actor.native_pursuit.inverted else 0)
	runtime["flags695"] = (int(runtime["flags695"]) & 0xff) | (int(runtime["flags696"]) << 8)
	var entry := quest_log.entry(str(runtime.get("handle", ""))) if quest_log != null else {}
	if not entry.is_empty():
		runtime["dialogue581"] = int(entry["dialogue"])

func _tick_native_pursuit(actor: ActorState, target: ActorState, radius: int, context: Dictionary) -> bool:
	var movement := actor.native_movement
	var pursuit := actor.native_pursuit
	if movement.state252 not in [4,8]: return false
	pursuit.target_xy = target.native_movement.world_position
	if actor.native_type not in [1,313,308] or movement.is_horse or movement.linked_ref != 0 \
			or actor.support_ref != target.support_ref or actor.support_layer != target.support_layer:
		error = "ordinary pursuit requires hero1/313/308 unmounted same-support operands; linked/support-transition families are not admitted"
		return false
	if not context["hostile"] or context["target_untargetable"]:
		cancel_attack(actor.id)
		return false
	var flags500 := int(actor.native_runtime["flags500"])
	var flags512 := int(actor.native_runtime["flags512"])
	if (flags500 & 0x20000) != 0 or (flags500 & 0x40000) != 0 and target.native_reference <= 16 \
			or (flags512 & 0x4007000) != 0 and actor.id != player_id:
		cancel_attack(actor.id)
		return false
	if movement.state252 == 8:
		if (int(actor.native_runtime["flags512"]) & 0x600000) != 0:
			error = "KiBow ranged/art-special pursuit is outside selected ordinary primary4"
			return false
		movement.state252 = 4
		movement.substate254 = 0
		return false
	var distance := HandMode.raw_distance(movement.world_position, pursuit.target_xy)
	var low := radius - 15
	var high := radius + (45 if actor.native_reference <= 16 else 15)
	if movement.substate254 == 0:
		pursuit.attempt = 0
		pursuit.retreat_attempt = 0
		if low <= distance and distance <= high:
			movement.substate254 = 2
		else:
			movement.substate254 = 1
			movement.mode = (2 if ambient.draw() % 11 >= 4 else 1)
		return false
	if distance > 2000:
		movement.state252 = 0
		movement.substate254 = 0
		return false
	if movement.substate254 == 1:
		var too_close: bool = not context["source_controllable"] and distance < low
		if distance > high or too_close:
			pursuit.approach(actor, target, radius, distance < low)
			if too_close:
				var delta := movement.world_position - pursuit.target_xy
				var midpoint := (low+high)/2
				if distance > 2:
					pursuit.endpoint = movement.world_position + Vector2i(midpoint*delta.x/distance, midpoint*delta.y/distance)
				else:
					var angle := float(ambient.draw() % 360) * 0.01744444444444445
					pursuit.endpoint = movement.world_position + Vector2i(int(cos(angle)*midpoint), int(sin(angle)*midpoint))
				pursuit.stop_mode = 0
				pursuit.radius = 0
		movement.substate254 = 2
		if int(actor.native_runtime["class"]) != 5 and int(actor.native_runtime["secondary"]) == 1 and ambient.draw() % 3 != 0:
			movement.mode = 2
		return false
	if movement.substate254 != 2:
		error = "ordinary primary4 received an unqualified source substate"
		return false
	if int(actor.native_runtime["secondary"]) == 1:
		if pursuit.attempt > 0 and pursuit.retreat_attempt > 0:
			if pursuit.attempt > 3 and pursuit.retreat_attempt > 3:
				return _handoff_native_melee(actor)
			var delta := movement.world_position-pursuit.target_xy
			var divisor := maxi(1,distance)
			pursuit.endpoint = pursuit.target_xy+Vector2i(delta.x*(low+high)/2/divisor, delta.y*(low+high)/2/divisor)
			pursuit.stop_mode = 1
			pursuit.radius = 20
			pursuit.inverted = distance <= high
			pursuit.attempt = (pursuit.attempt + 1) & 255
			pursuit.retreat_attempt = (pursuit.retreat_attempt + 1) & 255
			return false
		if distance <= high:
			if distance >= low or context["source_controllable"]:
				return _handoff_native_melee(actor)
			pursuit.endpoint = 2*movement.world_position-pursuit.target_xy
			pursuit.layer = target.support_layer
			pursuit.stop_mode = 0
			pursuit.inverted = true
			pursuit.retreat_attempt = (pursuit.retreat_attempt + 1) & 255
		else:
			pursuit.approach(actor,target,radius,distance < low)
			pursuit.attempt = (pursuit.attempt + 1) & 255
		return false
	# Stopped secondary:8307F80 and navigation admission are separate guards.
	if distance <= high or context["los"]:
		return _handoff_native_melee(actor)
	var admitted := NativeRoute.request(actor,target.native_movement.world_position,sim.walk,false,_native_navigation_admission)
	if admitted.has("error"):
		error = str(admitted["error"])
		return false
	if int(admitted["result"]) != 0:
		var returned: Vector2i = admitted["endpoint"]
		if absi(returned.x-pursuit.target_xy.x) < radius+80 and absi(returned.y-pursuit.target_xy.y) < radius+80:
			movement.substate254 = 0
			return false
	# The door selector consumes real sector-local cObject refs and their
	# cItemBin+52 state, not static art or an invented no-door assumption.
	error = "81C7BCE requires the source sector door-object/cItemBin population before its refusal transition can be consumed"
	return false

func _handoff_native_melee(actor: ActorState) -> bool:
	var cached_target := actor.native_pursuit.target_xy
	actor.native_pursuit.clear()
	actor.native_pursuit.target_xy = cached_target
	actor.native_movement.state252 = 0
	actor.native_movement.substate254 = 0
	actor.native_runtime["secondary"] = 3
	actor.native_runtime["state336"] = 3
	actor.native_runtime["state338"] = 0
	return true

func _native_navigation_admission(actor: ActorState, cell: Vector2i) -> Dictionary:
	if _source_event_adapter == null:
		return {"error": "native route requires the mounted824560A/824565C admission owner"}
	var bypass: Dictionary = _source_event_adapter._crowd_bypass(actor)
	if bypass.has("error"): return bypass
	return _source_event_adapter._admit(actor, actor.native_pursuit.transient_reference, cell,
		bool(bypass["bypass"]), int(actor.native_runtime["flags500"]))

func _tick_native_defence(actor: ActorState) -> bool:
	var identity := int(actor.native_runtime.get("defence_control", 0))
	if identity == 0: return false
	if actor.native_motion == null or not actor.native_motion.owns_control(identity):
		actor.native_runtime["defence_control"] = 0
		actor.native_runtime["defence_substate"] = 1
		return false
	var motion := actor.native_motion
	var selected := int(actor.native_runtime["defence_motion"])
	if motion.active != selected and motion.queued == selected and motion.blend_left > 0.0:
		return true
	var window := motion.control_window(true)
	if float(window["end"]) > motion.elapsed: return true
	actor.native_runtime["defence_control"] = 0
	actor.native_runtime["defence_substate"] = 1
	var idle := motion.select(0)
	if idle == 0:
		error = motion.error
		return false
	motion._blend(idle, 0.05, 1.0, 10000)
	return true

func collect_nearby(mode: int) -> Dictionary:
	var actor := registry.get_actor(player_id)
	if mode == 0 or not _native_alive(actor) or pending_pickup_id != NO_PICKUP:
		return {"ok": true, "collected": 0}
	var count := 0
	if mode == 1:
		for item: ItemInstances.Instance in items.all_instances():
			if item.location != ItemInstances.Location.GROUND:
				continue
			var ready := _pickup_ready(actor, item)
			if ready.get("ready", false):
				var problem := pickup_item(item.instance_id)
				if not problem.is_empty():
					return {"ok": false, "error": problem, "collected": count}
				count += 1
	for currency: Dictionary in native_currency:
		if currency["consumed"] or int(currency["support_layer"]) != actor.support_layer:
			continue
		var position: Vector3i = currency["position"]
		if HandMode.raw_distance(actor.native_movement.world_position, Vector2i(position.x, position.y)) > 100:
			continue
		native_pending_currency_ref = int(currency["reference"])
		_complete_currency_pickup()
		native_pending_currency_ref = 0
		if currency["consumed"]:
			count += 1
	return {"ok": true, "collected": count}

const HUD_POTIONS := [
	[5171, 5145, 5140, 5056, 5057, 5058, 3999],
	[5169, 5143, 5138], [5170, 5144, 5139],
	[5168, 5142, 5137], [5172, 5146, 5141]]
const HUD_POTION_NAMES := ["Healing potion", "Potion of the mentor", "Antidote",
	"Potion of undead death", "Potion of concentration"]
var _hud_resources: Sacred.Resources

func learned_arts() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var actor := registry.get_actor(player_id)
	if actor == null: return out
	if _hud_resources == null:
		_hud_resources = Sacred.Resources.new(install.path_join("scripts/us/global.res"))
	for art: Dictionary in actor.native_runtime["combat_arts"]:
		var row := art.duplicate(true)
		var presentation := _art_data.presentation(int(art["id"]))
		row["name"] = _hud_resources.by_id(int(presentation.get("name_key", art["id"])))
		row["description"] = _hud_resources.by_id(int(presentation.get("description_key", 0))).replace("<n>", "\n")
		var elements: Array[int] = []
		for element: int in presentation.get("elem", []): elements.append(element + 1)
		row["elements"] = elements # Reader catalog ids are native element ids +1.
		row["cast_supported"] = int(art["id"]) in [1071, 18] and actor.native_type == 1
		out.append(row)
	return out

func select_art(art_id: int) -> String:
	var actor := registry.get_actor(player_id)
	if actor == null: return "No active hero."
	for art: Dictionary in actor.native_runtime["combat_arts"]:
		if int(art["id"]) == art_id:
			actor.native_runtime["selected_art"] = art_id
			return ""
	return "The hero has not learned that art."

## Portrait mini control:81EB176 summarizes worn item bonuses, not timers.
func hero_effect_lines() -> String:
	var actor := registry.get_actor(player_id)
	if actor == null or actor.native_runtime.is_empty(): return ""
	if _hud_resources == null:
		_hud_resources = Sacred.Resources.new(install.path_join("scripts/us/global.res"))
	var equipment := _native_equipment(actor)
	if equipment.has("error"): return ""
	return preload("res://world/bonus_summary.gd").collect(equipment["equipped"],actor,_hud_resources,_art_data)

func hud_state() -> Dictionary:
	var actor := registry.get_actor(player_id)
	if actor == null: return {}
	var potions: Array[Dictionary] = []
	for name: String in HUD_POTION_NAMES: potions.append({"name": name, "count": 0})
	for item: ItemInstances.Instance in items.all_instances():
		if item.owner_id != player_id or item.location != ItemInstances.Location.INVENTORY: continue
		for index in HUD_POTIONS.size():
			if HUD_POTIONS[index].has(item.definition_id):
				potions[index]["count"] = int(potions[index]["count"]) + 1
				break
	var arts := learned_arts()
	var selected := int(actor.native_runtime.get("selected_art", int(arts[0]["id"]) if not arts.is_empty() else 0))
	var chosen := {}
	for art: Dictionary in arts:
		if int(art["id"]) == selected: chosen = art
	var profile := actor.native_profile
	var text := "Level %d   Health %d / %d\nXP %d / %d   Gold %d\n\n" % [
		hero_level, actor.hp, actor.hp_max, hero_xp, Progression.xp_threshold(hero_level), hero_gold]
	var labels := ["Strength", "Endurance", "Dexterity", "Physical regeneration", "Mental regeneration", "Charisma"]
	for i in 6: text += "%s: %d\n" % [labels[i], profile["attributes"][i]]
	text += "\nAttack: %.1f   Defence: %.1f\n" % [profile["attack_rating"], profile["defence_rating"]]
	for channel in 4:
		text += "%s: damage %.1f – %.1f   armour %.1f   resistance %d%%\n" % [
			["Physical", "Fire", "Magic", "Poison"][channel],
			profile["damage_lower"][channel], profile["damage_upper"][channel],
			profile["armour"][channel], profile["resistance"][channel]]
	text += "\nUnspent skill points: %d\n" % hero_skill_points
	for skill: Dictionary in profile["skills"]:
		text += "Skill %d: rank %d\n" % [skill["id"], skill["total"]]
	var book := ""
	for line: Dictionary in quest_log.lines:
		var value := str(line["text"])
		if value.is_empty(): value = _hud_resources.resolve(str(line["key"]))
		book += "%s%s\n\n" % ["Completed: " if quest_log.is_done(int(line["quest"])) and int(line["kind"]) == 0 else "", value.replace("<n>", "\n")]
	return {"hp": actor.hp, "hp_max": actor.hp_max, "level": hero_level, "xp": hero_xp,
		"next_xp": Progression.xp_threshold(hero_level), "gold": hero_gold, "potions": potions,
		"arts": arts, "art": chosen, "selected_art": selected, "character": text,
		"journal": book if not book.is_empty() else "No journal entries yet."}

## 836250A/83625D4 -> 816C244 health/33:4/33:5/30/recovery events.
func use_potion(index: int) -> String:
	var actor := registry.get_actor(player_id)
	if not game_active or not _native_alive(actor): return "Potions require a living active hero."
	if index < 0 or index >= HUD_POTIONS.size(): return "Unknown potion slot."
	var selected: ItemInstances.Instance
	for item: ItemInstances.Instance in items.all_instances():
		if item.owner_id == player_id and item.location == ItemInstances.Location.INVENTORY \
				and HUD_POTIONS[index].has(item.definition_id):
			selected = item
			break
	if selected == null: return "No %s in inventory." % HUD_POTION_NAMES[index].to_lower()
	var size := clampi(HUD_POTIONS[index].find(selected.definition_id), 0, 2)
	if index == 0:
		size = 0 if selected.definition_id in [5171, 5056] else (1 if selected.definition_id in [5145, 5057] else 2)
		if actor.hp >= actor.hp_max: return "Health is already full."
		var divisor := _native_balance.i32(4608 + ambient.difficulty * 4)
		if divisor <= 0: return "The owned healing-potion divisor is invalid."
		var strength := mini(100, _native_balance.i32(4596 + size * 4) / divisor)
		actor.hp = mini(actor.hp_max, actor.hp + strength * actor.hp_max / 100)
		player_hp = actor.hp
	elif index in [1, 3]:
		var duration := float(int(_native_balance.f32((4392 if index == 1 else 4456) + size * 20 + ambient.difficulty * 4)))
		if not is_finite(duration) or duration <= 0: return "The owned potion duration is invalid."
		var effects: Array = actor.native_runtime["effects"]
		var kind := 5 if index == 1 else 4
		var existing := {}
		for effect: Dictionary in effects:
			if int(effect["id"]) == 33 and int(effect["arg4"]) == kind: existing = effect
		if existing.is_empty():
			effects.append({"id": 33, "arg4": kind, "value20": _native_balance.f32(4388 if index == 1 else 4452),
				"remaining": duration, "hud_potion": true})
		elif existing.get("hud_potion", false):
			existing["remaining"] = maxf(float(existing["remaining"]), duration)
		else:
			return "The existing potion effect has no owned expiry clock."
		actor.native_runtime["flags176"] = int(actor.native_runtime["flags176"]) | (0x1000000 if index == 1 else 0x80000)
	elif index == 2:
		var strength: float = [25.0, 50.0, 100.0][size]
		for i in range(actor.native_runtime["effects"].size() - 1, -1, -1):
			var effect: Dictionary = actor.native_runtime["effects"][i]
			if int(effect["id"]) != 30: continue
			effect["value20"] = PackedFloat32Array([float(effect["value20"]) * (1.0 - strength * 0.0099999998)])[0]
			if strength > 89: actor.native_runtime["effects"].remove_at(i)
	else:
		#81F0DA6 kind3 selects combo recovery, never the ordinary art clocks.
		var divisor := _native_balance.i32(4608 + ambient.difficulty * 4)
		if divisor <= 0: return "The owned concentration-potion divisor is invalid."
		var factor := _native_balance.f32(4860 - size * 4)
		for combo: Dictionary in actor.native_runtime.get("combat_combos", []):
			combo["elapsed"] = minf(float(combo["total"]), float(combo["total"]) * factor / float(divisor))
	items.despawn(selected.instance_id)
	invalidate_actor_profile(player_id)
	return ""

func _tick_hero_recovery(elapsed: float) -> void:
	var actor := registry.get_actor(player_id)
	if not _native_alive(actor) or not game_active: return
	var dt := minf(elapsed, 0.3)
	var fields: Dictionary = actor.native_profile["native_fields"]
	for art: Dictionary in actor.native_runtime["combat_arts"]:
		if float(art["remaining"]) <= 0: continue
		var rate := float(fields[238 if int(art["kind"]) == 1 or int(art["id"]) == 1019 else 242])
		art["remaining"] = PackedFloat32Array([Regen.tick(art["remaining"], art["total"], dt, rate, art["multiplier"])])[0]
	var effects: Array = actor.native_runtime["effects"]
	for i in range(effects.size() - 1, -1, -1):
		if not effects[i].get("hud_potion", false): continue
		effects[i]["remaining"] = maxf(0.0, float(effects[i]["remaining"]) - dt)
		if float(effects[i]["remaining"]) == 0:
			actor.native_runtime["flags176"] = int(actor.native_runtime["flags176"]) & ~(0x1000000 if int(effects[i]["arg4"]) == 5 else 0x80000)
			effects.remove_at(i)
			invalidate_actor_profile(player_id)

func cast_selected_art(target_id: int) -> Dictionary:
	var actor := registry.get_actor(player_id)
	if not game_active or not _native_alive(actor):
		return {"ok": false, "error": "Casting requires a living active hero."}
	if actor.native_runtime.has("art_action"):
		return {"ok": false, "error": "An art is already being cast."}
	var arts: Array = actor.native_runtime["combat_arts"]
	if arts.is_empty(): return {"ok": false, "error": "The hero has no learned combat arts."}
	var selected := int(actor.native_runtime.get("selected_art", arts[0]["id"]))
	var art := {}
	for row: Dictionary in arts:
		if int(row["id"]) == selected: art = row
	if art.is_empty(): return {"ok": false, "error": "The selected art is not learned."}
	if selected not in [1071, 18] or actor.native_type != 1:
		return {"ok": false, "error": "This art requires its source-specific effect controller; no generic attack is substituted."}
	if not Regen.ready(float(art["remaining"])):
		return {"ok": false, "error": "This art is still regenerating."}
	var target := registry.get_actor(target_id)
	if not _native_alive(target) or not is_hostile(target_id):
		return {"ok": false, "error": "Point at or select a living enemy before casting."}
	var context := _melee_context(actor, target)
	if context.has("error"): return {"ok": false, "error": context["error"]}
	if not context["los"] or actor.support_layer != target.support_layer:
		return {"ok": false, "error": "The selected enemy is not visible on the same floor."}
	if selected == 1071:
		var distance := HandMode.raw_distance(actor.native_movement.world_position, target.native_movement.world_position)
		var reach := (HandMode.body_radius(actor.native_type, actor.native_motion.weapon_mode)
			+ HandMode.body_radius(target.native_type, target.native_motion.weapon_mode)) / 2
		if distance > reach: return {"ok": false, "error": "Move closer to cast this art."}
	_bind_sim_hooks()
	var result := AttackArt.begin(self, actor, target, selected)
	if result["ok"]:
		native_transitions.append({"kind": "art_cast", "source": player_id, "target": target_id, "art": selected})
	return result

func _apply_irritation(caster: ActorState, target: ActorState, art: Dictionary) -> String:
	if not _native_alive(target): return "Irritation lost its living recipient."
	var duration := _art_data.status_duration(18, int(art["level"]) + int(art["temp"]))
	var difference := int(target.native_profile["level"]) - int(caster.native_profile["level"])
	if difference > 0: duration /= float(difference) #82FB128:7658-7665.
	if not is_finite(duration) or duration <= 0: return "Irritation has no owned status duration."
	cancel_attack(target.id)
	target.native_runtime["confusion"] = {"remaining": PackedFloat32Array([duration])[0],
		"turn_clock": 0.0, "caster_ref": caster.native_reference}
	return ""

func _tick_confusion(actor: ActorState, elapsed: float) -> bool:
	if not actor.native_runtime.has("confusion"): return false
	var state: Dictionary = actor.native_runtime["confusion"]
	var dt := minf(elapsed, 0.3)
	state["remaining"] = maxf(0.0, float(state["remaining"]) - dt)
	actor.native_target_id = 0
	if float(state["remaining"]) <= 0:
		actor.native_runtime.erase("confusion")
		actor.heading = Vector2.ZERO
		actor.native_movement.local_target = Vector2(INF, INF)
		actor.native_movement.stop()
		return false
	state["turn_clock"] = float(state["turn_clock"]) - dt
	if float(state["turn_clock"]) <= 0:
		# ponytail: confused wandering is authored; replace with qualified native
		# turn distribution/cadence before claiming AI parity.
		var direction: Vector2i = NativeSourceEvents.RING[ambient.draw() % 8]
		actor.heading = Vector2(direction).normalized()
		actor.local_command_direct = false
		actor.native_movement.local_target = Vector2(INF, INF)
		state["turn_clock"] = float(actor.native_runtime["primary_interval516"])
	return true

## 82A8D7C: current dialogue definition +72, with native service-flag priority.
## Compass destinations are independent and never imply a floating NPC sign.
func quest_marker_states() -> Dictionary[int, int]:
	var out: Dictionary[int, int] = {}
	if dialogue_runtime == null or quest_log == null: return out
	for entry: Dictionary in quest_log.cast:
		var id := int(entry.get("actor_id", 0))
		var index := int(entry.get("dialogue", 0))
		if entry.get("deleted", false) or id == player_id: continue
		var actor := registry.get_actor(id)
		if not _native_alive(actor): continue
		var flags := int(actor.native_runtime.get("flags512", 0))
		var state := -1
		if flags & 0x1000: state = 32
		elif flags & 0x2000: state = 33
		elif flags & 0x4000: state = 34
		elif flags & 0x04000000: state = 35
		elif index > 0 and index < dialogue_runtime.definitions.size():
			state = int(dialogue_runtime.definitions[index]["state"])
		else: continue
		out[id] = state
	return out
