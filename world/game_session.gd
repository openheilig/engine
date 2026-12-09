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
const ArmalionSource := preload("res://formats/armalion_source.gd")
const ArmalionBootstrap := preload("res://world/armalion_bootstrap.gd")
const ArmalionWave := preload("res://world/armalion_local_wave.gd")
const ArmalionCurve := preload("res://world/armalion_move_curve.gd")
const ArmalionPlacedScript := preload("res://world/armalion_placed_script.gd")
const ArmalionArrow := preload("res://world/armalion_arrow.gd")
const ArmalionClock := preload("res://world/armalion_clock.gd")
const ArmalionPursuit := preload("res://world/armalion_pursuit.gd")
const ArmalionModels := preload("res://formats/armalion_models.gd")

## Deterministic ambient seeding for scenario/checkpoint harness runs. The engine
## sets these before new_game so _initialize_ambient uses a fixed rng_state + clock
## instead of the wall clock and Godot's randomly-seeded global RNG; repeat runs are
## then bit-identical. Defaults (0 / -1) mean ordinary play: real clock, random seed.
static var deterministic_ambient_rng: int = 0
static var deterministic_ambient_clock_ms: int = -1

signal armalion_effect_requested(stream: AudioStreamMP3)
signal armalion_notice_requested(text: String)
signal armalion_dialogue_changed(state: Dictionary)
signal armalion_actors_changed()
signal armalion_placement_effect(actor_id: int, seed: int)
signal armalion_music_requested(stream: AudioStreamMP3)
signal armalion_scene_changed(state: Dictionary)
signal armalion_actor_morphed(id: int)
signal armalion_attack_parried(attacker_id: int, defender_id: int)
signal armalion_arrow_impact(attacker_id: int, target_id: int, damage: int)
var _armalion_source: ArmalionSource
var _armalion_triggers: RefCounted
var _armalion_placed_script: ArmalionPlacedScript
var _armalion_npc_clock := 0.0
var _armalion_npc_seen: Dictionary[int, float] = {}
var _armalion_npc_scan_due: Dictionary[int, float] = {}
var _armalion_arrow_geometry := ArmalionArrow.new()
var _armalion_pursuit := ArmalionPursuit.new()
var armalion_arrow_anchor: Callable
var armalion_arrow_intersection: Callable
var armalion_clock_seconds := ArmalionClock.START
var _armalion_curve: ArmalionCurve
var _armalion_route := PackedVector2Array()
var _armalion_goal := Vector2i.ZERO
var _armalion_leg := 0
var _armalion_leg_origin := Vector2i.ZERO
var _armalion_distance := 0.0
var _armalion_stop := 0.0
var _armalion_pace := Vector2.ZERO
var _armalion_blend_age := 0.0
var _armalion_entering_speed := 0.0
const NativeRealization := preload("res://world/item_realization.gd")
const NativeLoot := preload("res://world/loot_roll.gd")
const GroundLootMotion := preload("res://world/ground_loot_motion.gd")
const NativeReward := preload("res://world/kill_reward.gd")
const NativeSourceItems := preload("res://world/source_item_metadata.gd")
const NativeSourceEvents := preload("res://world/source_event_metadata.gd")
const NativeCorpseMetadata := preload("res://world/corpse_source_metadata.gd")
const NativeCorpseEffects := preload("res://world/native_corpse_fx.gd")
const NativeStargate := preload("res://world/native_stargate.gd")
var _stargate_images: Array[Image] = []
var _stargate_assets_checked := false
var _stargate_rng := RandomNumberGenerator.new()
const NativeMorphSigil := preload("res://world/native_morph_sigil.gd")
const NativeMorphBurst := preload("res://world/native_morph_burst.gd")
const REGION19_MORPH_FX := "region19_morph_fx"
var region19_surface_sampler: Callable
const NativeObjectPopulation := preload("res://world/source_object_population.gd")
const AttackArt := preload("res://world/attack_art.gd")
const PositionedMeteor := preload("res://world/native_positioned_meteor.gd")
const PositionedTeleport := preload("res://world/native_positioned_teleport.gd")
const WoodElfBow := preload("res://world/wood_elf_bow.gd")
const NativePistolGround := preload("res://world/native_pistol_ground.gd")
signal pistol_gunfire_started(shot: Dictionary, volume: float)
const InventoryGrid := preload("res://world/inventory_grid.gd")
const MerchantQuote := preload("res://world/merchant_quote.gd")
const MerchantStock := preload("res://world/merchant_stock.gd")
const EquipmentSlots := preload("res://world/equipment_slots.gd")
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
signal item_picked_up(text: String, raw: Vector2i, layer: int, tint: Color, gold: bool)
signal meteor_fall(reference: int, sample: int, gain: float, raw: Vector2i)
signal ritual_barrier_sound(reference: int, raw: Vector2i)
signal ground_item_emitted(instance_id: int, origin_cell: Vector2)
signal container_opened(trigger: String)
signal hero_chest_opened
signal hero_weapon_swing(weapon_mode: int, world_position: Vector2i)
signal hero_weapon_contact(profile: int, slot: int, world_position: Vector2i)
signal hero_footstep(profile: int, slot: int, world_position: Vector2i)
signal creature_voice(type: int, slot: int, world_position: Vector2i)
signal civilian_reply(actor: ActorState)
signal armalion_speech_requested(stream: AudioStreamMP3)
signal merchant_interaction(actor_id: int, refusal: String)
signal bow_released(reference: int, origin: Vector2i)
signal bow_contact(reference: int, target_id: int, damage: int)
signal mount_refused(reason: String)
var _mount_approach_id := ActorRegistry.INVALID_ID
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
## Live actor ids restored with a RETAINED legacy hand control (an in-flight
## melee). Cheap admission for the retirement boundary: only these actors
## ever pay the durable-item re-derivation, and each drops out once converted.
var _legacy_hand_retire_ids := {}
var tick := 0
var tick_hz: int = Sim.TICK_HZ
## Music/view residency is transient; script-entry history belongs to the session.
var _sector_current := Vector2i(-1, -1)
var _sector_visited: Dictionary[Vector2i, bool] = {}
const REGION_LIFETIME := "script_region_lifetime"
const REGION_DISCOVERY := "physical_region_discovery"
var _region_script_ids := PackedByteArray()
var game_active := true
var _talk: RefCounted
var _dialogue_requests: Array[Dictionary] = []
var source_commands: Array[Dictionary] = []
var ambient: RefCounted = AmbientState.new()
var _native_sectors: Sacred.Sectors
var _native_factions: Sacred.Factions
var _native_sets: Sacred.Sets
var _ambient_profiles: Dictionary = {}
var _native_pools: Sacred.Equipment
var _ambient_actor_ids: Dictionary[int, bool] = {}
var _ambient_overrides_proven_empty := false
## Explicit external native runtime inputs are data-only and durable.
var native_source_context: Dictionary = {"rune_feature_enabled": true, "cell_entry_serial": 0,
	"groups29968": {}, REGION_DISCOVERY: {}}
var native_definition_metadata: Callable
var native_event_metadata: Callable
var native_next_reference: int = 17
var native_encounter_quest: int = -1
var _materialized_cast := Vector4i(-1, -1, -1, -1)
var native_callbacks: Array[Dictionary] = []
var native_pending_events: Array[Dictionary] = []
var bow_arrows: Array[Dictionary] = []
## Runtime binding samples the actual retained animation control, not a render-clock pose.
var native_pose_anchor: Callable
var native_muzzle_anchor: Callable
## Durable once-only receipts. Ordinary damage and presentation events are not history.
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
var _ground_motion_active := false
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

func _emit_hero_footfalls(actor: ActorState, contacts: int) -> void:
	if sim.walk == null or actor.support_layer != 0 or (actor.native_flags & 2) != 0:
		return
	var cell := Movement.native_cell(actor.native_movement.world_position)
	var surface := sim.walk.footstep_surface(cell.x, cell.y)
	if surface < 0:
		return
	if actor.id != player_id:
		if not actor.native_movement.is_horse or local_move_actor() != actor \
				or actor.native_type not in [72, 261, 550, 551, 552, 553, 554, 555, 556, 557, 558]:
			return
		var hoof_slot := 1
		match surface:
			0x50, 0x90, 0xa0: hoof_slot = 2
			0xb0, 0xc0, 0xd0: hoof_slot = 5
		for i in contacts:
			hero_footstep.emit(105, hoof_slot, actor.native_movement.world_position)
		return
	var slot := 1
	match surface:
		0x10, 0xc0, 0xf0: slot = 6
		0x20: slot = 3
		0x90, 0xa0: slot = 2
		0x50: slot = 4
		0x60, 0x70, 0x80, 0xb0, 0xd0: slot = 5
		0xe0: slot = 7
	var profile := 103 if actor.native_type in [1, 6, 7, 9] else 102
	for i in contacts:
		hero_footstep.emit(profile, slot, actor.native_movement.world_position)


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
	sim.hero_footfalls = _emit_hero_footfalls
	sim.actor_committed = _after_native_actor_step
	sim.destination_command = _talk_destination
	sim.destination_result = _talk_movement_result
	sim.pursuit_draw = ambient.draw
	sim.pursuit_admission = _native_navigation_admission
	sim.pursuit_door_query = _initial_pursuit_door
	sim.restrict_focus_support = _chapel_exit_locked


func _chapel_exit_locked(actor: ActorState) -> bool:
	# The novice's installed exit01 choice closes Quest 1 and starts Quest 9.
	return actor.support_ref == 758530 and campaign.is_empty() and start_class == START_CLASS \
		and quest_log.is_running(1)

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

## LGP idle speech banks; the base campaign has no NPCUWR stock dialogue pages.
static func civilian_voice_bank(type: int) -> Vector2i:
	if type in [233, 687] or (type >= 645 and type <= 651) or (type >= 657 and type <= 663) \
			or (type >= 672 and type <= 676) or type in [685, 686]:
		return Vector2i(13450, 47)
	if type in [220, 221, 232] or (type >= 239 and type <= 244) or (type >= 640 and type <= 644) \
			or (type >= 652 and type <= 656) or (type >= 665 and type <= 671) or (type >= 680 and type <= 684):
		return Vector2i(13600, 58)
	return Vector2i.ZERO

func _can_reply(actor: ActorState) -> bool:
	return _native_alive(actor) and actor.id != player_id and not is_hostile(actor.id) \
		and (civilian_voice_bank(actor.native_type) != Vector2i.ZERO or actor.native_type in [677, 678, 679])

func can_talk_to(actor: ActorState) -> bool:
	if not _native_alive(actor) or actor.id == player_id: return false
	var entry := quest_log.entry(quest_log.handle_for_actor(actor.id))
	return int(entry.get("dialogue", 0)) > 0 or _is_merchant(actor) or _can_reply(actor)


func request_talk(actor_id: int) -> Dictionary:
	var handle := quest_log.handle_for_actor(actor_id)
	var entry := quest_log.entry(handle)
	var hero := registry.get_actor(player_id)
	var actor := registry.get_actor(actor_id)
	var scripted := int(entry.get("dialogue", 0)) > 0
	var merchant := _is_merchant(actor)
	if not scripted and not merchant and not _can_reply(actor):
		return {"ok": false, "error": "talk target has no dialogue or spoken reply"}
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
	var result: Dictionary = _talk_command().request(hero, actor, hero.native_type, actor.native_type,
		equipment[0], equipment[1], equipment[2], equipment[3])
	if result.get("outcome") == "error":
		return {"ok": false, "error": result["error"]}
	_cancel_loot_approach()
	_stop_talk_movement()
	_sync_talk_action()
	return {"ok": true, "queued": true}


func _stop_talk_movement() -> void:
	_mount_approach_id = ActorRegistry.INVALID_ID
	sim.pending_goal_actor_id = ActorRegistry.INVALID_ID
	sim.pending_goal = PathWindow.NO_GOAL
	sim.point_destination_raw = PathWindow.NO_GOAL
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
	var merchant := _is_merchant(actor)
	var scripted := int(entry.get("dialogue", 0)) > 0
	var equipment := _talk_equipment(entry)
	var reason := _bind_talk_equipment(equipment)
	if not reason.is_empty():
		error = reason
		cancel_talk()
		return
	var result: Dictionary = _talk.tick(registry, _talk.secondary,
		merchant or scripted or _can_reply(actor),
		equipment, hero.native_type if hero != null else -1, actor.native_type if actor != null else -1)
	match result["outcome"]:
		"open":
			_stop_talk_movement()
			if merchant:
				_talk.cancel()
				merchant_interaction.emit(actor.id, open_merchant(actor.id))
			elif not scripted:
				_talk.cancel()
				if hero.support_ref == actor.support_ref and hero.support_layer == actor.support_layer:
					civilian_reply.emit(actor)
			else:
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
	if actor == null or actor.native_motion == null or actor.native_runtime.is_empty():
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

func publish_ritual_barrier(label: String) -> void:
	var barriers: Dictionary = native_source_context.get_or_add("script_ritual_barriers", {})
	if barriers.has(label): return
	var cell: Vector3i = QuestCast.RITUAL_BARRIERS[label]
	var raw := Movement.cell_center(Vector2i(cell.x, cell.y))
	var reference := _allocate_native_reference()
	barriers[label] = {"ref": reference, "raw": raw, "support": 0, "layer": cell.z, "age": 0.0}
	ritual_barrier_sound.emit(reference, raw)


func toggle_ritual_carry(carrier: ActorState, apply: bool) -> bool:
	var passenger := registry.get_actor(int(quest_log.entry("res:17790").get("actor_id", 0)))
	if campaign != "underworld" or not _native_alive(carrier) or carrier.native_type != 185 \
			or not _native_alive(passenger) or passenger.native_type != 224 or passenger.native_motion == null \
			or passenger.native_motion.descriptor(175).is_empty() or carrier.support_ref != 0 \
			or carrier.support_layer != 0 or not carrier.native_movement.positioned:
		return false
	var owner: int = passenger.native_runtime.get("ritual_carrier", 0)
	if owner != 0 and owner != carrier.id: return false
	if not apply: return true
	if owner == carrier.id:
		retire_ritual_carry(carrier.id)
	else:
		passenger.heading = Vector2.ZERO
		passenger.native_movement.stop()
		passenger.native_motion._replace(175, 1.0)
		passenger.native_runtime["ritual_carrier"] = carrier.id
		_sync_ritual_carry(carrier)
	return true


func retire_ritual_carry(actor_id: int) -> void:
	if campaign != "underworld": return
	var passenger := registry.get_actor(int(quest_log.entry("res:17790").get("actor_id", 0)))
	if passenger == null or not passenger.native_runtime.has("ritual_carrier"): return
	if passenger.id != actor_id and passenger.native_runtime["ritual_carrier"] != actor_id: return
	passenger.native_runtime.erase("ritual_carrier")
	if passenger.id != actor_id:
		passenger.native_motion.enter_native_idle()
		_stamp_native_cell(passenger, true)


func _sync_ritual_carry(carrier: ActorState) -> void:
	if campaign != "underworld" or carrier.native_runtime.get("handle") != "res:17801": return
	var passenger := registry.get_actor(int(quest_log.entry("res:17790").get("actor_id", 0)))
	if passenger == null or passenger.native_runtime.get("ritual_carrier") != carrier.id: return
	passenger.cell = carrier.cell
	passenger.native_movement.world_position = carrier.native_movement.world_position
	passenger.support_ref = carrier.support_ref
	passenger.support_layer = carrier.support_layer
	_stamp_native_cell(passenger)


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
		var actor := registry.get_actor(player_id if handle.nocasecmp_to("HERO") == 0 else int(entry.get("actor_id", 0)))
		if actor == null:
			i += 1
			continue # Production binding may arrive after the script command.
		if actor.native_runtime.has("confusion"):
			i += 1
			continue
		var complete := false
		match int(command["kind"]):
			1:
				if actor.native_movement.state252 in [4, 8] or actor.native_runtime.has(PositionedMeteor.ACTION):
					i += 1
					continue # Native combat/mounted action exclusion; no task bypass.
				if sim.walk == null or not actor.native_movement.ready():
					error = "source Goto requires its mounted ordinary movement primitive"
					i += 1
					continue
				if int(command["layer"]) == -1:
					command["layer"] = actor.support_layer
				var current := actor.native_movement.world_position if actor.native_movement.positioned else Movement.cell_to_world(actor.cell)
				var raw: Vector2i = command.get("raw", QuestCast.NO_CELL)
				var target := Movement.cell_center(command["cell"]) if raw == QuestCast.NO_CELL else raw
				var active := actor.heading != Vector2.ZERO and actor.native_movement.local_target.is_finite()
				var ritual_demon := campaign == "underworld" and handle == "res:17801" and (quest_log.script_mode & 1) != 0
				if ritual_demon and command["started"] and not actor.native_movement.command_accepted: active = false
				var distance_ok := (absi(current.x - target.x) <= 40 and absi(current.y - target.y) <= 40) \
					if raw == QuestCast.NO_CELL else current == target
				if raw != QuestCast.NO_CELL and (not _native_alive(actor) \
						or absi(current.x - raw.x) > 2000 or absi(current.y - raw.y) > 2000):
					complete = true # 08233C34 clears an out-of-range pending movement selector.
				elif not active and distance_ok and actor.support_layer == int(command["layer"]):
					complete = true
				else:
					command["started"] = true
					entry["cell"] = command["cell"]
					entry["goto_set"] = true
					if not active:
						if int(command["attempts"]) == 0:
							command["origin"] = [current.x, current.y, actor.support_layer]
						if ritual_demon:
							var referent := registry.get_actor(int(quest_log.entry("res:17790").get("actor_id", 0)))
							if referent != null and command["cell"] == Movement.native_cell(referent.native_movement.world_position):
								actor.native_pursuit.transient_reference = referent.native_reference
							var route := NativeRoute.request(actor, target, sim.walk, false, _native_navigation_admission)
							if route.has("error"): error = route["error"]
							var points: Array = route["points"]
							if points.size() >= 2:
								quest_log._apply_goto({"actor_id": actor.id, "goto_set": true,
									"cell": Movement.native_cell(points[1])}, 2, points[1])
							else:
								actor.heading = Vector2.ZERO
								actor.native_movement.stop()
						else:
							var mode := 2 if int(command["attempts"]) == 0 \
								and not _is_prutuk_guard(actor.native_type, actor.native_runtime) else 1
							quest_log._apply_goto(entry, mode, raw)
						command["attempts"] = int(command["attempts"]) + 1
						if int(command["attempts"]) > 5:
							if command["origin"] == [current.x, current.y, actor.support_layer]:
								complete = true # Native FIFO retires a stationary retry, not a successful walk.
							else:
								command["attempts"] = 0
			2:
				if command.has("deadline"):
					if sim.native_ring_dispatch_clock > float(command["deadline"]):
						quest_log.source_commands.remove_at(i)
					else:
						i += 1
					continue
				var target := registry.get_actor(int(quest_log.entry(command["target"]).get("actor_id", 0)))
				if command["target"] == "HERO": target = registry.get_actor(player_id)
				complete = target == null or target.hp <= 0 or (target.native_movement.state252 == 0 \
					and int(target.native_runtime.get("state336", 0)) == 0 \
					and not quest_log.source_commands.any(func(task: Dictionary) -> bool:
						return task["kind"] == 3 and task.get("started", false) and task["handle"] == command["target"]))
			3:
				if command.has("carry"):
					complete = toggle_ritual_carry(actor, true)
					if not complete: error = "opening demon lost Vilya's carry identity"
					if complete: quest_log.source_commands.remove_at(i)
					else: i += 1
					continue
				if actor.hp <= 0:
					complete = true
				elif actor.native_motion == null:
					error = "source animation lost its native control owner"
				elif quest_log.is_demon_missing_motion(actor, command["motion"]):
					# A zero slot leaves the existing Granny control installed.
					# Native state 102 exits for an ended or long-running control.
					var remaining := float(actor.native_motion.control_window()["end"]) - actor.native_motion.elapsed
					complete = command["started"] and (remaining <= 0.0 or remaining > 150.0)
					command["started"] = true
				elif not command["started"]:
					command["started"] = actor.native_motion.start_script_animation(command["motion"])
					if not command["started"]: error = "source animation lost its original clip"
				else:
					complete = actor.native_motion.script_animation_finished(command["motion"])
					if complete and actor.native_motion.active == command["motion"]:
						error = actor.native_motion.enter_native_idle()
			13:
				if actor.hp > 0:
					var rows: Array = native_source_context.get_or_add("script_cast_effect791", [])
					# Gold task13 creates two detached objects and samples creature+998 once.
					for subtype in [21, 22]:
						rows.append({"ref": _allocate_native_reference(), "raw": actor.native_movement.world_position,
							"support": actor.support_ref, "layer": actor.support_layer, "age": 0.0,
							"selector": command["selector"], "subtype": subtype, "rate": actor.native_profile["defence"]})
				complete = true
			11:
				publish_ritual_barrier(command["barrier"])
				complete = true
			14:
				complete = quest_log.play_sound(command["sound"])
			4:
				if command.has("meteor"):
					if authored_listener8(actor) == 0x80:
						complete = quest_log.script_attack(QuestCast.DEMON_METEOR, true)
						if not complete: error = "opening demon Meteor refused its native cast"
					elif actor.hp <= 0:
						complete = true
					if complete: quest_log.source_commands.remove_at(i)
					else: i += 1
					continue
				var target := registry.get_actor(int(quest_log.entry("res:17205").get("actor_id", 0)))
				if not _native_alive(actor) or not _native_alive(target):
					if _native_alive(actor) and (actor.native_target_id != 0 or actor.native_melee.active()):
						cancel_attack(actor.id)
					complete = true
				else:
					var record := {"op": ScriptVM.OP_ATTACK, "offset": command["offset"], "length": 26,
						"args": QuestCast.FORCED_DUEL_ARGS}
					if not quest_log.forced_duel(record, true):
						error = "Region16 attack task lost its original actor or faction"
			6:
				var door := region16_door()
				if door.is_empty():
					error = "Region16 door task lost trigger811's live object"
				else:
					var store := sim.interior.triggers
					var trigger: int = door["trigger_id"]
					complete = store.reset_bits(trigger, 0x8000) and store.open_door(trigger)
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
	# Follower cells reach two cells past the rectangle (00018.c:1359-1361),
	# so the birth-sector maps cover one ring beyond it; out-of-grid sectors
	# keep native's not-found defaults (no dungeon birth, no cap addition).
	for y in range((rectangle.position.y >> 6) - 1, (end.y >> 6) + 2):
		for x in range((rectangle.position.x >> 6) - 1, (end.x >> 6) + 2):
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
	var rng_seed: int
	var clock: int
	if deterministic_ambient_rng != 0:
		# Deterministic harness: fixed ambient seed + clock, never the wall clock
		# or Godot's randomly-seeded global RNG, so repeat runs are bit-identical.
		rng_seed = deterministic_ambient_rng
		clock = deterministic_ambient_clock_ms
	else:
		var unix_ms := int(Time.get_unix_time_from_system() * 1000.0)
		# The LGP platform clock uses this epoch, or first-observation minus1
		# when the system clock predates it. Persist the supplied port clock.
		clock = (unix_ms - mini(1219300000000, unix_ms - 1)) & 0xffffffff
		rng_seed = int(randi() % (AmbientState.RNG_MODULUS - 1)) + 1
	ambient.initialize({"rng_state": rng_seed,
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
## `groups` are the admission's opcode-115 declarations, `births` its whole-hook
## allocator shadow and `fill_offset` the owning Fill record. The equipment lane
## arms ONLY the mounted Sector12013 witness (see _qualified_pool_records);
## its weapons resolve per row in native planning order (827FC1E at
## 00018.c:1048, ahead of the first placement). Every other fill keeps the
## unarmed stream unchanged.
func prepare_ambient(args: Array, sector: Vector2i, scratch: Vector3i,
		environment: Dictionary, staged: RefCounted, groups: Array = [],
		births: Dictionary = {}, fill_offset: int = -1) -> Dictionary:
	var context := _ambient_context(args, sector, scratch, environment, staged)
	if context.has("error"):
		return {"ok": false, "error": context["error"]}
	var equip := Callable()
	var group_occupied := Callable()
	var pool_records := {}
	if not groups.is_empty() and not births.is_empty():
		pool_records = _qualified_pool_records(args, groups, sector, fill_offset)
	var start_reference := int(births.get("next_reference", 0))
	var start_thresholds: Array = (births.get("thresholds", []) as Array).duplicate()
	var start_rng: int = staged.rng_state
	if not pool_records.is_empty():
		# The armed lane also models the native leader bookkeeping and the
		# follower attach pass (00018.c:1066-1486); its 5000..10000 identity
		# draws probe the live group map through _fill_group_occupied.
		group_occupied = _fill_group_occupied
		equip = func(type_id: int, level: int) -> Dictionary:
			return _ambient_pool_equip_row(type_id, level, pool_records, births, staged)
	var result := AmbientFill.plan(args, context, _native_balance, _ambient_class_of,
		sim.interior.ambient_admit, staged.draw, equip, group_occupied)
	if not result["ok"]:
		return result
	if not pool_records.is_empty():
		result["equip_reference_start"] = start_reference
		result["equip_reference_end"] = int(births["next_reference"])
		result["equip_threshold_start"] = start_thresholds
		result["equip_thresholds"] = births["thresholds"]
		result["equip_rng_start"] = start_rng
		# The armed lane's drawn identities; execution publishes only these,
		# each with its immutable admitted birth cell and owning fill record
		# (the creature may later travel; restore re-derives the mount).
		var group_ids := {}
		for birth: Dictionary in result["births"]:
			if int(birth.get("group", 0)) > 0:
				group_ids[int(birth["group"])] = true
				birth["group_fill"] = fill_offset
				birth["group_cell"] = birth["cell"]
		result["group_ids"] = group_ids
	var prepared: Array[ActorState] = []
	for birth: Dictionary in result["births"]:
		var type := int(birth["type"])
		var profile := _ambient_profile(type, int(birth["level"]))
		if profile.has("error"):
			return {"ok": false, "error": profile["error"], "placed": []}
		var first := 0
		if birth.has("equip"):
			# The armed profile keeps the population owner's life and movement
			# contract, so the unarmed profile already carries them; only the
			# motion admission needs the worn weapon here. The item/profile
			# staging itself is atomic at commit (fill_ambient).
			first = int(birth["equip"]["definition"])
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
		var reason := _configure_native_actor(actor, type, int(profile["movement"]), 1, first, 0)
		if reason != "":
			return {"ok": false, "error": reason, "placed": []}
		prepared.append(actor)
	result["prepared"] = prepared
	result["rng_state"] = staged.rng_state
	return result


func ambient_admission(departure: Vector2i = Vector2i(-1, -1)) -> RefCounted:
	var staged: RefCounted = ambient.copy()
	_exit_ambient_sector(departure, staged)
	return staged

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
	# The whole-hook admission reserved the pool item identities at planning;
	# execution must find the live allocator, rarity thresholds and RNG stream
	# exactly where validation left them. Every refusal below precedes every
	# live mutation; the shadow commit above touched only the private copy.
	var staged_items: ItemInstances = items
	var actor_ids: Array[int] = []
	var actor_references: Array[int] = []
	if result.has("equip_reference_start"):
		if native_next_reference != int(result["equip_reference_start"]) \
				or native_rarity_thresholds != result["equip_threshold_start"] \
				or ambient.rng_state != int(result["equip_rng_start"]):
			return {"ok": false, "error": "ambient pool equip lost its admitted allocator/RNG order", "placed": []}
		staged_items = _stage_items()
		var first_id := registry.next_id()
		var first_reference := int(result["equip_reference_end"])
		for index in prepared.size():
			actor_ids.append(first_id + index)
			actor_references.append(first_reference + index)
		for index in prepared.size():
			var birth: Dictionary = result["births"][index]
			if not birth.has("equip"):
				continue
			var reason := _stage_equipped_birth(birth, prepared[index], actor_ids[index],
				actor_references[index], staged_items)
			if not reason.is_empty():
				return {"ok": false, "error": reason, "placed": []}
	if result.has("group_ids"):
		# A drifted admitted plan may not publish a group identity the
		# planning draws never produced; refusal precedes every live change.
		for birth: Dictionary in result["births"]:
			if int(birth.get("group", 0)) > 0 and (not result["group_ids"].has(int(birth["group"])) \
					or not birth.get("group_fill") is int or not birth.get("group_cell") is Vector2i \
					or not birth.get("group_anchor") is Vector2i):
				return {"ok": false, "error": "ambient pool birth carries an unplanned group identity", "placed": []}
	if result.has("equip_reference_start"):
		# Native allocates every row item before the birth loop's creature
		# references (00018.c:1048 before :2775); publication follows.
		native_next_reference = int(result["equip_reference_end"])
		native_rarity_thresholds = result["equip_thresholds"]
		items = staged_items
	_retire_ambient_actors(retired)
	for index in range(staged.actors.size() - 1, -1, -1):
		if registry.get_actor(int(staged.actors[index]["actor_id"])) == null:
			staged.actors.remove_at(index)
	var placed: Array[Dictionary] = []
	for index in prepared.size():
		var body := prepared[index]
		var birth: Dictionary = result["births"][index]
		var id := registry.spawn(body.native_type, body.cell, body.hp, body.hp_max)
		var actor := registry.get_actor(id)
		if not actor_ids.is_empty():
			# The staged ownership was keyed to these exact identities.
			assert(id == actor_ids[index], "ambient pool birth lost its staged identity")
		actor.native_type = body.native_type
		actor.native_flags = body.native_flags
		actor.native_movement = body.native_movement
		actor.native_motion = body.native_motion
		actor.facing = body.facing
		actor.support_ref = body.support_ref
		actor.support_layer = body.support_layer
		actor.native_reference = _allocate_native_reference()
		if not actor_ids.is_empty():
			assert(actor.native_reference == actor_references[index],
				"ambient pool birth lost its staged native reference")
		if birth.has("equip"):
			# 8281676 attaches the planned pool items at birth; the runtime and
			# profile were staged with the real item ownership.
			actor.native_runtime = body.native_runtime
			actor.native_profile = body.native_profile
			actor.native_profile_revision = items.equipment_revision(id)
			actor.native_profile_level = int(birth["level"])
			actor.hp_max = int(actor.native_profile["hp_max"])
			actor.hp = actor.hp_max
		else:
			actor.native_runtime = _constructor_runtime(actor.native_reference, actor.native_type,
				_ambient_class_of(actor.native_type), actor.native_flags,
				AmbientFill.birth_flags(actor.native_type, _native_creatures.flags_of(actor.native_type)), 0x20)
			actor.native_runtime["origin"] = "ambient"
			actor.native_runtime["level"] = int(birth["level"])
			actor.native_runtime["hp_cache"] = actor.hp
			actor.native_profile = _ambient_profile(actor.native_type, int(birth["level"])).duplicate(true)
			actor.native_profile_revision = items.equipment_revision(id)
			actor.native_profile_level = int(birth["level"])
		if birth.has("group"):
			# 00018.c:1757-1763: the birth stores its row's group identity
			# (creature+585) and joins the script group map's bucket; the
			# admitted birth cell and owning fill record publish with it so a
			# cold restore can re-derive the mounted cohort provenance.
			var group := int(birth["group"])
			actor.native_runtime["group"] = group
			if group > 0:
				_register_source_group(group, actor.native_reference)
				actor.native_runtime["group_fill"] = int(birth["group_fill"])
				actor.native_runtime["group_cell"] = birth["group_cell"]
				actor.native_runtime["group_anchor"] = birth["group_anchor"]
		if birth.has("name_res"):
			actor.native_runtime["script_name_resource"] = int(birth["name_res"])
			actor.native_runtime["name_offset"] = int(birth["name_offset"])
			actor.native_runtime["name_proc"] = str(birth["name_proc"])
			actor.native_runtime["name_fill"] = int(birth["name_fill"])
			actor.native_runtime["name_cell"] = birth["name_cell"]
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

## The armed birth's fallible half, staged on a private container with the
## precomputed actor identity: item import, native slot, worn transfer, and
## the equipment-derived runtime/profile. Nothing live changes on refusal.
func _stage_equipped_birth(birth: Dictionary, body: ActorState, actor_id: int,
		actor_reference: int, container: ItemInstances) -> String:
	var equip: Dictionary = birth["equip"]
	var definition := int(equip["definition"])
	var item_id := container.import_record({"definition_id": definition, "source_type": definition,
		"source_ref": int(equip["source_ref"]), "source_flags": int(equip["instance_flags"]),
		"source_relation": 0, "native_inline": equip["native_inline"],
		"native_modifiers": equip["native_modifiers"],
		"native_state": {"realization": equip["realization"]}},
		ItemInstances.Location.INVENTORY, actor_id)
	if item_id == 0:
		return "ambient pool item cannot enter its native container: " + container.error
	body.id = actor_id
	body.native_reference = actor_reference
	var slot := _native_slot(body, container.instance(item_id), container)
	if slot < 0:
		return "ambient pool item has no native worn slot"
	if not container.transfer(item_id, ItemInstances.Location.EQUIPPED, actor_id,
			actor_reference, slot).is_empty():
		return "ambient pool item cannot take its native worn slot"
	var equipment := _native_equipment(body, container)
	if equipment.has("error"):
		return str(equipment["error"])
	body.native_runtime = _constructor_runtime(actor_reference, body.native_type,
		_ambient_class_of(body.native_type), body.native_flags,
		AmbientFill.birth_flags(body.native_type, _native_creatures.flags_of(body.native_type)), 0x20)
	body.native_runtime["origin"] = "ambient"
	body.native_runtime["level"] = int(birth["level"])
	body.native_runtime["hp_cache"] = body.hp
	body.native_runtime = _profile_inputs(body, equipment, container)
	body.native_runtime["equip_proc"] = str(equip["proc"])
	body.native_runtime["equip_offset"] = int(equip["offset"])
	body.native_runtime["equip_fill"] = int(equip["fill"])
	body.native_runtime["equip_pool"] = int(equip["pool"])
	body.native_runtime["equip_cell"] = birth["cell"]
	body.native_runtime["equip_level"] = int(equip["level"])
	var profile := _equipped_ambient_profile(body, equipment, int(birth["level"]))
	if profile.has("error"):
		return str(profile["error"])
	body.native_profile = profile
	body.hp_max = int(profile["hp_max"])
	body.hp = body.hp_max
	body.native_runtime["hp_cache"] = body.hp
	return ""

## The ONE mounted witness this lane arms: Sector12013Enter's fill at
## 2093690, whose population 207/208 is first-declared by the record at
## 2093440 with pair (pool 202, chance 80) and two zero-chance pairs, no ECS
## pick and no 0x8b byte (whose rand()%51<=level draws at 00018.c:2722-2764
## this port does not model). Native ALSO draws a per-leader group-size
## counter between equipment creation and the first placement (00018.c:891,
## 1091-1112) and attaches followers with fresh group identities in its
## second pass (00018.c:1338-1486); the port's planner models neither, so no
## other cohort may use this path.
const EQUIP_WITNESS_SECTOR := Vector2i(12, 13)
const EQUIP_WITNESS_FILL_OFFSET := 2093690
const EQUIP_WITNESS_RECORD_OFFSET := 2093440
const EQUIP_WITNESS_POOL := 202
const EQUIP_WITNESS_POPULATION := [207, 208]
## 827FC1E's fixed main-hand replacement family for these types
## (00018.c:2573-2587): a non-family (shield) pool pick is replaced by ONE
## modulo-5 draw from this set.
const EQUIP_FAMILY_MAIN := [3651, 3652, 3655, 3656, 3657]
## The native creation-identity floor: no reference below it is a pool birth.
const EQUIP_REFERENCE_FLOOR := 17

## The mounted witness Fill's rectangle, re-derived from the mounted Enter
## procedure (never trusted from a save); an empty string means the mounted
## tree carries no such Fill record.
func _decode_witness_fill_bounds(visited: Array) -> Variant:
	if dialogue_runtime == null:
		return ""
	var entered := false
	for pair: Array in visited:
		if int(pair[0]) == EQUIP_WITNESS_SECTOR.x and int(pair[1]) == EQUIP_WITNESS_SECTOR.y:
			entered = true
			break
	if not entered:
		return ""
	var procedure: Dictionary = dialogue_runtime.table.procedure(
		Sacred.SectorScheduler.proc_name(EQUIP_WITNESS_SECTOR.x, EQUIP_WITNESS_SECTOR.y, "Enter"))
	if procedure.is_empty():
		return ""
	var records: Array = dialogue_runtime.vm.decode(dialogue_runtime.code,
		int(procedure["offset"]), int(procedure["length"]))
	for record: Dictionary in records:
		if int(record.get("op", -1)) != ScriptVM.OP_FILL_SECTOR \
				or int(record.get("offset", -1)) != EQUIP_WITNESS_FILL_OFFSET:
			continue
		var population := AmbientFill.population_types(record["args"])
		if population.size() == 2 and population.has(207) and population.has(208):
			return AmbientFill.bounds(record["args"], EQUIP_WITNESS_SECTOR)
	return ""

func _qualified_pool_records(args: Array, groups: Array, sector: Vector2i, fill_offset: int) -> Dictionary:
	if sector != EQUIP_WITNESS_SECTOR or fill_offset != EQUIP_WITNESS_FILL_OFFSET:
		return {}
	_open_native_readers()
	if _native_pools == null:
		_native_pools = Sacred.Equipment.new(install)
	if not _native_pools.found:
		return {}
	var population: Array[int] = AmbientFill.population_types(args)
	if population.size() != EQUIP_WITNESS_POPULATION.size():
		return {}
	for type: int in population:
		if not EQUIP_WITNESS_POPULATION.has(type):
			return {}
	var records := {}
	for type: int in population:
		var first := {}
		for group: Dictionary in groups:
			if (group["types"] as PackedInt32Array).has(type):
				first = group
				break
		if first.is_empty() or int(first.get("ecs", 1)) != 0 or int(first.get("byte8b", -1)) != 0 \
				or int(first.get("offset", -1)) != EQUIP_WITNESS_RECORD_OFFSET:
			return {}
		var pairs: Array = first.get("pairs", [])
		if pairs.size() != 3 or not (pairs[0] is Vector2i and pairs[1] is Vector2i and pairs[2] is Vector2i):
			return {}
		var main: Vector2i = pairs[0]
		if main.x != EQUIP_WITNESS_POOL or main.y <= 0 or main.y > 100 \
				or (pairs[1] as Vector2i).y != 0 or (pairs[2] as Vector2i).y != 0:
			return {}
		var members := _native_pools.members_of(main.x)
		if members.is_empty():
			return {}
		for member: int in members:
			var payload := _native_weapons.native_payload(_native_items.weapon_row_of(member))
			if payload.size() != ItemInstances.NATIVE_PAYLOAD_SIZE \
					or _realization_readers(payload).has("error"):
				return {}
		records[type] = {"pairs": pairs, "members": members, "offset": int(first["offset"])}
	return records

## One planned row's MakeGroup weapon resolution (827FC1E, 00018.c:2032-2101):
## all three modulo-100 chances are drawn even when their chance is zero, a
## hit lane reads its pool with one index draw (single-member pools draw
## nothing), a non-family main pick is replaced by ONE modulo-family draw,
## then the native realization runs on the shared staged stream with the
## pre-placement base level and reserves the next creation identity.
func _ambient_pool_equip_row(type_id: int, level: int, records: Dictionary,
		births: Dictionary, staged: RefCounted) -> Dictionary:
	var record: Dictionary = records.get(type_id, {})
	if record.is_empty():
		return {}
	var pairs: Array = record["pairs"]
	var picks := [0, 0, 0]
	for slot in 3:
		var pair: Vector2i = pairs[slot]
		if int(staged.draw.call()) % 100 >= pair.y:
			continue
		var pool := (record["members"] as PackedInt32Array) if slot == 0 \
			else _native_pools.members_of(pair.x)
		if pool.size() == 1:
			picks[slot] = pool[0]
		elif pool.size() > 1:
			picks[slot] = pool[int(staged.draw.call()) % pool.size()]
	var main: int = picks[0]
	if main == 0:
		return {}
	if not EQUIP_FAMILY_MAIN.has(main):
		main = EQUIP_FAMILY_MAIN[int(staged.draw.call()) % EQUIP_FAMILY_MAIN.size()]
	var descriptor := _native_weapons.native_payload(_native_items.weapon_row_of(main))
	if descriptor.size() != ItemInstances.NATIVE_PAYLOAD_SIZE:
		return {"error": "pool weapon %d lacks its native constructor payload" % main}
	var readers := _realization_readers(descriptor)
	if readers.has("error"):
		return {"error": str(readers["error"])}
	var thresholds: Array = births["thresholds"]
	if thresholds.is_empty():
		thresholds = readers["rarity_thresholds"].duplicate()
		births["thresholds"] = thresholds
	readers["rarity_thresholds"] = thresholds
	var realization := NativeRealization.realize(level, 0, descriptor.decode_u32(0), 0,
		descriptor, false, 2, false, 0, readers, staged.draw)
	if realization.has("error"):
		return {"error": str(realization["error"])}
	births["thresholds"] = realization["rarity_thresholds"]
	var reference := int(births["next_reference"])
	births["next_reference"] = reference + 1
	return {"definition": main, "source_ref": reference,
		"native_inline": realization["native_inline"], "native_modifiers": realization["native_modifiers"],
		"instance_flags": int(realization["instance_flags"]), "realization": realization,
		"pool": int((pairs[0] as Vector2i).x), "offset": int(record["offset"]), "level": level}

## The commit-shape equipped profile for an ambient birth: the full derived
## profile for its actual equipment, keeping the population owner's spawn
## life and movement contract (the same override _refresh_actor_profile and
## the restore comparison apply).
func _equipped_ambient_profile(actor: ActorState, equipment: Dictionary, level: int) -> Dictionary:
	var profile := ActorStats.native_profile(_native_creatures, actor.native_type, level,
		_native_balance, ambient.difficulty, equipment["equipped"], actor.native_runtime)
	if profile.has("error"):
		return profile
	var birth := _ambient_profile(actor.native_type, level)
	if birth.has("error"):
		return {"error": str(birth["error"])}
	profile["hp_max"] = int(birth["hp_max"])
	profile["movement"] = int(birth["movement"])
	return profile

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
	var retired: Array[int] = []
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
				retired.append(actor.id)
			state.actors.remove_at(index)
	if staged == null:
		_retire_ambient_actors(retired)
		_rebuild_ambient_actor_ids()


func _retire_ambient_actors(ids: Array[int]) -> void:
	if ids.is_empty(): return
	var retired: Dictionary[int, bool] = {}
	var references: Dictionary[int, bool] = {}
	for id in ids:
		var actor := registry.get_actor(id)
		if actor == null: continue
		retired[id] = true
		if actor.native_reference != 0: references[actor.native_reference] = true
		# A retired member leaves its group bucket (native leaves the stale id
		# to its own collision scan; this port keeps the map equal to live
		# membership, which the save validation demands).
		var group := int(actor.native_runtime.get("group", 0))
		if group != 0:
			var members: Array = native_source_context["groups29968"].get(group, [])
			members.erase(actor.native_reference)
			if members.is_empty():
				native_source_context["groups29968"].erase(group)
		# A retired body takes its still-owned worn and carried instances with
		# it: the id is despawned, never reissued, and an orphaned equipped row
		# would fail the absent-owner restore check. Dropped or other owners'
		# gear is untouched.
		var owned: Array[int] = []
		for instance: ItemInstances.Instance in items.all_instances():
			if instance.owner_id == id and instance.location in [ItemInstances.Location.EQUIPPED,
					ItemInstances.Location.INVENTORY]:
				owned.append(instance.instance_id)
		for item_id: int in owned:
			items.despawn(item_id)
		items.equipment_revisions.erase(id)
		registry.despawn(id)
	# Cache eviction happens between actor ticks; saving here must not
	# preserve an attack or an undispatched hit against a removed body.
	for id: int in registry.ids():
		var actor := registry.get_actor(id)
		if retired.has(actor.native_target_id) or retired.has(actor.native_melee.target_id) \
				or references.has(actor.native_pursuit.live_reference) \
				or retired.has(int(actor.native_runtime.get("art_action", {}).get("target", 0))) \
				or retired.has(int(actor.native_runtime.get("stationary_attack", {}).get("target", 0))):
			cancel_attack(id)
			# A retained corpse still owns its death control, not a renewed attack.
			if actor.native_death_consumed: actor.native_target_id = 0
	for i in range(native_pending_events.size() - 1, -1, -1):
		var hit := native_pending_events[i]
		if retired.has(int(hit["source_id"])) or retired.has(int(hit["target_id"])):
			native_pending_events.remove_at(i)
	# Reward and generation effects are committed separately. Their receipts
	# cannot outlive an evicted ambient body; authored death history is retained.
	for i in range(native_transitions.size() - 1, -1, -1):
		var row := native_transitions[i]
		if (row["kind"] == "reward" and references.has(row["event"]["source_ref"])) \
				or (row["kind"] in ["generation", "generation_refused"] and retired.has(row["victim"])):
			native_transitions.remove_at(i)


## shortcut: only full ordinary region triples verified for this source tree
## dispatch; expand as the remaining hook and lifecycle gates pass.
func _qualified_script_region(physical: int) -> int:
	if physical < 0 or _content_identity.get("sha256") != "623e3d9a44eaf823f4af0f6d1ab3989921d60acb9ee4b984d9c4bde45845de3e":
		return -1
	if _region_script_ids.is_empty():
		_region_script_ids = Sacred.Sectors.region_script_ids(install)
	if physical >= _region_script_ids.size(): return -1
	var script := int(_region_script_ids[physical])
	if campaign == "underworld":
		return 26 if script == 26 and start_class in ["type_npc_zwerg", "type_npc_daemonin"] else -1
	if not campaign.is_empty() or start_class != START_CLASS: return -1
	return script if script in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 110, 111] else -1


func _plan_region_transition(sector: Vector2i, vec: Sacred.Vectoren, code: PackedByteArray,
		vm: ScriptVM) -> Dictionary:
	var physical := map_region(sector)
	var script := _qualified_script_region(physical)
	var state: Dictionary = native_source_context.get(REGION_LIFETIME, {})
	var active := int(state.get("active", -1))
	if dialogue_runtime == null or dialogue_runtime.table != vec:
		return {} if state.is_empty() else {"error": "region transition lacks the active script table"}
	var known: Dictionary = state.get("known", {})
	if active == script:
		if script < 0 or known.has(physical): return {}
		known = known.duplicate()
		known[physical] = script
		return {"state": {"active": script, "known": known}}
	var hooks := {}
	if active >= 0:
		var leaving := Sacred.SectorScheduler.transition_records(vec, code, "Region%dExit" % active, vm)
		if not leaving["ok"]:
			return {"error": "Region%dExit has a malformed source span" % active}
		var exit_ready := vm.prepare_records(leaving["records"], quest_log, PackedInt32Array(),
			dialogue_runtime._resolve_named_call)
		if not exit_ready["ok"]:
			return {"error": "Region%dExit requires an unqualified effect owner" % active}
		for record: Dictionary in exit_ready["records"]:
			if record["op"] == ScriptVM.OP_NOP: continue
			# These writes commute with the already restricted, inert SectorExit
			# and ambient retirement. Select destination branches after the write.
			if record["op"] != ScriptVM.OP_RESET_VAR_BIT or record["offset"] not in [1167312, 1167756] \
					or record["args"] != [[1, "DQ_AktivRgn"], [11, 13]]:
				return {"error": "Region%dExit requires an unqualified effect owner" % active}
			var prefix: Array = hooks.get_or_add("Exit", [])
			prefix.append(record)
	if script >= 0:
		var phases: Array[String] = ["Enter"]
		if not known.values().has(script): phases.push_front("Init")
		for phase: String in phases:
			var name := "Region%d%s" % [script, phase]
			var body := Sacred.SectorScheduler.transition_records(vec, code, name, vm)
			if not body["ok"]: return {"error": name + " has a malformed source span"}
			hooks[phase] = body["records"]
		known = known.duplicate()
		known[physical] = script
	return {"hooks": hooks, "state": {"active": script, "known": known}}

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
	var bootstrap := {"ok": true, "records": []}
	var same_window := sector == _sector_current and previous == current
	var vm := ScriptVM.new()
	# Hero cell callbacks can fire before the next center-sector update.
	# Mount the guard records when the court first resides in the window,
	# including when a cold save already owns that resident window.
	if current.has(QuestCast.PRINCE_GUARD_SECTOR):
		bootstrap = quest_log.prince_guard_bootstrap(vm, QuestCast.PRINCE_GUARD_SECTOR)
	if not bootstrap["ok"]: return {"ok": false, "error": "sector bootstrap refused"}
	if same_window and bootstrap["records"].is_empty():
		return {"ok": true, "entered": false, "ran": false, "placed": []}
	var region := {} if same_window else _plan_region_transition(sector, vec, code, vm)
	if region.has("error"): return {"ok": false, "error": region["error"]}
	var first := not _sector_visited.has(sector)
	var phases: Array[Dictionary] = []
	var hooks: Dictionary = region.get("hooks", {})
	if hooks.has("Exit"):
		phases.append({"sector": sector, "name": "RegionExit", "raw": hooks["Exit"]})
	if not bootstrap["records"].is_empty():
		phases.append({"sector": QuestCast.PRINCE_GUARD_SECTOR, "name": "Bootstrap", "raw": bootstrap["records"]})
	if hooks.has("Init"):
		phases.append({"sector": sector, "name": "RegionInit", "raw": hooks["Init"]})
	for coordinate: Vector2i in current:
		if coordinate.x >= 0 and not _sector_visited.has(coordinate):
			phases.append({"sector": coordinate, "name": "Init"})
	if hooks.has("Enter"):
		phases.append({"sector": sector, "name": "RegionEnter", "raw": hooks["Enter"]})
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
	var result := _run_sector_phases(phases, vec, code, cast, vm)
	cast.source_sector = previous_sector
	cast.source_live_births = previous_birth_mode
	cast.source_spawn_values = previous_spawn_values
	if not result["ok"]:
		cast.ambient_placed.clear()
		return result
	_sector_current = sector
	if region.has("state"): native_source_context[REGION_LIFETIME] = region["state"]
	var physical := map_region(sector)
	if physical >= 0: native_source_context[REGION_DISCOVERY][physical] = true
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
		# MakeGroup declarations belong to one procedure, not the resident window.
		cast._fill_admission[-1]["groups"].clear()
		var raw: Array = phase.get("raw", [])
		var ran_phase := not raw.is_empty()
		if not phase.has("raw"):
			var body := Sacred.SectorScheduler.transition_records(vec, code,
				Sacred.SectorScheduler.proc_name(coordinate.x, coordinate.y, name), vm)
			if not body["ok"]:
				cast.end_script_validation()
				return {"ok": false, "error": "malformed sector %s %s" % [coordinate, name]}
			raw = body["records"]
			ran_phase = not body["spans"].is_empty()
		if name in ["RegionInit", "RegionEnter"]:
			for record: Dictionary in raw:
				record["region_phase"] = true
		var resolver := Callable(dialogue_runtime, "_resolve_named_call") if name.begins_with("Region") and dialogue_runtime != null else Callable()
		var plan := Sacred.SectorScheduler._prepare_sector(vm, raw, cast, resolver) if name != "Exit" \
			else vm.prepare_records(raw, cast, Sacred.SectorScheduler.SKIP_OPS)
		var admitted: bool = plan["ok"]
		var records: Array = plan.get("records", [])
		ran = ran or ran_phase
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
	if native_source_context.has("armalion_build"):
		return "session is already bound to an Armalion content profile"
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



## The caller owns the CRT state at ACS entry; no fixture seed is installed
## as a gameplay default.
func run_armalion_init(source: ArmalionSource, crt_state: int) -> Dictionary:
	if source.build != "2001-09-20" or not _armalion_fresh_owners() or crt_state < 0 or crt_state > 0xffffffff:
		return {"ok": false, "error": "Armalion init requires fresh shared owners and the original CRT state"}
	var plan := ArmalionBootstrap.prepare(source, registry)
	return _commit_armalion_births(source, plan, crt_state) if plan["ok"] else plan


## The original selected actor is created before the September ACS init.
func run_armalion_september_character(source: ArmalionSource, type: int, crt_state: int) -> Dictionary:
	if source.build != "2001-09-20" or not _armalion_fresh_owners() or crt_state < 0 or crt_state > 0xffffffff:
		return {"ok": false, "error": "September selection requires fresh owners and the original CRT state"}
	var player := ArmalionBootstrap.prepare_selected_character(source, type)
	if not player["ok"]: return player
	var motion := ArmalionMotion.from_armalion_character(source.models, player["model"]["entry"], 0, true)
	if motion == null:
		return {"ok": false, "error": "September character lacks its original idle and locomotion descriptors"}
	var triggers := source.open_trigger_state()
	if triggers == null or triggers.count() == 0:
		return {"ok": false, "error": "September local travel requires its original trigger table"}
	var plan := ArmalionBootstrap.prepare(source, registry, player)
	if not plan["ok"]: return plan
	var result := _commit_armalion_births(source, plan, crt_state)
	if result["ok"]:
		player_id = result["born"][0]
		registry.get_actor(player_id).native_motion = motion
		_bind_armalion_world(source, triggers)
	return result

## Native December selection and its init fallback own their inputs before
## publishing the real body, gear and inventory to shared state.
func run_armalion_december_character(source: ArmalionSource, type: int) -> Dictionary:
	if source.build != "2001-12-11" or not _armalion_fresh_owners():
		return {"ok": false, "error": "Armalion character selection requires fresh shared owners"}
	var player := ArmalionBootstrap.prepare_selected_character(source, type)
	if not player["ok"]: return player
	var plan := ArmalionBootstrap.prepare(source, registry)
	if not plan["ok"]: return plan
	if not plan["actors"].is_empty() or not plan["lookup"].is_empty():
		return {"ok": false, "error": "the December selected start requires the original inert init"}
	var group := source.december_starter_hand_group(source.item_definition_by_id(player["equipment"][10]["type"]))
	var motion := ArmalionMotion.from_armalion_character(source.models, player["model"]["entry"], group)
	if motion == null:
		return {"ok": false, "error": "the original December character locomotion control cannot bind"}
	var triggers := source.open_trigger_state()
	if triggers == null or triggers.count() == 0:
		return {"ok": false, "error": "December local travel requires its original trigger table"}
	plan["actors"].append(player)
	var result := _commit_armalion_births(source, plan, -1)
	if result["ok"]:
		player_id = result["born"][0]
		registry.get_actor(player_id).native_motion = motion
		_bind_armalion_world(source, triggers)
	return result


func _bind_armalion_world(source: ArmalionSource, triggers: RefCounted) -> void:
	_armalion_source = source
	_armalion_triggers = triggers
	if source.build == "2001-09-20":
		_armalion_placed_script = ArmalionPlacedScript.new(source, "de" if source.variant == "de" else "us", triggers)


## Local routing proposes waypoints without committing occupancy.
func plan_armalion_route(goal: Vector2i) -> PackedVector2Array:
	var hero := _armalion_hero()
	if hero == null: return PackedVector2Array()
	var origin := Movement.native_cell(hero.native_movement.world_position)
	var blocked: Dictionary[Vector2i, bool] = {}
	for id: int in registry.ids():
		var cell: Variant = _armalion_blocking_cell(hero, id, hero.support_ref)
		if cell is Vector2i and cell != origin: blocked[cell] = true
	var destination := _armalion_floor_step(hero, origin, goal, true, _armalion_source.world_patch(goal, hero.support_layer))
	var entry_blocked := false
	if destination.z >= 0 or destination.w >= 0:
		var landing := _armalion_landing(destination, goal)
		for id: int in registry.ids():
			if _armalion_blocking_cell(hero, id, destination.x) == landing:
				entry_blocked = true
				break
	var enter := func(cell: Vector2i) -> bool:
		if cell == goal: return destination.x >= 0 and not entry_blocked and not blocked.has(cell)
		return not blocked.has(cell) and _armalion_floor_step(hero, origin, cell, false,
			_armalion_source.world_patch(cell, hero.support_layer)).x >= 0
	return ArmalionWave.september_route(origin, goal, enter) if _armalion_source.build == "2001-09-20" \
		else ArmalionWave.route(origin, goal, enter)


## September event3 and December event4 use their own authored pace rows.
func request_armalion_move(target: Vector2i, mode: int) -> bool:
	return _request_armalion_move(target, mode, 0)


func _request_armalion_move(target: Vector2i, mode: int, referent: int) -> bool:
	var hero := _armalion_hero()
	if _armalion_actions_locked(): return false
	if hero == null or hero.native_motion == null or items == null or mode not in [1, 2]:
		return false
	var row := 65 if mode == 1 else 68
	if _armalion_source.build == "2001-12-11":
		var hand_group := -1
		for item: ItemInstances.Instance in items.equipped_by(hero.id):
			if item.slot == 9: return false
			if item.slot == 10:
				hand_group = _armalion_source.december_starter_hand_group(_armalion_source.item_definition_by_id(item.definition_id))
		if hand_group < 0 or hand_group != hero.native_motion.weapon_mode: return false
		row = (72 if mode == 1 else 80) + hand_group
	var target_cell := Movement.native_cell(target)
	var route := plan_armalion_route(target_cell)
	if route.size() < 2: return false
	var travel := ArmalionModels.travel_fields(_armalion_source.models, hero.native_motion.model_entry, row)
	if travel.x <= 0 or travel.y <= 0 or not hero.native_motion.begin_armalion_pose(mode, 1.0):
		return false
	_clear_armalion_weapon_actions()
	_armalion_entering_speed = _armalion_current_speed() if not _armalion_route.is_empty() else 0.0
	_armalion_pace = Vector2(float(travel.x) / 100.0, float(travel.y) / 1000.0)
	_armalion_blend_age = 0.0
	if _armalion_curve == null: _armalion_curve = ArmalionCurve.new()
	_armalion_route = route
	var admitted := Vector2i(route[-1])
	_armalion_goal = target if admitted == target_cell else Movement.cell_center(admitted)
	_armalion_leg = 1
	hero.native_target_id = referent
	_armalion_begin_leg(hero.native_movement.world_position, referent != 0)
	return true


## September GetInteractionEvent converts the picked target into offense or talk.
func request_armalion_interaction(id: int) -> bool:
	if not armalion_hostile_target(id): return request_armalion_talk(id)
	var hero := _armalion_hero()
	var target := registry.get_actor(id)
	if _armalion_actions_locked() or hero.native_motion == null or target.support_ref != hero.support_ref:
		return false
	var weapon := _armalion_melee_weapon(hero)
	var bow := _armalion_source.september_ranged_motion(weapon.x)
	if bow >= 0:
		var draw: Array = native_source_context.get("armalion_draws", {}).get(hero.id, [])
		if not draw.is_empty() and draw[0] == id and not draw[4]: return true
		return _begin_armalion_draw(hero, target, weapon.x, bow)
	if _armalion_source.september_melee_motion(weapon.x, weapon.y != 0, -1) < 0: return false
	var active: Array = native_source_context.get("armalion_melee", [])
	if not active.is_empty() and active[0] == id: return true
	if _armalion_close_for_talk(hero, target, 1.5): return _begin_armalion_melee(hero, target, weapon)
	return _request_armalion_move(target.native_movement.world_position, 2, id)


func _armalion_melee_weapon(actor: ActorState) -> Vector2i:
	var right := 0
	var left := 0
	for item: ItemInstances.Instance in items.equipped_by(actor.id):
		if item.slot == 10: right = item.definition_id
		elif item.slot == 9: left = item.definition_id
	if right == 0 and _armalion_source.september_ranged_motion(left) >= 0: right = left
	var shield: bool = left != 0 and _armalion_source.item_definition_by_id(left).get("category", 0) == 13
	return Vector2i(right, int(shield))


static func _armalion_combat_rate(motion: int) -> float:
	return 1.5 if motion in [128, 129, 130, 136, 137, 193, 194, 195, 196, 198] else 1.0


## 473870 emits event0x100 operand2; 42E2C0 chooses defense flags4 at contact.
func request_armalion_defense(id: int) -> bool:
	if _armalion_actions_locked() or not armalion_hostile_target(id): return false
	var hero := _armalion_hero()
	var target := registry.get_actor(id)
	if hero.native_motion == null or target.support_ref != hero.support_ref \
			or not _armalion_close_for_talk(hero, target, 1.5):
		return false
	var weapon := _armalion_melee_weapon(hero)
	var pose := _armalion_source.september_defense_motion(weapon.x, weapon.y != 0)
	var active: Array = native_source_context.get("armalion_defense", [])
	if not active.is_empty() and active[0] == id and active[1] == weapon.x: return true
	if not hero.native_motion.begin_armalion_combat_pose(pose, _armalion_combat_rate(pose)): return false
	_clear_armalion_weapon_actions()
	_armalion_route.clear()
	hero.native_target_id = 0
	_face_armalion_target(hero, target)
	native_source_context["armalion_defense"] = [id, weapon.x, pose]
	return true


func _clear_armalion_weapon_actions() -> void:
	native_source_context.erase("armalion_melee")
	native_source_context.erase("armalion_defense")
	_forget_armalion_draw(player_id)


static func _armalion_defense_expired(actor: ActorState, npc := false) -> bool:
	var pose := actor.native_motion.active
	var clock := actor.native_motion.descriptor(pose)
	var age_ms := (actor.native_motion.elapsed - actor.native_motion.active_start) * 1000.0
	var end: float = clock.get("duration_ms", 0.0)
	return age_ms + 0.000001 >= (end - 100.0 if npc else end / _armalion_combat_rate(pose) - 50.0)


func _begin_armalion_melee(hero: ActorState, target: ActorState, weapon: Vector2i) -> bool:
	var motion := _armalion_source.september_melee_motion(weapon.x, weapon.y != 0, -1)
	if motion == 0:
		var seed := _armalion_next_crt()
		motion = _armalion_source.september_melee_motion(weapon.x, false, ((seed >> 16) & 0x7fff) % 101)
		if not hero.native_motion.begin_armalion_combat_pose(motion, _armalion_combat_rate(motion)): return false
		native_source_context["armalion_facing_rng_state"] = seed
	elif not hero.native_motion.begin_armalion_combat_pose(motion, _armalion_combat_rate(motion)):
		return false
	_clear_armalion_weapon_actions()
	_armalion_route.clear()
	hero.native_target_id = 0
	_face_armalion_target(hero, target)
	native_source_context["armalion_melee"] = [target.id, weapon.x, motion, 0.0, false]
	return true


static func _face_armalion_target(hero: ActorState, target: ActorState) -> void:
	var facing := Vector2(target.native_movement.world_position - hero.native_movement.world_position).normalized()
	if not facing.is_zero_approx():
		hero.facing = facing
		hero.native_movement.previous_direction = facing


func _armalion_next_crt() -> int:
	return (214013 * int(native_source_context["armalion_facing_rng_state"]) + 2531011) & 0xffffffff


func _tick_armalion_melee(hero: ActorState, elapsed: float) -> void:
	var action: Array = native_source_context["armalion_melee"]
	var descriptor := hero.native_motion.descriptor(action[2])
	var rate := _armalion_combat_rate(action[2])
	action[3] += elapsed * 1000.0
	if not action[4] and action[3] + 0.000001 >= float(descriptor["contact_ms"]) - 50.0:
		action[4] = true
		var victim := registry.get_actor(action[0])
		if armalion_hostile_target(action[0]) and victim.support_ref == hero.support_ref \
				and _armalion_close_for_talk(hero, victim, 1.5) and _armalion_melee_weapon(hero).x == action[1]:
			_resolve_armalion_melee(hero, victim, action[1])
			if victim.hp == 0 and victim.native_runtime.get("armalion_on_death", 0) == 0:
				victim.flags &= ~ActorState.FLAG_ALIVE
				armalion_actors_changed.emit()
			_tick_armalion_callbacks(hero, 0.0)
	if _armalion_actions_locked() or action[3] + 0.000001 >= float(descriptor["duration_ms"]) / rate - 50.0:
		native_source_context.erase("armalion_melee")
		hero.native_motion.begin_armalion_pose(0, 1.0)


func _resolve_armalion_melee(attacker: ActorState, victim: ActorState, weapon: int) -> void:
	var npc := victim.id != player_id
	var defending: bool = native_source_context.get("armalion_npc_guard", {}).has(victim.id) if npc \
		else native_source_context.has("armalion_defense")
	if defending and not _armalion_defense_expired(victim, npc):
		# 42D3D0 dispatches the parry before either random stream advances.
		armalion_attack_parried.emit(attacker.id, victim.id)
		return
	var defender_level: int = victim.native_runtime["level"]
	var parry := _armalion_source.september_parry(victim.native_type, defender_level,
		_armalion_current_settings(victim) if victim.id == player_id else PackedByteArray())
	if parry < 0: return
	_apply_armalion_physical(victim, attacker.native_runtime["level"], _roll_armalion_power(attacker, weapon), parry)


func _roll_armalion_power(attacker: ActorState, weapon: int) -> int:
	var params := _armalion_source.september_weapon_parameters(weapon)
	var hero_attack := attacker.id == player_id
	var settings := _armalion_current_settings(attacker) if hero_attack else PackedByteArray()
	var innate := 0 if hero_attack else _armalion_source.september_innate_power(attacker.native_type, attacker.native_runtime["level"])
	if innate < 0 or params.x < 0 or params.x >= 12: return 0
	var roll := _armalion_random_byte() % (100 * params.z + 1)
	var skill := maxi(0, settings.decode_s8(0x3c + params.x)) if hero_attack else 0
	@warning_ignore("integer_division")
	return (innate + params.y * roll + 100 * params.w) * (100 + skill * 10) / 100


func _armalion_random_byte() -> int:
	var index := (int(native_source_context.get("armalion_weapon_roll_index", 0)) + 1) & 255
	native_source_context["armalion_weapon_roll_index"] = index
	return _armalion_source.september_weapon_random_byte(index)


func _apply_armalion_physical(victim: ActorState, level: int, damage: int, parry: int) -> void:
	if damage <= 0 or parry < 0: return
	var defender_level: int = victim.native_runtime["level"]
	var armor := 0
	for item: ItemInstances.Instance in items.equipped_by(victim.id):
		if item.slot != 0 and item.slot != 1 and item.slot != 9: continue
		if item.slot == 9 and _armalion_source.item_definition_by_id(item.definition_id).get("category", 0) != 13:
			continue
		var points := _armalion_source.september_armor_points(item.definition_id)
		if points >= 0: armor += points
	# 421CF0's stock event7 receiver passes the attacker level word twice.
	var chance := clampi(int((200.0 * level / (level + defender_level)) * (float(level) / (level + parry))), 5, 95)
	var seed := _armalion_next_crt()
	native_source_context["armalion_facing_rng_state"] = seed
	if ((seed >> 16) & 0x7fff) % 101 >= chance or damage < 100: return
	@warning_ignore("integer_division")
	victim.hp = maxi(0, victim.hp - maxi(0, damage - armor / 4))
	if victim.hp == 0:
		_forget_armalion_npc_action(victim.id)
		_forget_armalion_draw(victim.id)
		var pursuits: Dictionary = native_source_context.get("armalion_pursuits", {})
		pursuits.erase(victim.id)


func _forget_armalion_npc_action(id: int) -> void:
	var actions: Dictionary = native_source_context.get("armalion_npc_melee", {})
	actions.erase(id)
	if actions.is_empty(): native_source_context.erase("armalion_npc_melee")
	var guards: Dictionary = native_source_context.get("armalion_npc_guard", {})
	guards.erase(id)
	if guards.is_empty(): native_source_context.erase("armalion_npc_guard")
	var retreats: Dictionary = native_source_context.get("armalion_retreats", {})
	retreats.erase(id)
	if retreats.is_empty(): native_source_context.erase("armalion_retreats")


func _forget_armalion_draw(id: int) -> void:
	var draws: Dictionary = native_source_context.get("armalion_draws", {})
	draws.erase(id)
	if draws.is_empty(): native_source_context.erase("armalion_draws")


static func _armalion_bow_rate(hero: bool, motion: int) -> float:
	if not hero: return 1.0
	return 3.0 if motion == 140 else 1.5


func _armalion_shot_floor(cell: Vector2i, layer: int) -> bool:
	var patch := _armalion_source.world_patch(cell, layer)
	return not patch.is_empty() and _armalion_source._armalion_floor_passes(patch, _armalion_triggers)


func _begin_armalion_draw(actor: ActorState, target: ActorState, weapon: int, pose: int) -> bool:
	if not armalion_arrow_anchor.is_valid() or not armalion_arrow_intersection.is_valid(): return false
	var from: Vector3 = armalion_arrow_anchor.call(actor, "")
	var to: Vector3 = armalion_arrow_anchor.call(target, "")
	if not _armalion_arrow_geometry.in_sight(from, to, _armalion_shot_floor.bind(actor.support_layer)):
		return false
	if not actor.native_motion.begin_armalion_combat_pose(pose, _armalion_bow_rate(actor.id == player_id, pose)):
		return false
	if actor.id == player_id:
		_clear_armalion_weapon_actions()
		_armalion_route.clear()
		actor.native_target_id = 0
	_face_armalion_target(actor, target)
	var draws: Dictionary = native_source_context.get("armalion_draws", {})
	draws[actor.id] = [target.id, weapon, pose, 0.0, false]
	native_source_context["armalion_draws"] = draws
	return true


func _tick_armalion_arrows(hero: ActorState, elapsed: float) -> Dictionary:
	# Impact is resolved on the subsequent world update, not at release or ray sampling.
	var flights: Dictionary = native_source_context.get("armalion_flights", {})
	if armalion_arrow_anchor.is_valid() and armalion_arrow_intersection.is_valid():
		for serial: int in flights.keys():
			var shot: Array = flights[serial]
			var target := registry.get_actor(shot[1])
			if target == null or target.hp <= 0:
				flights.erase(serial)
				continue
			if shot[9]:
				flights.erase(serial)
				var old_hp := target.hp
				var parry := _armalion_source.september_parry(target.native_type, target.native_runtime["level"],
					_armalion_current_settings(target) if target.id == player_id else PackedByteArray())
				_apply_armalion_physical(target, shot[3], shot[2], parry)
				if target.hp == 0 and target.native_runtime.get("armalion_on_death", 0) == 0:
					target.flags &= ~ActorState.FLAG_ALIVE
					armalion_actors_changed.emit()
				armalion_arrow_impact.emit(shot[0], target.id, old_hp - target.hp)
				_tick_armalion_callbacks(hero, 0.0)
				continue
			shot[6] -= elapsed
			if shot[6] <= 0.0:
				flights.erase(serial)
				continue
			var at: Vector3 = shot[4]
			var direction: Vector3 = shot[5]
			var steps := maxi(1, ceili(ArmalionArrow.SPEED * elapsed / ArmalionArrow.SIGHT_STEP))
			for i in steps:
				if target.support_ref == shot[8]:
					var hit: Vector3 = armalion_arrow_intersection.call(target, at, direction)
					if ArmalionArrow.contacts_mesh(at, hit):
						shot[4] = hit
						shot[9] = true
						break
				at = ArmalionArrow.advance(at, direction, elapsed / steps)
				if not _armalion_shot_floor(_armalion_arrow_geometry.ground_cell(at), shot[7]):
					shot[6] = 0.0
					break
			if not shot[9]:
				shot[4] = at
				if shot[6] <= 0.0: flights.erase(serial)
	var draws: Dictionary = native_source_context.get("armalion_draws", {})
	var stepping := {}
	for id: int in draws.keys():
		var actor := registry.get_actor(id)
		var draw: Array = draws[id]
		if actor == null or actor.hp <= 0 or _armalion_melee_weapon(actor).x != draw[1]:
			_forget_armalion_draw(id)
			continue
		stepping[id] = true
		if id != player_id: actor.native_motion.advance(elapsed)
		var clock := actor.native_motion.descriptor(draw[2])
		var rate := _armalion_bow_rate(id == player_id, draw[2])
		draw[3] += elapsed * 1000.0
		var lead := 50.0 if id == player_id else 100.0
		if not draw[4] and draw[3] + 0.000001 >= float(clock["contact_ms"]) / (rate if draw[2] == 140 else 1.0) - lead:
			draw[4] = true
			var target := registry.get_actor(draw[0])
			if target != null and target.hp > 0 and armalion_arrow_anchor.is_valid():
				var start: Vector3 = armalion_arrow_anchor.call(actor, "Bip01 R Hand")
				var aim: Vector3 = armalion_arrow_anchor.call(target, "Bip01 Spine2")
				var delta := aim - start
				if delta.is_finite() and not delta.is_zero_approx():
					var serial := int(native_source_context.get("armalion_arrow_serial", 0)) + 1
					native_source_context["armalion_arrow_serial"] = serial
					flights[serial] = [id, target.id, _roll_armalion_power(actor, draw[1]),
						actor.native_runtime["level"], start, delta.normalized(), ArmalionArrow.LIFE,
						actor.support_layer, actor.support_ref, false]
		if draw[3] + 0.000001 >= float(clock["duration_ms"]) / rate - lead:
			_forget_armalion_draw(id)
			actor.native_motion.begin_armalion_pose(0, 1.0)
	if flights.is_empty(): native_source_context.erase("armalion_flights")
	else: native_source_context["armalion_flights"] = flights
	return stepping


## The original scan only wakes a creature rendered in the previous 1000 ms.
func observe_armalion_npc(id: int) -> void:
	if _armalion_placed_script != null:
		_armalion_npc_seen[id] = _armalion_npc_clock


func _armalion_npc_target(attacker: ActorState) -> ActorState:
	var cell := Movement.native_cell(attacker.native_movement.world_position)
	var enemies: Array[ActorState] = []
	var friends := _september_actor_faction(attacker).y
	for id: int in registry.ids():
		var target := registry.get_actor(id)
		if target == attacker or target.hp <= 0 or target.support_ref != attacker.support_ref: continue
		var diff := (Movement.native_cell(target.native_movement.world_position) - cell).abs()
		if diff.x > 7 or diff.y > 7: continue
		var membership := _september_actor_faction(target).x
		if membership != 0 and (membership & friends) == 0: enemies.append(target)
	enemies.sort_custom(func(a: ActorState, b: ActorState) -> bool:
		var ca: Vector2i = a.native_runtime["occupancy_cell"]
		var cb: Vector2i = b.native_runtime["occupancy_cell"]
		if ca.x != cb.x: return ca.x < cb.x
		if ca.y != cb.y: return ca.y < cb.y
		return a.native_runtime["cell_entry_order"] > b.native_runtime["cell_entry_order"])
	var closest: ActorState
	var best := INF
	for i in mini(5, enemies.size()):
		var target := enemies[i]
		var delta := Vector2(target.native_movement.world_position - attacker.native_movement.world_position)
		var d := Vector2((delta.x - delta.y) * ArmalionCurve.LATTICE_X,
			(delta.x + delta.y) * ArmalionCurve.LATTICE_Y).length_squared()
		if d < best:
			best = d
			closest = target
	return closest


func _tick_armalion_npc_melee(hero: ActorState, elapsed: float, ranged: Dictionary) -> void:
	var pursuits: Dictionary = native_source_context.get("armalion_pursuits", {})
	var guards: Dictionary = native_source_context.get("armalion_npc_guard", {})
	var retreats: Dictionary = native_source_context.get("armalion_retreats", {})
	if _armalion_npc_seen.is_empty() and not native_source_context.has("armalion_npc_melee") \
			and pursuits.is_empty() and guards.is_empty() and retreats.is_empty():
		return
	_armalion_npc_clock += elapsed * 1000.0
	var pending: Dictionary = native_source_context.get("armalion_npc_melee", {})
	var stepping := pending.keys()
	for id: int in retreats.keys():
		stepping.append(id)
		var runner := registry.get_actor(id)
		if runner == null or runner.hp <= 0 or not _armalion_pursuit.tick_retreat(self, runner, retreats[id], elapsed):
			retreats.erase(id)
			if runner != null and runner.hp > 0: runner.native_motion.begin_armalion_pose(0, 1.0)
	if retreats.is_empty(): native_source_context.erase("armalion_retreats")
	for id: int in guards.keys():
		stepping.append(id)
		var defender := registry.get_actor(id)
		if defender == null or defender.hp <= 0:
			guards.erase(id)
			continue
		defender.native_motion.advance(elapsed)
		if _armalion_defense_expired(defender, true):
			guards.erase(id)
			defender.native_motion.begin_armalion_pose(0, 1.0)
	if guards.is_empty(): native_source_context.erase("armalion_npc_guard")
	for id: int in stepping:
		if not pending.has(id): continue
		var npc := registry.get_actor(id)
		var action: Array = pending[id]
		if npc == null or npc.hp <= 0:
			pending.erase(id)
			continue
		npc.native_motion.advance(elapsed)
		var clock := npc.native_motion.descriptor(action[2])
		action[3] += elapsed * 1000.0
		if not action[4] and action[3] + 0.000001 >= float(clock["contact_ms"]) - 50.0:
			action[4] = true
			var target := registry.get_actor(action[0])
			if target != null and target.hp > 0 and npc.support_ref == target.support_ref \
					and _armalion_close_for_talk(npc, target, 1.5) and _armalion_melee_weapon(npc).x == action[1]:
				_resolve_armalion_melee(npc, target, action[1])
				if target.hp == 0 and target.native_runtime.get("armalion_on_death", 0) == 0:
					target.flags &= ~ActorState.FLAG_ALIVE
					armalion_actors_changed.emit()
				_tick_armalion_callbacks(hero, 0.0)
		if action[3] + 0.000001 >= float(clock["duration_ms"]) - 50.0:
			pending.erase(id)
			npc.native_motion.begin_armalion_pose(0, 1.0)
	for id: int in pursuits.keys():
		stepping.append(id)
		var npc := registry.get_actor(id)
		if npc == null or npc.hp <= 0:
			pursuits.erase(id)
			continue
		var chase: Array = pursuits[id]
		var target := registry.get_actor(chase[0])
		npc.native_motion.advance(elapsed)
		var result := _armalion_pursuit.tick(self, npc, target, chase, elapsed)
		if result == ArmalionPursuit.Result.MOVING: continue
		pursuits.erase(id)
		if result == ArmalionPursuit.Result.CONTACT:
			var weapon := _armalion_melee_weapon(npc)
			var pose := _armalion_source.september_melee_motion(weapon.x, weapon.y != 0, -1)
			if pose >= 0 and _begin_armalion_npc_melee(npc, target, weapon.x, pose, pending): continue
		npc.native_motion.begin_armalion_pose(0, 1.0)
		_armalion_npc_scan_due[id] = _armalion_npc_clock + 4000.0
	if pursuits.is_empty(): native_source_context.erase("armalion_pursuits")
	for id: int in _armalion_npc_seen:
		if id in stepping or ranged.has(id): continue
		var npc := registry.get_actor(id)
		if npc == null or npc.hp <= 0 or id == player_id: continue
		if npc.native_motion != null: npc.native_motion.advance(elapsed)
		if _armalion_npc_clock - _armalion_npc_seen[id] >= 1000.0 \
				or _armalion_npc_clock < float(_armalion_npc_scan_due.get(id, 0.0)):
			continue
		if _armalion_source.september_innate_power(npc.native_type, npc.native_runtime["level"]) < 0: continue
		var weapon := _armalion_melee_weapon(npc)
		var bow := _armalion_source.september_ranged_motion(weapon.x)
		var pose := _armalion_source.september_melee_motion(weapon.x, weapon.y != 0, -1) if bow < 0 else bow
		if pose < 0: continue
		var target := _armalion_npc_target(npc)
		if target == null:
			_armalion_npc_scan_due[id] = _armalion_npc_clock + 4000.0
			continue
		if npc.native_motion == null:
			npc.native_motion = ArmalionMotion.from_armalion_character(_armalion_source.models, npc.native_runtime["model"]["entry"], 0, true)
		if npc.native_motion == null: continue
		if bow >= 0:
			if not _begin_armalion_draw(npc, target, weapon.x, bow):
				_armalion_npc_scan_due[id] = _armalion_npc_clock + 4000.0
			continue
		if not _armalion_close_for_talk(npc, target, 1.5):
			if not _armalion_pursuit.begin(self, npc, target):
				_armalion_npc_scan_due[id] = _armalion_npc_clock + 4000.0
			continue
		_begin_armalion_npc_melee(npc, target, weapon.x, pose, pending)
	if pending.is_empty(): native_source_context.erase("armalion_npc_melee")
	else: native_source_context["armalion_npc_melee"] = pending


func _begin_armalion_npc_melee(npc: ActorState, target: ActorState, weapon: int, pose: int, pending: Dictionary) -> bool:
	# 42F360: the low-life CRT draw precedes the reciprocal guard draw.
	if npc.hp <= 300 and npc.native_type not in [13, 14]:
		var retreat_seed := _armalion_next_crt()
		native_source_context["armalion_facing_rng_state"] = retreat_seed
		if (((retreat_seed >> 16) & 0x7fff) * 5) < 32767:
			return _armalion_pursuit.begin_retreat(self, npc, target)
	if _armalion_npc_guard(npc, target, pending): return true
	var seed := _armalion_next_crt() if pose == 0 else -1
	if seed >= 0: pose = _armalion_source.september_melee_motion(weapon, false, ((seed >> 16) & 0x7fff) % 101)
	if not npc.native_motion.begin_armalion_combat_pose(pose, 1.0): return false
	if seed >= 0: native_source_context["armalion_facing_rng_state"] = seed
	_face_armalion_target(npc, target)
	pending[npc.id] = [target.id, weapon, pose, 0.0, false]
	return true


func _armalion_npc_guard(npc: ActorState, target: ActorState, pending: Dictionary) -> bool:
	var attack: Array = (native_source_context.get("armalion_melee", []) if target.id == player_id \
		else pending.get(target.id, []))
	if attack.is_empty() or attack[0] != npc.id or attack[4]: return false
	var seed := _armalion_next_crt()
	native_source_context["armalion_facing_rng_state"] = seed
	if (((seed >> 16) & 0x7fff) * 4) >= 32767: return false
	var wielded := _armalion_melee_weapon(npc)
	var pose := _armalion_source.september_defense_motion(wielded.x, wielded.y != 0)
	if not npc.native_motion.begin_armalion_combat_pose(pose, 1.0): return false
	_face_armalion_target(npc, target)
	var guards: Dictionary = native_source_context.get_or_add("armalion_npc_guard", {})
	guards[npc.id] = [target.id, wielded.x, pose]
	return true


## September 473B71 sends the picked actor as event9; 42E750 approaches
## until the event9 radius is satisfied, then addresses that actor's script.
func request_armalion_talk(id: int) -> bool:
	var hero := _armalion_hero()
	if hero == null or _armalion_placed_script == null or _armalion_actions_locked():
		return false
	var target := _armalion_talk_actor(hero, id)
	if target == null: return false
	if _armalion_close_for_talk(hero, target):
		return _armalion_talk(hero, target)
	return _request_armalion_move(target.native_movement.world_position, 1, target.id)


func _armalion_talk_actor(hero: ActorState, id: int) -> ActorState:
	var actor := registry.get_actor(id)
	if actor == null or actor == hero or actor.hp <= 0 or actor.support_ref != hero.support_ref \
			or actor.native_runtime.get("armalion_build") != "2001-09-20" \
			or actor.native_runtime.get("dialogue", 0) <= 0:
		return null
	return actor


## 42A420: a distinct live target is hostile only if its membership is nonzero
## and absent from the selected actor's friendship byte.
func armalion_hostile_target(id: int) -> bool:
	var hero := _armalion_hero()
	if hero == null or _armalion_source.build != "2001-09-20": return false
	var target := registry.get_actor(id)
	if target == null or target == hero or target.hp <= 0 \
			or target.native_runtime.get("armalion_build") != _armalion_source.build:
		return false
	var membership := _september_actor_faction(target).x
	return membership != 0 and (membership & _september_actor_faction(hero).y) == 0


static func _september_actor_faction(actor: ActorState) -> Vector2i:
	# 427E70 initializes the two bytes independently, then applies ACS modes.
	var type := actor.native_type
	var initial := Vector2i(32, 255)
	if type == 23 or type >= 1 and type <= 12:
		initial = Vector2i(1, 35)
	elif type >= 60 and type <= 89:
		initial = Vector2i(2, 255)
	elif type >= 13 and type <= 30:
		initial = Vector2i(16, 50)
	var faction := initial
	for change: Array in actor.native_runtime.get("alliance", []):
		var bits := int(change[1]) & 255
		match int(change[0]) & 255:
			0: faction = initial
			1: faction.y = bits
			2: faction.y |= bits
			3: faction.y &= ~bits
			4: faction.x = bits
	return faction


func _armalion_close_for_talk(hero: ActorState, target: ActorState, reach_scale := 1.0) -> bool:
	# 419CF0 case1: unscaled projected contact combines the two type radii.
	var delta := Vector2(target.native_movement.world_position - hero.native_movement.world_position)
	var projected := Vector2((delta.x - delta.y) * ArmalionCurve.LATTICE_X,
		(delta.x + delta.y) * ArmalionCurve.LATTICE_Y)
	var reach := (_armalion_talk_radius(hero.native_type) + _armalion_talk_radius(target.native_type)) * reach_scale
	return projected.length_squared() <= reach * reach


func _armalion_talk_radius(type: int) -> int:
	match type:
		17: return 40
		22: return 45
		61: return 200
		_: return 30


func _armalion_talk(hero: ActorState, target: ActorState) -> bool:
	var result := _armalion_placed_script.talk(target.native_runtime["dialogue"],
		native_source_context.get("armalion_quest_flags", {}), native_source_context["armalion_facing_rng_state"],
		_armalion_current_settings(hero))
	if not result.get("ok", false): return false
	_clear_armalion_weapon_actions()
	_armalion_route.clear()
	hero.native_target_id = 0
	hero.native_motion.begin_armalion_pose(0, 1.0)
	_face_armalion_target(hero, target)
	_publish_armalion_dialogue(result, target.id)
	return true


func choose_armalion_dialogue(answer: int) -> bool:
	var hero := _armalion_hero()
	var state: Dictionary = native_source_context.get("armalion_dialogue", {})
	if hero == null or state.is_empty() or _armalion_placed_script == null: return false
	var actor := _armalion_talk_actor(hero, state["actor"])
	if actor == null: return false
	var result := _armalion_placed_script.choose(actor.native_runtime["dialogue"],
		native_source_context.get("armalion_quest_flags", {}), state, answer, _armalion_current_settings(hero),
		registry, native_source_context["armalion_lookup"])
	if not result.get("ok", false):
		if state["choices"].has(answer): push_warning(result["error"])
		return false
	_publish_armalion_dialogue(result, actor.id)
	return true


func _publish_armalion_dialogue(result: Dictionary, actor: int) -> void:
	native_source_context["armalion_facing_rng_state"] = result["rng"]
	var state: Dictionary = result["dialogue"]
	var previous: bool = not native_source_context.get("armalion_dialogue", {}).is_empty()
	if state.is_empty():
		native_source_context.erase("armalion_dialogue")
	else:
		state["actor"] = actor
		native_source_context["armalion_dialogue"] = state
	_publish_armalion_cues(result)
	if previous or not state.is_empty(): armalion_dialogue_changed.emit(state)


## 43E030 / 42A369 ramp open-ground walk/run displacement with the pose.
func tick_armalion_move(elapsed: float) -> void:
	var hero := _armalion_hero()
	if hero == null or hero.native_motion == null or not is_finite(elapsed) or elapsed <= 0.0: return
	armalion_clock_seconds = ArmalionClock.advance(armalion_clock_seconds, elapsed)
	hero.native_motion.advance(elapsed)
	if _armalion_placed_script != null: _tick_armalion_callbacks(hero, elapsed)
	if _armalion_placed_script != null and not _armalion_actions_locked():
		var ranged := _tick_armalion_arrows(hero, elapsed)
		_tick_armalion_npc_melee(hero, elapsed, ranged)
		if hero.hp <= 0: return
	if native_source_context.has("armalion_defense"):
		if _armalion_defense_expired(hero):
			native_source_context.erase("armalion_defense")
			hero.native_motion.begin_armalion_pose(0, 1.0)
		return
	if native_source_context.has("armalion_melee"):
		_tick_armalion_melee(hero, elapsed)
		return
	if _armalion_route.is_empty(): return
	_armalion_blend_age = minf(0.25, _armalion_blend_age + elapsed)
	var next := advance_armalion_base_sample(_armalion_curve, _armalion_distance,
		elapsed, _armalion_current_speed(), _armalion_stop)
	if _armalion_route.is_empty(): return
	if hero.native_target_id != 0 and _armalion_placed_script != null:
		if armalion_hostile_target(hero.native_target_id):
			var victim := registry.get_actor(hero.native_target_id)
			if victim.support_ref == hero.support_ref and _armalion_close_for_talk(hero, victim, 1.5) \
					and _begin_armalion_melee(hero, victim, _armalion_melee_weapon(hero)):
				return
		else:
			var target := _armalion_talk_actor(hero, hero.native_target_id)
			if target == null or _armalion_close_for_talk(hero, target):
				hero.native_target_id = 0
				if target != null and _armalion_talk(hero, target): return
				_armalion_route.clear()
				hero.native_motion.begin_armalion_pose(0, 1.0)
				return
	if next > _armalion_distance:
		_armalion_distance = next
		if next < _armalion_stop: return
		_armalion_leg += 1
		if _armalion_leg < _armalion_route.size():
			_armalion_begin_leg(hero.native_movement.world_position, hero.native_target_id != 0)
			return
	_armalion_route.clear()
	if _armalion_placed_script != null: hero.native_target_id = 0
	hero.native_motion.begin_armalion_pose(0, 1.0)


func _armalion_current_speed() -> float:
	return lerpf(_armalion_entering_speed, _armalion_pace.x, _armalion_blend_age * 4.0)


func _armalion_begin_leg(origin: Vector2i, targeted: bool) -> void:
	_armalion_leg_origin = origin
	var final := _armalion_leg == _armalion_route.size() - 1
	var from := _armalion_curve.project_base(Vector2(origin))
	var target := _armalion_goal if final else Movement.cell_center(Vector2i(_armalion_route[_armalion_leg]))
	var direction := _armalion_curve.project_base(Vector2(target)) - from
	var angle := direction.angle()
	# shortcut: use the 44B62C aligned curve for each admitted flat leg;
	# switch to retained turn curves at the original moving-state handoff.
	_armalion_curve.bind(from, angle, angle, _armalion_pace.y)
	_armalion_distance = 0.0
	# 44A170 tests the final move-to against speed / turning radius.
	var reach := _armalion_pace.x / _armalion_pace.y if final and not targeted else 0.0
	_armalion_stop = Vector2(maxf(0.0, direction.length() - reach), 0).x


## Retain the previous curve distance when the sampled point does not commit.
func advance_armalion_base_sample(curve: ArmalionCurve, progress: float,
		elapsed: float, speed: float, stop_at: float) -> float:
	if curve == null or not is_finite(progress) or not is_finite(elapsed) \
			or not is_finite(speed) or not is_finite(stop_at) or progress < 0.0 \
			or elapsed <= 0.0 or speed <= 0.0 or stop_at <= progress:
		return progress
	var next := curve.advance_distance(progress, elapsed, speed, stop_at)
	return next if next > progress and commit_armalion_base_sample(curve, next) else progress


## 423A40 commits one admitted cell step after rechecking the live floor and occupants.
func commit_armalion_base_sample(curve: ArmalionCurve, distance: float) -> bool:
	var hero := _armalion_hero()
	if hero == null or curve == null or not is_finite(distance) or distance < 0.0:
		return false
	var pose := curve.sample(distance)
	var world := curve.unproject_base(Vector2(pose.x, pose.y))
	var before := hero.native_movement.world_position
	var delta := (world - Vector2(before)).abs()
	if not world.is_finite() or maxf(delta.x, delta.y) > Movement.CELL_TO_WORLD:
		return false
	var candidate := Vector2i(world)
	var cell := Movement.native_cell(candidate)
	var prior := Movement.native_cell(before)
	var threshold := _armalion_route.is_empty() or cell == Vector2i(_armalion_route[-1])
	var ground := _armalion_source.world_patch(cell, hero.support_layer)
	var next := _armalion_floor_step(hero, prior, cell, threshold, ground)
	if next.x < 0: return false
	var landing := _armalion_landing(next, cell)
	var portal: bool = next.w >= 0 and ground["surface"] == 64
	if portal:
		candidate = Movement.cell_center(landing)
	elif landing != cell:
		var scale := Movement.WORLD_TO_CELL
		var first := Vector2i(ceili(landing.x / scale), ceili(landing.y / scale))
		var last := Vector2i(ceili((landing.x + 1) / scale), ceili((landing.y + 1) / scale)) - Vector2i.ONE
		# Neighboring cells can round to different native integer widths.
		candidate = (candidate + Movement.cell_center(landing) - Movement.cell_center(cell)).clamp(first, last)
	if cell != prior:
		for id: int in registry.ids():
			if _armalion_blocking_cell(hero, id, next.x) == landing \
					or ((next.z >= 0 or portal) and _armalion_blocking_cell(hero, id, hero.support_ref) == cell):
				return false
	var direction := curve.unproject_base(Vector2(pose.z, pose.w)).normalized()
	if not direction.is_finite() or direction.is_zero_approx(): return false
	var previous_selector := _armalion_source.building_visibility(prior).x \
		if portal and hero.support_layer > 0 else -1
	_commit_armalion_occupancy(hero, prior, landing, candidate, direction, next, cell != prior)
	# 445C35 and the portal's event11/idle dispatch discard the previous route.
	if next.w >= 0:
		_armalion_route.clear()
		hero.native_motion.begin_armalion_pose(0, 1.0)
	if previous_selector != next.z and _armalion_triggers != null and _armalion_triggers.has_trigger(previous_selector):
		_armalion_triggers.replace_state(previous_selector, 1)
	if next.z >= 0:
		_armalion_triggers.replace_state(next.z, 1 << next.y)
	if cell != prior and _armalion_placed_script != null and ground.get("surface") == 65:
		var placed := _armalion_source.september_step_script(ground)
		if placed != 0:
			_publish_armalion_cues(_armalion_placed_script.enter(placed, ground["sector"],
				native_source_context.get("armalion_quest_flags", {}), _armalion_current_settings(hero),
				registry, native_source_context["armalion_lookup"]))
	return true


func _commit_armalion_pursuit_sample(actor: ActorState, curve: ArmalionCurve, distance: float, probe_only := false) -> bool:
	var pose := curve.sample(distance)
	var world := curve.unproject_base(Vector2(pose.x, pose.y))
	var before := actor.native_movement.world_position
	var change := (world - Vector2(before)).abs()
	if not world.is_finite() or maxf(change.x, change.y) > Movement.CELL_TO_WORLD: return false
	var candidate := Vector2i(world)
	var prior := Movement.native_cell(before)
	var cell := Movement.native_cell(candidate)
	if cell != prior:
		for id: int in registry.ids():
			if _armalion_blocking_cell(actor, id, actor.support_ref) == cell: return false
	var floor := _armalion_source.world_patch(cell, actor.support_layer)
	var step := _armalion_floor_step(actor, prior, cell, false, floor)
	if step.x != actor.support_ref or step.y != actor.support_layer or step.w >= 0: return false
	if probe_only: return true
	var facing := curve.unproject_base(Vector2(pose.z, pose.w)).normalized()
	if not facing.is_finite() or facing.is_zero_approx(): return false
	_commit_armalion_occupancy(actor, prior, cell, candidate, facing, step, cell != prior)
	return true


func _commit_armalion_occupancy(actor: ActorState, prior: Vector2i, landing: Vector2i,
		candidate: Vector2i, direction: Vector2, support: Vector4i, crossed: bool) -> void:
	if crossed:
		actor.native_movement.older_cell = prior
		actor.native_movement.previous_cell = landing
	actor.native_movement.world_position = candidate
	actor.native_movement.previous_direction = direction
	actor.cell = Movement.world_to_cell(candidate)
	actor.facing = direction
	actor.support_ref = support.x
	actor.support_layer = support.y
	_stamp_native_cell(actor)


func _armalion_current_settings(hero: ActorState) -> PackedByteArray:
	return hero.native_runtime.get("armalion_progression", hero.native_runtime["armalion_character_settings"])

func _armalion_actions_locked() -> bool:
	return not native_source_context.get("armalion_dialogue", {}).is_empty() \
		or native_source_context.get("armalion_scene", {}).get("locked", false)


func _tick_armalion_callbacks(hero: ActorState, elapsed: float) -> void:
	if native_source_context.has("armalion_timers"):
		var timers: Array = native_source_context["armalion_timers"]
		var remaining := timers.size()
		var index := 0
		while index < remaining:
			var entry: Array = timers[index]
			entry[1] = maxf(0.0, float(entry[1]) - elapsed)
			if entry[1] > 0.0000001:
				index += 1
				continue
			timers.remove_at(index)
			remaining -= 1
			_run_armalion_callback(hero, entry[0])
		if timers.is_empty(): native_source_context.erase("armalion_timers")
	if not native_source_context.has("armalion_death_watch"): return
	var watched: Array = native_source_context["armalion_death_watch"]
	var index := 0
	var changed := false
	while index < watched.size():
		var victim := registry.get_actor(watched[index])
		if victim == null or victim.native_death_consumed:
			watched.remove_at(index)
			continue
		if victim.hp > 0:
			index += 1
			continue
		# 429650/43639D run the owned function once on the actual dead actor.
		victim.native_death_consumed = true
		victim.flags &= ~ActorState.FLAG_ALIVE
		changed = true
		watched.remove_at(index)
		_run_armalion_callback(hero, victim.native_runtime["armalion_on_death"])
	if watched.is_empty(): native_source_context.erase("armalion_death_watch")
	if changed: armalion_actors_changed.emit()


func _run_armalion_callback(hero: ActorState, script_id: int) -> void:
	var result := _armalion_placed_script.callback(script_id, native_source_context.get("armalion_quest_flags", {}),
		_armalion_current_settings(hero), registry, native_source_context["armalion_lookup"])
	if result.get("ok", false):
		_publish_armalion_cues(result)
	else:
		push_warning(result["error"])


func _publish_armalion_cues(result: Dictionary) -> void:
	if result.has("quest_flags"): native_source_context["armalion_quest_flags"] = result["quest_flags"]
	if result.has("diary"): native_source_context.get_or_add("armalion_diary", []).append_array(result["diary"])
	if result.has("timers"): native_source_context.get_or_add("armalion_timers", []).append_array(result["timers"])
	if result.has("actor_changes"):
		var changes: Dictionary = result["actor_changes"]
		for id: int in changes:
			var actor := registry.get_actor(id)
			var update: Dictionary = changes[id]
			var morphed := update.has("type")
			if update.has("dialogue"): actor.native_runtime["dialogue"] = update["dialogue"]
			if morphed:
				actor.native_type = update["type"]
				actor.native_runtime["model"] = update["model"]
				actor.native_runtime["alliance"] = []
				if id != player_id:
					_forget_armalion_npc_action(id)
					actor.native_motion = null
			if update.has("alliance"): actor.native_runtime["alliance"].append_array(update["alliance"])
			if update.has("life"):
				actor.hp = update["life"]["hp"]
				actor.hp_max = update["life"]["hp_max"]
				actor.native_runtime["level"] = update["life"]["level"]
			if morphed:
				armalion_actor_morphed.emit(id)
	if result.has("scene"):
		var scene: Dictionary = native_source_context.get_or_add("armalion_scene", {})
		scene.merge(result["scene"], true)
		if scene.get("locked", false):
			_clear_armalion_weapon_actions()
			var hero := registry.get_actor(player_id)
			_armalion_route.clear()
			hero.native_target_id = 0
			hero.native_motion.begin_armalion_pose(0, 1.0)
		if scene.get("lock") == 1: scene.erase("center")
		armalion_scene_changed.emit(scene)
	if result.has("stats"):
		var hero := registry.get_actor(player_id)
		var stats: PackedByteArray = result["stats"]
		if int(stats[0x28]) > int(hero.native_runtime["level"]):
			hero.hp = stats.decode_u32(8)
			hero.hp_max = stats.decode_u32(12)
		hero.native_runtime["level"] = int(stats[0x28])
		hero.native_runtime["armalion_progression"] = stats
	if result.has("birth_plan"):
		var plan: Dictionary = result["birth_plan"]
		var spawned := _commit_armalion_births(_armalion_source, plan, native_source_context["armalion_facing_rng_state"])
		assert(spawned["ok"], "previously admitted actor effects must commit")
		armalion_actors_changed.emit()
		var seed: int = native_source_context["armalion_facing_rng_state"]
		for i in spawned["born"].size():
			if not plan["actors"][i].has("placement_effect"): continue
			armalion_placement_effect.emit(spawned["born"][i], seed)
			for _draw in ArmalionBootstrap.PLACEMENT_RANDOM_DRAWS: seed = (214013 * seed + 2531011) & 0xffffffff
		native_source_context["armalion_facing_rng_state"] = seed
	if result.has("music"):
		native_source_context["armalion_music_slot"] = result["music"]["slot"]
		armalion_music_requested.emit(result["music"]["stream"])
	for speech: AudioStreamMP3 in result.get("speech", []):
		armalion_speech_requested.emit(speech)
	for effect: AudioStreamMP3 in result.get("effects", []):
		armalion_effect_requested.emit(effect)
	for notice: String in result.get("notices", []):
		armalion_notice_requested.emit(notice)


func _armalion_hero() -> ActorState:
	if _armalion_source == null or registry == null: return null
	var hero := registry.get_actor(player_id)
	if hero == null or hero.hp <= 0 or not hero.native_movement.positioned \
			or hero.native_runtime.get("armalion_build") != _armalion_source.build:
		return null
	if (hero.support_layer == 0) != (hero.support_ref == 0):
		return null
	return hero


# Return support, layer, parent trigger and linear landing cell (-1 means unchanged).
func _armalion_floor_step(actor: ActorState, from: Vector2i, cell: Vector2i, threshold: bool, patch: Dictionary) -> Vector4i:
	const DENIED := Vector4i(-1, 0, -1, -1)
	var same := Vector4i(actor.support_ref, actor.support_layer, -1, -1)
	var open: bool = not patch.is_empty() and patch.get("support_ref", 0) == actor.support_ref \
		and _armalion_source.armalion_base_floor_open(patch, _armalion_triggers)
	if open and cell != from and patch["surface"] == 64:
		var link := _armalion_source.december_portal_link(patch, _armalion_triggers)
		if link.z < 0: return same
		var landing := Vector2i(link.x, link.y)
		var floor := _armalion_source.world_patch(landing, link.z)
		if not _armalion_source.armalion_base_floor_open(floor, _armalion_triggers): return DENIED
		var trigger := _armalion_source.building_visibility(landing).x if link.z > 0 else -1
		if link.z > 0 and not _armalion_triggers.has_trigger(trigger): return DENIED
		return Vector4i(floor.get("support_ref", 0), link.z, trigger, landing.y * 6400 + landing.x)
	if open and cell != from and patch.has("stair_delta"):
		# 44E09F / 4628ED: surfaces 66/67 change one storey, 68/69 change two.
		var stair: int = patch["surface"] - 66
		var layer := maxi(0, actor.support_layer + (stair / 2 + 1) * (1 if (stair & 1) == 0 else -1))
		var landing := cell if layer == 0 else cell + (patch["stair_delta"] as Vector2i)
		var trigger := _armalion_source.building_visibility(cell).x
		var floor := _armalion_source.world_patch(landing, layer)
		if not _armalion_triggers.has_trigger(trigger) \
				or _armalion_source.building_visibility(landing).x != trigger \
				or not _armalion_source.armalion_base_floor_open(floor, _armalion_triggers):
			return DENIED
		return Vector4i(floor.get("support_ref", 0), layer, trigger, landing.y * 6400 + landing.x)
	if actor.support_layer == 0:
		if open: return same
		if not _armalion_source.armalion_door_floor_open(patch, _armalion_triggers): return DENIED
		if patch["surface"] == 29: return same
		# 44DA65 / 46229A: the admitted exterior threshold selects the first child.
		if not threshold or cell == from: return DENIED
		var inside := _armalion_source.world_patch(cell, 1)
		var trigger := _armalion_source.building_visibility(cell).x
		if not _armalion_triggers.has_trigger(trigger) \
				or not _armalion_source.armalion_door_floor_open(inside, _armalion_triggers):
			return DENIED
		return Vector4i(inside["support_ref"], 1, trigger, -1)
	if not open: return DENIED
	# 44DB7E / 4623BB: the outside apron clears an attached support.
	if cell != from and patch["surface"] == 29:
		var exterior := _armalion_source.world_patch(cell)
		var trigger := _armalion_source.building_visibility(cell).x
		if exterior.get("surface") == 29 and _armalion_triggers.has_trigger(trigger):
			return Vector4i(0, 0, trigger, -1) if threshold \
				and _armalion_source.armalion_door_floor_open(exterior, _armalion_triggers) else DENIED
	return same


func _armalion_landing(step: Vector4i, cell: Vector2i) -> Vector2i:
	return cell if step.w < 0 else Vector2i(step.w % 6400, step.w / 6400)


func _armalion_blocking_cell(hero: ActorState, id: int, support_ref: int) -> Variant:
	if id == hero.id or id == hero.native_target_id: return null
	var actor := registry.get_actor(id)
	if actor.hp <= 0 or actor.support_ref != support_ref \
			or actor.native_runtime.get("armalion_build") != _armalion_source.build:
		return null
	# December 41D180 exempts these creature types, including its mounts.
	if _armalion_source.build == "2001-12-11" and (actor.native_type in [524, 530, 544] \
			or (actor.native_type >= 550 and actor.native_type <= 558)):
		return null
	return actor.native_runtime.get("occupancy_cell")


func _armalion_fresh_owners() -> bool:
	return registry != null and items != null and registry.count() == 0 and items.count() == 0 \
		and player_id == ActorRegistry.INVALID_ID and _content_identity.is_empty() and install.is_empty() \
		and not native_source_context.has("armalion_build")


## 493000/493360 runs the native view window independently of drawn ground.
## Retained sectors do not dispatch again while their native marker is set.
func update_armalion_december_sector_window(center: Vector2i) -> Dictionary:
	var born := PackedInt64Array()
	var retired := PackedInt64Array()
	var errors := PackedStringArray()
	var next := _armalion_source.december_sector_neighborhood(center) if _armalion_source != null else []
	if next.is_empty():
		errors.append("December view sector is not in the original world")
		return {"born": born, "retired": retired, "errors": errors}
	var previous: Array = native_source_context.get("armalion_sector_window", [])
	var active: Dictionary = native_source_context.get_or_add("armalion_sector_hooks", {})
	if previous == next:
		return {"born": born, "retired": retired, "errors": errors}
	for index in next.size():
		var arriving: Vector2i = next[index]
		if arriving != ArmalionSource.MISSING_SECTOR and not active.has(arriving):
			_armalion_window_hook(arriving, true, active, born, retired, errors)
		if index >= previous.size(): continue
		var departing: Vector2i = previous[index]
		if active.has(departing) and not next.has(departing):
			_armalion_window_hook(departing, false, active, born, retired, errors)
	native_source_context["armalion_sector_window"] = next
	return {"born": born, "retired": retired, "errors": errors}


func _armalion_window_hook(sector: Vector2i, entering: bool, active: Dictionary,
		born: PackedInt64Array, retired: PackedInt64Array, errors: PackedStringArray) -> void:
	var result := run_armalion_sector_hook(_armalion_source, sector, entering)
	if not result["ok"]:
		errors.append("%s: %s" % [sector, result["error"]])
		return
	if entering: active[sector] = true
	else: active.erase(sector)
	born.append_array(result["born"])
	retired.append_array(result["retired"])


## Source-dialect entry on an owned prototype registry. Gold sessions never
## interpret Armalion lookups, even when a positive ID happens to match.
func run_armalion_sector_hook(source: ArmalionSource, coordinates: Vector2i, entering := true) -> Dictionary:
	var bound: String = native_source_context.get("armalion_build", "")
	if registry == null or not _content_identity.is_empty() or not install.is_empty() \
			or (bound.is_empty() and registry.count() != 0) \
			or (not bound.is_empty() and bound != source.build):
		return {"ok": false, "error": "Armalion sector has no matching world owner"}
	var plan := ArmalionBootstrap.prepare_sector(source, coordinates,
		native_source_context.get("armalion_lookup", {}), registry, entering,
		native_source_context.get("armalion_quest_flags", {}))
	if not plan["ok"]:
		return plan
	for birth: Dictionary in plan["actors"]:
		if not birth["birth_facing"].has("degrees") or (items == null and not birth["equipment"].is_empty()):
			return {"ok": false, "error": "Armalion birth lacks its original facing or shared worn-item owner"}
	if plan["retired"].has(player_id):
		return {"ok": false, "error": "an Armalion sector script may not retire the selected player"}
	return _commit_armalion_births(source, plan, -1)


func _commit_armalion_births(source: ArmalionSource, plan: Dictionary, crt_state: int) -> Dictionary:
	var births: Array[Dictionary] = plan["actors"]
	var retired: PackedInt64Array = plan["retired"]
	if births.size() > ActorRegistry.MAX_ACTORS - registry.count() + retired.size():
		return {"ok": false, "error": "Armalion births exceed the shared actor capacity"}
	if not retired.is_empty():
		if items != null:
			for item: ItemInstances.Instance in items.all_instances():
				if retired.has(item.owner_id): items.despawn(item.instance_id)
		for id: int in retired: registry.despawn(id)
	var born := PackedInt64Array()
	for birth: Dictionary in births:
		var life: Dictionary = birth["life"]
		var world: Vector2i = birth["position"]
		var id := registry.spawn(birth["type"], Movement.world_to_cell(world), life["hp"], life["hp_max"])
		var actor := registry.get_actor(id)
		actor.native_type = birth["type"]
		var support: Dictionary = birth["support"]
		actor.support_ref = support["ref"]
		actor.support_layer = support["layer"]
		var facing: Dictionary = birth["birth_facing"]
		var initial_angle: float
		if facing.has("random_max_degrees"):
			crt_state = (214013 * crt_state + 2531011) & 0xffffffff
			initial_angle = float((crt_state >> 16) & 0x7fff) * float(facing["random_max_degrees"]) / 32767.0
		else:
			initial_angle = facing["degrees"]
		var angle := float(birth.get("facing_degrees", initial_angle))
		actor.facing = Movement.heading_from_degrees(angle)
		actor.native_movement.bind_native_position(world, actor.facing)
		actor.native_runtime = {"armalion_build": source.build, "level": life["level"],
			"model": birth["model"], "dialogue": birth.get("dialogue", 0),
			"behaviour_event6": birth.get("behaviour_event6", []), "alliance": birth.get("alliance", [])}
		if birth.has("on_death"):
			actor.native_runtime["armalion_on_death"] = birth["on_death"]
			native_source_context.get_or_add("armalion_death_watch", []).append(id)
		if birth.has("character_settings"):
			actor.native_runtime["armalion_character_settings"] = birth["character_settings"]
		var equipment: Dictionary = birth["equipment"]
		for slot: int in equipment:
			var equipped := items.spawn_equipped_definition(equipment[slot]["type"], actor.id, slot)
			assert(equipped != 0, "Armalion authored equipment lost its admitted owner/slot")
		for definition: int in birth.get("inventory", PackedInt32Array()):
			var bagged := items.spawn_inventory_definition(definition, actor.id)
			assert(bagged != 0, "Armalion authored inventory lost its admitted owner")
		_stamp_native_cell(actor, true)
		born.append(id)
	native_source_context["armalion_build"] = source.build
	native_source_context["armalion_lookup"] = plan["lookup"]
	if crt_state >= 0:
		native_source_context["armalion_facing_rng_state"] = crt_state
	return {"ok": true, "born": born, "retired": retired}


## Derives the new-game state at `spawn_cell`. `walk` may be null in
## renderless construction; the hero's own admission is not re-checked here
## because the composition root already resolved the cell against it --
## re-checking with a second Walkable would make the state depend on which
## caller remembered to bind one.
static func new_game(install_path: String, spawn_cell: Vector2,
		hero_path: String = "", template: String = "", difficulty: int = 0,
		selected_campaign: String = "") -> GameSession:
	var candidate: GameSession = _new_game_candidate(install_path, spawn_cell, hero_path, template, difficulty, selected_campaign)
	if candidate.error.is_empty() and (selected_campaign == "underworld" or candidate.start_class == "type_npc_daemonin"):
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
	s._mount_source_levels()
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
	s.error = InventoryGrid.arrange(s.items, s.player_id, s._native_items, s._native_weapons)
	if not s.error.is_empty():
		return s
	s.error = s.refresh_hero_movement()
	s.player_cell = actor.cell
	s._stamp_native_cell(actor, true)
	return s

func _initialize_default_wear(type: int) -> String:
	var native_reference := registry.get_actor(player_id).native_reference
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
			reason = items.transfer(id, ItemInstances.Location.EQUIPPED, player_id, native_reference, key.y)
		if reason != "":
			return reason
	return ""

## Builds the campaign's level bands once; needs start_class, so it is not part
## of _open_native_readers (which runs before the hero names the class).
func _mount_source_levels() -> void:
	if _source_levels == null:
		_source_levels = Sacred.SpawnLevels.new(install.path_join("bin/addon" if campaign == "underworld" else "bin").path_join(start_class))

func _open_native_readers() -> void:
	if _native_items != null:
		return
	var pak_dir := install.path_join("pak")
	_native_items = Sacred.Items.shared(pak_dir.path_join("items.pak"))
	_native_creatures = Sacred.Creatures.new(pak_dir)
	_native_items.bind_creatures(_native_creatures)
	_native_balance = Sacred.Balance.new(install)
	_native_weapons = Sacred.Weapons.new(pak_dir.path_join("weapon.pak"))
	_art_data = CombatArts.new(install)
	_native_wpmod = Sacred.Wpmod.new(install)
	_motion_models = Sacred.Models.shared(pak_dir.path_join("models.pak"))
	_hand_mode = HandMode.new(_native_weapons)
	_native_sectors = Sacred.Sectors.new(install)
	_native_factions = Sacred.Factions.new(install)
	_native_sets = Sacred.Sets.new(install)
	_native_armour = Sacred.Armour.new(install, _native_items)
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


var _apparition_duration := 0.0


func apparition_duration() -> float:
	if _apparition_duration > 0.0: return _apparition_duration
	var models := native_models()
	if _native_items.native_definition_kind(917) != 12: return 0.0
	var entry := models.index_of(QuestCast.APPARITION_MODEL)
	if entry < 0: return 0.0
	var motion := models.native_motion_entry(entry, 154)
	if motion < 0: return 0.0
	var textures := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	var texture := Sacred.TextureFormat.find_model_texture(textures, QuestCast.APPARITION_SKIN)
	if texture < 0 or Sacred.TextureFormat.decode_texture(textures, texture, false) == null: return 0.0
	# 848AB00: scale selector2 = 0.5; the control lasts twice the clip.
	_apparition_duration = models.clip_length(motion) * 2.0
	return _apparition_duration


func apparition_age(row: Dictionary, clock_ms: int) -> float:
	return float((clock_ms - int(row["clock_ms"])) & 0xffffffff) * 0.001


func stargate_assets_available() -> bool:
	if _stargate_assets_checked: return true
	if native_items().native_definition_kind(NativeStargate.TYPE) != 12: return false
	_stargate_images = NativeStargate.mount(Sacred.Pak.new(install.path_join("pak/texture.pak")))
	_stargate_assets_checked = not _stargate_images.is_empty()
	return _stargate_assets_checked


func create_stargate(reference: int) -> bool:
	if native_source_context.has(NativeStargate.KEY) or reference != native_next_reference: return false
	_stargate_rng.randomize()
	native_source_context[NativeStargate.KEY] = NativeStargate.create(_allocate_native_reference(), _stargate_rng)
	return true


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
	if actor.is_attached_rider():
		return "mounted equipment or level changes require dismount"
	_open_native_readers()
	var profile := _derive_hero_profile(items, player_id, actor.native_type, actor.native_flags,
		hero_base_attributes, hero_attribute_points, hero_skills, hero_level)
	if profile.has("error"):
		return str(profile["error"])
	# An in-flight legacy action keeps its retained control: the routine hero
	# refresh must not swap the live motion/queue or profile under it. The
	# retirement boundary re-derives once the action is quiescent.
	if actor.native_melee.active() and actor.native_motion != null \
			and int(profile["hand_mode"]) != actor.native_motion.weapon_mode:
		return ""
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
	var mirror := ActorStats.is_daemon_mirror(type,actor.native_runtime)
	if not _native_creatures.has(type) and not mirror:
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
	var speeds := Vector2i(100,200) if mirror else _native_creatures.speed(type) # 82449F8 no-CIF ordinary branch.
	var reason := actor.native_movement.configure(speeds.x, speeds.y,
		percentage, 1.0, game_speed, preference)
	if reason != "":
		return reason
	var movement := actor.native_movement
	# Refreshing the speed or equipment profile does not retire an action.
	reason = movement.configure_steering(_native_creatures.flags_of(type), false, 0,
		movement.state252, movement.substate254)
	if reason != "" or not actor.native_movement.ready():
		return reason if reason != "" else "native actor turning context is unavailable"
	actor.native_type = type
	actor.native_motion = motion
	if not actor.native_movement.positioned and not actor.native_corpse.spatial_retired:
		actor.native_movement.bind_position(actor.cell, actor.facing)
		actor.cell = Movement.world_to_cell(actor.native_movement.world_position)
	return ""

func set_hero_rate_mode(mode: int) -> String:
	if mode not in [1, 2] or registry.get_actor(player_id) == null:
		return "invalid player movement mode"
	var actor := local_move_actor()
	if actor == null:
		return "" # An uncommitted pair cannot receive a gait change.
	mode = actor.native_motion.resolve_mode(mode) if actor.native_motion != null else mode
	if actor.native_movement.mode == mode:
		return ""
	var movement := actor.native_movement
	return movement.configure(movement.walk_speed, movement.run_speed,
		movement.percentage, movement.actor_multiplier, movement.game_speed, mode)


## Commands enter here -- the one path. v1 carries movement, item
## pickup/drop. Combat/art commands arrive with B1/B2 through the same door.
func _cancel_loot_approach() -> void:
	_mount_approach_id = ActorRegistry.INVALID_ID
	_collect_mode = -1
	_collect_reaching = false
	_collect_tried.clear()
	pending_pickup_id = NO_PICKUP
	pickup_motion = null
	native_pending_currency_ref = 0
	pending_container = {}

## Local input follows a committed riding pair, never a one-sided actor link.
func local_move_actor() -> ActorState:
	var rider := registry.get_actor(player_id)
	if rider == null or not rider.is_attached_rider():
		return rider
	var reference := int(rider.native_runtime.get("linked_ref", 0))
	if reference <= 16 or rider.native_reference < 1 or rider.native_reference > 16:
		return null
	var horse := registry.get_actor(sim.focus_actor_id)
	if not _native_alive(rider) or not _native_alive(horse) or horse.native_reference != reference \
			or _native_creatures.class_of(horse.native_type) != 4 \
			or (int(horse.native_runtime.get("flags512", 0)) & 8) == 0 \
			or int(horse.native_runtime.get("linked_ref", 0)) != rider.native_reference \
			or not horse.native_movement.is_horse or horse.native_movement.linked_ref != rider.native_reference \
			or not horse.native_movement.positioned or not horse.native_movement.ready():
		return null
	return horse


func is_mount_target(actor: ActorState) -> bool:
	return _native_alive(actor) and actor.native_runtime.get("origin") == "authored" \
		and actor.native_reference > 16 and _ambient_class_of(actor.native_type) == 4


func request_mount_interaction(horse_id: int) -> Dictionary:
	var horse := registry.get_actor(horse_id)
	if not is_mount_target(horse):
		return {"ok": false, "error": "That creature is not an authored mount."}
	var rider := registry.get_actor(player_id)
	if rider != null and rider.is_attached_rider():
		var reason := dismount_on_ground() if local_move_actor() == horse else "Dismount before choosing another horse."
		return {"ok": reason.is_empty(), "error": reason}
	var approach := prepare_mount_approach(horse_id)
	if approach.has("error"):
		return {"ok": false, "error": approach["error"]}
	if approach["within_reach"]:
		var reason := mount_on_ground(horse_id)
		return {"ok": reason.is_empty(), "error": reason}
	if sim.path_window == null:
		return {"ok": false, "error": "Mount approach requires the local path owner."}
	var raw: Vector2i = approach["position"]
	move_command(Movement.native_cell(raw), raw)
	_mount_approach_id = horse_id
	return {"ok": true, "queued": true}


func _complete_mount_approach() -> void:
	if _mount_approach_id == ActorRegistry.INVALID_ID:
		return
	var approach := prepare_mount_approach(_mount_approach_id)
	if approach.get("within_reach", false):
		var horse_id := _mount_approach_id
		_mount_approach_id = ActorRegistry.INVALID_ID
		var reason := mount_on_ground(horse_id)
		if not reason.is_empty():
			mount_refused.emit(reason)
	elif approach.has("error") or (sim.pending_goal == PathWindow.NO_GOAL and not sim.path_window.has_goal()):
		_stop_talk_movement()
		mount_refused.emit(str(approach.get("error", "The horse's mount point is out of reach.")))


## Read-only 81846D0 case-4 admission for a named-anchor local rider.
func prepare_mount_approach(horse_id: int) -> Dictionary:
	var rider := registry.get_actor(player_id)
	var horse := registry.get_actor(horse_id)
	if not _native_alive(rider) or not _native_alive(horse) or rider == horse \
			or rider.native_reference < 1 or rider.native_reference > 16 or horse.native_reference <= 16 \
			or not rider.native_movement.positioned or not horse.native_movement.positioned \
			or (int(rider.native_runtime.get("flags512", 0)) & 0x14) != 0 \
			or (int(horse.native_runtime.get("flags512", 0)) & 0x18) != 0 \
			or int(horse.native_runtime.get("linked_ref", 0)) != 0:
		return {"error": "mount approach requires two live unoccupied actors"}
	if _ambient_class_of(horse.native_type) != 4 or horse.native_runtime.get("origin") != "authored" \
			or not horse.native_runtime.get("creation_tags") is Array:
		return {"error": "mount approach requires an authored class-4 horse"}
	if rider.support_ref != horse.support_ref or rider.support_layer != horse.support_layer:
		return {"error": "mount approach requires shared support"}
	var baseline := ActorStats.authored_horse_movement(_native_balance, horse.native_runtime["creation_tags"])
	if baseline.has("error"):
		return baseline
	if rider.native_type not in [1, 5, 6, 7, 309, 691, 693, 697] or not native_pose_anchor.is_valid():
		return {"error": "mount approach needs its qualified rider and live pose"}
	var anchor: Vector3 = native_pose_anchor.call(horse, "start_bone")
	var raw := PlayerView.NativeActorShadow.anchored_dismount_position(
		anchor, horse.native_movement.world_position, false)
	if not raw.is_finite():
		return {"error": "mount horse has no sampled start_bone"}
	var position := Vector2i(raw)
	return {"position": position, "horse_profile": baseline["profile"], "movement": baseline["movement"],
		"within_reach": HandMode.raw_distance(rider.native_movement.world_position, position) <= 24}


## Build both fixed-tick controls before writing either actor's slot18.
func prepare_mount_controls(horse_id: int) -> Dictionary:
	var approach := prepare_mount_approach(horse_id)
	if not approach.get("within_reach", false):
		return approach if approach.has("error") else {"error": "rider has not reached the mount anchor"}
	var rider := registry.get_actor(player_id)
	var horse := registry.get_actor(horse_id)
	var body := _motion_models.index_of(_native_items.name_of(horse.native_type))
	var game_speed := _native_balance.f32(1792)
	var motion := ActorMotion.new()
	var problem := motion.configure(_motion_models, body, 0, rider.native_movement.mode, game_speed, 1.0)
	if not problem.is_empty():
		return {"error": problem}
	var mode := motion.resolve_mode(rider.native_movement.mode)
	var movement := Movement.new()
	var speeds := _native_creatures.speed(horse.native_type)
	problem = movement.configure(speeds.x, speeds.y, int(approach["movement"]), 1.0, game_speed, mode)
	if not problem.is_empty():
		return {"error": problem}
	problem = movement.configure_steering(_native_creatures.flags_of(horse.native_type), true, rider.native_reference)
	if not problem.is_empty() or not movement.ready():
		return {"error": "horse requires its native turn context"}
	movement.bind_native_position(horse.native_movement.world_position, horse.facing)
	if rider.native_motion == null:
		return {"error": "mount requires the rider's authored motion owner"}
	var riding := ActorMotion.new()
	problem = riding.configure(_motion_models, rider.native_motion.model_entry,
		rider.native_motion.weapon_mode, rider.native_movement.mode, game_speed, 1.0)
	if problem.is_empty():
		problem = riding.enter_riding_pose()
	if not problem.is_empty():
		return {"error": problem}
	return {"motion": motion, "movement": movement, "rider_motion": riding}


## Finish the base-ground mount approach for an unsaddled horse. Owned-saddle
## stat recalculation and replacing another horse are separate native branches.
func mount_on_ground(horse_id: int) -> String:
	var controls := prepare_mount_controls(horse_id)
	if controls.has("error"):
		return str(controls["error"])
	var rider := registry.get_actor(player_id)
	var horse := registry.get_actor(horse_id)
	if rider.support_ref != 0 or rider.support_layer != 0 \
			or rider.native_runtime.get("horse_relation1384", 0) not in [0, horse.native_reference] \
			or horse.native_runtime.get("horse_relation1384", 0) not in [0, rider.native_reference]:
		return "mount requires base support and no other horse ownership relation"
	for item: ItemInstances.Instance in items.all_instances():
		if item.owner_id == horse_id and item.location == ItemInstances.Location.EQUIPPED:
			return "mounted rider stats require the horse's equipped contributions"
	var prepared_profiles: Array[Dictionary] = []
	for body: ActorState in [rider, horse]:
		var worn := _native_equipment(body)
		if worn.has("error"):
			return str(worn["error"])
		var inputs := _profile_inputs(body, worn)
		inputs["flags"] = (body.native_flags | 0x82) if body == rider else ((body.native_flags & ~0x90000000) | 0x80)
		var level := hero_level if body == rider else int(inputs["level"])
		var profile := _unsaddled_mount_profile(body.native_type, level, ambient.difficulty, worn, inputs, body == horse)
		if profile.has("error"):
			return str(profile["error"])
		prepared_profiles.append(profile)
	if prepared_profiles[0]["movement"] != rider.native_movement.percentage \
			or prepared_profiles[1]["movement"] != controls["movement"].percentage \
			or rider.hp_max <= 0 or horse.hp_max <= 0:
		return "mount profile requires its committed movement rates and positive previous life"
	_cancel_loot_approach()
	cancel_talk()
	cancel_attack(player_id)
	rider.native_flags |= 0x82
	horse.native_flags = (horse.native_flags & ~0x90000000) | 0x80
	rider.native_runtime["flags"] = rider.native_flags
	horse.native_runtime["flags"] = horse.native_flags
	rider.native_runtime["flags512"] = int(rider.native_runtime["flags512"]) | 4
	horse.native_runtime["flags512"] = int(horse.native_runtime["flags512"]) | 8
	rider.native_runtime["linked_ref"] = horse.native_reference
	horse.native_runtime["linked_ref"] = rider.native_reference
	rider.native_runtime["horse_relation1384"] = horse.native_reference
	horse.native_runtime["horse_relation1384"] = rider.native_reference
	rider.native_motion = controls["rider_motion"]
	horse.native_motion = controls["motion"]
	horse.native_movement = controls["movement"]
	for index in 2:
		var body: ActorState = rider if index == 0 else horse
		var profile := prepared_profiles[index]
		var hp_maximum := int(profile["hp_max"])
		body.hp = int(float(hp_maximum) * body.hp / body.hp_max)
		body.hp_max = hp_maximum
		body.native_runtime["hp_cache"] = body.hp
		body.native_runtime["combat_arts"] = profile["combat_arts"]
		body.native_profile = profile
		body.native_profile_revision = items.equipment_revision(body.id)
		body.native_profile_level = int(profile["level"])
	player_hp = rider.hp
	player_hp_max = rider.hp_max
	rider.native_movement.stop()
	rider.native_movement.local_target = Vector2(INF, INF)
	rider.native_movement.bind_native_position(horse.native_movement.world_position, horse.facing)
	rider.cell = horse.cell
	rider.facing = horse.facing
	rider.heading = Vector2.ZERO
	horse.heading = Vector2.ZERO
	rider.local_command_direct = false
	horse.local_command_direct = false
	rider.movement_phase = 0
	horse.movement_phase = 0
	sim.focus_actor_id = horse.id
	sim.pending_goal_actor_id = ActorRegistry.INVALID_ID
	sim.pending_goal = PathWindow.NO_GOAL
	sim.point_destination_raw = PathWindow.NO_GOAL
	sim.pending_goal_tick = -1
	if sim.path_window != null:
		sim.path_window.clear_goal()
	_stamp_native_cell(rider)
	player_cell = rider.cell
	return ""


## Plan the named-bone release before any actor link or placement is changed.
func prepare_dismount_release(release_pose: bool) -> Dictionary:
	var rider := registry.get_actor(player_id)
	var horse := local_move_actor()
	if horse == null or horse == rider:
		return {"error": "dismount requires a reciprocal riding pair"}
	if rider.native_type not in [1, 5, 6, 7, 309, 691, 693, 697] \
			or not native_pose_anchor.is_valid() or _source_event_adapter == null:
		return {"error": "dismount requires a qualified rider and live release pose"}
	var anchor: Vector3 = native_pose_anchor.call(horse, "start_bone")
	var raw := PlayerView.NativeActorShadow.anchored_dismount_position(
		anchor, horse.native_movement.world_position, release_pose)
	if not raw.is_finite():
		return {"error": "dismount horse has no sampled start_bone"}
	var admission: Dictionary = _source_event_adapter.dismount_release(rider, Vector2i(raw))
	if admission.get("open", false):
		admission["position"] = Vector2i(raw)
	return admission


## Base-ground, nonanimated branch of 81846D0. Do not detach either body
## until the release position and the rider's unlinked profile are admitted.
func dismount_on_ground() -> String:
	var rider := registry.get_actor(player_id)
	var horse := local_move_actor()
	if horse == null or horse == rider:
		return "dismount requires a reciprocal riding pair"
	if rider.support_ref != 0 or rider.support_layer != 0 \
			or horse.support_ref != 0 or horse.support_layer != 0 or rider.hp_max <= 0:
		return "dismount requires the qualified base-ground release branch"
	var release := prepare_dismount_release(false)
	if not release.get("open", false):
		return str(release.get("error", "dismount landing is blocked"))
	var equipment := _native_equipment(rider)
	if equipment.has("error"):
		return str(equipment["error"])
	var inputs := _profile_inputs(rider, equipment)
	inputs["linked_ref"] = 0
	inputs["flags512"] = int(inputs["flags512"]) & ~0x14
	inputs["flags695"] = int(inputs["flags695"]) & ~0x10
	inputs["flags"] = rider.native_flags & ~0x82
	var profile := ActorStats.native_profile(_native_creatures, rider.native_type, hero_level,
		_native_balance, ambient.difficulty, equipment["equipped"], inputs)
	if profile.has("error"):
		return str(profile["error"])
	var staged := ActorState.new()
	staged.facing = Vector2(-horse.facing.y, horse.facing.x)
	staged.native_movement.bind_native_position(release["position"], staged.facing)
	var problem := _configure_native_actor(staged, rider.native_type, int(profile["movement"]),
		rider.native_movement.mode, int(equipment["first"]), int(equipment["second"]))
	if not problem.is_empty():
		return problem
	staged.cell = Movement.world_to_cell(staged.native_movement.world_position)
	var horse_equipment := _native_equipment(horse)
	if horse_equipment.has("error"):
		return str(horse_equipment["error"])
	var horse_inputs := _profile_inputs(horse, horse_equipment)
	horse_inputs["flags"] = horse.native_flags & ~0x80
	horse_inputs["flags512"] = int(horse_inputs["flags512"]) & ~0x18
	horse_inputs["flags695"] = int(horse_inputs["flags695"]) & ~0x10
	horse_inputs["linked_ref"] = 0
	var horse_level := int(horse_inputs["level"])
	var horse_profile := ActorStats.native_profile(_native_creatures, horse.native_type, horse_level,
		_native_balance, ambient.difficulty, horse_equipment["equipped"], horse_inputs)
	if horse_profile.has("error"):
		return str(horse_profile["error"])
	if horse_profile["hp_max"] != horse.hp_max:
		return "dismount would change the horse's maximum life"
	horse_inputs.erase("art_definitions")
	horse_inputs.erase("art_skill_targets")
	horse_inputs["combat_arts"] = horse_profile["combat_arts"]
	var parked := ActorState.new()
	parked.native_movement.bind_native_position(horse.native_movement.world_position, horse.facing)
	horse_inputs["motion_admission_error"] = _configure_native_actor(parked, horse.native_type,
		int(horse_profile["movement"]), 1, int(horse_equipment["first"]), int(horse_equipment["second"]))
	if horse_inputs["motion_admission_error"] == "":
		return "dismount cannot release a horse into an unqualified autonomous controller"
	var maximum := int(profile["hp_max"])
	var life := int(float(maximum) * float(rider.hp) / float(rider.hp_max) + 0.5)
	inputs["hp_cache"] = life
	inputs.erase("art_definitions")
	inputs.erase("art_skill_targets")
	inputs["combat_arts"] = profile["combat_arts"]
	# Commit both relations and restore the rider as the independently moving body.
	rider.native_flags = inputs["flags"]
	rider.native_runtime = inputs
	rider.native_profile = profile
	rider.native_profile_revision = items.equipment_revision(rider.id)
	rider.native_profile_level = hero_level
	rider.hp_max = maximum
	rider.hp = life
	rider.native_movement = staged.native_movement
	rider.native_motion = staged.native_motion
	rider.cell = staged.cell
	rider.facing = staged.facing
	horse.native_flags = horse_inputs["flags"]
	horse.native_runtime = horse_inputs
	horse.native_profile = horse_profile
	horse.native_profile_revision = items.equipment_revision(horse.id)
	horse.native_profile_level = horse_level
	horse.native_movement = parked.native_movement
	horse.native_motion = null
	horse.direct_movement = false
	horse.movement_phase = 0
	horse.heading = Vector2.ZERO
	horse.local_command_direct = false
	rider.heading = Vector2.ZERO
	rider.local_command_direct = false
	sim.focus_actor_id = rider.id
	native_source_context["engine_focus_reference"] = rider.native_reference
	sim.pending_goal_actor_id = ActorRegistry.INVALID_ID
	sim.pending_goal = PathWindow.NO_GOAL
	sim.point_destination_raw = PathWindow.NO_GOAL
	sim.pending_goal_tick = -1
	if sim.path_window != null:
		sim.path_window.clear_goal()
	_stamp_native_cell(rider, true)
	player_cell = rider.cell
	player_hp = life
	player_hp_max = maximum
	return ""


func move_command(goal: Vector2i, raw: Vector2i = PathWindow.NO_GOAL) -> void:
	var actor := local_move_actor()
	if actor == null:
		return
	_cancel_loot_approach()
	cancel_talk()
	cancel_attack(player_id)
	_queue_move(goal, raw, actor.id)

func _queue_move(goal: Vector2i, raw: Vector2i = PathWindow.NO_GOAL, owner_id: int = 0) -> void:
	if owner_id == 0:
		owner_id = player_id
	var actor := registry.get_actor(owner_id)
	if actor != null:
		actor.heading = Vector2.ZERO
		actor.local_command_direct = false
		actor.native_movement.local_target = Vector2(INF, INF)
	sim.pending_goal_actor_id = owner_id
	sim.pending_goal = goal
	sim.point_destination_raw = raw
	sim.pending_goal_tick = -1


## Direct button-lifetime input is local collision-swept steering, not a
## retained destination. Hardware button state belongs to the input owner.
func steer_command(heading: Vector2, target: Vector2 = Vector2(INF, INF)) -> void:
	var actor := local_move_actor()
	if actor == null:
		return
	_cancel_loot_approach()
	cancel_talk()
	cancel_attack(player_id)
	sim.pending_goal_actor_id = ActorRegistry.INVALID_ID
	sim.pending_goal = PathWindow.NO_GOAL
	sim.point_destination_raw = PathWindow.NO_GOAL
	sim.pending_goal_tick = -1
	if sim.path_window != null:
		sim.path_window.clear_goal()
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
	return _take_ground_item(i, actor)


func _take_ground_item(i: ItemInstances.Instance, actor: ActorState) -> String:
	if i.source_flags & 0x10: return "native item is not available for pickup"
	var instance_id := i.instance_id
	var by_actor := actor.id
	var counted := by_actor == player_id and i.definition_id == QuestCast.GLORB_ITEM \
		and (i.source_flags & 0x400000) == 0 and native_source_context.has(QuestCast.GLORB_PICKUP)
	if counted or i.native_state.has("quest_ground_offset"):
		var take := "eq_12" if counted else _ground_quest_take(i)
		if dialogue_runtime == null or by_actor != player_id or take.is_empty():
			return "quest object has no valid hero Take binding"
		var proc: Dictionary = dialogue_runtime.table.procedure(take)
		if not dialogue_runtime._run_named_event(proc, by_actor): return dialogue_runtime.last_error
		if counted: native_source_context.erase(QuestCast.GLORB_PICKUP)
		var quest_items: Dictionary = actor.native_runtime.get_or_add("main_quest_items", {})
		quest_items[i.definition_id] = i.definition_id
		items.despawn(instance_id)
		loot_dirty = true
		return ""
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
			if current.owner_id == by_actor and current.location == ItemInstances.Location.EQUIPPED \
					and _occupies_equip_slot(i.definition_id, slot, current):
				auto_equip = false
				break
	if auto_equip and _native_items.category_of(i.definition_id) == 5:
		var equipment := _native_equipment(actor)
		auto_equip = int(equipment["first"]) == 0 and int(equipment["second"]) == 0
	var move_error := staged.transfer(instance_id, ItemInstances.Location.EQUIPPED if auto_equip else ItemInstances.Location.INVENTORY,
		by_actor, actor.native_reference, slot if auto_equip else -1)
	if not move_error.is_empty(): return move_error
	var incoming := staged.instance(instance_id)
	incoming.source_flags = (incoming.source_flags & ~0x20) | 0x4000
	if acquired_definition != 0 and acquired_definition != 32352:
		staged.remap_definition(instance_id, acquired_definition)
	var problem := _commit_item_container(actor, staged)
	if problem.is_empty() and by_actor == player_id:
		var tint := Color(0xffff80ff) if admitted else Color.RED
		if _native_items.always_collect(i.definition_id) or (i.source_flags & 0x800) != 0:
			tint = Color(0xff80ffff)
		_announce_pickup(item_label(incoming), actor, tint)
	return problem


func _announce_pickup(text: String, actor: ActorState, tint: Color, gold := false) -> void:
	if not text.is_empty():
		item_picked_up.emit(text, actor.native_movement.world_position, actor.support_layer, tint, gold)


func item_label(item: ItemInstances.Instance) -> String:
	var realization: Dictionary = item.native_state.get("realization", {})
	var name_roll: Dictionary = realization.get("source_name_roll", {})
	var reference := int(realization.get("name_reference", 0))
	if reference != 0:
		return _pickup_resource(reference)
	if not name_roll.is_empty():
		if _hud_resources == null:
			_hud_resources = Sacred.Resources.for_install(install)
		var candidate := int(name_roll.get("resource_candidate", 0))
		var text := _pickup_resource(candidate) if candidate != 0 else ""
		if not text.is_empty(): return text
		var key := str(name_roll.get("generated_key", ""))
		if not key.is_empty():
			for suffix in range(int(name_roll.get("suffix", 0)), 0, -1):
				text = _hud_resources.by_name(key + str(suffix))
				if not text.is_empty(): return Sacred.Resources.presentation_text(text)
			text = _hud_resources.by_name(key)
			if not text.is_empty(): return Sacred.Resources.presentation_text(text)
		text = _hud_resources.by_name(str(name_roll.get("fallback", "")))
		if not text.is_empty(): return Sacred.Resources.presentation_text(text)
	return definition_label(item.definition_id)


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
	if i.definition_id in InventoryGrid.COSMETIC_HAIR:
		return "Hair is part of the character's appearance."
	var actor := registry.get_actor(by_actor)
	if actor == null or cell != Movement.native_cell(actor.native_movement.world_position):
		return "drop requires the owner's actual native ground position"
	var staged := _stage_items()
	staged.restore_next_id(items.next_id())
	var reason := staged.transfer(instance_id, ItemInstances.Location.GROUND, 0, 0, -1, cell)
	if reason != "": return reason
	reason = _admit_item_container(actor, staged)
	if reason != "": return reason
	var position := actor.native_movement.world_position
	var raw := Vector3i(position.x, position.y, 0)
	var placement := {"launch_height": 60.0,
		"linear_impulse": Vector3((ambient.draw() % 201 - 100) * 10, (ambient.draw() % 201 - 100) * 10, 150),
		"angular_impulse": Vector3(ambient.draw() % 31 - 15, ambient.draw() % 31 - 15, ambient.draw() % 31 - 15)}
	var flight := GroundLootMotion.launch(placement, raw, actor.support_ref, sim.interior)
	if not flight.is_empty():
		placement["flight"] = flight
		raw = GroundLootMotion.raw_position(flight)
	reason = staged.set_ground_source(instance_id, raw, actor.support_layer, actor.support_ref, placement)
	if reason != "": return reason
	_ground_motion_active = _ground_motion_active or not flight.is_empty()
	return _publish_item_container(actor, staged)


func prepare_quest_ground(definition: int, cell: Vector2i, offset: int, admission: Dictionary) -> Dictionary:
	if sim.interior == null or not _ground_quest_category(definition) or offset < 0 \
			or not Rect2i(0,0,6400,6400).has_point(cell) or sim.interior.cell_data(cell).size() != Sacred.CELL:
		return {"error": "quest object lacks a valid authored ground placement"}
	var support := sim.interior.initial_support_ref(cell, definition, 0)
	return _stage_quest_ground(definition, Movement.cell_center(cell), 1 if support != 0 else 0, support, offset, admission)


func prepare_quest_ground_at_hero(definition: int, offset: int, admission: Dictionary) -> Dictionary:
	var hero := registry.get_actor(player_id)
	if not _native_alive(hero) or not hero.native_movement.positioned or sim.interior == null:
		return {"error": "quest object requires a positioned living hero"}
	var raw := hero.native_movement.world_position
	var cell := Movement.native_cell(raw)
	if not Rect2i(0, 0, 6400, 6400).has_point(cell) \
			or not sim.interior.support_is_valid(hero.support_ref, hero.support_layer) \
			or sim.interior.cell_data(cell, hero.support_ref).size() != Sacred.CELL:
		return {"error": "quest object lacks the hero's mounted ground support"}
	return _stage_quest_ground(definition, raw, hero.support_layer, hero.support_ref, offset, admission)

func prepare_mine_glyph(owner: ActorState, definition: int, offset: int, admission: Dictionary) -> Dictionary:
	if not owner.native_movement.positioned or sim.interior == null:
		return {"error":"quest glyph requires its positioned body"}
	var raw := owner.native_movement.world_position
	if not sim.interior.support_is_valid(owner.support_ref, owner.support_layer) \
			or sim.interior.cell_data(Movement.native_cell(raw), owner.support_ref).size() != Sacred.CELL:
		return {"error":"quest glyph lacks its owner's mounted ground support"}
	return _stage_quest_ground(definition, raw, owner.support_layer, owner.support_ref, offset, admission)


func _stage_quest_ground(definition: int, raw: Vector2i, layer: int, support: int,
		offset: int, admission: Dictionary) -> Dictionary:
	var row := _native_items.weapon_row_of(definition)
	if _native_weapons.type_at(row) != definition: return {"error": "quest object lacks its source item descriptor"}
	var reference := int(admission["next_reference"])
	if reference >= 0x7fffffff: return {"error": "quest object exhausted native references"}
	var staged := _stage_items(admission["items"])
	var id := staged.import_record({"definition_id": definition, "source_ref": reference,
		"source_type": definition, "source_flags": 0x801, "source_relation": support,
		"native_inline": _native_weapons.native_payload(row), "native_modifiers": [],
		"native_state": {"quest_ground_offset": offset}}, ItemInstances.Location.GROUND, 0)
	if id == 0: return {"error": staged.error}
	var reason := staged.set_ground_source(id, Vector3i(raw.x, raw.y, 0), layer, support, {})
	if not reason.is_empty(): return {"error": reason}
	admission["items"] = staged
	admission["next_reference"] = reference + 1
	return {"items": staged, "reference": reference}


func _ground_quest_category(definition: int) -> bool:
	var category := _native_items.category_of(definition)
	return category == 15 or (definition == 6081 and category == 9 and campaign.is_empty() and start_class == START_CLASS) \
		or (category == 20 and definition in QuestCast.VERNON_AMULET_IDS and quest_log._owns_glorb_source())


func _ground_quest_take(item: ItemInstances.Instance) -> String:
	if dialogue_runtime == null or item.location != ItemInstances.Location.GROUND \
			or item.owner_id != 0 or (item.source_flags & 0x801) != 0x801 \
			or not _ground_quest_category(item.definition_id): return ""
	var offset: Variant = item.native_state.get("quest_ground_offset")
	var code: PackedByteArray = dialogue_runtime.code
	if not offset is int or offset < 0 or offset > code.size() - 4: return ""
	var length := code.decode_u16(offset + 2)
	if length < 4 or offset + length > code.size() or code.decode_u16(offset) != ScriptVM.OP_CREATE_OBJECT: return ""
	var records: Array = dialogue_runtime.vm.decode(code, offset, length)
	if records.size() != 1: return ""
	if offset in QuestCast.VERNON_AMULETS:
		var part := quest_log.vernon_amulet_binding(records[0]["args"], offset)
		return part[5] if not part.is_empty() and part[0] == item.definition_id else ""
	var binding := QuestCast.ground_quest_binding(records[0]["args"])
	if offset == QuestCast.COURT_RUNE_OFFSET:
		binding = quest_log.court_rune_binding(records[0]["args"], length)
	if offset in QuestCast.SOURCE_GLYPH_OFFSETS:
		binding = quest_log.mine_glyph_binding(records[0]["args"], offset)
		return binding.get("take", "") if binding.get("definition") == item.definition_id else ""
	if binding.is_empty() and item.definition_id == 6081:
		binding = QuestCast.whisky_binding(records[0]["args"], offset)
	if binding.is_empty() and item.definition_id == 6082 and campaign.is_empty() and start_class == START_CLASS \
			and QuestCast.is_self_bound_elf_item(records[0]["args"], offset):
		return "take2301" if not dialogue_runtime.table.procedure("take2301").is_empty() else ""
	if binding.get("definition") != item.definition_id: return ""
	if binding["point"] is Vector2i and binding["point"] != item.cell: return ""
	return binding["take"] if not dialogue_runtime.table.procedure(binding["take"]).is_empty() else ""


func _script_ground_rune(definition: int, apply: bool) -> bool:
	var hero := registry.get_actor(player_id)
	if not _native_alive(hero) or not hero.native_movement.positioned or sim.walk == null \
			or hero.support_layer < 0 or hero.support_layer > 15 \
			or native_next_reference >= 0x7fffffff or _native_items.native_definition_kind(definition) != 28:
		return false
	var position := hero.native_movement.world_position
	var cell := Movement.native_cell(position)
	if not sim.walk.is_open_at_support(cell.x, cell.y, hero.support_ref, hero.support_layer):
		return false
	# 828A268 uses raw CPOS, and the kind-28 constructor copies without realization.
	var inline := _native_weapons.native_payload(_native_items.weapon_row_of(definition))
	if inline.size() != 130: return false
	if not apply: return true
	var id := items.import_record({"definition_id": definition, "source_type": definition,
		"source_ref": native_next_reference, "source_flags": 0x800 if (_native_items.draw_flags(definition) & 0x01000000) != 0 else 0,
		"source_relation": hero.support_ref,
		"native_inline": inline, "native_modifiers": []}, ItemInstances.Location.GROUND, 0)
	if id == 0: return false
	_allocate_native_reference()
	items.set_ground_source(id, Vector3i(position.x, position.y, 0), hero.support_layer, hero.support_ref, {})
	loot_dirty = true
	return true


## C2, arrival-based pickup: clicking an item's cell routes a WALK to that
## cell plus a pending pickup that executes when the path completes. The
## goal and the pending id are one command; `after_tick` (called by the
## composition root after each sim advance) completes it.
const NO_PICKUP := 0
var pending_pickup_id: int = NO_PICKUP
var pickup_animation_enabled := true
var pickup_motion: ActorMotion
var _collect_mode := -1
var _collect_reaching := false
var _collect_tried: Dictionary[int, bool] = {}


func request_pickup(instance_id: int) -> String:
	var i := items.instance(instance_id)
	if i == null:
		return "no instance %d" % instance_id
	if i.location != ItemInstances.Location.GROUND:
		return "instance %d is not on the ground" % instance_id
	if not i.native_state.has("ground"):
		return "pickup needs the source raw ground position/support"
	var ground: Dictionary = i.native_state["ground"]
	var at: Vector3i = ground["position"]
	move_command(i.cell, Vector2i(at.x, at.y))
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
var weather_seconds := 0.0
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

func map_region(sector: Vector2i) -> int:
	if _native_sectors == null or _native_sectors.index_of(sector.x, sector.y) < 0:
		return -1
	return _native_sectors.region(sector.x, sector.y)


func discovered_map_regions() -> Dictionary:
	return native_source_context[REGION_DISCOVERY].duplicate()


func _reveal_map() -> void:
	var hero := registry.get_actor(player_id)
	if not _native_alive(hero) or install.is_empty(): return
	var map := map_visibility()
	if not map.error.is_empty():
		error = map.error
		return
	var cell := Movement.native_cell(hero.native_movement.world_position)
	var sector := Vector2i(cell.x / 64, cell.y / 64)
	if not explored_map_cells.has(sector): explored_map_cells.append(sector)
	var environment := _native_sectors.native_environment_metadata(sector)
	if environment.has("error"):
		error = str(environment["error"])
		return
	var minute := int(day_seconds/60.0)
	# Environment40252 -> mode2; 83AD644 -> mode1 outside200..1340min.
	var mode := 2 if environment["interior40252"] else (1 if minute < 200 or minute > 1340 else 0)
	map.reveal(cell,mode)

static func _script_calendar_minute(calendar: Dictionary) -> int:
	return int(calendar["elapsed_days"]) * 1440 + int(calendar["hour32"]) * 60 + int(calendar["minute34"])

func _schedule_script_timer(id: int, delay: int, procedure: String) -> void:
	# 080F5EB2 replaces an existing timer in place; new IDs append.
	var timers: Array = native_source_context.get_or_add("script_timers", [])
	var entry := {"id": id, "delay": delay, "start": _script_calendar_minute(native_source_context["corpse_environment"]),
		"procedure": procedure}
	for i in timers.size():
		if timers[i]["id"] == id:
			timers[i] = entry
			return
	timers.append(entry)

func _delete_script_timer(id: int) -> void:
	var timers: Array = native_source_context.get("script_timers", [])
	for i in timers.size():
		if timers[i]["id"] != id: continue
		timers[i] = timers[-1]
		timers.pop_back()
		return


func _run_due_script_timers(minute: int) -> void:
	if dialogue_runtime == null or not native_source_context.has("script_timers"):
		return
	var timers: Array = native_source_context["script_timers"]
	var i := 0
	while i < timers.size():
		var entry: Dictionary = timers[i]
		if minute - int(entry["start"]) < int(entry["delay"]):
			i += 1
			continue
		var procedure: Dictionary = dialogue_runtime.table.procedure(entry["procedure"])
		var quest := int(procedure["quest"])
		if not quest_log.is_done(quest) and not quest_log.is_failed(quest):
			var was_live := quest_log.source_live_births
			if campaign.is_empty() and start_class == START_CLASS and entry["id"] == 500202 \
					and quest == 5002 and procedure.get("name") == "timer2_5002" \
					and procedure.get("offset") == 130783 and procedure.get("length") == 192:
				quest_log.source_live_births = true
			if campaign == "underworld" and entry["id"] == 9 and procedure.get("name") == "tor_beschworen2" \
					and procedure.get("offset") == 361114 and procedure.get("length") == 238:
				quest_log.source_live_births = true
			if quest_log.owns_class_opening("type_npc_daemonin") and entry["id"] == 1 \
					and quest == 1 and procedure.get("name") == "HQANIM_02" \
					and procedure.get("offset") == 1700648 and procedure.get("length") == 286:
				quest_log.source_live_births = true
			var ran: bool = dialogue_runtime._run_named_event(procedure, 0)
			quest_log.source_live_births = was_live
			if not ran:
				error = "calendar timer %d: %s" % [entry["id"], dialogue_runtime.last_error]
				return
		# 080F55B4 retires by ID after dispatch, swapping the tail into its slot.
		_delete_script_timer(int(entry["id"]))
		i = 0
	if timers.is_empty():
		native_source_context.erase("script_timers")


func _advance_calendar() -> void:
	weather_seconds += sim.last_elapsed
	var calendar: Dictionary = native_source_context.get("corpse_environment", {})
	if calendar.is_empty():
		day_seconds = fmod(day_seconds + sim.last_elapsed * CALENDAR_RATE, 86400.0)
		return
	var advanced := preload("res://world/native_corpse_environment.gd").advance(calendar, sim.last_elapsed)
	if advanced.has("error"):
		error = advanced["error"]
		return
	var before := _script_calendar_minute(calendar)
	calendar = advanced["state"]
	native_source_context["corpse_environment"] = calendar
	day_seconds = calendar["hour32"] * 3600 + calendar["minute34"] * 60 + calendar["second36"] \
		+ Sacred.Common.float64_value(calendar["fraction40"])
	var minute := _script_calendar_minute(calendar)
	if minute != before:
		_run_due_script_timers(minute)

## 819C0BE / 819ACFE, current player's light in the admitted scene.
func hero_light_radius(indoor: bool, solar: int) -> int:
	var hero := registry.get_actor(player_id)
	var radius := 200 if indoor else 1000 - 700 * solar / 255
	if not indoor and hero.native_type in [5, 7]: radius *= 2
	for item in items.all_instances():
		if item.owner_id == player_id and item.location == ItemInstances.Location.EQUIPPED \
				and item.definition_id in [5632, 5633]:
			radius += radius / 2
			break
	return int(radius * (1.0 + 0.01 * _source_item_query(hero, 865)))

## The taskbar compass targets relative to the hero, native world units.
## Retail (sub_82BCF84): slot 0 is the active MAIN quest (number <= 100),
## slot 1 the active SIDE quest (> 99, excluding 9000..9499), whose marker
## fades out over the last 255 units of its radius (record+32).
## StartQuest and ActivateQuest117 select the compass identity; setting a
## compass position alone does not. Completed quests do not emit.
const VALOR_GROUP_COMPASS := "valor_group_compass"
const VALOR_GROUP_COMPASS_MS := 60000

func compass_slots() -> Dictionary:
	var out := {"main":null, "side":null, "side_alpha":0.0, "waypoint":null, "temporary":null}
	var hero := registry.get_actor(player_id)
	if hero == null or quest_log == null: return out
	if map_waypoint_world != Vector2i.ZERO:
		out["waypoint"] = Vector2(map_waypoint_world-hero.native_movement.world_position)
	if native_source_context.has(VALOR_GROUP_COMPASS) \
			and not _valor_compass_expired(native_source_context[VALOR_GROUP_COMPASS], ambient.clock_ms):
		var temporary: Dictionary = native_source_context[VALOR_GROUP_COMPASS]
		var reference: int = temporary["reference"]
		var member := _actor_by_source_reference(reference) if reference > 0 else null
		if member != null:
			out["temporary"] = Vector2(member.native_movement.world_position - hero.native_movement.world_position)
	for slot: String in ["main","side"]:
		var quest := quest_log.active_main_quest if slot == "main" else quest_log.active_side_quest
		if quest < 0 or quest_log.is_done(quest) or quest_log.is_failed(quest): continue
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
var active_hero_chest: Dictionary = {}
const HERO_CHEST := 5200
const CHEST_INVENTORY := 17

func transfer_chest_item(id: int, withdraw: bool) -> String:
	var hero := registry.get_actor(player_id)
	if active_hero_chest.is_empty() or not game_active or not _native_alive(hero) \
			or active_hero_chest["layer"] != hero.support_layer or HandMode.raw_distance(
				hero.native_movement.world_position, Movement.cell_center(active_hero_chest["cell"])) > CONTAINER_REACH:
		return "No hero chest within reach."
	var item := items.instance(id)
	var origin := ItemInstances.Location.HERO_CHEST if withdraw else ItemInstances.Location.INVENTORY
	if item == null or item.owner_id != player_id or item.location != origin or item.definition_id in InventoryGrid.COSMETIC_HAIR:
		return "Item is not in the selected container."
	var dest := ItemInstances.Location.INVENTORY if withdraw else ItemInstances.Location.HERO_CHEST
	var staged := _stage_items(items)
	var reason := staged.transfer(id, dest, player_id, hero.native_reference if withdraw else CHEST_INVENTORY)
	if reason.is_empty(): reason = InventoryGrid.arrange(staged, player_id, _native_items, _native_weapons, dest)
	if reason.is_empty():
		staged.revision = items.revision + 1
		items = staged
	return reason
const CONTAINER_REACH := 100

func region_chest_reference() -> int:
	if sim.interior == null or sim.interior.triggers == null: return 0
	return sim.interior.triggers.script_trigger_reference(QuestCast.REGION_CHEST_TRIGGER)


func region_chest() -> Dictionary:
	var reference := region_chest_reference()
	if reference <= 16: return {}
	return {"cell": QuestCast.REGION_CHEST_CELL, "layer": 0, "model": QuestCast.REGION_CHEST_TYPE,
		"trigger": QuestCast.REGION_CHEST_TRIGGER, "kind": QuestCast.REGION_CHEST_CALLBACK, "reference": reference}

func daemon_opening_chest(trigger: String = QuestCast.DAEMON_CHEST_TRIGGER) -> Dictionary:
	if trigger not in [QuestCast.DAEMON_CHEST_TRIGGER,QuestCast.DAEMON_INNER_CHEST] \
			or not quest_log.owns_class_opening("type_npc_daemonin") or sim.interior == null or sim.interior.triggers == null: return {}
	var reference := sim.interior.triggers.script_trigger_reference(trigger)
	if reference <= 16: return {}
	return {"cell":QuestCast.DAEMON_INNER_CELL if trigger == QuestCast.DAEMON_INNER_CHEST else QuestCast.DAEMON_CHEST_CELL,
		"layer":0,"model":QuestCast.DAEMON_CHEST_TYPE,
		"trigger":trigger,"kind":QuestCast.DAEMON_CHEST_CALLBACK,"reference":reference}


func region22_door() -> Dictionary:
	if sim.interior == null or sim.interior.triggers == null: return {}
	var store := sim.interior.triggers
	var id := store.script_trigger_at(QuestCast.REGION22_DOOR_THRESHOLD, 0)
	var reference := store.script_trigger_reference(QuestCast.REGION22_DOOR_TRIGGER)
	if reference <= 16 or not store.has_trigger(id) or store.record(id)["ref"] != reference: return {}
	return {"cell": QuestCast.REGION22_DOOR_CELL, "raw": QuestCast.REGION22_DOOR_RAW,
		"model": QuestCast.REGION22_DOOR_TYPE, "layer": 0, "trigger": QuestCast.REGION22_DOOR_TRIGGER,
		"reference": reference, "trigger_id": id}

func underworld_door(trigger: String) -> Dictionary:
	if not QuestCast.UNDERWORLD_DOORS.has(trigger) or not quest_log._owns_glorb_source() \
			or sim.interior == null or sim.interior.triggers == null: return {}
	var store := sim.interior.triggers
	var source: Array = QuestCast.UNDERWORLD_DOORS[trigger]
	var cell: Vector2i = source[2]
	var id := store.script_trigger_at(source[5][0], 0)
	var reference := store.script_trigger_reference(trigger)
	if reference <= 16 or not store.has_trigger(id) or store.record(id)["ref"] != reference: return {}
	return {"cell":cell,"raw":source[3],"model":source[1],
		"layer":0,"trigger":trigger,"reference":reference,"trigger_id":id}


func region16_door() -> Dictionary:
	if sim.interior == null or sim.interior.triggers == null: return {}
	var store := sim.interior.triggers
	var id := store.script_trigger_at(QuestCast.REGION16_DOOR_PATCHES[0], 0)
	var reference := store.script_trigger_reference(QuestCast.REGION16_DOOR_TRIGGER)
	if reference <= 16 or not store.has_trigger(id) or store.record(id)["ref"] != reference \
			or store.script_trigger_at(QuestCast.REGION16_DOOR_PATCHES[1], 0) != id: return {}
	return {"cell": QuestCast.REGION16_DOOR_CELL, "raw": QuestCast.REGION16_DOOR_RAW,
		"model": QuestCast.REGION16_DOOR_TYPE, "layer": 0, "trigger": QuestCast.REGION16_DOOR_TRIGGER,
		"reference": reference, "trigger_id": id}


func porto_door(trigger: String) -> Dictionary:
	if not campaign.is_empty() or start_class != START_CLASS or sim.interior == null or sim.interior.triggers == null:
		return {}
	var store := sim.interior.triggers
	var reference := store.script_trigger_reference(trigger)
	if reference <= 16: return {}
	for source: Array in QuestCast.PORTO_DOORS.values():
		if source[1] != trigger: continue
		var id := store.script_trigger_at(source[4], 0)
		if not store.has_trigger(id) or store.record(id)["ref"] != reference: return {}
		return {"cell": source[2], "raw": source[3], "model": source[0], "layer": 0,
			"porto": true, "trigger": trigger, "reference": reference, "trigger_id": id}
	return {}


func script_hotspot_at(cell: Vector2i, layer: int) -> Dictionary:
	if layer not in [0, 1] or not native_source_context.has(QuestCast.HOTSPOTS): return {}
	return native_source_context[QuestCast.HOTSPOTS].get(cell, {})


static func _hotspot_in_reach(hero: ActorState, cell: Vector2i) -> bool:
	# Native KiInteract1/6 truncates distance before testing the one-cell reach.
	var delta := (Movement.native_cell(hero.native_movement.world_position) - cell).abs()
	return maxi(delta.x, delta.y) <= 1


## Walk to an authored container and open it on arrival.
func request_open_container(record: Dictionary) -> String:
	var trigger := str(record.get("trigger", ""))
	if trigger == QuestCast.REGION_CHEST_TRIGGER and record != region_chest():
		return "Region7 chest has no current source binding."
	if trigger in [QuestCast.DAEMON_CHEST_TRIGGER,QuestCast.DAEMON_INNER_CHEST] and record != daemon_opening_chest(trigger):
		return "Daemon opening chest has no current source binding."
	if trigger.is_empty():
		return "container has no authored identity"
	if opened_containers.has(trigger) and record.get("model", 0) != HERO_CHEST:
		return "It is empty."
	var cell: Vector2i = record["cell"]
	var hero := registry.get_actor(player_id)
	if hero == null:
		return "no hero"
	if record.get("model", 0) == HERO_CHEST:
		if _source_bootstrap == null or not _source_bootstrap.objects.has(record) or hero.support_layer != record["layer"]:
			return "No hero chest on this floor."
		if HandMode.raw_distance(hero.native_movement.world_position, Movement.cell_center(cell)) <= CONTAINER_REACH:
			pending_container = record
			return ""
	elif record.get("signpost", false):
		if dialogue_runtime == null or _source_bootstrap == null or not _source_bootstrap.objects.has(record) \
				or dialogue_runtime.table.procedure(record["kind"]).is_empty():
			return "This signpost has no mounted callback."
		if hero.support_layer != record["layer"]:
			return "This signpost is on another floor."
		if HandMode.raw_distance(hero.native_movement.world_position, Movement.cell_center(cell)) <= CONTAINER_REACH:
			pending_container = record
			return ""
	if record.has("take"):
		if record != script_hotspot_at(cell, hero.support_layer):
			return "That interaction is no longer available."
		if _hotspot_in_reach(hero, cell):
			pending_container = record
			return ""
	var underworld := QuestCast.UNDERWORLD_DOORS.has(trigger)
	if trigger == QuestCast.REGION22_DOOR_TRIGGER or underworld:
		var live := underworld_door(trigger) if underworld else region22_door()
		if record != live or hero.support_ref != 0 or hero.support_layer != 0:
			return "The door is on another support."
		if (sim.interior.state(record["trigger_id"]) & 0xc000) != 0: return "The door is locked."
	if record.get("porto", false):
		if record != porto_door(trigger) or not _native_alive(hero) or hero.native_reference not in range(1, 17) \
				or hero.support_ref != 0 or hero.support_layer != 0:
			return "No live Porto door on this approach."
		if HandMode.raw_distance(hero.native_movement.world_position, Movement.cell_center(cell)) <= CONTAINER_REACH:
			pending_container = record
			return ""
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

func request_bellevue_door(reference: int) -> String:
	var door: Dictionary = native_source_context.get(QuestCast.BELLEVUE_DOOR_KEY, {})
	var hero := registry.get_actor(player_id)
	if reference <= 16 or door.get("reference", 0) != reference or not _native_alive(hero) \
			or sim.interior == null or hero.support_layer not in [0, 1]:
		return "No live Bellevue door on this approach."
	if hero.support_layer == 1 and hero.support_ref != sim.interior.support_ref_at(QuestCast.BELLEVUE_THRESHOLD, 1):
		return "The Bellevue door is on another support."
	var offset := Vector2i(-107, 52) if hero.support_layer == 0 else Vector2i(-75, -55)
	var contact := QuestCast.BELLEVUE_DOOR_RAW + offset
	var target := Movement.native_cell(contact)
	if not sim.walk.is_open_at_support(target.x, target.y, hero.support_ref, hero.support_layer):
		return "The Bellevue door approach is obstructed."
	move_command(target, contact)
	pending_container = {"door_ref": reference, "contact": contact, "support": hero.support_ref, "layer": hero.support_layer}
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
				or is_hostile(id) or actor.native_pursuit.moving() or actor.native_melee.active():
			_wander.erase(id)
			continue
		var handle := str(actor.native_runtime.get("handle", ""))
		if handle.is_empty() and actor.native_runtime.get("origin") != "ambient":
			handle = quest_log.handle_for_actor(id)
		if not _wanderable_handle(handle):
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
	if pending_container.has("door_ref"):
		var request := pending_container
		if hero.support_ref != request["support"] or hero.support_layer != request["layer"]:
			pending_container = {}
			return
		# 81846D0 checks the same-support contact on both native axes.
		var contact: Vector2i = request["contact"]
		var delta := (hero.native_movement.world_position - contact).abs()
		if delta.x > 24 or delta.y > 24:
			if sim.pending_goal == PathWindow.NO_GOAL and not sim.path_window.has_goal():
				pending_container = {}
			return
		pending_container = {}
		var door: Dictionary = native_source_context.get(QuestCast.BELLEVUE_DOOR_KEY, {})
		if door.get("reference", 0) == request["door_ref"]:
			sim.interior.triggers.toggle_bellevue_door(door["trigger_id"], door["reference"])
		return
	if pending_container.has("take"):
		var spot := pending_container
		var cell: Vector2i = spot["cell"]
		if spot != script_hotspot_at(cell, hero.support_layer):
			pending_container = {}
			return
		if not _hotspot_in_reach(hero, cell): return
		pending_container = {}
		var callback: Dictionary = dialogue_runtime.table.procedure(spot["take"])
		if not dialogue_runtime._run_named_event(callback, player_id):
			error = dialogue_runtime.last_error
			return
		var rows: Dictionary = native_source_context[QuestCast.HOTSPOTS]
		rows.erase(cell)
		if rows.is_empty(): native_source_context.erase(QuestCast.HOTSPOTS)
		return
	if pending_container.get("well", false) and hero.support_layer != int(pending_container["layer"]):
		return
	var center := Movement.cell_center(pending_container["cell"])
	if HandMode.raw_distance(hero.native_movement.world_position, center) > CONTAINER_REACH:
		return
	var container := pending_container
	pending_container = {}
	if container.get("model", 0) == HERO_CHEST:
		if hero.support_layer == container["layer"]:
			active_hero_chest = container
			container_opened.emit(str(container["trigger"]))
			hero_chest_opened.emit()
		return
	if container.get("signpost", false):
		if hero.support_layer == container["layer"]:
			var callback: Dictionary = dialogue_runtime.table.procedure(container["kind"])
			if not dialogue_runtime._run_named_event(callback, player_id):
				error = dialogue_runtime.last_error
		return
	if container.get("porto", false):
		if container == porto_door(container["trigger"]) and hero.support_ref == 0 and hero.support_layer == 0:
			sim.interior.triggers.use_porto_door(container["trigger_id"], container["reference"], hero.native_reference)
		return
	var underworld := QuestCast.UNDERWORLD_DOORS.has(container["trigger"])
	if container["trigger"] == QuestCast.REGION22_DOOR_TRIGGER or underworld:
		var live := underworld_door(container["trigger"]) if underworld else region22_door()
		if container != live or hero.support_ref != 0 or hero.support_layer != 0: return
		var store := sim.interior.triggers
		var id: int = container["trigger_id"]
		if (store.state(id) & 0xc000) == 0:
			if store.state(id) & 1: store.close_door(id)
			else: store.open_door(id)
		return
	var problem := _use_well(hero, container) if container.get("well", false) else open_container(container)
	if problem != "":
		error = problem
	elif container.get("single_use", false):
		opened_containers[container["trigger"]] = true


func _use_well(hero: ActorState, well: Dictionary) -> String:
	# BRUNNEN uses strict <50, <90 and >90 on an inclusive 1..100 draw.
	var roll: int = ambient.draw() % 100 + 1
	if roll == 90:
		return ""
	var size := 0 if roll < 50 else (1 if roll < 90 else 2)
	if well["trigger"] != "well:111317" or not campaign.is_empty() or start_class != START_CLASS:
		return _heal(hero, size)
	# BRUNNEN emits type 5056..5058 at CPOS:HERO; 815E344 resolves them to bottles.
	var definition := NativeSourceItems.factory_type(5056 + size)
	var row := _native_items.weapon_row_of(definition)
	if _native_weapons.type_at(row) != definition or native_next_reference >= 0x7fffffff:
		return "The opening well's potion definition is unavailable."
	var staged := _stage_items()
	var raw := hero.native_movement.world_position
	var id := staged.import_record({"definition_id": definition, "source_type": definition,
		"source_ref": native_next_reference, "source_flags": 0x800 if (_native_items.draw_flags(definition) & 0x01000000) else 0,
		"source_relation": hero.support_ref, "native_inline": _native_weapons.native_payload(row),
		"native_modifiers": []}, ItemInstances.Location.GROUND, 0)
	if id == 0: return staged.error
	var reason := staged.set_ground_source(id, Vector3i(raw.x, raw.y, 0), hero.support_layer, hero.support_ref, {})
	if not reason.is_empty(): return reason
	reason = _commit_item_container(hero, staged)
	if reason.is_empty(): _allocate_native_reference()
	return reason

## FillChest (op78) from the container's own procedure, then the shared loot
## producer. Currency remains an owned ground pile until acquired.
## `container` is the startcode opcode-8 record (model, cell, trigger, kind).
func open_container(container: Dictionary) -> String:
	var trigger := str(container["trigger"])
	if trigger == QuestCast.REGION_CHEST_TRIGGER and container != region_chest():
		return "Region7 chest has no current source binding."
	var daemon_chest := trigger in [QuestCast.DAEMON_CHEST_TRIGGER,QuestCast.DAEMON_INNER_CHEST]
	if daemon_chest and container != daemon_opening_chest(trigger):
		return "Daemon opening chest has no current source binding."
	if opened_containers.has(trigger):
		return ""
	var hero := registry.get_actor(player_id)
	var explicit: Array[int] = []
	var value := 0
	var scrolls := 0
	var procedure: Dictionary = dialogue_runtime.table.procedure(str(container["kind"])) \
		if dialogue_runtime != null and not str(container["kind"]).is_empty() else {}
	var callback: Array = ScriptVM.new().decode(dialogue_runtime.code,int(procedure["offset"]),int(procedure["length"])) \
		if not procedure.is_empty() else []
	if daemon_chest:
		if procedure.get("offset") != 1703632 or procedure.get("length") != 31 \
				or callback.size() != 3 or callback[0]["op"] != ScriptVM.OP_SET_VAR_BIT or callback[0]["args"] != [[1,"01"],[11,0]] \
				or callback[1]["op"] != 78 or callback[1]["args"] != [[2,5634]] \
				or callback[2]["op"] != 78 or callback[2]["args"] != [[2,1230]]:
			return "Daemon opening chest lost its authored loot callback."
	if not callback.is_empty():
		for record: Dictionary in callback:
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
	var region_birth := daemon_chest or trigger == QuestCast.REGION_CHEST_TRIGGER
	var position := Movement.cell_center(container["cell"])
	var reference := int(container["reference"]) if region_birth else _allocate_native_reference()
	var source := {"ref": reference, "type": int(container["model"]), "level": hero_level,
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
	if daemon_chest: quest_log.set_var("01",0)
	if region_birth:
		var store := sim.interior.triggers
		var id: int = store.script_trigger_names()[trigger]
		store.set_bits(id, 1)
	if not _emit_generation(ledger, hero.support_ref, Vector2(container["cell"]) + Vector2(0.5, 0.5)):
		return error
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
	var new_tick: bool = sim != null and sim.tick != ambient.last_tick
	if sim != null:
		ambient.advance(sim.tick, sim.last_elapsed, game_active, source_hero != null and source_hero.hp > 0)
		var apparition: Dictionary = native_source_context.get(QuestCast.APPARITION, {})
		if not apparition.is_empty() and apparition_age(apparition, ambient.clock_ms) >= apparition_duration():
			native_source_context.erase(QuestCast.APPARITION)
		if native_source_context.has(VALOR_GROUP_COMPASS) \
				and _valor_compass_expired(native_source_context[VALOR_GROUP_COMPASS], ambient.clock_ms):
			native_source_context.erase(VALOR_GROUP_COMPASS)
		if new_tick and game_active and native_source_context.has(NativeStargate.KEY):
			NativeStargate.advance(native_source_context[NativeStargate.KEY], sim.last_elapsed, _stargate_rng)
		if new_tick and game_active:
			_advance_ground_loot(sim.last_elapsed)
			if pickup_motion != null:
				pickup_motion.advance(sim.last_elapsed)
				if not pickup_motion.pending_control() and pickup_motion.elapsed > float(pickup_motion.control_window(true)["end"]) \
						and pending_pickup_id == NO_PICKUP and native_pending_currency_ref == 0:
					pickup_motion = null
			_advance_region19_morph_fx(sim.last_elapsed)
			var rituals: Array = native_source_context.get("script_cast_effect791", [])
			for j in range(rituals.size() - 1, -1, -1):
				rituals[j]["age"] += sim.last_elapsed * float(rituals[j].get("rate", 100)) * 0.01
				if rituals[j]["selector"] == 3: continue
				var duration := 255.0 / 104.0 if rituals[j]["selector"] == 0 else 10.0
				if rituals[j].get("subtype") == 21:
					# Emission uses cast time; alpha drains at 200/s of unscaled elapsed time.
					duration = 1.7 + (255.0 / 200.0) * float(rituals[j]["rate"]) * 0.01
				if rituals[j]["age"] >= duration: rituals.remove_at(j)
			if rituals.is_empty(): native_source_context.erase("script_cast_effect791")
			var ritual_objects: Dictionary = native_source_context.get("script_ritual_barriers", {})
			for label: String in ritual_objects:
				var object: Dictionary = ritual_objects[label]
				object["age"] += sim.last_elapsed
				if label in [QuestCast.ChapterOne.PORTAL,QuestCast.SECOND_DOWN_GATE] and object.get("closed", false):
					# 84B7646 subtracts accumulated age on each update, not only dt.
					object["scale"] = maxf(0.0, float(object["scale"]) - 0.25 * float(object["age"]))
			if float(ritual_objects.get("chapter15_dust_10", {}).get("age", 0.0)) >= QuestCast.ChapterOne.DUST_END_AT:
				for index in range(10,16): ritual_objects.erase(QuestCast.ChapterOne.dust_handle(index))
			if float(ritual_objects.get(QuestCast.SECOND_DUST_PREFIX + "10", {}).get("age", 0.0)) >= QuestCast.ChapterOne.DUST_END_AT:
				for index in range(10,16): ritual_objects.erase(QuestCast.SECOND_DUST_PREFIX + str(index))
	_after_talk_tick()
	if game_active:
		_complete_mount_approach()
		if source_hero != null and source_hero.native_motion != null \
				and source_hero.native_motion.active == 0 and not _self_dialogue_pending():
			_end_talk_control(source_hero)
			_sync_talk_action()
		_after_source_tick()
		if native_encounter_quest >= 0 and _materialized_cast != _cast_inputs(native_encounter_quest):
			var creation_error := materialize_source_actors(native_encounter_quest)
			if creation_error != "":
				error = creation_error
		_drain_native_events()
		if _collect_mode < 0: _complete_currency_pickup()
		_complete_container_open()
		_wander_tick()
		if new_tick: _advance_calendar()
		_reveal_map()
	else:
		return
	if _collect_mode >= 0:
		_complete_collect_sweep(source_hero)
	else:
		_complete_ground_pickup()

func _complete_ground_pickup() -> void:
	if pending_pickup_id == NO_PICKUP:
		return
	var id := pending_pickup_id
	var i := items.instance(id)
	var hero := registry.get_actor(player_id)
	if i == null or i.location != ItemInstances.Location.GROUND or not _native_alive(hero) \
			or i.source_flags & (0x10 | 0x1000 | 2):
		pending_pickup_id = NO_PICKUP
		pickup_motion = null
		return
	if pickup_motion == null:
		var ready := _pickup_ready(hero, i)
		if ready.has("error"):
			error = str(ready["error"])
			pending_pickup_id = NO_PICKUP
			return
		var ground: Dictionary = i.native_state["ground"]
		var raw: Vector3i = ground["position"]
		if not ready["ready"]:
			if not _retarget_loot(Vector2i(raw.x, raw.y)):
				pending_pickup_id = NO_PICKUP
			return
		_begin_pickup_motion(hero, Vector2i(raw.x, raw.y))
	if not _reached_pickup_contact(): return
	pending_pickup_id = NO_PICKUP
	error = _take_ground_item(i, hero)


func _retarget_loot(point: Vector2i) -> bool:
	var goal := sim.pending_goal if sim.pending_goal != PathWindow.NO_GOAL else sim.path_window.goal_cell()
	if goal == PathWindow.NO_GOAL: return false
	var cell := Movement.native_cell(point)
	if goal != cell: _queue_move(cell, point)
	return true


func _reached_pickup_contact() -> bool:
	if pickup_motion == null or not pickup_animation_enabled: return true
	if pickup_motion.active != 172 or pickup_motion.queued == 172: return false
	var window := pickup_motion.control_window(true)
	# 81846D0 only transfers after the first half, or on its no-animation
	# path. Holding exactly on the halfway boundary must not take the item.
	var duration := pickup_motion._f32(float(window["duration"]))
	var remaining := pickup_motion._f32(float(window["remaining"]))
	return duration > 10.0 or remaining < 0.5 * duration


func _begin_pickup_motion(hero: ActorState, raw: Vector2i, face_target := true) -> void:
	sim.pending_goal_actor_id = ActorRegistry.INVALID_ID
	sim.pending_goal_tick = -1
	sim.pending_goal = PathWindow.NO_GOAL
	sim.point_destination_raw = PathWindow.NO_GOAL
	sim.path_window.clear_goal()
	hero.heading = Vector2.ZERO
	hero.native_movement.stop()
	var direction := raw - hero.native_movement.world_position
	if face_target and direction != Vector2i.ZERO:
		hero.facing = Vector2(direction).normalized()
	var body := hero.native_motion
	if not pickup_animation_enabled or body == null or body.descriptor(172).is_empty():
		pickup_motion = null
		return
	var motion := pickup_motion
	if motion == null:
		motion = ActorMotion.new()
		if not motion.configure(_motion_models, body.model_entry, body.weapon_mode, body.mode,
				body.game_speed, hero.native_movement.actor_multiplier).is_empty() \
				or not motion.restore(body.snapshot()).is_empty():
			return
	if motion.active == 0:
		motion._replace(172, 1.0, 1)
		motion._sample_initial()
	else:
		motion.blend_pickup(hero.native_movement.percentage)
	pickup_motion = motion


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
	var world_bytes := var_to_bytes(native_state)
	if world_bytes.size() > ActorState.MAX_SOURCE_BYTES:
		error = ActorState.WORLD_SIZE_ERROR
		return {}
	snap["native_world"] = world_bytes.hex_encode()
	snap["script_lifetime"] = {"game_active": game_active, "requests": _dialogue_requests.duplicate(true),
		"talk": _talk_command().snapshot(), "pending_pickup_id": pending_pickup_id}
	if pickup_motion != null:
		snap["script_lifetime"]["pickup_motion"] = pickup_motion.snapshot()
	if _collect_mode >= 0:
		snap["script_lifetime"]["collect"] = {"mode": _collect_mode, "reaching": _collect_reaching,
			"tried": _collect_tried.keys()}
	snap["hero_level"] = hero_level
	snap["hero_xp"] = hero_xp
	snap["hero_skill_points"] = hero_skill_points
	snap["hero_gold"] = hero_gold
	snap["opened_containers"] = opened_containers.keys()
	snap["day_seconds"] = day_seconds
	snap["weather_seconds"] = weather_seconds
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
	var weather: Variant = snap.get("weather_seconds", 0.0)
	if not (weather is float or weather is int) or not is_finite(float(weather)) or weather < 0.0:
		return "Invalid saved weather clock"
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
	if not lifetime is Dictionary or lifetime.size() != 4 + int(lifetime.has("pickup_motion")) + int(lifetime.has("collect")) \
			or not lifetime.get("game_active") is bool or not lifetime.get("requests") is Array \
			or not lifetime.get("talk") is Dictionary or lifetime["talk"].size() != 10 \
			or not _save_integer(lifetime.get("pending_pickup_id"), 0, 9007199254740991) \
			or not snap.get("actors") is Array:
		return "save is missing source command lifetime state"
	var saved_collect: Variant = lifetime.get("collect", {})
	var collect_tried: Dictionary[int, bool] = {}
	if lifetime.has("collect"):
		if not saved_collect is Dictionary or saved_collect.size() != 3 \
				or not _save_integer(saved_collect.get("mode"), 0, 2) or not saved_collect.get("reaching") is bool \
				or not saved_collect.get("tried") is Array:
			return "invalid saved Collect All command"
		for id: Variant in saved_collect["tried"]:
			if not _save_integer(id, -2147483647, 9007199254740991) or id == 0 or collect_tried.has(int(id)):
				return "invalid saved Collect All approach exclusion"
			collect_tried[int(id)] = true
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
	var encoded: Variant = snap.get("native_world")
	if encoded is String and encoded.length() > 2 * ActorState.MAX_SOURCE_BYTES: return ActorState.WORLD_SIZE_ERROR
	var world_state: Variant = ActorState.decode_source_data(encoded)
	if not world_state is Dictionary or not world_state.get("equipment_revisions") is Dictionary:
		return "native source equipment revision map is malformed"
	# Retired profiles are validated inside _validate_native_world too. Their
	# staged item owner must already carry the saved revision history; live
	# items are not replaced until the whole candidate is admitted.
	restored_items.equipment_revisions = world_state["equipment_revisions"].duplicate()
	var valor_factions := {}
	var valor_callback_repairs: Array[Dictionary] = []
	var world_error := _validate_native_world(world_state, snap, restored_items, valor_factions, valor_callback_repairs)
	if world_error != "": return world_error
	if start_class == "type_npc_daemonin" and campaign.is_empty() and not world_state["context"].has("corpse_environment"):
		# Legacy Daemon saves could not schedule HQANIM_02, but do retain time of day.
		var native := preload("res://world/native_corpse_environment.gd")
		var calendar: Dictionary = native.new_game(install)
		if calendar.has("error"): return str(calendar["error"])
		var legacy_time := fposmod(float(snap.get("day_seconds",28800.0))-28800.0,86400.0)
		calendar = native.advance(calendar["state"],legacy_time / 24.0)
		if calendar.has("error"): return str(calendar["error"])
		world_state["context"]["corpse_environment"] = calendar["state"]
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
	var restored_pickup_motion: ActorMotion
	if lifetime.has("pickup_motion"):
		var state: Variant = lifetime["pickup_motion"]
		if not state is Dictionary or not ((state.get("active") == 172 and state.get("active_repetitions") == 1) \
				or (state.get("queued") == 172 and state.get("queued_repetitions") == 1)) \
				or not _save_integer(state.get("weapon_mode"), 0, 255) or not _save_integer(state.get("mode"), 0, 255):
			return "saved pickup lost its one-shot motion 172 control"
		var staged_motion: Variant = _restore_motion({"native_type": _hero_type_for_source()}, state)
		if not staged_motion is ActorMotion: return str(staged_motion.get("error", "saved pickup motion is unavailable"))
		var motion_error: String = staged_motion.restore(state)
		if not motion_error.is_empty(): return motion_error
		restored_pickup_motion = staged_motion
	if not saved_collect.is_empty() and (int(lifetime["pending_pickup_id"]) != 0 and int(world_state["pending_currency_ref"]) != 0
			or saved_collect["reaching"] and (restored_pickup_motion == null
				or int(lifetime["pending_pickup_id"]) == 0 and int(world_state["pending_currency_ref"]) == 0)):
		return "saved Collect All reach lost its target/control"
	var corrected_life := {}
	var retained_ids := {}
	var metadata_error := _validate_restored_profile(snap, restored_items, world_state, corrected_life, retained_ids, valor_factions)
	if metadata_error != "":
		return metadata_error
	var layout_error := InventoryGrid.arrange(restored_items, int(snap["player_id"]), _native_items, _native_weapons)
	if layout_error.is_empty():
		layout_error = InventoryGrid.arrange(restored_items, int(snap["player_id"]), _native_items, _native_weapons, ItemInstances.Location.HERO_CHEST)
	if not layout_error.is_empty():
		return layout_error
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
			if not _save_integer(support, 0, 0xffffffff) or not _save_integer(layer, 0, 15):
				return "save has an unresolved authored actor support identity"
			if sim.interior.support_is_valid(int(support), int(layer)): continue
			# Native insertion can set a nonfocus actor's child relation without
			# changing its layer byte. Re-derive it from the actual mounted cell.
			var movement: Variant = actor.get("native_movement")
			if layer != 0 or actor.get("id") == snap.get("player_id") \
					or not movement is Dictionary or movement.get("positioned") != true \
					or not _save_integer(actor.get("native_type"), 1, 0xffffffff):
				return "save has an unresolved authored actor support identity"
			var raw: Variant = movement.get("world_position")
			if not raw is Array or raw.size() != 2 or not _save_integer(raw[0], 0, 0x7fffffff) \
					or not _save_integer(raw[1], 0, 0x7fffffff) or support != sim.interior.initial_support_ref(
						Movement.native_cell(Vector2i(int(raw[0]), int(raw[1]))), int(actor["native_type"]), 0):
				return "save has an unresolved authored actor support identity"
	# SaveState validates its own fragment contract; the session owns the
	# composite version. Normalize the copy handed down so the fragment
	# validator sees its own version, never the composite's.
	var fragment: Dictionary = snap.duplicate()
	fragment["schema"] = SaveState.SCHEMA
	if not corrected_life.is_empty():
		fragment["actors"] = _replace_saved_actors(fragment["actors"], corrected_life)
		world_state["retired_actors"] = _replace_saved_actors(world_state["retired_actors"], corrected_life)
	var session := _as_session_dict()
	var callbacks: Array = world_state["callbacks"]
	valor_callback_repairs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["source_ref"] < b["source_ref"])
	for repair: Dictionary in valor_callback_repairs:
		var insertion := callbacks.size()
		for i in callbacks.size():
			if callbacks[i]["source_ref"] > repair["source_ref"]:
				insertion = mini(insertion, i)
			elif callbacks[i]["procedure"] == repair["procedure"]:
				# An earlier guard is the lower bound even if unrelated rows are out of order.
				insertion = i + 1
		callbacks.insert(insertion, repair)
	var err := SaveState.restore(fragment, session)
	if err != "":
		return err
	items = restored_items
	# The registry was replaced by the committed fragment; only its live
	# retained actors own the retirement markers.
	_legacy_hand_retire_ids = retained_ids
	if staged_source_adapter != null:
		_source_item_adapter = staged_source_adapter
		_source_item_context_pending.clear()
		native_definition_metadata = Callable(_source_item_adapter, "definition")
	player_id = int(session["player_id"])
	_restore_native_world(world_state)
	_sector_current = sector_state["current"]
	_sector_visited = sector_state["visited"]
	if not native_source_context.has(REGION_DISCOVERY):
		# Older saves recorded only successful sector arrivals. Preserve the
		# markers they exposed once, rather than deriving discovery every draw.
		var migrated := {}
		for sector: Vector2i in _sector_visited:
			var physical := map_region(sector)
			if physical >= 0: migrated[physical] = true
		native_source_context[REGION_DISCOVERY] = migrated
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
	weather_seconds = float(weather)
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
	_materialized_cast = Vector4i(-1, -1, -1, -1)
	active_hero_chest = {}
	var p := registry.get_actor(player_id)
	game_active = lifetime["game_active"]
	_dialogue_requests.clear()
	for request: Dictionary in lifetime["requests"]:
		_dialogue_requests.append({"definition": str(request["definition"]), "owner_id": int(request["owner_id"]), "handle": str(request["handle"])})
	_talk_command().restore(lifetime["talk"], lifetime_ids)
	_collect_mode = int(saved_collect.get("mode", -1))
	_collect_reaching = bool(saved_collect.get("reaching", false))
	_collect_tried = collect_tried
	pending_pickup_id = int(lifetime["pending_pickup_id"])
	pickup_motion = restored_pickup_motion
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
		sync_remote_valor_listener(actor, p)
		var arts: Variant = actor.native_runtime.get("combat_arts") if actor != null else null
		if arts is Array and arts.any(func(art: Dictionary) -> bool: return not art.has("remaining")):
			actor.native_profile_revision = -1
			var refresh_error := _refresh_actor_profile(actor)
			if refresh_error != "":
				return refresh_error
	if p != null:
		# The persisted cache was validated separately; recovery must tick the same rows.
		if p.native_profile.has("combat_arts"):
			p.native_profile["combat_arts"] = p.native_runtime["combat_arts"]
		player_cell = p.cell
		player_hp = p.hp
		player_hp_max = p.hp_max
	_merchant_window_reference = 0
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

## Exact derived-cache upgrades may increase maximum HP but never change life.
static func _can_upgrade_life(row: Dictionary, maximum: int) -> bool:
	return _save_integer(row["hp_max"], 1, maximum - 1) \
		and _save_integer(row.get("hp"), 0, int(row["hp_max"]))


static func _row_with_current_maximum(row: Dictionary, profile: Dictionary) -> Dictionary:
	var upgraded := row.duplicate()
	var source: Dictionary = row["native_source"].duplicate()
	source["profile"] = var_to_bytes(profile).hex_encode()
	upgraded["native_source"] = source
	upgraded["hp_max"] = profile["hp_max"]
	return upgraded


## A legacy classifier row staged for commit: corrected runtime mode/ranged,
## corrected profile, and the motion control's current weapon_mode. Life was
## verified unchanged, so hp/hp_max ride as saved. Null runtime/profile keeps
## the saved encoding (scripted-NPC rows carry only the motion correction).
static func _row_with_current_mode(row: Dictionary, runtime: Variant,
		profile: Variant, mode: int) -> Dictionary:
	var corrected := row.duplicate()
	var source: Dictionary = row["native_source"].duplicate()
	if runtime is Dictionary:
		source["runtime"] = var_to_bytes(runtime).hex_encode()
	if profile is Dictionary:
		source["profile"] = var_to_bytes(profile).hex_encode()
	corrected["native_source"] = source
	if row.get("native_motion") is Dictionary:
		var motion: Dictionary = row["native_motion"].duplicate()
		motion["weapon_mode"] = mode
		corrected["native_motion"] = motion
	return corrected

static func _replace_saved_actors(rows: Array, replacements: Dictionary) -> Array:
	var result := rows.duplicate()
	for i in result.size():
		var id := int(result[i]["id"])
		if replacements.has(id):
			result[i] = replacements[id]
	return result


func _validate_restored_profile(snap: Dictionary, incoming_items: ItemInstances, world: Dictionary,
		corrected_life: Dictionary, retained_ids: Dictionary, valor_factions: Dictionary) -> String:
	if not snap.get("actors") is Array or not _save_integer(snap.get("hero_level"), 1, 65535):
		return "saved hero's native actor or level is unavailable"
	# An empty registry has no native actor metadata to mount. Each real actor
	# below still requires its exact mounted creature, balance and equipment.
	if not snap["actors"].is_empty():
		_open_native_readers()
	var retired_by_id: Dictionary[int, bool] = {}
	var live_count: int = snap["actors"].size()
	var all_actors: Array = snap["actors"].duplicate()
	all_actors.append_array(world["retired_actors"])
	for i in all_actors.size():
		var incoming: Variant = all_actors[i]
		if not incoming is Dictionary or not _save_integer(incoming.get("id"), 1, 9007199254740991):
			return "saved native actor identity is invalid"
		retired_by_id[int(incoming["id"])] = i >= live_count
	for instance: ItemInstances.Instance in incoming_items.all_instances():
		if instance.location in [ItemInstances.Location.INVENTORY, ItemInstances.Location.EQUIPPED] \
				and not retired_by_id.has(instance.owner_id):
			return "saved item belongs to an absent actor"
	var npc_hands := {}
	var npc_legacy_hands := {}
	var source_actors := {}
	for source: Dictionary in snap["ambient_source"]["actors"]:
		source_actors[int(source["actor_id"])] = source
	var dialogue: Variant = snap.get("dialogue")
	if dialogue is Dictionary:
		for binding: Dictionary in dialogue["cast_bindings"].values():
			var id := int(binding["actor_id"])
			# Removal ends live dispatch, not the tombstone's authored hand binding.
			if id == 0 or (binding["deleted"] and not retired_by_id.get(id, false)):
				continue
			var hands := _equipment_mode(int(binding["main"]), int(binding["off"]))
			if not bool(hands.get("ok", false)):
				return "saved NPC equipment definition is unavailable"
			if npc_hands.has(id) and npc_hands[id] != int(hands["mode"]):
				return "saved NPC equipment bindings disagree"
			npc_hands[id] = int(hands["mode"])
			npc_legacy_hands[id] = _hand_mode.legacy_equipped_mode(int(binding["main"]), int(binding["off"]))
	for incoming: Variant in all_actors:
		if not incoming is Dictionary:
			return "saved native actor is invalid"
		var type: Variant = incoming.get("native_type")
		var movement: Variant = incoming.get("native_movement")
		var motion: Variant = incoming.get("native_motion")
		var source_runtime: Variant = ActorState.decode_source_data(incoming.get("native_source", {}).get("runtime"))
		var mirror: bool = _save_integer(type,1,Sacred.Weapons.MAX_TYPE) and source_runtime is Dictionary \
			and ActorStats.is_daemon_mirror(int(type),source_runtime) and quest_log.owns_class_opening("type_npc_daemonin")
		if not _save_integer(type, 1, Sacred.Weapons.MAX_TYPE) or (not _native_creatures.has(int(type)) and not mirror) \
				or not movement is Dictionary or Movement.validate(movement) != "":
			return "saved actor's native creature/movement inputs are invalid"
		var valor_faction: int = valor_factions.get(int(incoming["id"]), 0)
		if motion == null and source_runtime is Dictionary and source_runtime.has("motion_admission_error"):
			var source_error := _validate_native_actor_profile(incoming, snap, incoming_items, corrected_life, retained_ids, valor_faction)
			if source_error != "": return source_error
			continue
		var speeds := Vector2i(100,200) if mirror else _native_creatures.speed(int(type))
		if movement["walk_speed"] != speeds.x or movement["run_speed"] != speeds.y \
				or movement["creature_flags"] != _native_creatures.flags_of(int(type)) \
				or movement["game_speed"] != _native_balance.f32(1792) \
				or movement["actor_multiplier"] != 1.0:
			return "saved movement differs from mounted creature/balance metadata"
		if not motion is Dictionary or Common.float64_value(motion.get("multiplier")) != 1.0:
			return "saved qualified actor lacks its actual native control/multiplier"
		var source_profile_error := _validate_native_actor_profile(incoming, snap, incoming_items, corrected_life, retained_ids, valor_faction)
		if source_profile_error != "": return source_profile_error
		if int(incoming.get("id", 0)) == int(snap["player_id"]):
			# The source profile above already validates native movement and hand mode.
			var set_flags := int(incoming.get("native_flags", 0))
			if source_runtime is Dictionary and (int(source_runtime.get("flags512", 0)) & 4) != 0:
				set_flags &= ~2 # The validated horse has no equipped set contributors.
			var counts := _derive_set_counts(incoming_items, int(snap["player_id"]), set_flags)
			if counts.has("error"): return str(counts["error"])
			if counts["counts"] != PackedByteArray(snap["ambient_source"]["hero_set_counts"]):
				return "saved set-count cache disagrees with actual equipped/socketed ownership"
		elif source_actors.has(int(incoming["id"])):
			var source: Dictionary = source_actors[int(incoming["id"])]
			var profile := _ambient_profile(int(type), int(source["level"]), int(snap["ambient_source"]["difficulty"]))
			if profile.has("error"):
				return str(profile["error"])
			var checked: Dictionary = corrected_life.get(int(incoming["id"]), incoming)
			if int(source["source_class"]) != _ambient_class_of(int(type)) \
					or checked.get("hp_max") != profile["hp_max"] \
					or movement["percentage"] != profile["movement"] \
					or incoming.get("hp") != source["life1232"]:
				return "saved ambient body disagrees with its owned level/life/class profile"
			# Same rule as the hero branch: the hand mode is derived from durable
			# equipment, never taken from saved control metadata. The unarmed
			# ambient body has no hands and a MakeGroup pool birth exactly one.
			var probe := ActorState.new()
			probe.id = int(incoming["id"])
			probe.native_type = int(type)
			var durable := _native_equipment(probe, incoming_items)
			if durable.has("error"):
				return str(durable["error"])
			if int(motion.get("weapon_mode", 0)) != int(durable["hand"]["mode"]):
				return "saved ambient hand mode disagrees with its durable equipment"
		elif npc_hands.has(int(incoming["id"])):
			# CreateNPC operands are in declaration order, not worn slot order.
			# Source actors were validated against owned slots above; only
			# unmapped actors need the cast binding as their equipment authority.
			if int(incoming["native_source"]["reference"]) == 0:
				var id := int(incoming["id"])
				if int(motion.get("weapon_mode", 0)) != int(npc_hands[id]):
					# A pre-correction classifier save: the saved mode must be the
					# exact legacy derivation of the same binding, then the corrected
					# mode is staged with the row, never a live mutation.
					if int(motion.get("weapon_mode", 0)) != int(npc_legacy_hands[id]) \
							or int(npc_hands[id]) == int(npc_legacy_hands[id]):
						return "saved scripted NPC hand mode disagrees with its durable equipment binding"
					corrected_life[id] = _row_with_current_mode(incoming, null, null, int(npc_hands[id]))
		else:
			# Neither the hero, an ambient source, nor a scripted NPC: the snapshot
			# carries no durable equipment for this actor, so a nonzero hand mode
			# cannot be derived and must not be trusted.
			if int(motion.get("weapon_mode", 0)) != 0:
				return "saved hand mode has no durable equipment to derive it from"
	# Retired rows are not in the live registry; their marker would be inert.
	for id: Variant in retained_ids.keys():
		if retired_by_id.get(int(id), false):
			retained_ids.erase(id)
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
	var items: Sacred.Items = Sacred.Items.shared(install_path.path_join("pak/items.pak"))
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

## Callers have separately admitted the reciprocal pair and absent saddle.
func _unsaddled_mount_profile(type: int, level: int, difficulty: int,
		equipment: Dictionary, inputs: Dictionary, horse: bool) -> Dictionary:
	var stats := inputs.duplicate()
	stats["linked_ref"] = 0
	var profile := ActorStats.native_profile(_native_creatures, type, level, _native_balance,
		difficulty, equipment["equipped"], stats)
	if not horse or profile.has("error"):
		return profile
	var baseline := ActorStats.authored_horse_movement(_native_balance, inputs["creation_tags"])
	if baseline.has("error"):
		return baseline
	profile["movement"] = baseline["movement"]
	return profile


const SCRIPT_STABLE := "script_stable_31220"
const SCRIPT_PIRATE_STABLE := "script_pirate_stable_31220"
const SOURCE_STABLES := {
	SCRIPT_STABLE: [368898,369006,301,1,1],
	SCRIPT_PIRATE_STABLE: [57696,57731,226,40,9],
}

## 824F354: tag99 binds the named keeper, registers a stable entry and sets sale state.
func prepare_scripted_stable(placements: Array, key: String) -> Dictionary:
	var spec: Array = SOURCE_STABLES[key]
	var horse: ActorState
	var knight: ActorState
	for actor: ActorState in placements:
		var offset: int = actor.native_runtime.get("source_offset", -1)
		if offset == spec[0]: knight = actor
		elif offset == spec[1]: horse = actor
	if not _native_alive(horse) or not _native_alive(knight) or horse.native_type != 551 or knight.native_type != spec[2] \
			or horse.native_runtime.get("horse_relation1384", 0) != 0 \
			or knight.native_runtime.get("horse_relation1384", 0) != 0 \
			or horse.native_motion != null or (int(horse.native_runtime["flags512"]) & 0x1c) != 0 \
			or native_source_context.has(key):
		return {}
	var inputs := horse.native_runtime.duplicate()
	inputs["flags500"] = (int(inputs["flags500"]) | 0x80000) & ~0x200
	inputs["flags"] = horse.native_flags | 0x80000
	inputs["level"] = spec[3]
	inputs["default_level"] = false
	inputs["horse_relation1384"] = knight.native_reference
	var profile := ActorStats.native_profile(_native_creatures, horse.native_type, spec[3], _native_balance,
		ambient.difficulty, [], inputs)
	if profile.has("error"): return {}
	inputs["combat_arts"] = profile["combat_arts"]
	inputs["hp_cache"] = profile["hp_max"]
	var row := {"horse": horse.native_reference, "keeper": knight.native_reference, "body": horse.native_type,
		"level": spec[3], "xp_class": spec[4], "position": horse.native_movement.world_position,
		"layer": horse.support_layer, "saddle": 0, "holding_ms": 170000 if knight.native_runtime["flags500"] & 0x4000 else 160000}
	return {"key":key, "row":row, "runtime":inputs, "profile":profile, "horse_id":horse.id, "keeper_id":knight.id}


func commit_scripted_stable(plan: Dictionary) -> bool:
	var row: Dictionary = plan["row"]
	var horse := registry.get_actor(plan["horse_id"])
	var knight := registry.get_actor(plan["keeper_id"])
	if not _native_alive(horse) or not _native_alive(knight) \
			or horse.native_reference != row["horse"] or knight.native_reference != row["keeper"] \
			or horse.native_runtime.get("horse_relation1384", 0) != 0 \
			or knight.native_runtime.get("horse_relation1384", 0) != 0 \
			or native_source_context.has(plan["key"]):
		return false
	horse.native_runtime = plan["runtime"]
	horse.native_profile = plan["profile"]
	horse.native_flags = horse.native_runtime["flags"]
	horse.native_profile_level = row["level"]
	horse.hp_max = horse.native_profile["hp_max"]
	horse.hp = horse.hp_max
	knight.native_runtime["horse_relation1384"] = horse.native_reference
	native_source_context[plan["key"]] = row
	return true


func _refresh_actor_profile(actor: ActorState) -> String:
	if actor.native_runtime.is_empty():
		return "actor lacks its creation-origin native runtime"
	var level := hero_level if actor.id == player_id else int(actor.native_runtime["level"])
	var ambient_actor: bool = actor.native_runtime.get("origin") == "ambient"
	var combat_profile := ambient_actor and _hostile_to_hero(actor)
	if actor.native_profile_revision == items.equipment_revision(actor.id) \
			and actor.native_profile_level == level and not actor.native_profile.is_empty() \
			and (not combat_profile or actor.native_profile.has("flags500")):
		return ""
	var pool_birth := ambient_actor and actor.native_runtime.has("equip_offset")
	if ambient_actor and not combat_profile and not pool_birth:
		var profile := _ambient_profile(actor.native_type, level)
		if profile.has("error"): return str(profile["error"])
		actor.native_profile = profile.duplicate(true)
		actor.native_profile_revision = items.equipment_revision(actor.id)
		actor.native_profile_level = level
		return ""
	var equipment := _native_equipment(actor)
	if equipment.has("error"):
		return str(equipment["error"])
	# A retained legacy control owns its in-flight action: a routine refresh
	# (its revision was invalidated mid-action) must not swap the live
	# motion/queue or profile under it. Retirement re-derives at quiescence.
	if actor.native_melee.active() and actor.native_motion != null \
			and int(equipment["hand"]["mode"]) != actor.native_motion.weapon_mode:
		return ""
	var inputs := _profile_inputs(actor, equipment)
	if pool_birth and int(equipment["first"]) == 0:
		# Disarm releases the original owned instance but not the actor's group.
		for field: String in ["equip_offset", "equip_proc", "equip_fill", "equip_pool", "equip_cell", "equip_level"]:
			inputs.erase(field)
	var profile := ActorStats.native_profile(_native_creatures, actor.native_type, level,
		_native_balance, ambient.difficulty, equipment["equipped"], inputs)
	if profile.has("error"):
		return str(profile["error"])
	if ambient_actor:
		# Keep the population owner's spawn life and movement contract; the
		# full derived profile supplies the missing ordinary combat fields.
		var birth := _ambient_profile(actor.native_type, level)
		if birth.has("error"): return str(birth["error"])
		profile["hp_max"] = birth["hp_max"]
		profile["movement"] = birth["movement"]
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


func prepare_region19_retype(actor_id: int, offset: int) -> Dictionary:
	var actor := registry.get_actor(actor_id)
	if not _native_alive(actor) or actor.native_type != 646 or actor.native_reference <= 16 \
			or actor.native_runtime.get("origin") != "authored" \
			or actor.native_runtime.get("handle") != "res:17236" \
			or actor.native_runtime.get("source_offset") != 472894 \
			or actor.native_runtime.get("class") != 3 or actor.native_runtime.get("multiplayer") != false \
			or actor.native_movement.state252 != 0 or actor.native_runtime.get("state336") != 0 \
			or actor.native_movement.linked_ref != 0 or actor.support_ref != 0 \
			or (int(actor.native_runtime["flags500"]) & 0x80000) != 0 \
			or not actor.native_runtime["effects"].is_empty() or not actor.native_runtime["combat_arts"].is_empty():
		return {}
	var equipment := _native_equipment(actor)
	if equipment.has("error") or not equipment["equipped"].is_empty(): return {}
	var cell := Movement.native_cell(actor.native_movement.world_position)
	var sector := cell / Sacred.SECT
	var metadata := _native_sectors.ambient_metadata(sector)
	if not metadata.get("present", false): return {}
	# 822165A calls 81F4118(1,0,0); the unlinked actor uses the
	# difficulty offsets and occupied-sector cap.
	var index := Sacred.Balance.difficulty_index(ambient.difficulty)
	var level := maxi(1, int((1.0 + float(_native_balance.i32(4540 + 4 * index) & 0xffffffff) \
		* 0.0099999998) * (1 + _native_balance.i32(1932 + 4 * index)) + _native_balance.i32(4564 + 4 * index) + 0.5))
	var high := _ambient_environment_values(sector, metadata).z
	level = mini(level, _native_balance.i32(2448 + 4 * index) + high)
	if level <= 0: return {}
	var replacement := ActorState.new()
	replacement.id = actor.id
	replacement.native_reference = actor.native_reference
	replacement.native_flags = (actor.native_flags & ~0x1000) | 0x04000200
	replacement.facing = actor.facing
	replacement.cell = actor.cell
	replacement.native_movement.bind_native_position(actor.native_movement.world_position, actor.facing)
	var inputs := _profile_inputs(actor, equipment)
	inputs["flags"] = replacement.native_flags
	inputs["level"] = level
	inputs["default_level"] = false
	inputs["retype_offset"] = offset
	var profile := ActorStats.native_profile(_native_creatures, 45, level, _native_balance,
		ambient.difficulty, equipment["equipped"], inputs)
	if profile.has("error") or not _configure_native_actor(replacement, 45, int(profile["movement"]), 1, 0, 0).is_empty():
		return {}
	inputs.erase("art_definitions")
	inputs.erase("art_skill_targets")
	inputs["hp_cache"] = profile["hp_max"]
	inputs["combat_arts"] = profile["combat_arts"]
	return {"actor": actor, "replacement": replacement, "runtime": inputs, "profile": profile}


func commit_region19_retype(plan: Dictionary) -> bool:
	if plan.is_empty(): return false
	var actor: ActorState = plan["actor"]
	if registry.get_actor(actor.id) != actor or actor.native_type != 646: return false
	var replacement: ActorState = plan["replacement"]
	actor.native_type = replacement.native_type
	actor.native_flags = replacement.native_flags
	actor.native_movement = replacement.native_movement
	actor.native_motion = replacement.native_motion
	actor.native_runtime = plan["runtime"]
	actor.native_profile = plan["profile"]
	actor.native_profile_revision = items.equipment_revision(actor.id)
	actor.native_profile_level = actor.native_runtime["level"]
	actor.hp_max = actor.native_profile["hp_max"]
	actor.hp = actor.hp_max
	return true

func prepare_region19_morph(retype: Dictionary, offset: int, staged: RefCounted) -> Dictionary:
	if retype.is_empty() or not region19_surface_sampler.is_valid() or native_source_context.has(REGION19_MORPH_FX) \
			or native_next_reference >= 0x7ffffffd: return {}
	var original: ActorState = retype["actor"]
	var body: ActorState = retype["replacement"]
	var inputs: Dictionary = retype["runtime"].duplicate()
	if inputs.get("flags500") != 0 or (int(inputs["flags512"]) & 0x40000) != 0: return {}
	var hero := registry.get_actor(player_id)
	if not _native_alive(hero) or _source_event_adapter == null \
			or _source_event_adapter._hostility(original, hero).get("hostile") != false: return {}
	var raw := body.native_movement.world_position
	var cell := Movement.native_cell(raw)
	var grid := sim.interior.cell_data(cell, 0)
	if grid.size() < Sacred.CELL: return {}
	var height := PlayerView.NativeActorShadow.support_height_native(raw, grid, 0, 0.0)
	var xy := PlayerView.NativeActorShadow.lattice_to_native(Vector2(raw))
	var origin := Vector3(xy.x, xy.y, height)
	if not origin.is_finite(): return {}
	var surface: Dictionary = region19_surface_sampler.call(install, _motion_models, _native_items, body, height)
	if not surface.get("ok", false):
		quest_log.fill_error = str(surface.get("error", "FX856 did not get a posed surface"))
		return {}
	var points: PackedVector3Array = surface["positions"]
	for i in points.size(): points[i] += origin
	var rng_before: int = staged.rng_state
	var burst := NativeMorphBurst.from_surface(points, height, staged.draw)
	if burst.is_empty(): return {}
	inputs["class"] = 2
	inputs["flags500"] = 0x80001 # tag18 wake flag, tag31 link and level1
	inputs["flags512"] = int(inputs["flags512"]) & ~0x40
	inputs["level"] = 1
	inputs["primary_clock520"] = inputs["primary_interval516"]
	inputs["dialogue581"] = 0
	inputs["action96"] = 11
	inputs["action104"] = 0.0
	inputs["morph_state_offset"] = offset
	inputs["hostile_to_current_hero"] = _native_factions.hostile(2, int(hero.native_runtime["class"]))
	var profile := ActorStats.native_profile(_native_creatures, 45, 1, _native_balance, ambient.difficulty, [], inputs)
	if profile.has("error"): return {}
	inputs["hp_cache"] = profile["hp_max"]
	return {"actor": original, "runtime": inputs, "profile": profile, "raw": raw, "origin": origin,
		"burst": burst, "rng_before": rng_before, "rng_after": staged.rng_state, "next_ref": native_next_reference}


func commit_region19_morph(plan: Dictionary) -> bool:
	var actor: ActorState = plan["actor"]
	if actor.native_type != 45 or actor.native_runtime.get("class") != 3 \
			or ambient.rng_state != plan["rng_before"] or native_next_reference != plan["next_ref"]: return false
	if not dialogue_runtime.bind_dialogue("res:17236", 0): return false
	actor.native_runtime = plan["runtime"]
	actor.native_profile = plan["profile"]
	actor.native_profile_level = 1
	actor.hp_max = actor.native_profile["hp_max"]
	actor.hp = actor.hp_max
	actor.native_movement.substate254 = 1
	ambient.rng_state = plan["rng_after"]
	var sigil_ref := _allocate_native_reference()
	var burst_ref := _allocate_native_reference()
	var raw: Vector2i = plan["raw"]
	native_source_context[REGION19_MORPH_FX] = {"actor": actor.id, "raw": raw, "origin": plan["origin"],
		"sigil_ref": sigil_ref, "burst_ref": burst_ref,
		"sigil": NativeMorphSigil.initial(), "burst": plan["burst"]}
	quest_log.effects.append({"kind": "Region19MorphSound", "ref": sigil_ref, "x": raw.x, "y": raw.y})
	return true


func _advance_region19_morph_fx(seconds: float) -> void:
	var fx: Dictionary = native_source_context.get(REGION19_MORPH_FX, {})
	if fx.is_empty(): return
	if not fx["sigil"].is_empty() and not NativeMorphSigil.advance(fx["sigil"], seconds):
		fx["sigil"] = {}
	if not fx["burst"].is_empty() and not NativeMorphBurst.advance(fx["burst"], seconds):
		fx["burst"] = {}
	if fx["sigil"].is_empty() and fx["burst"].is_empty():
		native_source_context.erase(REGION19_MORPH_FX)


func _validate_region19_morph_fx(row: Variant, actors: Dictionary, runtimes: Dictionary,
		references: Dictionary, next_reference: int) -> bool:
	if not SaveState._keys(row, ["actor", "raw", "origin", "sigil_ref", "burst_ref", "sigil", "burst"]) \
			or not row["actor"] is int or not actors.has(row["actor"]) \
			or not runtimes.get(row["actor"], {}).has("morph_state_offset") \
			or not row["raw"] is Vector2i or not Rect2i(0, 0, 6400, 6400).has_point(Movement.native_cell(row["raw"])) \
			or not row["origin"] is Vector3 or not row["origin"].is_finite() \
			or not row["sigil"] is Dictionary or not row["burst"] is Dictionary \
			or (row["sigil"].is_empty() and row["burst"].is_empty()) \
			or (not row["sigil"].is_empty() and not NativeMorphSigil.valid(row["sigil"])) \
			or (not row["burst"].is_empty() and not NativeMorphBurst.valid(row["burst"])) \
			or not row["sigil_ref"] is int or not row["burst_ref"] is int \
			or row["sigil_ref"] <= 16 or row["burst_ref"] != row["sigil_ref"] + 1 or row["burst_ref"] >= next_reference \
			or references.has(row["sigil_ref"]) or references.has(row["burst_ref"]):
		return false
	references[row["sigil_ref"]] = true
	references[row["burst_ref"]] = true
	return true


func _prepare_companion_recruitment(actor_id: int, type: int) -> Dictionary:
	var hero := registry.get_actor(player_id)
	var actor := registry.get_actor(actor_id)
	if not _native_alive(actor) or not _native_alive(hero) or actor.native_type != type \
			or hero.native_reference < 1 or hero.native_reference > 16 or actor.native_motion == null \
			or not actor.native_movement.ready() or actor.native_runtime["owner_ref"] != 0:
		return {}
	var relations: PackedInt32Array = hero.native_runtime["relations924"]
	if relations.has(actor.native_reference) or relations.size() >= 99: return {}
	var equipment := _native_equipment(actor)
	if equipment.has("error"): return {}
	# 819EFC2 sets the final level from 81A7C26 and the live sector cap.
	var index := Sacred.Balance.difficulty_index(ambient.difficulty)
	var sector := Movement.native_cell(actor.native_movement.world_position) / Sacred.SECT
	var cache: Dictionary = ambient.sectors.get(sector, {})
	var high := int(cache.get("spawn_level_high", 0))
	if type == 679 and high <= 0:
		_mount_source_levels()
		high = maxi(0,_source_levels.band_at_cell(Movement.native_cell(actor.native_movement.world_position)).y)
	var cap := _native_balance.i32(2448 + 4 * index) + high
	var level := mini(cap, maxi(1, int((1.0 + float(_native_balance.i32(4540 + 4 * index) & 0xffffffff) \
		* 0.0099999998) * hero_level + _native_balance.i32(4564 + 4 * index) + 0.5)))
	if (high <= 0 and type != 679) or level <= 0: return {}
	var inputs := _profile_inputs(actor, equipment)
	inputs["owner_ref"] = hero.native_reference
	inputs["flags500"] = (int(inputs["flags500"]) & 0xeff62000) | (4 if type in [83,357,679] else 0x100)
	inputs["level"] = level
	var profile := ActorStats.native_profile(_native_creatures, actor.native_type, level,
		_native_balance, ambient.difficulty, equipment["equipped"], inputs)
	if profile.has("error"): return {}
	inputs.erase("art_definitions")
	inputs.erase("art_skill_targets")
	inputs["combat_arts"] = profile["combat_arts"]
	inputs["hp_cache"] = profile["hp_max"]
	return {"actor": actor.id, "reference": actor.native_reference, "leader": hero.native_reference,
		"runtime": inputs, "profile": profile, "first": equipment["first"], "off": equipment["second"]}

func _commit_companion_recruitment(plan: Dictionary) -> bool:
	var actor := registry.get_actor(plan["actor"])
	var hero := registry.get_actor(player_id)
	if not _native_alive(actor) or not _native_alive(hero) or actor.native_reference != plan["reference"] \
			or hero.native_reference != plan["leader"] or actor.native_runtime["owner_ref"] != 0:
		return false
	var profile: Dictionary = plan["profile"]
	var reason := _configure_native_actor(actor, actor.native_type, profile["movement"],
		actor.native_movement.mode, plan["first"], plan["off"])
	if not reason.is_empty(): return false
	cancel_attack(actor.id)
	actor.native_runtime = plan["runtime"]
	actor.native_profile = profile
	actor.native_profile_level = int(actor.native_runtime["level"])
	actor.native_profile_revision = items.equipment_revision(actor.id)
	actor.hp_max = profile["hp_max"]
	actor.hp = actor.hp_max
	var relations: PackedInt32Array = hero.native_runtime["relations924"]
	relations.append(actor.native_reference)
	hero.native_runtime["relations924"] = relations
	return true

func _tick_companion_follow(actor: ActorState) -> void:
	var hero := registry.get_actor(player_id)
	if not _native_alive(hero) or actor.native_runtime["owner_ref"] != hero.native_reference \
			or int(actor.native_runtime["secondary"]) == 7:
		return
	var movement := actor.native_movement
	var pursuit := actor.native_pursuit
	var xy := hero.native_movement.world_position
	var distance := HandMode.raw_distance(movement.world_position, xy)
	if distance <= 1500 and pursuit.moving() and pursuit.substate < 2 \
			and pursuit.layer == actor.support_layer and pursuit.support == actor.support_ref:
		return
	pursuit.clear()
	actor.native_runtime["secondary"] = 0
	if distance > 1500:
		_companion_catch_up(actor, hero)
		return
	if distance >= 150 and distance <= 240: return
	var near := distance < 150
	if near:
		# 82350C4 samples radians from rand%361, not degrees.
		var found := false
		for _sample in 10:
			var angle := float(ambient.draw() % 361)
			xy = hero.native_movement.world_position + Vector2i(220.0 * cos(angle), 220.0 * sin(angle))
			var candidate := Movement.native_cell(xy)
			if sim.walk.is_open_at_support(candidate.x, candidate.y, actor.support_ref, actor.support_layer):
				found = true
				break
		if not found: return
	pursuit.approach(actor, hero, 0 if near else 270, false)
	pursuit.endpoint = xy
	pursuit.layer = actor.support_layer
	pursuit.support = actor.support_ref
	pursuit.stop_mode = 0 if near else 1
	movement.mode = hero.native_movement.mode

func _companion_catch_up(actor: ActorState, hero: ActorState) -> void:
	# 8230E92 samples a ring behind the leader. Adopt only a legal landing
	# on the actor's current layer, as 81A08EA does for an ordinary follower.
	var behind := hero.facing.angle() + 3.1415
	var movement := actor.native_movement
	for sample in 63:
		var angle := behind + float(sample) * 0.1
		var raw := hero.native_movement.world_position + Vector2i(cos(angle) * 1024.0, sin(angle) * 1024.0)
		var cell := Movement.native_cell(raw)
		var support := sim.interior.support_ref_at(cell, actor.support_layer) if actor.support_layer != 0 else 0
		if not sim.walk.is_open_at_support(cell.x, cell.y, support, actor.support_layer): continue
		movement.stop()
		movement.bind_native_position(Movement.cell_center(cell), actor.facing)
		actor.cell = Movement.world_to_cell(movement.world_position)
		actor.support_ref = support
		sim.interior.refresh_actor_support(actor)
		actor.heading = Vector2.ZERO
		movement.local_target = Vector2(INF, INF)
		movement.state252 = 0
		movement.substate254 = 0
		actor.native_runtime["state336"] = 0
		actor.native_runtime["state338"] = 0
		actor.native_flags |= 0x40000000
		actor.native_runtime["flags"] = actor.native_flags
		actor.native_profile["flags"] = actor.native_flags
		_stamp_native_cell(actor)
		var route := NativeRoute.request(actor, hero.native_movement.world_position, sim.walk, false, _native_navigation_admission)
		if int(route["result"]) != 0: return


func is_hostile(actor_id: int) -> bool:
	var actor := registry.get_actor(actor_id)
	var hero := registry.get_actor(player_id)
	if actor == null or hero == null or actor.id == hero.id or actor.native_runtime.is_empty():
		return false
	return _native_alive(actor) and not _is_protected_court_speaker(actor) and _hostile_to_hero(actor)


func _is_protected_court_speaker(actor: ActorState) -> bool:
	# The stock prince carries tag 107 even when his class is 14. Older
	# saves lack its +695 bit; use the verified constructor identity.
	return campaign.is_empty() and start_class == START_CLASS and actor.native_type == 322 \
		and actor.native_runtime.get("source_offset") == 555262 \
		and actor.native_runtime.get("handle") == "Res:18104" \
		and actor.native_runtime.get("creation_tags", []).has([107,1])

func _hostile_to_hero(actor: ActorState) -> bool:
	var hero := registry.get_actor(player_id)
	return actor != null and hero != null and actor.id != hero.id \
		and _native_factions != null and _native_factions.found \
		and not actor.native_runtime.is_empty() and not hero.native_runtime.is_empty() \
		and _native_factions.hostile(int(actor.native_runtime["class"]), int(hero.native_runtime["class"]))


## Named and grouped NPC combat admits only source-qualified pairs.
func authored_npc_hostility(source: ActorState, target: ActorState) -> bool:
	if _source_event_adapter == null or source.native_runtime.get("origin") != "authored" \
			or target.native_runtime.get("origin") != "authored":
		return false
	var a: int = source.native_runtime["class"]
	var b: int = target.native_runtime["class"]
	var a_group := int(source.native_runtime["group"])
	var b_group := int(target.native_runtime["group"])
	var battle_pair := (a == 8 and b == 7 and a_group in [6000, 6002] and b_group == a_group + 1) \
		or (a == 7 and b == 8 and b_group in [6000, 6002] and a_group == b_group + 1)
	var forced_pair: bool = (a == 13 and source.native_runtime.get("forced_duel_offset") == QuestCast.FORCED_DUEL_OFFSET \
		and QuestCast.is_forced_duel_victim(target.native_type, target.native_runtime)) \
		or (b == 13 and target.native_runtime.get("forced_duel_offset") == QuestCast.FORCED_DUEL_OFFSET \
			and QuestCast.is_forced_duel_victim(source.native_type, source.native_runtime))
	var morph_pair: bool = (source.native_runtime.has("morph_state_offset") and b == 3 \
		and target.native_runtime.get("source_offset") == 472959 and target.native_type == 661) \
		or (target.native_runtime.has("morph_state_offset") and a == 3 \
			and source.native_runtime.get("source_offset") == 472959 and source.native_type == 661)
	var ambush_pair: bool = (QuestCast.is_ambush_attacker(source.native_type, source.native_runtime) \
		and QuestCast.is_ambush_defender(target.native_runtime)) \
		or (QuestCast.is_ambush_attacker(target.native_type, target.native_runtime) \
			and QuestCast.is_ambush_defender(source.native_runtime))
	return (QuestCast.is_reciprocal_battle_pair(source, target) or QuestCast.is_reciprocal_battle_pair(target, source) \
		or ambush_pair or morph_pair or forced_pair or battle_pair or (a == 3 and b == 14) or (a == 14 and b == 3)) \
		and _source_event_adapter._hostility(source, target).get("hostile", false)


func _combat_hostility(source: ActorState, target: ActorState) -> bool:
	if target.id == player_id: return is_hostile(source.id)
	if source.id == player_id: return is_hostile(target.id)
	return authored_npc_hostility(source, target)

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
	_mount_source_levels()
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
	var command_post := ""
	if campaign.is_empty() and start_class == START_CLASS and quest_log.is_running(11):
		command_post = str(quest_log.quest_targets.get(11, {}).get("handle", "")).to_lower()
	# These bootstrap actors become local objectives through their authored
	# compass hooks; a remote marker alone is not a reason to create an actor.
	var local_objective := ""
	if campaign.is_empty() and start_class == START_CLASS:
		for q: int in [22, 43]:
			if not quest_log.is_running(q): continue
			var goal: Dictionary = quest_log.quest_targets.get(q, {})
			var handle := str(goal.get("handle", "")).to_lower()
			if (handle == "res:18101" if q == 22 else handle in ["res:18103", "res:18104"]) \
					and goal.get("cell") is Vector2i and Vector2i(goal["cell"]) / Sacred.SECT == _sector_current:
				local_objective = handle
				break
	for entry: Dictionary in quest_log.cast:
		if entry.get("deleted", false):
			continue
		var declaration: Dictionary = entry["creation"]
		var callback := str(declaration["death_callback"])
		var procedure: Dictionary = dialogue_runtime.table.procedure(callback) if not callback.is_empty() else {}
		var selected := not procedure.is_empty() and int(procedure.get("quest", -1)) == quest_id
		if local_objective == "res:18103" and _is_wilbur_champion(entry["handle"], declaration["source_offset"], callback):
			selected = true
		if _is_sakkara_callback(entry["handle"], declaration["source_offset"], callback) \
				or _is_prutuk_guard_callback(int(entry["creature"]), declaration["source_offset"], callback) \
				or _is_underworld_chain_callback(entry["handle"], int(entry["creature"]), declaration["source_offset"], callback) \
				or _is_pirate_fight_callback(int(entry["creature"]), declaration["source_offset"], callback):
			selected = true
		var executed_creation := not bool(entry.get("bootstrap", false))
		var command_post_target := not command_post.is_empty() and str(entry["handle"]).to_lower() == command_post
		var local_target := not local_objective.is_empty() and str(entry["handle"]).nocasecmp_to(local_objective) == 0
		if not executed_creation and int(entry.get("dialogue", 0)) > 0 \
				and dialogue_runtime.startup_speakers.has(int(declaration["source_offset"])) \
				and Movement.native_cell(entry["spawn_world"]) / Sacred.SECT == _sector_current:
			local_target = true
		if local_objective == "res:18104" and str(entry["handle"]).nocasecmp_to("res:18102") == 0:
			local_target = true # The authored BewegeSoldat42 callback orders this guard.
		if not selected and not executed_creation and not command_post_target and not local_target:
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
	var romata_error := materialize_romata()
	if romata_error.is_empty(): _materialized_cast = _cast_inputs(quest_id)
	return romata_error

func _cast_inputs(quest_id: int) -> Vector4i:
	# New declarations, sector entry and quest target activation are the
	# only changes that can admit an unbound member on a normal tick.
	var active := 0
	for quest: int in [2, 10, 11, 22, 43]:
		active = active * 2 + int(quest_log.is_running(quest))
	return Vector4i(quest_log.cast_input_revision, _sector_current.x + 100 * _sector_current.y, quest_id, active)

func materialize_romata() -> String:
	var quest := 2 if quest_log.owns_class_opening("type_npc_daemonin") else \
		(10 if quest_log.owns_class_opening("type_npc_vampirelady") else -1)
	if quest == -1 or not quest_log.is_running(quest): return ""
	var goal: Dictionary = quest_log.quest_targets.get(quest,{})
	if str(goal.get("handle","")).nocasecmp_to(QuestCast.ROMATA) != 0: return ""
	var romata := quest_log.entry(QuestCast.ROMATA)
	if romata.get("actor_id",0) != 0 or romata.get("deleted",false) \
			or not romata.get("bootstrap",false) or romata.get("creature") != 297 \
			or romata.get("creation",{}).get("source_offset") != 1724 or romata["cell"] / Sacred.SECT != _sector_current:
		return ""
	if not quest_log.prepare_romata_handoff(quest):
		return "Romata's installed StartCode handoff refuses: " + dialogue_runtime.last_error
	return _materialize_source_entry(romata,false)

## Whole-hook admission shadows the same constructor, item allocator and RNG
## as execution. FillSector advances these cursors too, in bytecode order.
func source_birth_admission(state: RefCounted) -> Dictionary:
	return {"state": state, "items": items, "next_id": registry.next_id(),
		"next_reference": native_next_reference, "thresholds": native_rarity_thresholds.duplicate(),
		"placements": []}

func _is_wilbur_champion(handle: String, offset: int, callback: String) -> bool:
	return campaign.is_empty() and start_class == START_CLASS and handle == "Res:18105" \
		and offset == 555308 and callback == "OrkChampionTot43"

func _is_sakkara_callback(handle: String, offset: int, callback: String) -> bool:
	return quest_log._owns_glorb_source() and handle == "res:17792" \
		and ((offset == 65551 and callback == "od_sakkara_kap1") \
			or (offset == 73454 and callback == QuestCast.SECOND_SAKKARA_DEATH) \
			or (offset == 80212 and callback == "od_sakkara_hq_36"))

func _is_prutuk_guard_callback(type: int, offset: int, callback: String) -> bool:
	return quest_log._owns_glorb_source() and type == 187 and offset in [68337,68410] \
		and callback == QuestCast.PRUTUK_DEATH

func _is_underworld_chain_callback(handle: String, type: int, offset: int, callback: String) -> bool:
	if not quest_log._owns_glorb_source(): return false
	if (handle == "res:17808" and type == 363 and offset == 69361 and callback == QuestCast.TUKTUK_DEATH) \
			or (handle == "res:17809" and type == 252 and offset == 70872 and callback == QuestCast.CERIRI_DEATH) \
			or (handle == "res:17812" and type == 250 and offset == 80857 and callback == "od_fisban"):
		return true
	for drop_offset: int in QuestCast.VERNON_AMULETS:
		var part: Array = QuestCast.VERNON_AMULETS[drop_offset]
		if handle == part[2] and type == part[3] and offset == part[4] and callback == part[7]: return true
	return false

func _is_prutuk_guard(type: int, runtime: Dictionary) -> bool:
	return runtime.get("origin") == "authored" and runtime.get("group") == QuestCast.PRUTUK_GUARD_GROUP \
		and _is_prutuk_guard_callback(type, int(runtime.get("source_offset", -1)), QuestCast.PRUTUK_DEATH)

func _is_pirate_fight_callback(type: int, offset: int, callback: String) -> bool:
	if callback not in ["od_3201", "od_3301"] or not quest_log._owns_glorb_source(): return false
	return QuestCast.pirate_fight_group(type, offset) == (3201 if callback == "od_3201" else 3301)


func source_callback_selected(entry: Dictionary) -> bool:
	var callback := str(entry["creation"]["death_callback"])
	if _is_sakkara_callback(entry["handle"], entry["creation"]["source_offset"], callback): return true
	if _is_prutuk_guard_callback(int(entry["creature"]), entry["creation"]["source_offset"], callback): return true
	if _is_underworld_chain_callback(entry["handle"], int(entry["creature"]), entry["creation"]["source_offset"], callback): return true
	if _is_pirate_fight_callback(entry["creature"], entry["creation"]["source_offset"], callback): return true
	var procedure: Dictionary = dialogue_runtime.table.procedure(callback) \
		if dialogue_runtime != null and not callback.is_empty() else {}
	return not procedure.is_empty() and int(procedure.get("quest", -1)) == native_encounter_quest

## 826A014+8269F2A: try two axis draws per cell, up to ten attempts.
## A nullable base cell passes the source query; the constructor still
## validates its final support and world bounds before publishing a birth.
func _sample_source_birth_cell(point: Vector4i, draw: Callable, placements: Array) -> Vector2i:
	var cell := Vector2i(point.x, point.y)
	for attempt in 10:
		cell = Vector2i(point.x + int(draw.call()) % (2 * point.z + 1) - point.z,
			point.y + int(draw.call()) % (2 * point.z + 1) - point.z)
		var base := sim.interior.cell_data(cell)
		if base.is_empty(): break
		if (base[30] & 9) != 0 or (base[31] & 15) in [1, 2]: continue
		var occupied := false
		for id: int in registry.ids():
			if _source_birth_cell_blocked(registry.get_actor(id), cell):
				occupied = true
				break
		if not occupied:
			for actor: ActorState in placements:
				if _source_birth_cell_blocked(actor, cell):
					occupied = true
					break
		if not occupied: break
	return cell


func _source_birth_cell_blocked(actor: ActorState, cell: Vector2i) -> bool:
	return actor != null and actor.support_ref == 0 and actor.native_movement.positioned \
		and not actor.is_attached_rider() and not actor.native_runtime.has("ritual_carrier") \
		and Movement.native_cell(actor.native_movement.world_position) == cell \
		and _native_items.category_of(actor.native_type) in [2, 3, 32]


## CreateNPC (82846B4): tag4 stores XYZ, then tag32 negates its two XY
## words without touching layer. The signed (X & Y) < 0 path negates
## them back into exact world units; X == -1 is the earlier unset guard.
## Admit only the ordered literal pair, not other position writers.
static func _literal_raw_birth_position(tags: Array) -> Vector2i:
	var literal := false
	var raw := QuestCast.NO_CELL
	for arg: Array in tags:
		match int(arg[0]):
			4:
				if literal or not arg[1] is Vector3i or arg[1].z < 0 or arg[1].z > 15:
					return QuestCast.NO_CELL
				literal = true
			32:
				if not literal or raw != QuestCast.NO_CELL or not arg[1] is Vector3i:
					return QuestCast.NO_CELL
				var point := Vector2i(arg[1].x, arg[1].y)
				if point.x <= 1 or point.y <= 0 \
						or not Rect2i(0, 0, 6400, 6400).has_point(Movement.native_cell(point)):
					return QuestCast.NO_CELL
				raw = point
			12, 13, 42:
				return QuestCast.NO_CELL
	return raw

const DWARF_VALOR_BIRTHS := {59333: Vector3i(2327, 1246, 0), 59381: Vector3i(2326, 1244, 0)}
const DWARF_VALOR_GHOST_OFFSET := 59173
const DWARF_VALOR_GHOST_HANDLE := "res:17793"
const DWARF_VALOR_GHOST_MARKER := "pos_valor_throninit"


## Only the two mounted Dwarf setup frames have this admitted constructor option.
func _is_dwarf_valor_constructor(entry: Dictionary, declaration: Dictionary) -> bool:
	var offset: Variant = declaration.get("source_offset")
	if campaign != "underworld" or start_class != "type_npc_zwerg" or dialogue_runtime == null \
			or not DWARF_VALOR_BIRTHS.has(offset) or entry.get("bootstrap", false) != false or entry.get("creature") != 197 \
			or entry.get("main") != 0 or entry.get("off") != 0:
		return false
	var cell: Vector3i = DWARF_VALOR_BIRTHS[offset]
	var args := [[2, 197], [4, cell], [96, "tq_11"], [17, 1101], [5, "gd_1101"], [3, 45], [8, 0], [18, 0]]
	if declaration != {"source_offset": offset, "explicit_level": 0, "suppress_realization": false,
			"death_callback": "gd_1101", "heading": 45, "group": 1101, "tags": args}:
		return false
	var setup: Dictionary = dialogue_runtime.table.hook(11, Sacred.Vectoren.H_ON_SETUP)
	if setup.get("offset") != 58859 or setup.get("length") != 734:
		return false
	var mounted: Array = dialogue_runtime.vm.decode(dialogue_runtime.code, offset, 48)
	return mounted.size() == 1 and mounted[0]["op"] == ScriptVM.OP_CREATE_NPC and mounted[0]["args"] == args


func _is_dwarf_valor_ghost_constructor(entry: Dictionary, declaration: Dictionary, origin: Vector2i) -> bool:
	var cell := Vector2i(2320, 1942)
	if declaration.get("source_offset") != DWARF_VALOR_GHOST_OFFSET \
			or campaign != "underworld" or start_class != "type_npc_zwerg" or dialogue_runtime == null \
			or entry.get("bootstrap", false) != false or entry.get("creature") != 223 \
			or entry.get("handle") != DWARF_VALOR_GHOST_HANDLE or entry.get("name") != DWARF_VALOR_GHOST_MARKER \
			or entry.get("main") != 0 or entry.get("off") != 0 or entry.get("layer", 0) != 0 \
			or _source_bootstrap == null or _source_bootstrap.places.get(DWARF_VALOR_GHOST_MARKER) != cell \
			or origin != Movement.cell_center(cell):
		return false
	var args := [[1, DWARF_VALOR_GHOST_HANDLE], [2, 223], [161, 0], [10, 0],
		[4, DWARF_VALOR_GHOST_MARKER], [14, 0], [116, 0], [107, 1]]
	if declaration != {"source_offset": DWARF_VALOR_GHOST_OFFSET, "explicit_level": 0,
			"suppress_realization": false, "death_callback": "", "heading": -1, "group": 0, "tags": args}:
		return false
	var setup: Dictionary = dialogue_runtime.table.hook(11, Sacred.Vectoren.H_ON_SETUP)
	if setup.get("name") != "QIS_OnSetUp11" or setup.get("offset") != 58859 or setup.get("length") != 734:
		return false
	var mounted: Array = dialogue_runtime.vm.decode(dialogue_runtime.code, 58859, 734)
	return mounted.has({"op": ScriptVM.OP_CREATE_NPC, "args": args, "offset": DWARF_VALOR_GHOST_OFFSET, "length": 54})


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
	var giver: Variant = ScriptVM.dynamic_quest_giver(declaration["tags"])
	if giver == null: return "source actor has a malformed dynamic quest giver operand"
	var type := int(entry["creature"])
	if native_source_context.has("corpse_object_population"):
		var producer: Dictionary = NativeObjectPopulation.admit_producer(native_source_context,
			"ordinary_creature", type, _native_items)
		if producer.has("error"): return str(producer["error"])
	var mirror: bool = type == 707 and declaration["source_offset"] == 1700842 and entry["handle"] == "res:Daemonin01" \
		and entry["cell"] == Vector2i(3549,2475) and quest_log.owns_class_opening("type_npc_daemonin") \
		and _native_items.creature_row_of(type) == 0 and not _native_creatures.has(type)
	var source_class := 0 if mirror else _ambient_class_of(type)
	if source_class < 0: return "source actor lacks its owned creature/class join"
	if source_class == 4:
		var horse := ActorStats.authored_horse_movement(_native_balance, declaration["tags"])
		if horse.has("error"):
			return str(horse["error"])
	var random_state: RefCounted = ambient.copy() if admission.is_empty() else admission["state"].copy()
	var spawn_world: Vector2i = entry["spawn_world"]
	var raw_birth := false
	if declaration.has("random_position"):
		var point: Vector4i = declaration["random_position"]
		if point.z > 6399: return "source birth radius is outside the supported map span"
		var sampled := _sample_source_birth_cell(point, random_state.draw, admission.get("placements", []))
		if not Rect2i(0, 0, 6400, 6400).has_point(sampled): return "source birth sampled outside the map"
		entry = entry.duplicate()
		entry["cell"] = sampled
		spawn_world = Movement.cell_center(sampled)
		entry["spawn_world"] = spawn_world
	elif not entry.get("bootstrap", false) and int(declaration["source_offset"]) >= 0:
		var raw := _literal_raw_birth_position(declaration["tags"])
		if raw != QuestCast.NO_CELL:
			spawn_world = raw
			raw_birth = true
	var layer := int(entry.get("layer", 0))
	var birth_cell := Movement.native_cell(spawn_world)
	var support := sim.interior.initial_support_ref(birth_cell, type, layer)
	# Native initial placement promotes admitted base1/2 to child1.
	if layer == 0 and support != 0:
		layer = 1
	if not sim.interior.support_is_valid(support, layer):
		return "source actor has unresolved authored support"
	if admission.is_empty() and registry.count() >= ActorRegistry.MAX_ACTORS:
		return "source actor registry capacity refused"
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
	if mirror: actor.native_flags |= 0x200000
	var flags500 := _source_creation_flags(declaration["tags"]) | int(source_level.get("flags500", 0))
	actor.native_runtime = _constructor_runtime(reference, type, source_class, actor.native_flags, flags500, 0)
	var dwarf_valor := source_class == 7 and _is_dwarf_valor_constructor(entry, declaration)
	var valor_ghost := source_class == 11 and _is_dwarf_valor_ghost_constructor(entry, declaration, spawn_world)
	var opening_speaker: bool = (type == 182 and declaration["source_offset"] == 1701336 and entry["handle"] == QuestCast.ANDUCAR \
		and quest_log.owns_class_opening("type_npc_daemonin")) \
		or (type == 679 and declaration["source_offset"] == 1701594 and entry["handle"] == "res:17433" \
		and quest_log.owns_class_opening("type_npc_vampirelady"))
	opening_speaker = opening_speaker or (type == 297 and declaration["source_offset"] == 1724 \
		and str(entry["handle"]).nocasecmp_to(QuestCast.ROMATA) == 0 \
		and (quest_log.owns_class_opening("type_npc_vampirelady") or quest_log.owns_class_opening("type_npc_daemonin")))
	# 08283856: tag8 makes an authored NPC hostile; tags 14/43/46/48/50/66/138
	# make it peaceful. The class only changes when it disagrees with the hero.
	var disposition := -1
	for tag: Array in declaration["tags"]:
		match int(tag[0]):
			8: disposition = 1
			14, 43, 46, 48, 50, 66, 138: disposition = 0
	if disposition < 0 and (flags500 & 0xc000) != 0:
		disposition = 0
	if disposition >= 0 and not dwarf_valor and not valor_ghost:
		var guarded := (flags500 & 0x4000) != 0 or source_class == 7
		var hostile_now: bool = _native_factions.hostile(source_class, ambient.hero_source_class)
		if (disposition == 1 and (not hostile_now or source_class == 6)) or (disposition == 0 and hostile_now):
			source_class = (14 if guarded else 2) if disposition == 1 else (7 if guarded else 3)
			actor.native_runtime["class"] = source_class
		actor.native_runtime["flags512"] &= ~0x40
	if (opening_speaker or (type == 356 and declaration["source_offset"] == 78876 \
			and entry["handle"] == "res:17811" and quest_log._owns_glorb_source())) and declaration["tags"].has([107,1]):
		actor.native_runtime["flags695"] |= 8
	var profile_hero_class: int = ambient.hero_source_class
	var invert_relation := false
	if dwarf_valor:
		var hero := registry.get_actor(player_id)
		if hero != null and not hero.native_runtime.is_empty():
			profile_hero_class = int(hero.native_runtime["class"])
			invert_relation = (int(hero.native_runtime["flags500"]) & 0x40000) != 0
		# 8283856: tag8 picks class14 from class7. 819A932 is guard -> living HERO.
		if not _native_alive(hero) or _native_factions.hostile(source_class, profile_hero_class) == invert_relation:
			actor.native_runtime["class"] = 14
		# The class-option path clears this bit even when the class write was skipped.
		actor.native_runtime["flags512"] &= ~0x40
	elif valor_ghost:
		var hero := registry.get_actor(player_id)
		# 8283856: tag14 selects class3 from hostile class11 before CalcResults.
		if _native_alive(hero) and hero.native_type == 8 and hero.native_runtime.get("class") == 1:
			profile_hero_class = 1
			invert_relation = (int(hero.native_runtime["flags500"]) & 0x40000) != 0
			if _native_factions.hostile(source_class, profile_hero_class) != invert_relation:
				actor.native_runtime["class"] = 3
		actor.native_runtime["flags512"] &= ~0x40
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
	actor.cell = Movement.world_to_cell(spawn_world)
	actor.support_ref = support
	actor.support_layer = layer
	var heading := int(declaration["heading"])
	actor.facing = Vector2.from_angle(deg_to_rad(float(heading_draw if heading < 0 else heading)))
	actor.native_movement.bind_native_position(spawn_world, actor.facing)
	var staged := _stage_items(items if admission.is_empty() else admission["items"])
	var thresholds: Array = native_rarity_thresholds.duplicate() if admission.is_empty() else admission["thresholds"].duplicate()
	var occupied_slots := 0
	var duplicate_armor: bool = type == 129 and int(entry["main"]) == 3094 and int(entry["off"]) == 3094 \
		and declaration["source_offset"] in [491392, 504179] and campaign.is_empty() and start_class == START_CLASS \
		and _native_items.category_of(3094) == 6
	for definition: int in [int(entry["main"]), int(entry["off"])]:
		if definition == 0: continue
		var descriptor := _native_weapons.native_payload(_native_items.weapon_row_of(definition))
		if descriptor.size() != 130: return "authored hand has no native constructor payload"
		var realization := {"native_inline": descriptor, "native_modifiers": [], "instance_flags": 2}
		if not duplicate_armor and not declaration["suppress_realization"] and source_class != 1:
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
		# CreateNPC allocates the second armor, but 819CB44 cannot attach it.
		var unplaced := duplicate_armor and (occupied_slots & (1 << 1)) != 0
		var item_state := {"realization": realization}
		if unplaced: item_state["unplaced_birth"] = reference
		var item_id := staged.import_record({"definition_id": definition, "source_type": definition,
			"source_ref": next_reference, "source_flags": 0 if unplaced else int(realization["instance_flags"]),
			"source_relation": 0 if unplaced else reference, "native_inline": realization["native_inline"],
			"native_modifiers": realization["native_modifiers"], "native_state": item_state},
			ItemInstances.Location.SOURCE_UNPLACED if unplaced else ItemInstances.Location.INVENTORY, 0 if unplaced else actor.id)
		next_reference += 1
		if item_id == 0: return staged.error
		if unplaced: continue
		var slot := _native_slot(actor, staged.instance(item_id), staged)
		if slot < 0: return "authored hand failed native slot admission"
		if (occupied_slots & (1 << slot)) != 0:
			# 819CB44 tries the unused left hand when a category-5
			# weapon's preferred slot13 already contains an authored item.
			if slot != 13 or (occupied_slots & (1 << 12)) != 0 or _native_items.category_of(definition) != 5:
				return "authored item cannot use its occupied native slot"
			slot = 12
		occupied_slots |= 1 << slot
		var equip_error := staged.transfer(item_id, ItemInstances.Location.EQUIPPED, actor.id, reference, slot)
		if equip_error != "": return equip_error
	var equipment := _native_equipment(actor, staged)
	if equipment.has("error"): return str(equipment["error"])
	var inputs := _profile_inputs(actor, equipment, staged)
	inputs["hostile_to_current_hero"] = \
		_native_factions.hostile(int(inputs["class"]), profile_hero_class) != invert_relation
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
		"dynamic_quest_giver": giver, "dwarf_valor": dwarf_valor,
		"start_reference": reference, "start_rng_state": ambient.rng_state if admission.is_empty() else admission["state"].rng_state}
	if raw_birth:
		plan["raw_birth"] = true
	if not admission.is_empty():
		admission["state"].rng_state = random_state.rng_state
		admission["items"] = staged
		admission["next_id"] = actor.id + 1
		admission["next_reference"] = next_reference
		admission["thresholds"] = thresholds
		admission["placements"].append(actor)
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
	# 81126xx publishes the source object before registering its cListener.
	actor.native_runtime["source_listener8"] = 0x80
	sync_remote_valor_listener(actor, registry.get_actor(player_id))
	_register_source_group(int(declaration["group"]), actor.native_reference)
	items = plan["items"]
	ambient.rng_state = int(plan["rng_state"])
	native_next_reference = int(plan["next_reference"])
	native_rarity_thresholds = plan["thresholds"]
	if (_source_creation_flags(declaration["tags"]) & 1) != 0:
		_wake_source_group_member(actor)
		# LGPCreateNPC:4634-4635 changes516 AFTER WakeUp copied the old516.
		actor.native_runtime["primary_interval516"] = 2.5
	if declaration.has("random_position"):
		entry["cell"] = Movement.native_cell(actor.native_movement.world_position)
		entry["spawn_world"] = actor.native_movement.world_position
		declaration.erase("random_position")
	elif plan.get("raw_birth", false):
		entry["spawn_world"] = actor.native_movement.world_position
		if not entry["goto_set"]:
			entry["cell"] = Movement.native_cell(entry["spawn_world"])
	quest_log.bind_actor(str(entry["handle"]), actor.id)
	quest_log.register_dynamic_quest_giver(actor.native_reference, plan["dynamic_quest_giver"])
	_stamp_native_cell(actor, true)
	# CreateNPC's tag5 binds the procedure to this reference (Linux 00018.c:3981–3984,4600–4605).
	if selected or plan["dwarf_valor"]:
		native_callbacks.append({"actor_id": actor.id, "source_ref": actor.native_reference,
			"procedure": str(declaration["death_callback"]), "source_offset": int(declaration["source_offset"])})
	return ""


## 8283856 leaves a named actor detached when its placement is outside loaded sectors.
func sync_remote_valor_listener(actor: ActorState, hero: ActorState) -> void:
	var runtime := actor.native_runtime
	if campaign != "underworld" or actor.native_type != 223 or runtime.get("source_listener8") != 0x80 \
			or runtime.get("origin") != "authored" or runtime.get("source_offset") != 59173 \
			or runtime.get("handle") != "res:17793" or not actor.native_movement.positioned \
			or hero == null or actor.cell.distance_squared_to(hero.cell) <= Sim.R_LOAD * Sim.R_LOAD:
		return
	var cell := Movement.native_cell(actor.native_movement.world_position)
	if cell == Vector2i(2320,1942) or (cell == Vector2i(2319,1941) and actor.support_ref == 519840):
		runtime["source_listener8"] = 0


## Original listener byte+8, bit 0x80 (83CF22C). Older saves lack evidence
## until a real sector or render admission establishes the runtime owner.
func authored_listener8(actor: ActorState) -> int:
	return int(actor.native_runtime.get("source_listener8", -1)) if _native_alive(actor) \
		and actor.native_runtime.get("origin") == "authored" else -1


## 8218312: a learned row wins; otherwise use the live NPC level and
## the mounted spell enhancement coefficients.
func positioned_source_rank(actor: ActorState, art: int) -> int:
	if authored_listener8(actor) != 0x80 or art not in [1, 26]: return -1
	var runtime := actor.native_runtime
	for learned: Dictionary in runtime["combat_arts"]:
		if learned.get("id") == art:
			return int(learned["level"]) + int(learned["temp"])
	return _native_balance.npc_spell_rank(runtime["level"], runtime["flags500"], runtime["flags696"])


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

const MINE_DEMON_STATE := 63644
const MINE_DEMON_DEATH := "od_ssskrak"
const MINE_DEMON_SIGHT := "os_ssskrak"

func _prepare_scripted_boss_state(actor_id: int, state_offset: int) -> Dictionary:
	var vernon := state_offset == QuestCast.VERNON_DECLINE_STATE
	var actor := registry.get_actor(actor_id)
	if not quest_log._owns_glorb_source() or not _native_alive(actor):
		return {}
	if not vernon and (actor.native_type != 185 or actor.native_runtime.get("handle") != "res:17801" \
			or actor.native_runtime.has("mine_demon_state")): return {}
	var equipment := _native_equipment(actor)
	if equipment.has("error"): return {}
	var runtime := _profile_inputs(actor, equipment)
	# NPCstate activates the existing body, installs See/Dead and applies literal level 1000 as level 1.
	if vernon:
		runtime["flags500"] = (int(runtime["flags500"]) & 0x6682304 & ~0x200) | 0x80001
		var hero := registry.get_actor(player_id)
		if not _native_alive(hero): return {}
		var source_class := int(runtime["class"])
		var hero_class := int(hero.native_runtime["class"])
		if not _native_factions.hostile(source_class,hero_class) or source_class == 6:
			runtime["class"] = 14 if source_class == 7 or (int(runtime["flags500"]) & 0x4000) != 0 else 2
		runtime["flags512"] &= ~0x40
		runtime["dialogue581"] = 0
		runtime["vernon_decline_state"] = QuestCast.VERNON_DECLINE_STATE
	else:
		runtime["flags500"] = (int(runtime["flags500"]) & 0x6682304 & ~0x200) | 0x480001
		runtime["flags512"] &= ~0x40
		runtime["mine_demon_state"] = MINE_DEMON_STATE
	runtime["flags695"] &= ~8
	runtime["level"] = 1
	runtime["default_level"] = false
	var profile := ActorStats.native_profile(_native_creatures, actor.native_type, 1, _native_balance,
		ambient.difficulty, equipment["equipped"], runtime)
	if profile.has("error"): return {}
	runtime.erase("art_definitions")
	runtime.erase("art_skill_targets")
	runtime["combat_arts"] = profile["combat_arts"]
	runtime["hp_cache"] = profile["hp_max"]
	return {"actor":actor.id, "reference":actor.native_reference, "runtime":runtime, "profile":profile,
		"first":equipment["first"], "second":equipment["second"]}

func _commit_scripted_boss_state(plan: Dictionary, state_offset: int) -> bool:
	var vernon := state_offset == QuestCast.VERNON_DECLINE_STATE
	var actor := registry.get_actor(plan["actor"])
	if not _native_alive(actor) or actor.native_reference != plan["reference"]: return false
	var profile: Dictionary = plan["profile"]
	var reason := _configure_native_actor(actor, actor.native_type, profile["movement"],
		actor.native_movement.mode, plan["first"], plan["second"])
	if not reason.is_empty(): return false
	actor.native_runtime = plan["runtime"]
	actor.native_profile = profile
	actor.native_profile_level = 1
	actor.native_profile_revision = items.equipment_revision(actor.id)
	actor.hp_max = profile["hp_max"]
	actor.hp = actor.hp_max
	_wake_source_group_member(actor)
	native_callbacks.append({"actor_id":actor.id, "source_ref":actor.native_reference,
		"procedure":"od_vernon" if vernon else MINE_DEMON_DEATH,
		"source_offset":state_offset})
	return true

func _is_percy_betrayal(type: int,runtime: Dictionary) -> bool:
	return quest_log._owns_glorb_source() and type == 171 and QuestCast.is_volcano_pirate(type,runtime) \
		and runtime.get("handle") == "res:17816" and runtime.get("percy_betrayal_state") == QuestCast.PERCY_BETRAYAL_STATE \
		and (int(runtime.get("flags695",0)) & 8) == 0


func _is_vernon_duel(type: int, runtime: Dictionary) -> bool:
	return quest_log._owns_glorb_source() and QuestCast.is_vernon_duel(type,runtime)


func _is_mine_demon_state(type: int, runtime: Dictionary) -> bool:
	return quest_log._owns_glorb_source() and type == 185 and runtime.get("handle") == "res:17801" \
		and runtime.get("mine_demon_state") == MINE_DEMON_STATE and runtime.get("level") == 1 \
		and (int(runtime.get("flags500", 0)) & 0x80000) != 0

func _is_opening_mage(actor: ActorState) -> bool:
	return actor.native_type == 267 and actor.native_runtime.get("source_offset") == 551338 \
		and campaign.is_empty() and start_class == START_CLASS and quest_log.is_running(9)

## 82EC3CE: the authored See callback requires the current Hero in the view cone and LOS.
func _tick_authored_sight(actor: ActorState, hero: ActorState) -> String:
	var runtime := actor.native_runtime
	if (int(runtime["flags500"]) & 0x400000) == 0 or (int(runtime["flags512"]) & 0x40000) != 0 \
			or dialogue_runtime == null or (quest_log.script_mode & 1) != 0:
		return ""
	var delta := hero.native_movement.world_position - actor.native_movement.world_position
	if absi(delta.x) > 599 or absi(delta.y) > 399 \
			or absf(actor.facing.angle_to(Vector2(delta))) >= 1.0:
		return ""
	var visibility := _native_los(actor, hero)
	if visibility.has("error"): return str(visibility["error"])
	if not visibility["los"]: return ""
	var name := MINE_DEMON_SIGHT if _is_mine_demon_state(actor.native_type, runtime) else ""
	if name.is_empty():
		if not QuestCast.is_valor_guard(actor) and not _is_prutuk_guard(actor.native_type, runtime) \
				and not _is_opening_mage(actor): return ""
		for tag: Array in runtime["creation_tags"]:
			if tag[0] == 96:
				name = str(tag[1])
				break
		if _is_prutuk_guard(actor.native_type, runtime) and name != QuestCast.PRUTUK_SIGHT:
			return "Prutuk guard lost its authored OnSee procedure"
	var procedure: Dictionary = dialogue_runtime.table.procedure(name)
	if procedure.is_empty(): return "authored OnSee procedure unavailable"
	if not dialogue_runtime._run_named_event(procedure, actor.id): return dialogue_runtime.last_error
	runtime["flags500"] &= ~0x400000
	actor.native_profile["flags500"] &= ~0x400000
	return ""


## 82C296C: script+29968 owns vectors of native references, never registry IDs.
## Native creation references are monotonic: initial append order is reference order.
func _register_source_group(group: int, reference: int) -> void:
	if group == 0: return
	var groups: Dictionary = native_source_context["groups29968"]
	if not groups.has(group): groups[group] = []
	var members: Array = groups[group]
	if not members.has(reference): members.append(reference)

## 00018.c:1382-1411: a drawn 5000..10000 group identity is free only while no
## creature still holds it. Native redraws on a live member and evicts dead
## ones during the scan; this port's death/retire paths already keep buckets
## free of dead members, so the planning probe stays read-only and a refused
## fill never mutates live state. Dormant retained members still hold their id.
func _fill_group_occupied(group: int) -> bool:
	var members: Array = native_source_context["groups29968"].get(group, [])
	for reference: int in members:
		var actor := _actor_by_source_reference(reference)
		if actor == null:
			continue
		if _group_dead_alive(actor) or (actor.flags & ActorState.FLAG_ALIVE) == 0:
			return true
	return false

static func _validate_source_groups(groups: Variant, expected: Dictionary, transitions: Array) -> String:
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
		if group == 3201:
			# GroupDead swap-removes each consumed pirate; rebuild that order
			# from the birth references and successful death callback receipts.
			var deaths: Array[int] = []
			for row: Variant in transitions:
				if not row is Dictionary or row.get("kind") != "callback" or row.get("procedure") != "od_3201" \
						or row.get("error") != "": continue
				var dead: Variant = row.get("source_ref")
				if not dead is int or dead <= 16 or ordered.has(dead):
					return "saved pirate group duplicates its successful death receipt"
				ordered.append(dead)
				deaths.append(dead)
			ordered.sort()
			for dead: int in deaths:
				var at := ordered.find(dead)
				ordered[at] = ordered.back()
				ordered.pop_back()
		else:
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
	return _validate_source_groups(native_source_context.get("groups29968"), expected, native_transitions)

func _actor_by_source_reference(reference: int) -> ActorState:
	for actor_id: int in registry.ids():
		var actor := registry.get_actor(actor_id)
		if actor.native_reference == reference: return actor
	return null


static func _valor_compass_expired(marker: Dictionary, clock_ms: int) -> bool:
	return ((clock_ms - int(marker["start_ms"])) & 0xffffffff) > int(marker["duration_ms"])


## 8295AD2 reads 819AA32's state252/state336/life1232, not faction or target admission.
static func _group_dead_alive(actor: ActorState) -> bool:
	return actor != null and actor.native_movement.state252 != 9 \
		and int(actor.native_runtime.get("state336", 0)) != 6 and actor.hp != 0


## -1 refuses the prepared branch, 0 continues, 1 stops. Admission reads only.
func _valor_group_dead(expected_stop: int, group := 1101) -> int:
	var groups: Dictionary = native_source_context["groups29968"]
	var refs: Array = groups.get(group, [])
	var pruned: Array[ActorState] = []
	var last_qualifier := -1
	for i in refs.size():
		var actor := _actor_by_source_reference(refs[i])
		if actor == null or actor.native_runtime.get("group") != group: continue
		if _group_dead_alive(actor) and (int(actor.native_runtime["flags500"]) & 0x02000000) == 0:
			if expected_stop < 0: return 1
			last_qualifier = i
		elif expected_stop >= 0:
			pruned.append(actor)
	var stop := int(last_qualifier >= 0)
	if expected_stop < 0: return 0
	if stop != expected_stop: return -1
	if stop == 1:
		var hero := registry.get_actor(player_id)
		var distance := 15000
		var target := 0
		# The last qualifying suffix wins. Its lookahead tests only native life,
		# and strictly smaller floor distance keeps the first reference on ties.
		for i in range(last_qualifier, refs.size()):
			var actor := _actor_by_source_reference(refs[i])
			if hero == null or not _group_dead_alive(actor): continue
			var delta := actor.native_movement.world_position - hero.native_movement.world_position
			var d := int(sqrt(float(delta.x * delta.x + delta.y * delta.y)))
			if d < distance:
				distance = d
				target = actor.native_reference
		native_source_context[VALOR_GROUP_COMPASS] = {
			"reference": target, "start_ms": ambient.clock_ms, "duration_ms": VALOR_GROUP_COMPASS_MS}
	else:
		native_source_context.erase(VALOR_GROUP_COMPASS)
	# Swap-remove from the backing vector in scan order, after reading the fetched order.
	for actor: ActorState in pruned:
		var index := refs.find(actor.native_reference)
		refs[index] = refs.back()
		refs.pop_back()
		actor.native_runtime["group"] = 0
	if refs.is_empty(): groups.erase(group)
	return stop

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
	var runtime := actor.native_runtime
	# 00015:21356–21369 also reawakens ungrouped authored aggressors.
	if int(runtime["group"]) == 0 \
			and (runtime.get("origin") != "authored" or (int(runtime["flags500"]) & 1) == 0):
		return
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
## Birth flags and later source commands/recipients decide whether the idle
## group branch can run; faction hostility by itself does not wake it.
func _tick_source_group_primary(actor: ActorState) -> String:
	if int(actor.native_runtime["group"]) == 0 or actor.native_movement.state252 != 0:
		return ""
	var runtime := actor.native_runtime
	if int(runtime["state338"]) in [101, 102] and _is_prutuk_guard(actor.native_type, runtime):
		var phase := int(runtime["state338"])
		if phase == 101:
			runtime["state338"] = 102
		else:
			var remaining := float(actor.native_motion.control_window(true)["end"]) - actor.native_motion.elapsed
			if remaining < -0.2 or remaining > 150.0: runtime["state338"] = 0
		return ""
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
	# The authored level1000/OnSee bits do not select another candidate arm
	# for this nonzero group (819459A mask1006DCF8; 502 bit3 tests group585).
	if (flags & ~0x480001) != 0 or not runtime["relations924"].is_empty():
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
			return _prutuk_guard_idle(actor, hero)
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


func _prutuk_guard_idle(actor: ActorState, hero: ActorState) -> String:
	var runtime := actor.native_runtime
	if not _is_prutuk_guard(actor.native_type, runtime) \
			or not quest_log._owns_glorb_source() or actor.native_motion == null \
			or actor.native_flags < 0 or int(runtime["weapon_mode"]) != 0 or int(runtime["action_gate607"]) != 0:
		return "819459A selected81A2336 idle requires its source noncombat route/task owner"
	# 81A2336 checks the same local life authority before joining its active group.
	if runtime["linked_ref"] != 0 or runtime["life_authority"] != hero.native_reference \
			or runtime["state336"] != 0 or (int(runtime["flags500"]) & 0x08020000) != 0:
		return ""
	var target := _choose_source_group_target(int(runtime["group"]), actor.native_reference)
	if target.has("error"): return target["error"]
	if int(target["reference"]) != 0:
		var opponent := _actor_by_source_reference(int(target["reference"]))
		if opponent == null: return "Prutuk idle assist lost its active group target"
		actor.native_movement.state252 = _source_group_combat_mode(actor)
		actor.native_target_id = opponent.id
		return ""
	if ambient.draw() % 10 == 9:
		# Type 187's owned body has neither the rest fallback 166 nor gestures 180–192.
		ambient.draw() # Native still draws the gesture branch before checking the slots.
		runtime["state338"] = 101
		return ""
	if ambient.draw() % 4 != 3: return ""
	var raw := actor.native_movement.world_position + Vector2i(ambient.draw() % 301 - 150, ambient.draw() % 301 - 150)
	var handle: String = runtime["handle"]
	if ambient.draw() % 4 == 2:
		raw = Vector2i(runtime["recovery701"], runtime["recovery705"]) if runtime.get("recovery_anchors_owned", false) \
			else quest_log.entry(handle)["spawn_world"] # Pre-anchor saves still have the immutable birth point.
	source_commands.append({"handle": handle, "kind": 1, "raw": raw, "cell": Movement.native_cell(raw),
		"layer": actor.support_layer, "started": false, "attempts": 0, "origin": null})
	return ""

func _allocate_native_reference() -> int:
	var reference := native_next_reference
	native_next_reference += 1
	return reference


func cancel_attack(actor_id: int) -> void:
	var actor := registry.get_actor(actor_id)
	if actor == null or actor.native_death_consumed:
		return
	WoodElfBow.cancel(actor)
	if actor.native_runtime.has("stationary_attack"):
		var control := int(actor.native_runtime["stationary_attack"]["control"])
		if control != 0 and actor.native_motion != null:
			actor.native_motion.interrupt_control(control)
		actor.native_runtime.erase("stationary_attack")
	if actor.native_runtime.has("art_action"): AttackArt.finish(actor)
	actor.native_runtime.erase("attack_art_approach")
	actor.native_melee.cancel()
	actor.native_runtime["secondary"] = 0
	actor.native_runtime["state336"] = 0
	if actor.native_motion != null and int(actor.native_runtime.get("defence_control", 0)) != 0:
		actor.native_motion.interrupt_control(int(actor.native_runtime["defence_control"]))
		actor.native_runtime["defence_control"] = 0
	actor.native_target_id = 0
	actor.native_runtime.erase("door_target260")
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
	if source.native_motion != null and source.native_motion.weapon_mode == 13:
		return {"ok": false, "error": "Targeted pistol fire is not supported. Equip a melee weapon to attack this enemy."}
	_bind_sim_hooks()
	var reason := _refresh_actor_profile(source)
	if reason == "": reason = _refresh_actor_profile(target)
	if reason != "": return {"ok": false, "error": reason}
	var bow := WoodElfBow.supports(self, source)
	if bow:
		reason = WoodElfBow.admit(self, source, target)
		if not reason.is_empty(): return {"ok": false, "error": reason}
		if source.native_runtime.has("bow_action") and source.native_target_id == target_id:
			return {"ok": true}
	cancel_talk()
	_cancel_loot_approach()
	_stop_talk_movement()
	cancel_attack(player_id)
	if bow:
		reason = WoodElfBow.begin(self, source, target)
		return {"ok": reason.is_empty(), "error": reason}
	source.native_target_id = target_id
	source.native_movement.state252 = 4
	return {"ok": true}

## CTRL+left mouse attacks from the current position (retail help9904).
## A ground swing owns a real attack control but no fictitious recipient.
func request_stationary_attack(target_id: int, aim: Vector2, raw_press: Variant = null,
		ground_press: bool = true) -> Dictionary:
	var actor := registry.get_actor(player_id)
	if not _native_alive(actor) or actor.native_motion == null:
		return {"ok":false,"error":"Attacking requires a living active hero."}
	if actor.native_motion.weapon_mode == 13:
		var current: Dictionary = actor.native_runtime.get("stationary_attack", {})
		if raw_press == null or not current.is_empty():
			return {"ok": true} # Held-pointer polling never authors a pistol command.
		if not raw_press is Vector2i or target_id != 0 or not ground_press:
			return {"ok": false, "error": "Only ordinary ground aim is supported for this pistol."}
		_bind_sim_hooks()
		return NativePistolGround.begin(self, actor, raw_press)
	if WoodElfBow.supports(self, actor):
		return request_attack(target_id) if target_id > 0 else {"ok": false, "error": "Aim the shortbow at a living enemy."}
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
	_cancel_loot_approach()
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
	if command.has("weapon_ref"):
		NativePistolGround.tick(self, actor, command)
		return
	var target := registry.get_actor(int(command["target"]))
	if target != null and _native_alive(target):
		var context := _melee_context(actor,target)
		if context.has("error"):
			error = str(context["error"])
			cancel_attack(actor.id)
			return
		context["continuation"] = bool(command["held"])
		var result := actor.native_melee.step(context) if actor.native_melee.active() else actor.native_melee.request(context)
		if not actor.native_melee.active() and str(result.get("reason", "")) == MeleeAction.STALE_MODE_REFUSAL \
				and _retire_legacy_hand_control(actor):
			context = _melee_context(actor, target)
			if context.has("error"):
				error = str(context["error"])
				cancel_attack(actor.id)
				return
			result = actor.native_melee.request(context)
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

func _native_los(source: ActorState, target: ActorState, allow_attack_privilege: bool = true) -> Dictionary:
	if not native_event_metadata.is_valid():
		return {"error": "native LOS requires the qualified824560A source-cell admission adapter"}
	var metadata: Variant = native_event_metadata.call(source, target, allow_attack_privilege)
	if not metadata is Dictionary or metadata.has("error"):
		return metadata if metadata is Dictionary else {"error": "native event metadata is not a Dictionary"}
	if not metadata.get("los") is bool:
		return {"error": "native event metadata lacks the actual8307F80 LOS result"}
	return metadata

func _melee_context(source: ActorState, target: ActorState, allow_attack_privilege: bool = false) -> Dictionary:
	var metadata := _native_los(source, target, allow_attack_privilege)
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
		"derived_weapon_mode": int(equipment["hand"]["mode"]),
		"source_layer": source.support_layer, "target_layer": target.support_layer,
		"source_support": source.support_ref, "target_support": target.support_ref,
		"action_gate607": int(source.native_runtime["action_gate607"]), "global_flags": int(native_source_context["global_flags"]),
		"target_mode504": target.native_movement.state252,
		"target_mode672": int(target.native_runtime["secondary"]), "source_alive": _native_alive(source),
		"target_alive": _native_alive(target), "target_creature": true,
		"hostile": _combat_hostility(source, target),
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
	# 8161D48 registers a rendered object unless object flag20 bit4 disables it.
	if _native_alive(actor) and actor.native_runtime.get("origin") == "authored" \
			and (actor.native_flags & 0x10) == 0:
		actor.native_runtime["source_listener8"] = 0x80
		sync_remote_valor_listener(actor, registry.get_actor(player_id))


func _set_authored_sector_listeners(sector: Vector2i, active: bool) -> void:
	if sector.x < 0 or sector.y < 0: return
	var key := sector.y * 100 + sector.x
	for id: int in registry.ids():
		var actor := registry.get_actor(id)
		if _native_alive(actor) and actor.native_runtime.get("origin") == "authored" \
				and actor.native_movement.positioned and actor.sector_key() == key:
			if active:
				observe_authored_listener(actor)
			else:
				actor.native_runtime["source_listener8"] = 0


func _before_actor_tick(actor_id: int) -> void:
	if game_active and not native_pending_events.is_empty():
		_drain_native_events()
	if game_active and actor_id == player_id:
		NativePistolGround.advance(native_source_context, sim.last_elapsed)
	if game_active and actor_id == player_id and not bow_arrows.is_empty():
		WoodElfBow.flight(self, sim.last_elapsed)
	if game_active and actor_id == player_id and native_source_context.has(PositionedMeteor.FLIGHTS):
		PositionedMeteor.flight(self, sim.last_elapsed)
	var actor := registry.get_actor(actor_id)
	# Retained-migration admission is one dictionary hit per actor per tick;
	# only a still-unconverted retained control ever pays the durable scan.
	# This closes the cancel/fatal paths with no new strike, load or equip.
	if not _legacy_hand_retire_ids.is_empty() and _legacy_hand_retire_ids.has(actor_id):
		_retire_legacy_hand_control(actor)
	if actor != null and not actor.native_runtime.is_empty():
		_sync_native_runtime(actor)
	if game_active and actor != null and actor.native_death_consumed:
		if actor.native_type in NativeCorpseMetadata.BODY_TYPES:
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
	if actor.native_runtime.has("door_target260"):
		_consume_porto_door_target(actor)
		return
	if (int(actor.native_runtime["flags500"]) & 0x400000) != 0 and _is_opening_mage(actor):
		var hero := registry.get_actor(player_id)
		if _native_alive(hero):
			var sight_error := _tick_authored_sight(actor, hero)
			if not sight_error.is_empty():
				error = sight_error
				return
	if actor_id == player_id:
		_tick_hero_recovery(sim.last_elapsed)
		# Run the Hero's visibility scan before the newly born actors get primaries.
		if campaign == "underworld":
			for reference: int in native_source_context["groups29968"].get(1101, []):
				var guard := _actor_by_source_reference(reference)
				if not _native_alive(guard): continue
				var sight_error := _tick_authored_sight(guard, actor)
				if not sight_error.is_empty():
					error = sight_error
					return
			if quest_log.is_running(23):
				for reference: int in native_source_context["groups29968"].get(QuestCast.PRUTUK_GUARD_GROUP, []):
					var guard := _actor_by_source_reference(reference)
					if not _native_alive(guard): continue
					var sight_error := _tick_authored_sight(guard, actor)
					if not sight_error.is_empty():
						error = sight_error
						return
			if quest_log.is_running(14):
				var demon := registry.get_actor(int(quest_log.entry("res:17801").get("actor_id", 0)))
				if _native_alive(demon) and _is_mine_demon_state(demon.native_type, demon.native_runtime):
					var sight_error := _tick_authored_sight(demon, actor)
					if not sight_error.is_empty():
						error = sight_error
						return
	if _tick_confusion(actor, sim.last_elapsed): return
	if actor.native_runtime.has("bow_action"):
		WoodElfBow.windup(self, actor)
		return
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
	if int(actor.native_runtime.get("owner_ref", 0)) != 0 and (
			((actor.native_type == 83 or (actor.native_type == 679 and actor.native_runtime.get("source_offset") == 1701594 \
				and quest_log.owns_class_opening("type_npc_vampirelady")) \
				or (actor.native_type == 357 and actor.native_runtime.get("source_offset") == 76485 \
					and quest_log._owns_glorb_source())) and (int(actor.native_runtime["flags500"]) & 0x104) == 4)
			or ((actor.native_type == 224 and actor.native_runtime.get("handle") == "res:17790" \
				or actor.native_type == 368 and actor.native_runtime.get("handle") == "res:17807") \
				and (int(actor.native_runtime["flags500"]) & 0x104) == 0x100)):
		_tick_companion_follow(actor)
		return
	if campaign == "underworld" and (quest_log.script_mode & 1) != 0 \
			and actor.native_runtime.get("handle") == "res:17801":
		return # The opening cinematic owns this actor until its release.
	if int(actor.native_runtime["group"]) != 0 and actor.native_movement.local_target.is_finite():
		for task: Dictionary in source_commands:
			if task.has("raw") and task["handle"] == actor.native_runtime.get("handle") and task["started"]:
				return # The live secondary movement owns this tick.
	var primary_at_dispatch := actor.native_movement.state252
	var group_reason := _tick_source_group_primary(actor)
	if group_reason != "":
		error = group_reason
		return
	var group := int(actor.native_runtime["group"])
	var can_pursue := primary_at_dispatch != 0 or group == 0
	# 819459A: flagged authored idle actors consume a wake before candidate admission.
	var flags500 := int(actor.native_runtime["flags500"])
	var flagged_authored: bool = actor.native_runtime.get("origin") == "authored" and flags500 != 0
	if group == 0 and primary_at_dispatch == 0 and not actor.native_melee.active() \
			and (not flagged_authored or (actor.native_movement.substate254 == 1 and (flags500 & 1) != 0)):
		if flagged_authored:
			actor.native_movement.substate254 = 0
		var hero := registry.get_actor(player_id)
		# 819459A: the ordinary hostile candidate must be within 0x31f before LOS.
		if _native_alive(hero) and _hostile_to_hero(actor) and HandMode.raw_distance(actor.native_movement.world_position,
				hero.native_movement.world_position) <= 0x31f:
			var visibility := _native_los(actor, hero)
			if visibility.has("error"):
				error = str(visibility["error"])
			elif visibility["los"]:
				actor.native_target_id = player_id
				actor.native_movement.state252 = 4
				# The authored idle primary installs pursuit for the next dispatch.
				if flagged_authored: can_pursue = false
	var action_target := actor.native_melee.target_id if actor.native_melee.active() else \
		actor.native_target_id if can_pursue else 0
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
				if actor.native_runtime.has("attack_art_approach"):
					if handoff and context["los"] and AttackArt._within_melee_reach(actor, target):
						var cast := cast_selected_art(target.id)
						if not cast["ok"]: cancel_attack(actor.id)
					elif actor.native_movement.state252 != 4:
						cancel_attack(actor.id)
					return
				if handoff:
					actor.heading = Vector2.ZERO
					actor.native_movement.stop()
					var result := actor.native_melee.step(context) if actor.native_melee.active() else actor.native_melee.request(context)
					if not actor.native_melee.active() and str(result.get("reason", "")) == MeleeAction.STALE_MODE_REFUSAL \
							and _retire_legacy_hand_control(actor):
						context = _melee_context(actor, target)
						if context.has("error"):
							error = str(context["error"])
							return
						result = actor.native_melee.request(context)
					_apply_melee_result(actor, result)
					if result.get("outcome") == "reposition":
						actor.native_melee.cancel()
						actor.native_runtime["secondary"] = 0
						actor.native_runtime["state336"] = 0
						actor.native_movement.state252 = 4
						actor.native_movement.substate254 = 1
						if actor.support_ref != target.support_ref or actor.support_layer != target.support_layer:
							# The target changed floors during melee. Route to the threshold on our floor first.
							actor.native_pursuit.clear()
							_tick_native_pursuit(actor, target, radius, context)
						else:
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
			# Corpse flags are mirrored in the profile, not inputs to stat/rate changes.
			if actor.native_profile.has("flags"):
				actor.native_profile["flags"] = current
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
		sim.point_destination_raw = PathWindow.NO_GOAL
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

## A retained legacy hand control (a restored in-flight melee) is carried
## only for its owned action. Once the action, its FIFO and the control are
## quiescent, the control is recomputed from the durable items so the
## corrected derivation owns the next request with no manual equipment
## operation. Returns true when the retained control was retired.
func _retire_legacy_hand_control(actor: ActorState) -> bool:
	if not _native_alive(actor):
		return false # A fallen actor keeps its marker; the scan never runs past it.
	if actor.native_melee.active() or not actor.native_melee.pending_events.is_empty():
		return false
	var motion := actor.native_motion
	if motion == null or motion.pending_control() or motion.queued != 0:
		return false
	var equipment := _native_equipment(actor)
	if equipment.has("error") or int(equipment["hand"]["mode"]) == motion.weapon_mode:
		return false
	var reason := _configure_native_actor(actor, actor.native_type,
		int(actor.native_profile["movement"]), actor.native_movement.mode,
		int(equipment["first"]), int(equipment["second"]))
	if not reason.is_empty():
		error = reason
		return false
	actor.native_profile_revision = -1
	reason = _refresh_actor_profile(actor)
	if not reason.is_empty():
		error = reason
		return false
	_legacy_hand_retire_ids.erase(actor.id)
	return true

func _apply_melee_result(actor: ActorState, result: Dictionary) -> void:
	if result.has("error"):
		error = str(result["error"])
		return
	if result.get("outcome") == "started" and actor.id != player_id:
		creature_voice.emit(actor.native_type, 1, actor.native_movement.world_position)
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
	# The action's close boundary: a retained legacy control ends with its
	# action, never lingering until a manual equipment operation. The marker set
	# keeps this a dictionary hit, not a per-actor equipment scan; when finish
	# schedules a pending replacement, the per-tick site retries once the
	# control settles.
	if not actor.native_melee.active() and _legacy_hand_retire_ids.has(actor.id):
		_retire_legacy_hand_control(actor)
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
			_receive_attack(event, source, target, true)
		# 081E90EC emits cMSS event5/subtype2 after dispatching the ordinary attack.
		if source.id == player_id and source.native_reference <= 16 \
				and int(source.native_runtime["class"]) == 1:
			hero_weapon_swing.emit(int(event["weapon_mode"]), source.native_movement.world_position)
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

func _emit_weapon_contact(event: Dictionary, source: ActorState, target: ActorState, slot: int) -> void:
	if source.id != player_id or sim == null or sim.walk == null or not target.native_movement.positioned:
		return
	var cell := Vector2i(target.cell.floor())
	if sim.walk.surface_code(cell.x, cell.y) < 0 or _native_items.category_of(source.native_type) == 12:
		return
	var operands: Dictionary = event["source_operands"]
	var held: Dictionary = operands["held"]
	if int(operands["second_hand"]) != 0 or bool(operands["effect49"]):
		return # The selected native hand must be unambiguous.
	if slot == 2 and target.native_type in [512,536,543,545,567,568,569,570,573,574,575,576,577,578,579,580,581,582,584,585,586,587,588,591]:
		return # Retail routes these failed contacts through a separate miss cue.
	var profile := 0
	if held.is_empty() and int(event["weapon_mode"]) == 0:
		profile = 502
	elif not held.is_empty():
		profile = _native_items.sound_profile(int(held["definition"]))
	if profile > 0:
		hero_weapon_contact.emit(profile, slot, target.native_movement.world_position)


func _receive_attack(event: Dictionary, source: ActorState, target: ActorState, ordinary_melee: bool = false) -> void:
	var meteor: Variant = event.get(PositionedMeteor.ACTION)
	if not _native_alive(target) or target.native_movement.state252 in [9,10] \
			or (target.native_flags & 0x10) != 0 or int(target.native_runtime["secondary"]) in [6,7] \
			or (meteor == null and (HandMode.raw_distance(source.native_movement.world_position, target.native_movement.world_position) > 1500 \
				or not _combat_hostility(source, target))):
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
		if ordinary_melee:
			_emit_weapon_contact(event, source, target, 2)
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
			ambient.draw() # Native draw is consumed even on the zero-query branch.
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
	if ordinary_melee:
		_emit_weapon_contact(event, source, target, 1)
	target.native_runtime["hp_cache"] = mini(int(target.native_runtime["hp_cache"]), target.hp)
	target.hp = maxi(0, target.hp - loss)
	if target.id != player_id:
		creature_voice.emit(target.native_type, 7 if target.hp == 0 else (3 if target.hp <= 25 else 2),
			target.native_movement.world_position)
	target.native_target_id = source.id
	_receive_source_group_retaliation(source, target)
	if meteor == null:
		native_transitions.append({"kind": "hit", "source": source.id, "target": target.id,
			"serial": event["serial"], "loss": loss, "hp": target.hp})
	if target.id == player_id:
		player_hp = target.hp
	if target.hp == 0:
		_consume_native_death(target, source)

## 83860FE kind823 fills damage halfwords but leaves +20 at zero:
## 81FAC30 still samples AW/VW and takes its ordinary accuracy roll.
func _receive_meteor(source: ActorState, target: ActorState, raw: Vector4i) -> void:
	if not _source_event_adapter._hostility(source, target).get("hostile", false): return
	# Explicitly refuse unrecovered reflection/ownership effects.
	if _source_item_query(target, 858) != 0.0 or _has_effect(target, 26) or _has_effect(target, 56): return
	_receive_attack({PositionedMeteor.ACTION: raw}, source, target)


func _skill_total(actor: ActorState, id: int) -> int:
	for skill: Dictionary in actor.native_profile["skills"]:
		if int(skill["id"]) == id: return int(skill["total"])
	return 0

const Merchants := preload("res://formats/merchants.gd")
var _ordinary_trader_cells: Dictionary[Vector2i, bool] = {}
var _ordinary_trader_catalog_read := false

func _has_trade_service(type: int, runtime: Dictionary) -> bool:
	var services := int(runtime.get("flags512", 0)) & 0x7000
	if services != 0:
		return (services & 0x2000) != 0
	var trader_type := 692 if campaign.is_empty() else 239
	if type != trader_type or (not campaign.is_empty() and not quest_log._owns_glorb_source()) \
			or runtime.get("origin") != "authored" or int(runtime.get("source_offset", -1)) < 0:
		return false
	var tags: Array = runtime.get("creation_tags", [])
	if tags.size() != 5 or tags[0] != [1, "NON_UNIQUE"] or tags[1] != [2, trader_type] \
			or tags[2] != [36, 0] or tags[3][0] != 4 or not tags[3][1] is Vector3i:
		return false
	if not _ordinary_trader_catalog_read:
		_ordinary_trader_catalog_read = true
		var catalog := "bin/merc.bin" if campaign.is_empty() else "bin/addon/merc.bin"
		var source := Sacred.Pak.resolve(install.path_join(catalog))
		for row: Vector3i in Merchants.decode(FileAccess.get_file_as_bytes(source)):
			if row.z == 0: _ordinary_trader_cells[Vector2i(row.x, row.y)] = true
	# Resolve stock service at its authored placement, not the NPC's wandered position.
	var cell: Vector3i = tags[3][1]
	return _ordinary_trader_cells.has(Vector2i(cell.x, cell.y))

func _is_merchant(merchant: ActorState) -> bool:
	return game_active and _native_alive(merchant) \
		and _has_trade_service(merchant.native_type, merchant.native_runtime)
var _merchant_window_reference := 0 # 8593C3A/8593924 window owner, not save state.

func _merchant_reachable(hero: ActorState, merchant: ActorState) -> bool:
	if not _is_merchant(merchant) or not _native_alive(hero) \
			or not hero.native_movement.positioned or not merchant.native_movement.positioned \
			or hero.support_ref != merchant.support_ref or hero.support_layer != merchant.support_layer:
		return false
	var reach := (HandMode.body_radius(hero.native_type, int(hero.native_runtime["weapon_mode"])) \
		+ HandMode.body_radius(merchant.native_type, int(merchant.native_runtime["weapon_mode"]))) / 2
	return HandMode.raw_distance(hero.native_movement.world_position, merchant.native_movement.world_position) <= ((3 * reach) >> 1)

func open_merchant(merchant_id: int) -> String:
	var hero := registry.get_actor(player_id)
	var merchant := registry.get_actor(merchant_id)
	if not _merchant_reachable(hero, merchant):
		return "The merchant is out of reach."
	var problem := _bind_source_adapters(false, false)
	if not problem.is_empty(): return problem
	if _native_balance.i32(4708, -1) != 0:
		return "Merchant realization requires the installed zero slot bonus."
	var readers := NativeLoot.read_native_pools(install, _native_items)
	if readers.has("error"): return str(readers.error)
	var parts := _native_balance.merchant_parts()
	if parts.has("error"): return str(parts.error)
	readers.merge({"items": _native_items, "weapons": _native_weapons, "wpmod": _native_wpmod,
		"definition_metadata": native_definition_metadata, "difficulty": ambient.difficulty, "parts": parts.entries})
	var attributes: PackedInt32Array = hero.native_profile["attributes"]
	var ranks := {}
	for skill: Dictionary in hero.native_profile["skills"]:
		ranks[int(skill["id"])] = int(skill["total"])
	var buyer := {"type": hero.native_type, "level": hero_level, "skill_ranks": ranks,
		"admission_attributes": PackedInt32Array([attributes[0], attributes[1], attributes[5], attributes[2]])}
	var staged := _stage_items()
	var same_merchant := _merchant_window_reference == merchant.native_reference
	if not same_merchant:
		# 8590CB2(1) clears the shared tabs, not a per-merchant inventory.
		# Old saves can still have stock from both traders, so reset all three tabs.
		var stock_owner: ActorState
		for item: ItemInstances.Instance in staged.all_instances():
			if item.location == ItemInstances.Location.INVENTORY \
					and item.native_state.get("inventory_owner_ref") in [20, 21, 22] \
					and item.owner_id != 0:
				stock_owner = registry.get_actor(item.owner_id)
				if stock_owner == null or not _has_trade_service(stock_owner.native_type, stock_owner.native_runtime): continue
				staged.despawn(item.instance_id)
	var random_state: RefCounted = ambient.copy()
	var generated := MerchantStock.populate(staged, merchant_id, int(merchant.native_profile["level"]),
		native_next_reference, buyer, readers, _realization_readers, random_state.draw, same_merchant)
	if generated.has("error"): return str(generated.error)
	items = staged
	ambient.rng_state = random_state.rng_state
	native_next_reference = int(generated.next_reference)
	_merchant_window_reference = merchant.native_reference
	return ""

func merchant_price(merchant_id: int, item_id: int, buying: bool) -> int:
	var hero := registry.get_actor(player_id)
	var merchant := registry.get_actor(merchant_id)
	if not _merchant_reachable(hero, merchant):
		return -1
	var item := items.instance(item_id)
	if item == null or item.location != ItemInstances.Location.INVENTORY \
			or item.owner_id != (merchant_id if buying else player_id) or item.source_ref <= 0 \
			or item.definition_id in InventoryGrid.COSMETIC_HAIR:
		return -1
	if buying and (not item.native_state.get(InventoryGrid.KEY) is Vector2i \
			or item.native_state.get("inventory_owner_ref", 0) not in [20, 21, 22]):
		return -1
	var sector := Movement.native_cell(hero.native_movement.world_position) / Sacred.SECT
	var region := map_region(sector)
	if region < 0 or hero.native_profile.is_empty():
		return -1
	# 82C71FC -> 80CF600: 1 + 128 / 100, stored as float32 by MerchantQuote.
	var factor := 2.28 if native_source_context.has("pacified_trade_regions") \
		and native_source_context["pacified_trade_regions"].has(region) else 1.0
	return MerchantQuote.price(item, _native_balance, factor, _skill_total(hero, 21), hero_level,
		int(hero.native_profile["attributes"][5]), buying)

## Recheck the confirmation against current ownership, price and capacity.
## No equipment changes: leave the actor profile and equipment revisions alone.
func merchant_checkout(merchant_id: int, item_id: int, buying: bool, confirmed_price: int) -> String:
	var price := merchant_price(merchant_id, item_id, buying)
	if price < 0 or price != confirmed_price:
		return "The item or merchant quote is no longer available."
	if buying and hero_gold < price:
		return "Not enough gold."
	if not buying and hero_gold > 0xffffffff - price:
		return "The sale exceeds the hero's gold limit."
	var staged := _stage_items()
	var problem := ""
	if buying:
		var hero := registry.get_actor(player_id)
		problem = staged.transfer(item_id, ItemInstances.Location.INVENTORY, player_id, hero.native_reference)
		if problem.is_empty():
			problem = InventoryGrid.arrange(staged, player_id, _native_items, _native_weapons)
		if problem.is_empty():
			var item := staged.instance(item_id)
			item.native_inline.encode_u32(4, item.native_inline.decode_u32(4) & ~0x200000)
	else:
		var item := staged.instance(item_id)
		var tab := MerchantStock.sale_tab(_native_items.category_of(item.definition_id))
		var cell := MerchantStock.first_fit(staged, merchant_id, 20 + tab, item.definition_id, _native_items, _native_weapons)
		if cell.x < 0:
			staged.despawn(item_id) # Native 46/7 retires stock that no tab can place.
		else:
			problem = staged.transfer(item_id, ItemInstances.Location.INVENTORY, merchant_id, 20 + tab)
			item.native_state[InventoryGrid.KEY] = cell
	if not problem.is_empty():
		return problem
	items = staged
	hero_gold += -price if buying else price
	return ""

func _release_native_hand(actor: ActorState, slot: int) -> void:
	for instance: ItemInstances.Instance in items.all_instances():
		if instance.owner_id == actor.id and instance.location == ItemInstances.Location.EQUIPPED and instance.slot == slot:
			items.transfer(instance.instance_id, ItemInstances.Location.GROUND, 0, 0, -1, Movement.native_cell(actor.native_movement.world_position))
			items.set_ground_source(instance.instance_id, Vector3i(actor.native_movement.world_position.x, actor.native_movement.world_position.y, 0), actor.support_layer, actor.support_ref, {})
			actor.native_profile_revision = -1
			error = _refresh_actor_profile(actor)
			loot_dirty = true
			ground_item_emitted.emit(instance.instance_id, actor.cell)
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
	WoodElfBow.cancel(victim)
	if victim.id == player_id and victim.native_type == 8:
		var command: Variant = victim.native_runtime.get("stationary_attack")
		if command is Dictionary and command.has("weapon_ref"):
			cancel_attack(victim.id) # The shot's FX belongs to the world, not the dying command.
	if victim.native_runtime.has("art_action"): AttackArt.finish(victim)
	victim.native_runtime.erase("attack_art_approach")
	if victim.native_runtime.has(PositionedTeleport.ACTION): PositionedTeleport._clear(victim)
	if victim.native_runtime.has(PositionedMeteor.ACTION): PositionedMeteor.clear(victim)
	victim.native_runtime.erase("confusion")
	victim.native_death_consumed = true
	victim.flags &= ~ActorState.FLAG_ALIVE
	if _ambient_actor_ids.has(victim.id):
		# A reactivated actor may die outside the sector that previously retained it.
		for sector: Vector2i in ambient.sectors:
			ambient.sectors[sector]["retained"].erase(victim.id)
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
	if native_source_context.has(QuestCast.GLORB_DROPS):
		context["source_drop_definition"] = NativeLoot.authored_drop_at(native_source_context[QuestCast.GLORB_DROPS],
			int(source["type"]), int(Time.get_unix_time_from_system()))
	var ledger := NativeLoot.process_death(source, beneficiary, context, readers, ambient.draw)
	if ledger.has("error"):
		error = str(ledger["error"])
		native_transitions.append({"kind": "generation_refused", "victim": victim.id, "error": error})
		return
	if not _emit_generation(ledger, victim.support_ref, victim.cell):
		return
	native_transitions.append({"kind": "generation", "victim": victim.id, "ledger": ledger})

## Materializes a loot-producer ledger: references, currency and ground items.
func _emit_generation(ledger: Dictionary, support_ref: int, origin_cell: Vector2) -> bool:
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
		var placement: Dictionary = emitted.get("native_generated_placement", {}).duplicate()
		var flight := GroundLootMotion.launch(placement, position, support_ref, sim.interior)
		if not flight.is_empty():
			_ground_motion_active = true
			placement["flight"] = flight
			position = GroundLootMotion.raw_position(flight)
		var layer := int(emitted["support_layer"])
		if emitted["kind"] == "currency":
			var coin := emitted.duplicate(true)
			coin["native_generated_placement"] = placement
			items.register_ground(placement)
			coin["position"] = position
			coin["reference"] = retained.pop_front() if not retained.is_empty() else _allocate_native_reference()
			coin["consumed"] = false
			coin["support_ref"] = support_ref
			native_currency.append(coin)
			emitted["instance_id"] = -int(coin["reference"])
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
	for emitted: Dictionary in ledger["produced"]:
		if emitted.has("instance_id"):
			ground_item_emitted.emit(emitted["instance_id"], origin_cell)
	return true

func _advance_ground_loot(elapsed: float) -> void:
	if not _ground_motion_active or sim.interior == null or elapsed <= 0.0: return
	_ground_motion_active = false
	for item: ItemInstances.Instance in items.all_instances():
		if item.location != ItemInstances.Location.GROUND: continue
		var ground: Dictionary = item.native_state.get("ground", {})
		if not _step_ground_loot(ground, "placement", "layer", "support", elapsed): continue
		var raw: Vector3i = ground["position"]
		item.cell = Movement.native_cell(Vector2i(raw.x, raw.y))
		item.source_relation = int(ground["support"])
	for coin: Dictionary in native_currency:
		if not coin["consumed"]:
			_step_ground_loot(coin, "native_generated_placement", "support_layer", "support_ref", elapsed)


func _step_ground_loot(ground: Dictionary, placement: String, layer: String, support: String, elapsed: float) -> bool:
	var data: Dictionary = ground.get(placement, {})
	var flight: Dictionary = data.get("flight", {})
	if not flight.get("airborne", false): return false
	var admitted := GroundLootMotion.advance(flight, int(ground[layer]), int(ground[support]), sim.interior, elapsed)
	var point := GroundLootMotion.raw_position(flight)
	var previous: Vector3i = ground["position"]
	if point.x != previous.x or point.y != previous.y or admitted.y != int(ground[support]):
		items.register_ground(data)
	ground[layer] = admitted.x
	ground[support] = admitted.y
	ground["position"] = point
	_ground_motion_active = _ground_motion_active or bool(flight["airborne"])
	loot_dirty = true
	return true

func _consume_reward269(event: Dictionary) -> void:
	var hero := registry.get_actor(player_id)
	if hero == null or int(event["receiver_ref"]) != hero.native_reference:
		error = "event269 recipient is outside the ordinary current-hero reward lane"
		return
	native_transitions.append({"kind": "reward", "event": event.duplicate(true)})
	award_xp(int(event["amount"]))

func _native_slot(actor: ActorState, item: ItemInstances.Instance, container: ItemInstances = items,
		requested_slot: int = -1) -> int:
	var category := _native_items.category_of(item.definition_id)
	var slot := int({6:1,17:0,25:17,18:3,24:4,22:5,21:15,19:2,23:16,29:1,33:14,13:12}.get(category, -1))
	if category == 5:
		var row := _native_items.weapon_row_of(item.definition_id)
		if _native_weapons.type_at(row) <= 0: return -1
		slot = 12 if _native_weapons.mode(row) in [7, 12] else 13
	if category in [8,20]:
		if requested_slot >= 0:
			return requested_slot if requested_slot in ([8,9,10,11] if category == 8 else [6,7]) \
				and _slot_admitted(actor, requested_slot) else -1
		for candidate: int in ([8,9,10,11] if category == 8 else [6,7]):
			if not _slot_admitted(actor, candidate): continue
			var occupied := false
			for current: ItemInstances.Instance in container.all_instances():
				if current.owner_id == actor.id and current.location == ItemInstances.Location.EQUIPPED and current.slot == candidate:
					occupied = true
			if not occupied: return candidate
		return -1
	return slot if _slot_admitted(actor, slot) and (requested_slot < 0 or requested_slot == slot) else -1

func _slot_admitted(actor: ActorState, slot: int) -> bool:
	if actor.native_reference > 16: return slot >= 0 and slot <= 17
	return EquipmentSlots.admits(actor.native_type, slot)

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

## 8368F44 uses the weapon descriptor's raw mode and a one-hop parent.
func _two_handed(definition: int) -> bool:
	if _native_items.category_of(definition) != 5: return false
	var row := _native_items.weapon_row_of(definition)
	var parent := _native_weapons.parent_type(row)
	return _native_weapons.mode(row) in [2, 3, 4, 7, 12] \
		or (parent if parent > 0 else definition) in [4067, 4068, 4069, 4070, 4071, 4072]


func _occupies_equip_slot(definition: int, slot: int, current: ItemInstances.Instance) -> bool:
	return current.slot == slot or (slot in [12, 13] and current.slot == 25 - slot \
		and (_two_handed(definition) or _two_handed(current.definition_id)))


func equip_item(instance_id: int, requested_slot: int = -1) -> String:
	var actor := registry.get_actor(player_id)
	var item := items.instance(instance_id)
	if actor == null or item == null or item.owner_id != player_id or item.location not in [ItemInstances.Location.INVENTORY, ItemInstances.Location.EQUIPPED]:
		return "equip requires this hero's carried instance"
	if item.definition_id in InventoryGrid.COSMETIC_HAIR:
		return "Hair is part of the character's appearance."
	if requested_slot < -1:
		return "item has no compatible native worn slot"
	if item.location == ItemInstances.Location.EQUIPPED and (requested_slot < 0 or requested_slot == item.slot):
		return ""
	var reason := _item_admission(actor, item)
	if reason != "": return reason
	var slot := _native_slot(actor, item, items, requested_slot)
	if slot < 0: return "item has no compatible native worn slot"
	var staged := _stage_items()
	staged.restore_next_id(items.next_id())
	for current: ItemInstances.Instance in staged.all_instances():
		if current.owner_id == player_id and current.location == ItemInstances.Location.EQUIPPED \
				and _occupies_equip_slot(item.definition_id, slot, current):
			reason = staged.transfer(current.instance_id, ItemInstances.Location.INVENTORY, player_id, actor.native_reference)
			if not reason.is_empty(): return reason
	var translation: Dictionary = _source_item_adapter.class_translation(actor.native_type, item.definition_id)
	if translation.has("error"): return str(translation["error"])
	var remapped := int(translation["translation"])
	if remapped == 0 or remapped == 32352: remapped = item.definition_id
	staged.remap_definition(instance_id, remapped)
	reason = staged.transfer(instance_id, ItemInstances.Location.EQUIPPED, player_id, actor.native_reference, slot)
	if not reason.is_empty(): return reason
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
	if item.definition_id in InventoryGrid.COSMETIC_HAIR:
		return "Hair is part of the character's appearance."
	if item.location == ItemInstances.Location.INVENTORY:
		return ""
	var staged := _stage_items()
	staged.restore_next_id(items.next_id())
	var reason := staged.transfer(instance_id, ItemInstances.Location.INVENTORY, player_id, actor.native_reference)
	if not reason.is_empty():
		return reason
	return _commit_item_container(actor, staged)


## Validate the complete swap before changing any live item or anchor.
func place_inventory_item(instance_id: int, cell: Vector2i) -> String:
	var item := items.instance(instance_id)
	var actor := registry.get_actor(player_id)
	if actor == null or item == null or item.owner_id != player_id \
			or item.location not in [ItemInstances.Location.INVENTORY, ItemInstances.Location.EQUIPPED]:
		return "placement requires this hero's carried instance"
	if item.definition_id in InventoryGrid.COSMETIC_HAIR:
		return "Hair is part of the character's appearance."
	var plan := InventoryGrid.plan_move(items, player_id, item, cell, _native_items, _native_weapons)
	if plan.has("error"): return plan["error"]
	var displaced := int(plan.get("displaced", 0))
	if item.location == ItemInstances.Location.INVENTORY:
		if displaced != 0:
			items.instance(displaced).native_state[InventoryGrid.KEY] = plan["cell"]
		if displaced != 0 or item.native_state.get(InventoryGrid.KEY) != cell:
			item.native_state[InventoryGrid.KEY] = cell
			items.revision += 1
		return ""
	var staged := _stage_items()
	var reason := staged.transfer(instance_id, ItemInstances.Location.INVENTORY, player_id, actor.native_reference)
	if not reason.is_empty():
		return reason
	var incoming := staged.instance(instance_id)
	incoming.native_state[InventoryGrid.KEY] = cell
	if displaced != 0:
		staged.instance(displaced).native_state[InventoryGrid.KEY] = plan["cell"]
	return _commit_item_container(actor, staged)


## The inventory window's autosort button; `by_rows` is its toggled state.
func autosort_inventory(by_rows: bool) -> String:
	if registry.get_actor(player_id) == null:
		return "autosort requires the hero"
	var reason := InventoryGrid.autosort(items, player_id, _native_items, _native_weapons, by_rows)
	if reason.is_empty():
		items.revision += 1
	return reason


func actor_label(actor: ActorState) -> String:
	var name_ref := int(actor.native_runtime.get("script_name_resource", 0))
	if name_ref != 0 and dialogue_runtime != null:
		var name := Sacred.Resources.presentation_text(dialogue_runtime._resolve("res:%d" % name_ref))
		if not name.is_empty(): return name
	return definition_label(actor.native_type)


func definition_label(type: int) -> String:
	var ref := _native_items.base_name_reference(type)
	if ref <= 0: return ""
	return _pickup_resource(ref)


func _pickup_resource(ref: int) -> String:
	if ref >= 0x80000000: ref -= 0x100000000
	if _hud_resources == null:
		_hud_resources = Sacred.Resources.for_install(install)
	return Sacred.Resources.presentation_text(_hud_resources.by_id(ref))

const ATTRIBUTE_NAMES := ["Strength", "Endurance", "Dexterity", "Physical regeneration", "Mental regeneration", "Charisma"]

## The mounted text a numeric opcode-115 name id resolves to, through the same
## resource path actor_label consumes. Empty when the id does not resolve.
func group_name_text(res: int) -> String:
	if res <= 0 or dialogue_runtime == null:
		return ""
	return Sacred.Resources.presentation_text(dialogue_runtime._resolve("res:%d" % res))

## An ambient group name is re-derived from the mounted class tree, never
## trusted from the save. The five provenance fields are all-or-none and
## strictly typed; the procedure must be the exact `Sector<xx><yyy>Enter` of a
## sector the save actually visited, a live actor must be a real ambient
## source birth, and the saved offsets must name the Fill record that owns the
## birth -- in the combined transition-span execution order, with only the
## declarations preceding that Fill deciding the first match, that Fill's
## population containing the type, and its mounted rectangle containing the
## immutable birth cell (the actor's CURRENT position is never consulted --
## it moves). Consistency with the mount is the whole guarantee, not
## authentication of the save's author.
func _validate_ambient_group_name(incoming: Dictionary, runtime: Dictionary,
		snap: Dictionary, retired: bool) -> String:
	if dialogue_runtime == null:
		return "saved ambient group name has no mounted class source"
	for field: String in ["script_name_resource", "name_offset", "name_proc", "name_fill", "name_cell"]:
		if not runtime.has(field):
			return "saved ambient group name lacks its complete provenance"
	var name_res: Variant = runtime["script_name_resource"]
	var offset: Variant = runtime["name_offset"]
	var fill_offset: Variant = runtime["name_fill"]
	if not name_res is int or not offset is int or not fill_offset is int \
			or name_res <= 0 or offset < 0 or fill_offset < 0 or group_name_text(name_res).is_empty():
		return "saved ambient group name is not a mounted resolvable name record"
	var procedure: Variant = runtime["name_proc"]
	if not procedure is String:
		return "saved ambient group name procedure is not its authored string"
	var cell: Variant = runtime["name_cell"]
	if not cell is Vector2i:
		return "saved ambient group name birth cell is malformed"
	var match := RegEx.create_from_string("^Sector([0-9]{2})([0-9]{3})Enter$").search(procedure)
	if match == null:
		return "saved ambient group name is not an entered sector procedure"
	var sector := Vector2i(int(match.get_string(1)), int(match.get_string(2)))
	var visited := false
	for pair: Variant in snap.get("sector_lifecycle", {}).get("visited", []):
		if pair is Array and pair.size() == 2 and int(pair[0]) == sector.x and int(pair[1]) == sector.y:
			visited = true
			break
	if not visited:
		return "saved ambient group name comes from a sector the save never entered"
	if not retired:
		var sourced := false
		for source: Dictionary in snap.get("ambient_source", {}).get("actors", []):
			if int(source.get("actor_id", 0)) == int(incoming["id"]):
				sourced = true
				break
		if not sourced:
			return "saved ambient group name is not an ambient source birth"
	var type := int(incoming.get("native_type", -1))
	var spans: Array[Dictionary] = dialogue_runtime.table.transition_procedures(procedure)
	var first := {}
	var fill: Dictionary = {}
	var fill_seen := false
	for span: Dictionary in spans:
		var records: Array = dialogue_runtime.vm.decode(dialogue_runtime.code,
			int(span["offset"]), int(span["length"]))
		if records.is_empty() and int(span["length"]) != 0:
			return "saved ambient group name procedure is undecodable"
		for record: Dictionary in records:
			var op := int(record["op"])
			if op in [ScriptVM.OP_IF, ScriptVM.OP_ELSEIF, ScriptVM.OP_ELSE]:
				return "saved ambient group name procedure has unordered declarations"
			if op == ScriptVM.OP_MAKE_GROUP:
				var decl := ScriptVM.make_group_declaration(record["args"])
				if decl.is_empty():
					return "saved ambient group name procedure has an unsupported MakeGroup"
				for member: int in decl["types"]:
					if not first.has(member):
						first[member] = {"decl": decl, "offset": int(record["offset"])}
			elif op in [ScriptVM.OP_FILL_SECTOR, ScriptVM.OP_FILL_REGION] and not fill_seen:
				if int(record["offset"]) != fill_offset:
					continue
				fill_seen = true
				fill = record
				break
		if fill_seen:
			break
	if not fill_seen:
		return "saved ambient group name fill record is not in its source procedure"
	var reached_decl: Dictionary = first.get(type, {})
	if reached_decl.is_empty() or int(reached_decl["decl"]["name_res"]) != name_res \
			or int(reached_decl["offset"]) != offset:
		return "saved ambient group name is not its type's first declared record"
	var population: Array[int] = AmbientFill.population_types(fill["args"])
	if not population.has(type) or not AmbientFill.bounds(fill["args"], sector).has_point(cell):
		return "saved ambient group name birth is not owned by its fill's population/rectangle"
	return ""

## The save's equipped item rows owned by one actor id.
static func _ambient_equip_rows(snap: Dictionary, actor_id: int) -> Array:
	var rows: Array = []
	for row: Variant in snap.get(SCHEMA_KEY_ITEMS, []):
		if row is Dictionary and int(row.get("owner_id", -1)) == actor_id \
				and int(row.get("location", -1)) == ItemInstances.Location.EQUIPPED:
			rows.append(row)
	return rows


## An ambient MakeGroup weapon birth is re-derived from the mounted class
## tree, never trusted from the save. The six provenance fields are
## all-or-none and strictly typed; the procedure must be the exact
## `Sector<xx><yyy>Enter` of a sector the save actually visited; the record
## at equip_offset must be the type's FIRST declaration and carry the saved
## pool as its main-hand pair; the Fill at equip_fill must own the
## population and the immutable birth cell; and the actor must own exactly
## one equipped family main-hand item whose source_ref and association are
## the birth's reserved identity. Consistency with the mount is the whole
## guarantee, not authentication of the save's author.
func _validate_ambient_group_equip(incoming: Dictionary, runtime: Dictionary,
		snap: Dictionary, equipped_rows: Array, retired: bool) -> String:
	if runtime.get("origin") != "ambient":
		return "saved MakeGroup equip provenance is not an ambient birth"
	for field: String in ["equip_proc", "equip_offset", "equip_fill", "equip_pool",
			"equip_cell", "equip_level"]:
		if not runtime.has(field):
			return "saved MakeGroup equip lacks its complete provenance"
	var procedure: Variant = runtime["equip_proc"]
	var offset: Variant = runtime["equip_offset"]
	var fill_offset: Variant = runtime["equip_fill"]
	var pool: Variant = runtime["equip_pool"]
	if not procedure is String or not offset is int or not fill_offset is int \
			or not pool is int or offset < 0 or fill_offset < 0 or pool < 0 or pool > 254 \
			or not _save_integer(runtime["equip_level"], 1, 65535):
		return "saved MakeGroup equip provenance is malformed"
	var cell: Variant = runtime["equip_cell"]
	if not cell is Vector2i:
		return "saved MakeGroup equip birth cell is malformed"
	if dialogue_runtime == null:
		return "saved MakeGroup equip has no mounted class source"
	var type := int(incoming.get("native_type", -1))
	var match := RegEx.create_from_string("^Sector([0-9]{2})([0-9]{3})Enter$").search(procedure)
	if match == null:
		return "saved MakeGroup equip is not an entered sector procedure"
	var sector := Vector2i(int(match.get_string(1)), int(match.get_string(2)))
	var visited := false
	for pair: Variant in snap.get("sector_lifecycle", {}).get("visited", []):
		if pair is Array and pair.size() == 2 and int(pair[0]) == sector.x and int(pair[1]) == sector.y:
			visited = true
			break
	if not visited:
		return "saved MakeGroup equip comes from a sector the save never entered"
	if not retired:
		var sourced := false
		for source: Dictionary in snap.get("ambient_source", {}).get("actors", []):
			if int(source.get("actor_id", 0)) == int(incoming["id"]):
				sourced = true
				break
		if not sourced:
			return "saved MakeGroup equip is not an ambient source birth"
	var spans: Array[Dictionary] = dialogue_runtime.table.transition_procedures(procedure)
	var first := {}
	var fill: Dictionary = {}
	var fill_seen := false
	for span: Dictionary in spans:
		var records: Array = dialogue_runtime.vm.decode(dialogue_runtime.code,
			int(span["offset"]), int(span["length"]))
		if records.is_empty() and int(span["length"]) != 0:
			return "saved MakeGroup equip procedure is undecodable"
		for record: Dictionary in records:
			var op := int(record["op"])
			if op == ScriptVM.OP_MAKE_GROUP:
				var decl := ScriptVM.make_group_declaration(record["args"])
				if decl.is_empty():
					return "saved MakeGroup equip procedure has an unsupported MakeGroup"
				for member: int in decl["types"]:
					if not first.has(member):
						first[member] = {"decl": decl, "offset": int(record["offset"])}
			elif op in [ScriptVM.OP_FILL_SECTOR, ScriptVM.OP_FILL_REGION] and not fill_seen:
				if int(record["offset"]) != fill_offset:
					continue
				fill_seen = true
				fill = record
				break
		if fill_seen:
			break
	if sector != EQUIP_WITNESS_SECTOR or offset != EQUIP_WITNESS_RECORD_OFFSET \
			or fill_offset != EQUIP_WITNESS_FILL_OFFSET or pool != EQUIP_WITNESS_POOL:
		return "saved MakeGroup equip is not the mounted witness cohort"
	if not fill_seen:
		return "saved MakeGroup equip fill record is not in its source procedure"
	var reached: Dictionary = first.get(type, {})
	if reached.is_empty() or int(reached["offset"]) != offset:
		return "saved MakeGroup equip is not its type's first declared record"
	var decl: Dictionary = reached["decl"]
	var pairs: Array = decl["pairs"]
	if pairs.size() != 3 or not (pairs[0] is Vector2i) or int((pairs[0] as Vector2i).x) != pool \
			or int(decl["byte8b"]) != 0 or int(decl["ecs"]) != 0:
		return "saved MakeGroup equip record does not own its main-hand pool"
	var population: Array[int] = AmbientFill.population_types(fill["args"])
	# The follower pass may place a row outside the original rectangle.
	# Group restore validates that offset against the admitted leader cell.
	var grouped_birth: bool = int(runtime.get("group", 0)) > 0 and runtime.get("group_cell") == cell
	if not population.has(type) or population.size() != EQUIP_WITNESS_POPULATION.size() \
			or not grouped_birth and not AmbientFill.bounds(fill["args"], sector).has_point(cell):
		return "saved MakeGroup equip birth is not owned by its fill's population/rectangle"
	if equipped_rows.size() != 1:
		return "saved MakeGroup equip birth does not own exactly one worn item"
	var row: Dictionary = equipped_rows[0]
	var definition := int(row["definition_id"])
	if not EQUIP_FAMILY_MAIN.has(definition) or _native_items.category_of(definition) != 5 \
			or int(row["slot"]) != 13 or int(row["source_relation"]) != int(runtime["reference"]) \
			or (int(row["source_flags"]) & 0x402) != 0x402 \
			or int(row["source_ref"]) < EQUIP_REFERENCE_FLOOR \
			or int(row["source_ref"]) >= int(runtime["reference"]):
		return "saved MakeGroup equip item is not the birth's owned family main-hand identity"
	var native: Variant = ItemInstances.decode_native_state(row.get("native_state"))
	if not native is Dictionary or not native.get("realization") is Dictionary:
		return "saved MakeGroup equip item lacks its native realization"
	var realization: Dictionary = native["realization"]
	var arguments: Variant = realization.get("source_arguments")
	if not arguments is Dictionary:
		return "saved MakeGroup equip realization lacks its source arguments"
	if int(arguments.get("level", -1)) != int(runtime["equip_level"]) \
			or str(row.get("native_inline", "")) != (realization.get("native_inline") as PackedByteArray).hex_encode():
		return "saved MakeGroup equip payload or level disagrees with its realization"
	if _native_weapons.native_payload(_native_items.weapon_row_of(definition)).decode_u32(0) \
			!= int(arguments.get("stat_type", -1)):
		return "saved MakeGroup equip realization is not its definition's"
	return ""

func spend_attribute(index: int) -> String:
	var hero := registry.get_actor(player_id)
	if not game_active or not _native_alive(hero): return "No active hero."
	if index < 0 or index >= 6 or hero_attribute_points[index] >= 255: return "Invalid attribute allocation."
	var free := int(hero.native_runtime["free_attribute_points"])
	if free <= 0: return "No attribute points available."
	hero_attribute_points[index] += 1
	invalidate_actor_profile(player_id)
	var problem := refresh_hero_movement()
	if not problem.is_empty():
		hero_attribute_points[index] -= 1
		invalidate_actor_profile(player_id)
		refresh_hero_movement()
		return problem
	hero.native_runtime["free_attribute_points"] = free - 1
	return ""

func spend_skill(id: int) -> String:
	if not game_active or not _native_alive(registry.get_actor(player_id)): return "No active hero."
	if hero_skill_points <= 0: return "No skill points available."
	for skill in hero_skills:
		if skill.id != id: continue
		# 854E358's caller compares permanent rank, not the equipment-adjusted total.
		if skill.level >= mini(hero_level, 255): return "Skill rank is at its level limit."
		skill.level += 1
		invalidate_actor_profile(player_id)
		var problem := refresh_hero_movement()
		if not problem.is_empty():
			skill.level -= 1
			invalidate_actor_profile(player_id)
			refresh_hero_movement()
			return problem
		hero_skill_points -= 1
		return ""
	return "Skill not learned."

func skill_choices() -> PackedByteArray:
	var choices := PackedByteArray()
	var hero := registry.get_actor(player_id)
	if not game_active or not _native_alive(hero) or hero_skills.size() >= 8 or int(hero.native_runtime.learn_points) <= 0:
		return choices
	var unavailable := PackedByteArray()
	for skill in hero_skills: unavailable.append(skill.id)
	for id in _native_creatures.learning_table(hero.native_type):
		if id != 0 and not unavailable.has(id):
			unavailable.append(id)
			choices.append(id)
			if choices.size() == 8: break
	return choices

func learn_skill(id: int) -> String:
	if id <= 0 or id > 255 or not skill_choices().has(id): return "That skill is not available to learn."
	hero_skills.append({"id": id, "level": 1})
	invalidate_actor_profile(player_id)
	var problem := refresh_hero_movement()
	if not problem.is_empty():
		hero_skills.pop_back()
		invalidate_actor_profile(player_id)
		refresh_hero_movement()
		return problem
	registry.get_actor(player_id).native_runtime.learn_points -= 1
	return ""

func skill_name(id: int) -> String:
	if _hud_resources == null: _hud_resources = Sacred.Resources.for_install(install)
	var label := Sacred.Resources.presentation_text(_hud_resources.by_id(9399 + id))
	return label if not label.is_empty() else "Skill %d" % id

static func potion_slot(definition: int) -> int:
	for slot in HUD_POTIONS.size():
		if definition in HUD_POTIONS[slot]: return slot
	return -1

func inventory_rows() -> Array[Dictionary]:
	if _hud_resources == null:
		_hud_resources = Sacred.Resources.for_install(install)
	var rows: Array[Dictionary] = []
	var actor := registry.get_actor(player_id)
	for item: ItemInstances.Instance in items.all_instances():
		if item.owner_id != player_id or item.location not in [ItemInstances.Location.INVENTORY, ItemInstances.Location.EQUIPPED] \
				or item.definition_id in InventoryGrid.COSMETIC_HAIR:
			continue
		var category := _native_items.category_of(item.definition_id)
		var admission := _item_admission(actor, item)
		var slot := _native_slot(actor, item)
		var name := item_label(item)
		if name.is_empty(): name = "Unknown item"
		var title := name
		var lines := PackedStringArray()
		if item.native_inline.size() == 130:
			var data := item.native_inline
			var equipment := category in [5, 6, 8, 13, 17, 18, 19, 20, 21, 22, 23, 24, 25, 29, 33]
			var sockets := ""
			if equipment:
				var flags := data.decode_u32(4)
				var set_id := _native_sets.set_of_item(item.definition_id)
				var set_name := Sacred.Resources.presentation_text(_native_sets.name_of(set_id, _hud_resources))
				if set_id > 0:
					title = "\\cFF80E880" + title
					if not set_name.is_empty(): lines.append("Set: " + set_name)
				elif (flags & 0xf0000) != 0:
					title = "\\cFF%06X" % (0xffdf75 if ((flags >> 16) & 15) >= 7 else 0xc4d8ff) + title
				var capacity := 0
				var occupied := 0
				for index in 8:
					var grade := int(data[12 + index])
					if grade < 1 or grade > 4: continue
					var filled := index < item.native_modifiers.size() and item.native_modifiers[index].decode_u32(0) != 0
					capacity += 1
					occupied += int(filled)
					# Catalog 394–399: empty/fill bronze, silver, gold. Inline gfx is zero-based.
					sockets += "\\gFFFFFFFF%08X" % (392 + mini(grade, 3) + (3 if filled else 0))
				if capacity > 0: title += " (%d/%d)" % [occupied, capacity]
				if category == 5:
					var mode := _native_weapons.mode(_native_items.weapon_row_of(item.definition_id))
					var skill := ActorStats._native_weapon_skill(mode, [int(data[5])], mode in [1, 7], false)
					if skill > 0: lines.append(skill_name(skill))
				var class_mask := flags & NativeSourceItems.CLASS_MASK
				if class_mask != 0 and class_mask != NativeSourceItems.CLASS_MASK:
					var classes := PackedStringArray()
					for type: int in [1, 2, 3, 4, 5, 6, 8, 9]:
						if (class_mask & int(NativeSourceItems.CLASS_BITS[type])) != 0:
							classes.append(["", "Seraphim", "Gladiator", "Battle Mage", "Dark Elf", "Wood Elf",
								"Vampiress", "", "Dwarf", "Daemon"][type])
					lines.append("Class: " + ", ".join(classes))
				lines.append("Price: %d" % data.decode_u32(8))
				var damage := Vector2i.ZERO
				var protection := 0
				for channel in 4:
					damage += Vector2i(data.decode_s16(28 + channel * 2), data.decode_s16(36 + channel * 2))
					protection += data.decode_s16(50 + channel * 2)
				if category == 5 or damage != Vector2i.ZERO:
					lines.append("Damage: %d–%d" % [damage.x, damage.y])
				if category not in [5, 8, 20] or protection != 0:
					lines.append("Protection: %d" % protection)
				var defence := data.decode_s16(46)
				if defence != 0: lines.append("Defence: %d" % defence)
				lines.append("Item level: %d" % data[25])
			if data[20] > 0: lines.append("Required level: %d" % data[20])
			for i in 4:
				var needed := int(data[21+i])
				if needed > 0:
					var attr: int = [0,1,5,2][i]
					lines.append("%sRequired %s: %d\\r" % ["\\cFFFF8080" if needed > actor.native_profile.attributes[attr] else "", ATTRIBUTE_NAMES[attr], needed])
			if data[26] != 0 and data[27] != 0:
				var skill := _hud_resources.by_id(9399 + int(data[26]))
				var have := _skill_total(actor, data[26])
				lines.append("%sRequired %s: %d (current %d)\\r" % ["\\cFFFF8080" if have < data[27] else "",
					skill if not skill.is_empty() else "skill %d" % data[26], data[27], have])
			var bonuses := preload("res://world/bonus_summary.gd").collect([{"native_inline": data,
				"native_modifiers": item.native_modifiers}], actor, _hud_resources, _art_data)
			if not bonuses.is_empty(): lines.append(bonuses)
			for channel in 4:
				var channel_name: String = ["Physical", "Fire", "Magic", "Poison"][channel]
				var low := data.decode_s16(28 + channel * 2)
				var high := data.decode_s16(36 + channel * 2)
				var armour := data.decode_s16(50 + channel * 2)
				if low or high: lines.append("%s damage: %d–%d" % [channel_name, low, high])
				if armour: lines.append("%s armour: %d" % [channel_name, armour])
			if not sockets.is_empty(): lines.append(sockets)
		if not admission.is_empty():
			lines.append("\\cFFFF8080" + str({"native item virtual class admission excludes this hero": "Not usable by this hero class.",
				"native item level requirement is not met": "Level requirement not met.",
				"native item attribute requirement is not met": "Attribute requirement not met.",
				"native item skill requirement is not met": "Skill requirement not met."}.get(admission, admission)) + "\\r")
		rows.append({"instance_id": item.instance_id, "definition_id": item.definition_id,
			"owner_id": item.owner_id, "location": item.location, "slot": item.slot,
			"weapon_slot": slot if category == 5 else -1,
			"backpack_cell": item.native_state.get(InventoryGrid.KEY, Vector2i(-1, -1)),
			"readable": _native_items.book_reference(item.definition_id) != 0,
			"footprint": InventoryGrid.footprint(item.definition_id, _native_items, _native_weapons),
			"name": name, "tooltip_title": title, "details": "\n".join(lines),
			"consumable": potion_slot(item.definition_id) >= 0 or _inventory_rune_id(item.definition_id) > 0,
			"can_equip": item.location == ItemInstances.Location.INVENTORY and admission.is_empty() and slot >= 0,
			"usable": admission.is_empty(), "can_drop": true})
	return rows

## 82315AC searches whole rings in y/x order; the contact sweep instead visits
## the adjacent 3×3 in row order. 811577A keeps the newest registration at the head.
func _collect_rows(hero: ActorState, mode: int, radius: int) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var center := Movement.native_cell(hero.native_movement.world_position)
	for item: ItemInstances.Instance in items.all_instances():
		if item.location != ItemInstances.Location.GROUND or item.source_relation != hero.support_ref \
				or not _collect_allowed(item, mode): continue
		var ground: Dictionary = item.native_state.get("ground", {})
		if ground.get("layer") != hero.support_layer: continue
		var rank := _collect_rank(item.cell - center, radius)
		if rank < 0: continue
		rows.append({"id": item.instance_id, "rank": rank, "point": ground["position"],
			"ref": item.source_ref, "order": ground["placement"].get("registration", 0)})
	for coin: Dictionary in native_currency:
		if coin["consumed"] or coin["support_ref"] != hero.support_ref or coin["support_layer"] != hero.support_layer:
			continue
		var point: Vector3i = coin["position"]
		var rank := _collect_rank(Movement.native_cell(Vector2i(point.x, point.y)) - center, radius)
		if rank < 0: continue
		rows.append({"id": -int(coin["reference"]), "rank": rank, "point": point, "ref": coin["reference"],
			"order": coin.get("native_generated_placement", {}).get("registration", 0), "coin": coin})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["rank"] != b["rank"]: return a["rank"] < b["rank"]
		if a["order"] != b["order"]: return a["order"] > b["order"]
		return a["ref"] > b["ref"] if a["ref"] != b["ref"] else a["id"] > b["id"])
	return rows


func _collect_rank(offset: Vector2i, radius: int) -> int:
	var ring := maxi(absi(offset.x), absi(offset.y))
	if ring > radius: return -1
	return (ring * 39 if radius != 1 else 0) * 39 + (offset.y + 19) * 39 + offset.x + 19


func _collect_destination(hero: ActorState, mode: int) -> Dictionary:
	var used := PackedByteArray()
	used.resize(InventoryGrid.SIZE.x * InventoryGrid.SIZE.y)
	for item: ItemInstances.Instance in items.all_instances():
		if item.owner_id == hero.id and item.location == ItemInstances.Location.INVENTORY \
				and item.native_state.has(InventoryGrid.KEY):
			InventoryGrid.mark(used, item.native_state[InventoryGrid.KEY],
				InventoryGrid.footprint(item.definition_id, _native_items, _native_weapons))
	for row: Dictionary in _collect_rows(hero, mode, 19):
		var id := int(row["id"])
		if _collect_tried.has(id): continue
		if id < 0: return row
		var item := items.instance(id)
		if _ground_quest_category(item.definition_id) or InventoryGrid.first_fit(used,
				InventoryGrid.footprint(item.definition_id, _native_items, _native_weapons)).x >= 0:
			return row
	return {}


func can_collect_nearby(mode: int) -> bool:
	var hero := registry.get_actor(player_id)
	return game_active and _native_alive(hero) and mode in [0, 1, 2] \
		and not _collect_destination(hero, mode).is_empty()


func collect_nearby(mode: int) -> String:
	var hero := registry.get_actor(player_id)
	if not game_active or not _native_alive(hero): return "Collect requires a living hero."
	if mode not in [0, 1, 2]: return "Invalid collection filter."
	_cancel_loot_approach()
	cancel_talk()
	cancel_attack(player_id)
	_collect_mode = mode
	return "" if _next_collect_target(hero) else "No matching loot nearby."


func _next_collect_target(hero: ActorState) -> bool:
	var row := _collect_destination(hero, _collect_mode)
	if row.is_empty():
		_collect_mode = -1
		_collect_tried.clear()
		return false
	var id := int(row["id"])
	var point: Vector3i = row["point"]
	var raw := Vector2i(point.x, point.y)
	pending_pickup_id = maxi(0, id)
	native_pending_currency_ref = maxi(0, -id)
	_queue_move(Movement.native_cell(raw), raw)
	return true


func _complete_collect_sweep(hero: ActorState) -> void:
	if not _native_alive(hero):
		_cancel_loot_approach()
		return
	var id := pending_pickup_id if pending_pickup_id != NO_PICKUP else -native_pending_currency_ref
	if id == 0:
		if pickup_motion != null and float(pickup_motion.control_window(true)["remaining"]) >= 0.2: return
		if not _next_collect_target(hero): return
		id = pending_pickup_id if pending_pickup_id != NO_PICKUP else -native_pending_currency_ref
	if not _collect_reaching:
		var raw := sim.point_destination_raw
		if (sim.pending_goal != PathWindow.NO_GOAL or sim.path_window.has_goal()) \
				and (raw == PathWindow.NO_GOAL or HandMode.raw_distance(hero.native_movement.world_position, raw) > 20):
			return
		if _collect_rows(hero, _collect_mode, 1).is_empty():
			_collect_tried[id] = true
			pending_pickup_id = NO_PICKUP
			native_pending_currency_ref = 0
			return
		_begin_pickup_motion(hero, hero.native_movement.world_position, false)
		_collect_reaching = true
	if not _reached_pickup_contact(): return
	var mode := _collect_mode
	var taken_cell := -1
	pending_pickup_id = NO_PICKUP
	native_pending_currency_ref = 0
	_collect_reaching = false
	for row: Dictionary in _collect_rows(hero, mode, 1):
		if row["rank"] == taken_cell: continue
		if row.has("coin"):
			if row["coin"]["consumed"]: continue
			_take_currency(row["coin"])
		else:
			var item := items.instance(int(row["id"]))
			if item == null or item.location != ItemInstances.Location.GROUND \
					or not _take_ground_item(item, hero).is_empty():
				continue
		taken_cell = int(row["rank"])
		if _collect_mode < 0: return
	if taken_cell >= 0:
		_collect_tried.clear()
	else:
		_collect_tried[id] = true

## 8231352: the middle filter includes exceptional socketed and high-rarity items.
func _collect_allowed(item: ItemInstances.Instance, mode: int) -> bool:
	# Unlike direct pickup, this selector does not test 0x1000.
	if item.source_flags & 2: return false
	var type := item.definition_id
	var category := _native_items.category_of(type)
	if mode == 0 or item.source_flags & 0x800 or _native_items.always_collect(type): return true
	if mode == 2: return false
	if category == 28 or type in [3999, 5058] or (type >= 5137 and type <= 5141): return true
	var data := item.native_inline
	if category == 9 or data.size() != 130: return false
	var rarity := (data.decode_u32(4) >> 16) & 15
	if hero_level < 10: return rarity >= 7 or data[12] != 0
	if hero_level < 25: return rarity >= 10 or (data[12] and data[13])
	if hero_level < 35: return rarity >= 12 or (data[12] and data[13] and maxi(data[12], data[13]) >= 2)
	return rarity >= 13 or (data[12] and data[13] and data[14] and maxi(data[12], data[13]) >= 3)

func request_currency(reference: int) -> String:
	for coin: Dictionary in native_currency:
		if int(coin["reference"]) != reference or coin["consumed"]: continue
		var pos: Vector3i = coin["position"]
		move_command(Movement.native_cell(Vector2i(pos.x,pos.y)), Vector2i(pos.x,pos.y))
		native_pending_currency_ref = reference
		return ""
	return "Gold is no longer on the ground."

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
	var visibility := _native_los(actor, recipient, false)
	if visibility.has("error"): return visibility
	return {"ready": bool(visibility["los"]) and (item.source_flags & (0x10 | 0x1000 | 2)) == 0}

## Stage the ordinary 8282A86 -> 83711A6 lane with the exact created actor,
## inverse level, zero quality/variation selectors and continued RNG.
func prepare_scripted_equip(actor: ActorState, definition: int, admission: Dictionary) -> Dictionary:
	if not _native_alive(actor) or actor.native_runtime.get("origin") != "authored" \
			or actor.native_reference <= 16 or (int(actor.native_runtime["flags512"]) & 0x2000) != 0 \
			or actor.native_movement.state252 != 0:
		return {"error": "scripted equipment requires its immediate idle NPC owner"}
	var descriptor := _native_weapons.native_payload(_native_items.weapon_row_of(definition))
	if descriptor.size() != ItemInstances.NATIVE_PAYLOAD_SIZE:
		return {"error": "scripted equipment lacks its owned descriptor"}
	var staged := _stage_items(admission["items"])
	var occupied := 0
	for item: ItemInstances.Instance in staged.all_instances():
		if item.owner_id != actor.id or item.location != ItemInstances.Location.EQUIPPED: continue
		if item.slot in [12, 13] and _native_items.category_of(item.definition_id) == 5:
			var row := _native_items.weapon_row_of(item.definition_id)
			var logical := _native_weapons.parent_type(row)
			if _native_weapons.mode(row) in [2, 3, 4, 7, 12] \
					or (logical if logical > 0 else item.definition_id) in [4067, 4068, 4069, 4070, 4071, 4072]:
				# 81AB664 places the same instance at the actor, then clears
				# the worn binding and 0x1000. The script discards its return.
				var raw := actor.native_movement.world_position
				var released := staged.transfer(item.instance_id, ItemInstances.Location.GROUND, 0, 0, -1, Movement.native_cell(raw))
				if released.is_empty():
					released = staged.set_ground_source(item.instance_id, Vector3i(raw.x, raw.y, 0),
						actor.support_layer, actor.support_ref, {})
				if not released.is_empty(): return {"error": released}
				item.source_flags &= ~0x1000
				continue
		occupied |= 1 << item.slot
	var readers := _realization_readers(descriptor)
	if readers.has("error"): return readers
	if not admission["thresholds"].is_empty(): readers["rarity_thresholds"] = admission["thresholds"]
	var staged_rng: RefCounted = admission["state"].copy()
	var level := NativeReward.inverse_level(int(actor.native_runtime["level"]), ambient.difficulty, _native_balance)
	var result := NativeRealization.realize(level, 0, descriptor.decode_u32(0), 0, descriptor,
		false, 2, false, 0, readers, staged_rng.draw)
	if result.has("error"): return result
	var reference: int = admission["next_reference"]
	var item_id := staged.import_record({"definition_id": definition, "source_type": definition,
		"source_ref": reference, "source_flags": result["instance_flags"], "source_relation": actor.native_reference,
		"native_inline": result["native_inline"], "native_modifiers": result["native_modifiers"],
		"native_state": {"realization": result}}, ItemInstances.Location.INVENTORY, actor.id)
	if item_id == 0: return {"error": staged.error}
	var slot := _native_slot(actor, staged.instance(item_id), staged)
	if slot < 0: return {"error": "scripted equipment lacks an admissible native slot"}
	if (occupied & (1 << slot)) != 0:
		if slot != 13 or (occupied & (1 << 12)) != 0 or _native_items.category_of(definition) != 5:
			return {"error": "scripted equipment would overwrite an occupied slot"}
		slot = 12
	var error := staged.transfer(item_id, ItemInstances.Location.EQUIPPED, actor.id, actor.native_reference, slot)
	if error.is_empty(): error = _admit_item_container(actor, staged)
	if not error.is_empty(): return {"error": error}
	var plan := {"recipient": actor.native_reference, "items": staged, "reference": reference,
		"start_rng": admission["state"].rng_state, "end_rng": staged_rng.rng_state,
		"thresholds": result["rarity_thresholds"]}
	admission["items"] = staged
	admission["next_reference"] += 1
	admission["state"].rng_state = staged_rng.rng_state
	admission["thresholds"] = result["rarity_thresholds"]
	return plan


func commit_scripted_equip(actor: ActorState, plan: Dictionary) -> String:
	if not _native_alive(actor) or plan.is_empty() or actor.native_reference != plan["recipient"] \
			or native_next_reference != plan["reference"] or ambient.rng_state != plan["start_rng"]:
		return "scripted equipment lost its admitted actor/item/RNG order"
	var error := _publish_item_container(actor, plan["items"])
	if not error.is_empty(): return error
	native_next_reference += 1
	ambient.rng_state = plan["end_rng"]
	native_rarity_thresholds = plan["thresholds"]
	return ""


func prepare_script_base_attribute(actor: ActorState, value: int, staged: ItemInstances) -> Dictionary:
	if not _native_alive(actor) or actor.native_reference <= 16 or actor.native_motion == null \
			or actor.native_runtime.get("origin") != "authored" or actor.native_movement.state252 != 0 \
			or int(actor.native_runtime["secondary"]) != 0 or actor.hp_max <= 0:
		return {"error": "scripted base attribute requires an idle authored actor"}
	var equipment := _native_equipment(actor, staged)
	if equipment.has("error"): return equipment
	var inputs := _profile_inputs(actor, equipment, staged)
	inputs["script_physical_regeneration"] = value
	var level: int = inputs["level"]
	var profile := ActorStats.native_profile(_native_creatures, actor.native_type, level,
		_native_balance, ambient.difficulty, equipment["equipped"], inputs)
	if profile.has("error"): return profile
	var reason := _configure_native_actor(ActorState.new(), actor.native_type, int(profile["movement"]),
		actor.native_movement.mode, int(equipment["first"]), int(equipment["second"]))
	if not reason.is_empty(): return {"error": reason}
	inputs.erase("art_definitions")
	inputs.erase("art_skill_targets")
	inputs["combat_arts"] = profile["combat_arts"]
	inputs["hp_cache"] = profile["hp_max"]
	return {"reference": actor.native_reference, "runtime": inputs, "profile": profile,
		"first": equipment["first"], "second": equipment["second"], "revision": staged.equipment_revision(actor.id)}


func commit_script_base_attribute(actor: ActorState, plan: Dictionary) -> bool:
	if not _native_alive(actor) or plan.is_empty() or actor.native_reference != plan["reference"] \
			or items.equipment_revision(actor.id) != plan["revision"]:
		return false
	var profile: Dictionary = plan["profile"]
	if not _configure_native_actor(actor, actor.native_type, int(profile["movement"]),
			actor.native_movement.mode, int(plan["first"]), int(plan["second"])).is_empty(): return false
	var percent := 100 * actor.hp / actor.hp_max
	actor.hp_max = profile["hp_max"]
	actor.hp = percent * actor.hp_max / 100
	actor.native_profile = profile
	actor.native_runtime = plan["runtime"]
	actor.native_profile_revision = plan["revision"]
	actor.native_profile_level = actor.native_runtime["level"]
	return true


func _admit_item_container(actor: ActorState, staged: ItemInstances) -> String:
	if actor.id == player_id:
		var hair: ItemInstances.Instance
		var default_head := int(DEFAULT_WEAR.get(Vector2i(actor.native_type, 0), 0))
		if default_head in InventoryGrid.COSMETIC_HAIR:
			for item: ItemInstances.Instance in staged.all_instances():
				if item.owner_id != actor.id: continue
				if item.location == ItemInstances.Location.EQUIPPED and item.slot == 0:
					hair = null
					break
				if item.location == ItemInstances.Location.INVENTORY and item.definition_id == default_head:
					hair = item
			if hair != null:
				var reason := staged.transfer(hair.instance_id, ItemInstances.Location.EQUIPPED,
					actor.id, actor.native_reference, 0)
				if not reason.is_empty(): return reason
		var layout_error := InventoryGrid.arrange(staged, player_id, _native_items, _native_weapons)
		if not layout_error.is_empty():
			return layout_error
	var equipment := _native_equipment(actor, staged)
	if equipment.has("error"): return str(equipment["error"])
	var profile := ActorStats.native_profile(_native_creatures, actor.native_type,
		hero_level if actor.id == player_id else int(actor.native_runtime["level"]),
		_native_balance, ambient.difficulty, equipment["equipped"], _profile_inputs(actor, equipment, staged))
	if profile.has("error"): return str(profile["error"])
	var probe := ActorState.new()
	return _configure_native_actor(probe, actor.native_type, int(profile["movement"]),
		actor.native_movement.mode, int(equipment["first"]), int(equipment["second"]))


func _commit_item_container(actor: ActorState, staged: ItemInstances) -> String:
	var reason := _admit_item_container(actor, staged)
	return _publish_item_container(actor, staged) if reason.is_empty() else reason


func _publish_item_container(actor: ActorState, staged: ItemInstances) -> String:
	var revision := items.revision
	items = staged
	items.revision = revision + 1
	cancel_attack(actor.id)
	actor.native_profile_revision = -1
	var reason := ""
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
			pickup_motion = null
			return
		if pickup_motion == null:
			var position: Vector3i = currency["position"]
			var point := Vector2i(position.x, position.y)
			if int(currency["support_layer"]) != actor.support_layer \
					or HandMode.raw_distance(actor.native_movement.world_position, point) > 100:
				if not _retarget_loot(point): native_pending_currency_ref = 0
				return
			var target := ActorState.new()
			target.native_type = int(currency["definition"])
			target.native_reference = int(currency["reference"])
			target.native_movement.bind_native_position(point)
			target.support_ref = int(currency["support_ref"])
			target.support_layer = int(currency["support_layer"])
			var visibility := _native_los(actor, target, false)
			if visibility.has("error"):
				error = str(visibility["error"])
				native_pending_currency_ref = 0
				return
			if not visibility["los"]: return
			_begin_pickup_motion(actor, point)
		if not _reached_pickup_contact(): return
		native_pending_currency_ref = 0
		_take_currency(currency)
		return

func _take_currency(currency: Dictionary) -> void:
	currency["consumed"] = true
	hero_gold += int(currency["quantity"])
	loot_dirty = true
	_announce_pickup("%d %s" % [currency["quantity"], _pickup_resource(1004)],
		registry.get_actor(player_id), Color(0xffff80ff), true)

func _stage_items(container: ItemInstances = items) -> ItemInstances:
	var staged := ItemInstances.from_snapshot(container.snapshot())
	staged.restore_next_id(container.next_id())
	staged.revision = container.revision
	staged.equipment_revisions = container.equipment_revisions.duplicate()
	staged.ground_registration = container.ground_registration
	return staged

const TRANSIENT_COMBAT_DIAGNOSTICS := ["hit", "miss", "art_cast", "irritation", "level_up", "container", "currency_acquire"]


func _native_world_snapshot() -> Dictionary:
	var state := {"next_reference": native_next_reference, "encounter_quest": native_encounter_quest,
		"callbacks": native_callbacks.duplicate(true), "pending_events": native_pending_events.duplicate(true),
		"transitions": native_transitions.filter(func(row: Dictionary) -> bool:
			return row["kind"] not in TRANSIENT_COMBAT_DIAGNOSTICS).duplicate(true),
		"rarity_thresholds": native_rarity_thresholds.duplicate(),
		"last_rune_ref": native_last_rune_ref, "last_accessory_ref": native_last_accessory_ref,
		"currency": native_currency.duplicate(true), "pending_currency_ref": native_pending_currency_ref,
		"context": native_source_context.duplicate(true), "item_revision": items.revision,
		"retired_actors": native_retired_actors.duplicate(true), "corpse_effects": native_corpse_effects.duplicate(true),
		"corpse_fx": native_corpse_fx_owner.snapshot() if native_corpse_fx_owner != null and not _native_corpse_fx_pending else native_corpse_fx_state.duplicate(true),
		"equipment_revisions": items.equipment_revisions.duplicate(), "hero_dead": hero_dead}
	if not bow_arrows.is_empty(): state["bow_arrows"] = bow_arrows.duplicate(true)
	return state

func _restore_native_world(state: Dictionary) -> void:
	native_next_reference = int(state["next_reference"])
	native_encounter_quest = int(state["encounter_quest"])
	native_callbacks.assign(state["callbacks"])
	native_pending_events.assign(state["pending_events"])
	bow_arrows.assign(state.get("bow_arrows", []))
	native_transitions.clear()
	for row: Dictionary in state["transitions"]:
		# Legacy saves may contain diagnostics; the snapshot already owns their effects.
		if row["kind"] not in TRANSIENT_COMBAT_DIAGNOSTICS:
			native_transitions.append(row)
	native_rarity_thresholds = state["rarity_thresholds"].duplicate()
	native_last_rune_ref = int(state["last_rune_ref"])
	native_last_accessory_ref = int(state["last_accessory_ref"])
	native_currency.assign(state["currency"])
	for coin: Dictionary in native_currency:
		items.ground_registration = maxi(items.ground_registration,
			int(coin.get("native_generated_placement", {}).get("registration", 0)))
	# Rebuild the transient scan gate from restored positions on the next tick.
	_ground_motion_active = true
	native_pending_currency_ref = int(state["pending_currency_ref"])
	native_source_context = state["context"].duplicate(true)
	var hero := registry.get_actor(player_id)
	if hero != null:
		var command: Dictionary = hero.native_runtime.get("stationary_attack", {})
		if command.has("weapon_ref"):
			command["held"] = false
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
			_native_items,_native_creatures,_native_factions,sim.interior._statics,native_source_context,ambient)
		native_event_metadata = Callable(_source_event_adapter, "event")

## Snapshot pair identity is separate from staged stat/motion reconstruction.
func _validate_mounted_pair(snap: Dictionary, actors: Dictionary, runtime: Dictionary,
		mounted_ids: PackedInt64Array, container: ItemInstances) -> String:
	var rider_id := int(snap.get("player_id", 0))
	var sim_save: Variant = snap.get("sim")
	var horse_id := int(sim_save.get("focus_actor_id", 0)) if sim_save is Dictionary else 0
	if mounted_ids.size() != 2 or rider_id == horse_id \
			or not mounted_ids.has(rider_id) or not mounted_ids.has(horse_id):
		return "saved mounted actor requires its reciprocal placement transaction"
	var rider: Dictionary = actors[rider_id]
	var horse: Dictionary = actors[horse_id]
	var rr: Dictionary = runtime[rider_id]
	var hr: Dictionary = runtime[horse_id]
	var rider_ref := int(rider["native_source"]["reference"])
	var horse_ref := int(horse["native_source"]["reference"])
	var movement: Dictionary = horse["native_movement"]
	if rider_ref < 1 or rider_ref > 16 or horse_ref <= 16 \
			or (int(rr["flags512"]) & 0x1c) != 4 or (int(hr["flags512"]) & 0x1c) != 8 \
			or (int(rider["native_flags"]) & 0x82) != 0x82 or (int(horse["native_flags"]) & 0x82) != 0x80 \
			or rr.get("linked_ref") != horse_ref or hr.get("linked_ref") != rider_ref \
			or rr.get("horse_relation1384") != horse_ref or hr.get("horse_relation1384") != rider_ref \
			or not movement["is_horse"] or movement["linked_ref"] != rider_ref:
		return "saved mounted rider and horse do not have reciprocal active and ownership links"
	if not _save_integer(rider.get("hp"), 1, 2147483647) or not _save_integer(horse.get("hp"), 1, 2147483647) \
			or movement["world_position"] != rider["native_movement"]["world_position"] \
			or rider["support_ref"] != 0 or horse["support_ref"] != 0 \
			or rider["support_layer"] != 0 or horse["support_layer"] != 0:
		return "saved mounted pair lost its shared base-ground placement"
	var type := int(horse["native_type"])
	if _ambient_class_of(type) != 4 or hr.get("origin") != "authored" or not hr.get("creation_tags") is Array:
		return "saved mount lacks an authored HorseData selector"
	var baseline := ActorStats.authored_horse_movement(_native_balance, hr["creation_tags"])
	if baseline.has("error") or baseline["movement"] != movement["percentage"]:
		return "saved mount movement differs from its authored HorseData row"
	var pose: Variant = rider.get("native_motion")
	if not pose is Dictionary or not _save_integer(pose.get("active"), 166, 169) \
			or int(pose["active"]) not in [166, 169] \
			or pose.get("queued") != 0 or pose.get("request_motion") != 0:
		return "saved mounted rider lost its authored riding pose"
	for item: ItemInstances.Instance in container.all_instances():
		if item.owner_id == horse_id and item.location == ItemInstances.Location.EQUIPPED:
			return "saved mounted rider requires the horse's equipped contributions"
	return ""


func _validate_native_world(state: Variant, snap: Dictionary, container: ItemInstances,
		valor_factions: Dictionary, valor_callback_repairs: Array[Dictionary]) -> String:
	var keys := ["next_reference", "encounter_quest", "callbacks", "pending_events",
		"transitions", "rarity_thresholds", "last_rune_ref", "last_accessory_ref", "currency",
		"pending_currency_ref", "context", "item_revision", "equipment_revisions", "hero_dead",
		"retired_actors", "corpse_effects", "corpse_fx"]
	if state is Dictionary and state.has("bow_arrows"): keys.append("bow_arrows")
	if not SaveState._keys(state, keys):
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
	if not quest_log.valid_saved_glorb(state["context"], snap):
		return "saved Glorb objective lost its mounted quest, cast or drop ownership"
	if state["context"].has("script_ritual_barriers"):
		var barriers: Variant = state["context"]["script_ritual_barriers"]
		if not barriers is Dictionary \
				or barriers.size() > QuestCast.RITUAL_BARRIERS.size() + QuestCast.MINE_EFFECTS.size() + 32:
			return "saved ritual barriers are malformed"
		for label: Variant in barriers:
			var class_cell := quest_log.opening_barrier_cell(label) if label is String else QuestCast.NO_CELL
			if campaign != "underworld":
				var effect: Variant = barriers[label]
				if class_cell == QuestCast.NO_CELL or not snap["quest_entered"].has(1.0) and not snap["quest_entered"].has(1) \
						or not SaveState._keys(effect,["ref","raw","support","layer","age"]) \
						or not _save_integer(effect["ref"],17,int(state["next_reference"])-1) \
						or effect["raw"] != Movement.cell_center(class_cell) or effect["support"] != 0 or effect["layer"] != 0 \
						or not effect["age"] is float or not is_finite(effect["age"]) or effect["age"] < 0:
					return "saved class opening barrier lost its authored placement"
				continue
			if label in [QuestCast.VOLCANO_GATE,QuestCast.FINGONIEL_GATE]:
				var destination: bool = label == QuestCast.FINGONIEL_GATE
				var quest := 37 if destination else 36
				var cell := QuestCast.FINGONIEL_GATE_CELL if destination else QuestCast.VOLCANO_GATE_CELL
				var gate: Variant = barriers[label]
				if not quest_log._owns_glorb_source() or not snap["quest_entered"].any(func(q): return q == quest or q == float(quest)) \
						or not SaveState._keys(gate,["ref","raw","support","layer","age"]) \
						or not _save_integer(gate["ref"],17,int(state["next_reference"])-1) \
						or gate["raw"] != Movement.cell_center(cell) or destination and not barriers.has(QuestCast.VOLCANO_GATE) \
						or gate["support"] != 0 or gate["layer"] != 0 or not gate["age"] is float \
						or not is_finite(gate["age"]) or gate["age"] < 0:
					return "saved volcano gate lacks its authored Quest 36 placement"
				continue
			var second_gate: bool = label == QuestCast.SECOND_DOWN_GATE
			var second_dust: bool = label is String and QuestCast.second_dust_handle(label)
			var chapter_raw := QuestCast.SECOND_DOWN_GATE_RAW if second_gate else \
				(QuestCast.SECOND_DUST_RAW if second_dust else (QuestCast.ChapterOne.effect_raw(label) if label is String else Vector2i.ZERO))
			if chapter_raw != Vector2i.ZERO:
				var effect: Variant = barriers[label]
				var chapter_keys := ["ref","raw","support","layer","age"]
				var portal: bool = label == QuestCast.ChapterOne.PORTAL or second_gate
				var sector := (QuestCast.SECOND_DOWN_GATE_CELL if second_gate or second_dust else QuestCast.ChapterOne.PORTAL_CELL) / Sacred.SECT
				var visited: Array = snap["sector_lifecycle"]["visited"]
				var found := visited.has([sector.x, sector.y]) or visited.has([float(sector.x), float(sector.y)])
				if not quest_log._owns_glorb_source() or not effect is Dictionary or not found:
					return "saved chapter effect lost its source sector or profile"
				if second_dust and (not snap["quest_entered"].any(func(q): return q == 26) \
						or not barriers.has(QuestCast.SECOND_DOWN_GATE)):
					return "saved Chapter Two dust lacks its original portal and quest"
				var effect_age: Variant = effect.get("age")
				if not effect_age is float or not is_finite(effect_age) or effect_age < 0.0 or effect_age > 1.0e9:
					return "saved chapter effect has invalid elapsed time"
				if portal and effect.has("closed"):
					chapter_keys.append_array(["closed","scale","close_age"])
					var scale: Variant = effect.get("scale")
					var close_age: Variant = effect.get("close_age")
					if not effect["closed"] is bool or not effect["closed"] or not scale is float or not is_finite(scale) or scale < 0.0 or scale > 1.0 \
							or not close_age is float or not is_finite(close_age) or close_age < 0.0 or close_age > effect_age \
							or not snap["quest_entered"].any(func(q): return q == (26 if second_gate else 21)):
						return "saved downward portal closed before the Chapter 2 arrival or has invalid fade"
				if not SaveState._keys(effect,chapter_keys) or not _save_integer(effect["ref"],17,int(state["next_reference"])-1) \
						or effect["raw"] != chapter_raw or effect["support"] != 0 or effect["layer"] != 0:
					return "saved chapter effect differs from its authored raw placement"
				continue
			if label == QuestCast.MINE_EXIT:
				var gate: Variant = barriers[label]
				if not quest_log._owns_glorb_source() or not snap["quest_entered"].any(func(q): return q == 22) \
						or not SaveState._keys(gate, ["ref","raw","support","layer","age"]) \
						or not _save_integer(gate["ref"], 17, int(state["next_reference"]) - 1) \
						or gate["raw"] != Movement.cell_center(QuestCast.MINE_EXIT_CELL) \
						or gate["support"] != 0 or gate["layer"] != 0 \
						or not gate["age"] is float or not is_finite(gate["age"]) or gate["age"] < 0.0 or gate["age"] > 1.0e9:
					return "saved mine exit differs from the completed Valor choice"
				continue
			if label == QuestCast.RITUAL_GATE:
				var gate: Variant = barriers[label]
				if not SaveState._keys(gate, ["ref", "raw", "support", "layer", "age"]) \
						or not _save_integer(gate["ref"], 17, int(state["next_reference"]) - 1) \
						or gate["raw"] != QuestCast.RITUAL_GATE_RAW or gate["support"] != 0 or gate["layer"] != 0 \
						or not gate["age"] is float or not is_finite(gate["age"]) \
						or gate["age"] < 0.0 or gate["age"] > 1.0e9:
					return "saved opening hellgate differs"
				continue
			if QuestCast.MINE_EFFECTS.has(label):
				var effect: Variant = barriers[label]
				var ceriri_gate: bool = label == "res:17803" and snap["quest_entered"].any(func(q): return q == 25)
				var cell := quest_log.mine_effect_cell(label, ceriri_gate)
				var owner_quest := 33 if label == QuestCast.NAVIGATOR_CAGE else (25 if ceriri_gate else 14)
				if not Rect2i(1,1,6399,6399).has_point(cell) \
						or not snap["quest_entered"].any(func(q): return q == owner_quest) \
						or not SaveState._keys(effect, ["ref", "raw", "support", "layer", "age"]) \
						or not _save_integer(effect["ref"], 17, int(state["next_reference"]) - 1) \
						or effect["raw"] != Movement.cell_center(cell) or effect["support"] != 0 or effect["layer"] != 0 \
						or not effect["age"] is float or not is_finite(effect["age"]) or effect["age"] < 0.0 or effect["age"] > 1.0e9:
					return "saved dimension effect differs from its authored quest or position"
				continue
			var trap_cell := QuestCast.tuktuk_barrier_cell(label) if label is String else Vector3i.ZERO
			if trap_cell != Vector3i.ZERO and (not quest_log._owns_glorb_source() \
					or not snap["quest_entered"].any(func(q): return q == 24)):
				return "saved Tuktuk barrier lacks its authored quest"
			if trap_cell == Vector3i.ZERO and not QuestCast.RITUAL_BARRIERS.has(label): return "unknown saved ritual barrier"
			var row: Variant = barriers[label]
			var cell: Vector3i = QuestCast.RITUAL_BARRIERS.get(label, trap_cell)
			if not SaveState._keys(row, ["ref", "raw", "support", "layer", "age"]) \
					or not _save_integer(row["ref"], 17, int(state["next_reference"]) - 1) \
					or row["raw"] != Movement.cell_center(Vector2i(cell.x, cell.y)) \
					or row["support"] != 0 or row["layer"] != cell.z \
					or not row["age"] is float or not is_finite(row["age"]) \
					or row["age"] < 0.0 or row["age"] > 1.0e9:
				return "saved ritual barrier placement differs"
	if state["context"].has("script_cast_effect791"):
		var rituals: Variant = state["context"]["script_cast_effect791"]
		var daemon_pulse := quest_log.owns_class_opening("type_npc_daemonin")
		if (campaign != "underworld" and not daemon_pulse) or not rituals is Array or rituals.size() > (1 if daemon_pulse else 64):
			return "saved ritual effects are malformed"
		var references := {}
		for row: Variant in rituals:
			if not row is Dictionary: return "saved ritual effect is malformed"
			var effect_keys := ["ref", "raw", "support", "layer", "age", "selector"]
			if daemon_pulse:
				if not snap["quest_entered"].any(func(q): return q == 1) or row.get("rgb") != QuestCast.DAEMON_PULSE_RGB \
						or row.get("selector") != 0 or not row.get("age") is float or row["age"] >= 255.0/104.0:
					return "saved Daemon opening pulse differs from its source"
				effect_keys.append("rgb")
			elif row.has("chapter_two_pulse"):
				var offset: Variant = row["chapter_two_pulse"]
				var cell := QuestCast.second_pulse_cell(offset) if offset is int else Vector2i.ZERO
				var expected_rgb := 255 if offset == 71872 else 0xff0000
				if not quest_log._owns_glorb_source() or not snap["quest_entered"].any(func(q): return q == 26) \
						or row.get("rgb") != expected_rgb or row.get("selector") != 0 \
						or row.get("support") != 0 or row.get("layer") != 0 \
						or (cell == Vector2i.ZERO and offset != 72622) \
						or (offset != 72622 and row.get("raw") != Movement.cell_center(cell)):
					return "saved Chapter Two pulse lost its original color or placement"
				effect_keys.append_array(["rgb","chapter_two_pulse"])
			elif row.has("pirate_transfer"):
				var raw: Variant = row.get("raw")
				var cell := Movement.native_cell(raw) if raw is Vector2i else QuestCast.NO_CELL
				var shore: bool = Rect2i(2692,4977,7,6).has_point(cell) and snap["quest_entered"].any(func(q): return q == 34)
				if not quest_log._owns_glorb_source() or not snap["quest_entered"].any(func(q): return q == 32) \
						or row["pirate_transfer"] != true or row.get("selector") != 0 or row.get("rgb") != 33023 \
						or row.get("support") != 0 or row.get("layer") != 0 or not raw is Vector2i \
						or (not Rect2i(3203,4502,7,6).has_point(cell) and not shore) \
						or raw != Movement.cell_center(cell):
					return "saved pirate transfer effect lost its original color or placement"
				effect_keys.append_array(["rgb","pirate_transfer"])
			elif row.has("rgb"):
				if not quest_log._owns_glorb_source() or row.get("rgb") != QuestCast.ChapterOne.PULSE_RGB \
						or row.get("selector") != 0 or not QuestCast.ChapterOne.owns_pulse(row.get("raw")):
					return "saved Chapter 1 pulse lost its original color or placement"
				effect_keys.append("rgb")
			if row.has("subtype"):
				if row.get("selector", 0) not in [-1, -5, -2, -6, -3, -7] \
						or row["subtype"] not in [21, 22] or not _save_integer(row.get("rate"), 80, 260):
					return "saved paired ritual effect has an invalid subtype or cast rate"
				effect_keys.append_array(["subtype", "rate"])
			if not SaveState._keys(row, effect_keys) \
					or not _save_integer(row["ref"], 17, int(state["next_reference"]) - 1) \
					or references.has(row["ref"]) or not row["raw"] is Vector2i \
					or not Rect2i(0, 0, 6400, 6400).has_point(Movement.native_cell(row["raw"])) \
					or not _save_integer(row["support"], 0, 2147483647) or not _save_integer(row["layer"], 0, 15) \
					or not row["age"] is float or not is_finite(row["age"]) or row["age"] < 0.0 \
					or (row["selector"] != 3 and row["age"] >= 10.0) \
					or row["selector"] not in [0, 3, -1, -5, -2, -6, -3, -7]:
				return "saved ritual effect has an invalid placement or lifetime"
			if row["selector"] == 3 and (row["raw"] != Movement.cell_center(Vector2i(6258, 3871)) \
					or row["support"] != 0 or row["layer"] != 0):
				return "saved ritual release differs from its authored placement"
			references[row["ref"]] = true
	if state["context"].has("pacified_trade_regions"):
		var pacified: Variant = state["context"]["pacified_trade_regions"]
		if not pacified is Dictionary or pacified.size() > 256:
			return "saved trade region standing is malformed"
		for region: Variant in pacified:
			if not region is int or region < 0 or region > 255 or not pacified[region] is bool or not pacified[region]:
				return "saved trade region standing is malformed"
	if state["context"].has(QuestCast.DEFINED_POSITIONS):
		var points: Variant = state["context"][QuestCast.DEFINED_POSITIONS]
		if not points is Dictionary:
			return "saved script positions are malformed"
		for label: Variant in points:
			if not QuestCast.valid_named_position(label, points[label]):
				return "saved script positions are malformed"
	if state["context"].has(QuestCast.POSITION_POOLS):
		var pools: Variant = state["context"][QuestCast.POSITION_POOLS]
		if not pools is Dictionary or pools.is_empty():
			return "saved script position pools are malformed"
		for label: Variant in pools:
			var points: Variant = pools[label]
			if not points is Array or points.is_empty():
				return "saved script position pools are malformed"
			for point: Variant in points:
				if not point is Vector3i or point.z < -1 or point.z > 15 \
						or not QuestCast.valid_defined_position(label, Vector2i(point.x, point.y)):
					return "saved script position pools are malformed"
	if state["context"].has(QuestCast.REGION_POOLS):
		var pools: Variant = state["context"][QuestCast.REGION_POOLS]
		if not pools is Dictionary or pools.is_empty(): return "saved script region pools are malformed"
		for label: Variant in pools:
			var regions: Variant = pools[label]
			if not regions is Array or regions.is_empty(): return "saved script region pools are malformed"
			for row: Variant in regions:
				if not QuestCast.valid_region_pool(label, row): return "saved script region pools are malformed"
	if state["context"].has(QuestCast.QUEST_SETUP):
		var setup: Variant = state["context"][QuestCast.QUEST_SETUP]
		if not setup is Dictionary or dialogue_runtime == null:
			return "saved setup quest state is malformed"
		for quest: Variant in setup:
			if not quest is int or not dialogue_runtime.table.has_quest(quest) \
					or not setup[quest] is bool or not setup[quest]:
				return "saved setup quest identity is malformed"
	if state["context"].has(QuestCast.HOTSPOTS) \
			and not quest_log.validate_hotspots(state["context"][QuestCast.HOTSPOTS], state["context"]):
		return "saved scripted hotspot lost its original placement or callback"
	if state["context"].has(REGION_LIFETIME):
		var lifetime: Variant = state["context"][REGION_LIFETIME]
		if not lifetime is Dictionary or lifetime.size() != 2 or not lifetime.get("active") is int \
				or not lifetime.get("known") is Dictionary or lifetime["known"].is_empty():
			return "saved region lifetime is malformed"
		for physical: Variant in lifetime["known"]:
			if not physical is int or not lifetime["known"][physical] is int \
					or lifetime["known"][physical] < 0 or _qualified_script_region(physical) != lifetime["known"][physical]:
				return "saved region discovery differs from its source remap"
		var sector: Variant = snap["sector_lifecycle"]["current"]
		var active: int = lifetime["active"]
		var expected := -1 if sector == null else _qualified_script_region(map_region(Vector2i(sector[0], sector[1])))
		if active != expected or (active >= 0 and not lifetime["known"].values().has(active)):
			return "saved active region differs from the current sector"
	if state["context"].has(REGION_DISCOVERY):
		var discovery: Variant = state["context"][REGION_DISCOVERY]
		if not discovery is Dictionary or discovery.size() > 256:
			return "saved physical region discovery is malformed"
		for physical: Variant in discovery:
			if not physical is int or physical < 0 or physical > 255 or not discovery[physical] is bool \
					or not discovery[physical]:
				return "saved physical region discovery has an invalid source flag"
	for key: String in ["callbacks", "pending_events", "transitions", "rarity_thresholds", "currency", "retired_actors", "corpse_effects"]:
		if not state[key] is Array: return "native world ledger is not an array: " + key
	var callbacks: Array = state["callbacks"]
	if callbacks.is_typed() and callbacks.get_typed_builtin() != TYPE_DICTIONARY:
		return "native callback ledger has an incompatible array element type"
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
	if state["context"].has("script_timers"):
		var timers: Variant = state["context"]["script_timers"]
		if not state["context"].has("corpse_environment") or not timers is Array or dialogue_runtime == null:
			return "saved script timers have no calendar, queue, or procedure owner"
		var minute := _script_calendar_minute(state["context"]["corpse_environment"])
		var seen := {}
		for timer: Variant in timers:
			if not timer is Dictionary or timer.size() != 4 \
					or not _save_integer(timer.get("id"), 0, 0xfffffff) or seen.has(timer["id"]) \
					or not _save_integer(timer.get("delay"), 1, 0x7fffffff) \
					or not _save_integer(timer.get("start"), 0, minute) \
					or not timer.get("procedure") is String or timer["procedure"].to_utf8_buffer().size() > 63 \
					or dialogue_runtime.table.procedure(timer["procedure"]).is_empty():
				return "invalid saved calendar timer"
			if timer["id"] in [1501,1502,1503,1504] or timer["procedure"].begins_with("timer_hq_150"):
				if not quest_log._owns_glorb_source() or not QuestCast.ChapterOne.timer_matches(timer["id"],timer["delay"],timer["procedure"]):
					return "saved Chapter 1 timer lost its ID, delay or source procedure"
			if timer["id"] in [2601,2602,2603,2604] or timer["procedure"].begins_with("timer_hq_260"):
				if not quest_log._owns_glorb_source() or not snap["quest_entered"].any(func(q): return q == 26) \
						or not QuestCast.second_timer_matches(timer["id"],timer["delay"],timer["procedure"]):
					return "saved Chapter Two timer lost its ID, delay or source procedure"
			seen[timer["id"]] = true
	if state["context"].has("runtime_base_triggers") \
			and not quest_log.validate_runtime_base_triggers(state["context"]["runtime_base_triggers"]):
		return "invalid saved runtime base trigger"
	if state["context"].get("script_ritual_barriers", {}).has(QuestCast.MINE_EXIT) \
			!= state["context"].get("runtime_base_triggers", []).any(func(row): return row.get("offset") == 66686):
		return "saved mine exit portal and threshold differ"
	if state["context"].has(NativeObjectPopulation.CONTEXT_KEY):
		if dialogue_runtime == null or _source_bootstrap == null or sim == null or sim.interior == null:
			return "restored corpse producer census requires its actual script/static owners"
		population_reason = NativeObjectPopulation.validate_bindings(state["context"],
			_source_bootstrap, dialogue_runtime.code, sim.interior._statics, _native_items)
		if population_reason != "":
			return population_reason
	var actors := {}
	var references := {}
	var scripted_effects: Dictionary = state["context"].get("script_ritual_barriers", {})
	for label: String in scripted_effects:
		if label not in [QuestCast.MINE_EXIT,QuestCast.SECOND_DOWN_GATE,QuestCast.VOLCANO_GATE,QuestCast.FINGONIEL_GATE] \
				and not QuestCast.second_dust_handle(label) \
				and not QuestCast.MINE_EFFECTS.has(label) and QuestCast.ChapterOne.effect_raw(label) == Vector2i.ZERO \
				and quest_log.opening_barrier_cell(label) == QuestCast.NO_CELL and QuestCast.tuktuk_barrier_cell(label) == Vector3i.ZERO:
			continue
		var effect: Dictionary = scripted_effects[label]
		if effect.is_empty(): continue
		if references.has(effect["ref"]): return "saved mine effects share a native reference"
		references[effect["ref"]] = true
	if state["context"].has(QuestCast.APPARITION):
		var apparition: Variant = state["context"][QuestCast.APPARITION]
		if not quest_log.validate_apparition(apparition, state["next_reference"], int(snap["ambient_source"]["clock_ms"])):
			return "saved Region4 apparition lost its source identity or phase"
		references[apparition["reference"]] = true
	if state["context"].has(NativeStargate.KEY):
		var portal: Variant = state["context"][NativeStargate.KEY]
		if dialogue_runtime == null or not campaign.is_empty() or start_class != START_CLASS \
				or not NativeStargate.valid(portal, state["next_reference"]) \
				or references.has(portal["reference"]) or not stargate_assets_available():
			return "saved Region20 stargate lost its source reference or phase"
		var original: Array = dialogue_runtime.vm.decode(dialogue_runtime.code, NativeStargate.CREATE_OFFSET, 33)
		if original.size() != 1 or not NativeStargate.create_record(original[0]):
			return "saved Region20 stargate lost its original constructor"
		references[portal["reference"]] = true
	var occupancy_orders := {}
	var actor_runtime: Dictionary = {}
	var mounted_ids := PackedInt64Array()
	var expected_groups: Dictionary = {}
	var ambient_fill_cache: Variant = null
	var ambient_group_anchors: Dictionary[int, Vector2i] = {}
	var retired_ids := {}
	var previous_retired := 0
	for retired: Variant in state["retired_actors"]:
		var reason := _validate_retired_corpse(retired, snap)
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
			if runtime is Dictionary and runtime.get("flags512") is int \
					and (int(runtime["flags512"]) & 0x1c) != 0 \
					and not ((int(runtime["flags512"]) & 0x1c) == 0x10 \
						and ((runtime.has(PositionedTeleport.ACTION) \
							and PositionedTeleport.valid(runtime, incoming["native_movement"], incoming.get("native_motion"))) \
						or (runtime.has(PositionedMeteor.ACTION) and PositionedMeteor.valid_action(runtime, \
							incoming["native_movement"], incoming.get("native_motion"), int(state["next_reference"]))))):
				if retired_ids.has(int(incoming["id"])):
					return "saved mounted actor cannot be spatially retired"
				mounted_ids.append(int(incoming["id"]))
			if runtime is Dictionary and not PositionedMeteor.valid_action(runtime, incoming["native_movement"], \
					incoming.get("native_motion"), int(state["next_reference"])):
				return "saved positioned Meteor lost its actor cast control or reserved identities"
			if not runtime is Dictionary or not _save_integer(runtime.get("cell_entry_order"), 1, int(state["context"]["cell_entry_serial"])) \
					or occupancy_orders.has(int(runtime["cell_entry_order"])):
				return "native cell-head entry order is malformed/duplicated"
			if runtime.has("script_name_resource"):
				if runtime.get("origin") == "ambient":
					var name_error := _validate_ambient_group_name(incoming, runtime, snap,
						retired_ids.has(int(incoming["id"])))
					if not name_error.is_empty():
						return name_error
				else:
					var birth := int(runtime.get("source_offset", -1))
					if runtime["script_name_resource"] != 17784 or runtime.get("group") != 5003 \
							or runtime.get("origin") != "authored" or not campaign.is_empty() or start_class != START_CLASS \
							or runtime.has("name_offset") or runtime.has("name_proc") \
							or runtime.has("name_fill") or runtime.has("name_cell") \
							or not (QuestCast.valid_goblin_name_birth(birth, 491486) or QuestCast.valid_goblin_name_birth(birth, 504273)):
						return "saved group name lacks its source constructor and command"
			elif runtime.has("name_offset") or runtime.has("name_proc") \
					or runtime.has("name_fill") or runtime.has("name_cell"):
				return "saved ambient name provenance lacks its name"
			var equipped_rows: Array = _ambient_equip_rows(snap, int(incoming["id"]))
			if runtime.has("equip_offset"):
				var equip_error := _validate_ambient_group_equip(incoming, runtime, snap,
					equipped_rows, retired_ids.has(int(incoming["id"])))
				if not equip_error.is_empty():
					return equip_error
			elif runtime.get("origin") == "ambient" and not equipped_rows.is_empty():
				# An equipped ambient birth without its MakeGroup provenance is a
				# forged association; the unarmed lane and authored/hero owners
				# never carry one.
				return "saved ambient equipped item lacks its MakeGroup provenance"
			if runtime.has("forced_ambush_offset"):
				var attack_offset: Variant = runtime.get("forced_ambush_offset")
				if not campaign.is_empty() or start_class != START_CLASS or dialogue_runtime == null \
						or runtime.get("class") != 13 or runtime.get("field1223") != 1 \
						or not attack_offset is int or (attack_offset != QuestCast.AMBUSH_TIMER_ATTACK \
							and attack_offset not in QuestCast.AMBUSH_OPENING_ATTACKS) \
						or runtime.has("forced_duel_offset") \
						or not QuestCast.is_ambush_attacker(int(incoming.get("native_type", -1)), runtime):
					return "saved forced allegiance has no authored timer5002 owner"
				var source: Array = dialogue_runtime.vm.decode(dialogue_runtime.code, attack_offset, 14)
				if source.size() != 1 or source[0]["op"] != ScriptVM.OP_ATTACK \
						or source[0]["args"] != QuestCast.AMBUSH_TIMER_ARGS:
					return "saved ambush allegiance lost its actual source attack"
			elif runtime.has("volcano_attack_offset"):
				if not quest_log._owns_glorb_source() or runtime.get("class") != 13 or runtime.get("field1223") != 1 \
						or runtime["volcano_attack_offset"] != QuestCast.PERCY_VOLCANO_ATTACK \
						or not QuestCast.is_volcano_pirate(int(incoming["native_type"]),runtime) \
						or not snap.get("quest_entered",[]).any(func(q): return q == 35 or q == 35.0):
					return "saved pirate allegiance lacks its original volcano group"
				var source: Array = dialogue_runtime.vm.decode(dialogue_runtime.code, QuestCast.PERCY_VOLCANO_ATTACK,15)
				if source.size() != 1 or source[0]["op"] != ScriptVM.OP_ATTACK or source[0]["args"] != QuestCast.PERCY_ATTACK_ARGS:
					return "saved pirate allegiance lacks its original volcano attack"
			elif runtime.get("class") == 13 or runtime.has("forced_duel_offset"):
				if not campaign.is_empty() or start_class != START_CLASS or dialogue_runtime == null \
						or runtime.get("class") != 13 \
						or runtime.get("forced_duel_offset") != QuestCast.FORCED_DUEL_OFFSET \
						or runtime.get("multiplayer") != false \
						or not QuestCast.is_forced_duel_source(int(incoming.get("native_type", -1)), runtime):
					return "saved forced allegiance has no authored Region16 owner"
				var source: Array = dialogue_runtime.vm.decode(dialogue_runtime.code, QuestCast.FORCED_DUEL_OFFSET, 26)
				if source.size() != 1 or source[0]["op"] != ScriptVM.OP_ATTACK \
						or source[0]["args"] != QuestCast.FORCED_DUEL_ARGS:
					return "saved forced allegiance lost its actual source attack"
			if runtime.has("retype_offset") or (runtime.get("source_offset") == 472894 and incoming.get("native_type") != 646):
				var offset := int(runtime.get("retype_offset", -1))
				if not campaign.is_empty() or start_class != START_CLASS or dialogue_runtime == null \
						or incoming.get("native_type") != 45 or runtime.get("source_type") != 646 \
						or runtime.get("handle") != "res:17236" or runtime.get("source_offset") != 472894 \
						or runtime.get("class") != (2 if runtime.has("morph_state_offset") else 3) \
						or offset not in QuestCast.REGION19_RETYPE_OFFSETS:
					return "saved Region19 retype lost its original actor or body"
				var command: Array = dialogue_runtime.vm.decode(dialogue_runtime.code, offset, 20)
				if command.size() != 1 or int(command[0]["op"]) != ScriptVM.OP_RETYPE_NPC \
						or command[0]["args"] != QuestCast.REGION19_RETYPE_ARGS:
					return "saved Region19 retype lost its authored command"
				if runtime.has("morph_state_offset"):
					var morph: Array = dialogue_runtime.vm.decode(dialogue_runtime.code, int(runtime["morph_state_offset"]), 25)
					if morph.size() != 1 or not QuestCast.is_region19_morph_record(morph[0]) \
							or runtime.get("level") != 1 or (int(runtime.get("flags500", 0)) & 0x80000) == 0:
						return "saved Region19 morph lost its authored hostility/level command"
			## Authored creation carries any declared group; an ambient fill birth
			## may only carry one identity its armed lane drew (5000..10000,
			## 00018.c:1382) AND the mounted witness cohort's provenance: the owning
			## Fill record offset plus the immutable admitted birth cell, which the
			## mounted Enter procedure re-derives (chance-miss rows carry no equip
			## fields, so the group provenance stands alone).
			if not runtime.get("group") is int or runtime["group"] < 0 or runtime["group"] > 0xffffffff:
				return "native actor group585 is malformed"
			var group_origin: Variant = runtime.get("origin")
			if int(runtime["group"]) != 0 and group_origin != "authored" \
				and not (group_origin == "ambient" and int(runtime["group"]) >= 5000
					and int(runtime["group"]) <= 10000):
				return "native actor group585 is invented outside authored creation or the fill's drawn range"
			if int(runtime["group"]) != 0 and group_origin == "ambient":
				var cell: Variant = runtime.get("group_cell")
				var anchor: Variant = runtime.get("group_anchor")
				if not EQUIP_WITNESS_POPULATION.has(int(incoming["native_type"])) \
						or runtime.get("group_fill") != EQUIP_WITNESS_FILL_OFFSET \
						or not cell is Vector2i or not anchor is Vector2i:
					return "saved ambient group lacks its mounted fill provenance"
				if ambient_fill_cache == null:
					ambient_fill_cache = _decode_witness_fill_bounds(snap["sector_lifecycle"]["visited"])
				if not (ambient_fill_cache is Rect2i and (ambient_fill_cache as Rect2i).has_point(anchor)):
					return "saved ambient group leader is outside its mounted fill rectangle"
				var delta: Vector2i = (cell - anchor).abs()
				var group_id := int(runtime["group"])
				if delta.x > 2 or delta.y > 2 \
						or ambient_group_anchors.get(group_id, anchor) != anchor:
					return "saved ambient group birth cells disagree with their admitted leader"
				ambient_group_anchors[group_id] = anchor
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
	var carry_found := false
	for id: int in actor_runtime:
		var passenger: Dictionary = actors[id]
		var passenger_runtime: Dictionary = actor_runtime[id]
		if not passenger_runtime.has("ritual_carrier"): continue
		var owner_id: Variant = passenger_runtime.get("ritual_carrier")
		if carry_found or campaign != "underworld" or not owner_id is int \
				or passenger_runtime.get("handle") != "res:17790" or passenger.get("native_type") != 224 \
				or retired_ids.has(id) or retired_ids.has(owner_id) or not actor_runtime.has(owner_id):
			return "saved Vilya carry has no live authored pair"
		var owner: Dictionary = actors[owner_id]
		if actor_runtime[owner_id].get("handle") != "res:17801" or owner.get("native_type") != 185 \
				or owner["support_ref"] != passenger["support_ref"] or owner["support_layer"] != passenger["support_layer"] \
				or owner["native_movement"]["world_position"] != passenger["native_movement"]["world_position"]:
			return "saved Vilya carry lost the demon's spatial owner"
		carry_found = true
	if state["context"].has(REGION19_MORPH_FX) and not _validate_region19_morph_fx(
			state["context"][REGION19_MORPH_FX], actors, actor_runtime, references, state["next_reference"]):
		return "saved Region19 morph lost a real actor, reference or effect phase"
	if not mounted_ids.is_empty():
		var mount_error := _validate_mounted_pair(snap, actors, actor_runtime, mounted_ids, container)
		if not mount_error.is_empty():
			return mount_error
	for key: String in SOURCE_STABLES:
		if not state["context"].has(key): continue
		var spec: Array = SOURCE_STABLES[key]
		var stable: Variant = state["context"][key]
		if not stable is Dictionary or stable.size() != 9 or stable.get("body") != 551 \
				or stable.get("level") != spec[3] or stable.get("xp_class") != spec[4] or stable.get("saddle") != 0 \
				or not stable.get("position") is Vector2i or (key == SCRIPT_PIRATE_STABLE \
					and (not quest_log._owns_glorb_source() or not snap["quest_entered"].any(func(q): return q == 32))) \
				or not _save_integer(stable.get("layer"), 0, 15) or not _save_integer(stable.get("horse"), 17, 0x7fffffff) \
				or not _save_integer(stable.get("keeper"), 17, 0x7fffffff):
			return "saved stable entry is malformed"
		var horse := {}
		var knight := {}
		for runtime: Dictionary in actor_runtime.values():
			if runtime.get("reference") == stable["horse"]: horse = runtime
			if runtime.get("reference") == stable["keeper"]: knight = runtime
		if horse.get("source_offset") != spec[1] or knight.get("source_offset") != spec[0] \
				or stable.get("holding_ms") != (170000 if int(knight.get("flags500",0)) & 0x4000 else 160000) \
				or horse.get("horse_relation1384") != stable["keeper"] or knight.get("horse_relation1384") != stable["horse"]:
			return "saved stable entry lost its reciprocal source actors"
	var saved_leader: Dictionary = actor_runtime.get(int(snap["player_id"]), {})
	var leader_ref := int(saved_leader.get("reference", 0))
	var relations: Variant = saved_leader.get("relations924")
	if relations is PackedInt32Array and not relations.is_empty():
		if relations.size() > 99: return "saved party exceeds its source capacity"
		var seen := {}
		for reference: int in relations:
			if reference <= 16 or not references.has(reference) or seen.has(reference):
				return "saved party has missing or duplicate companion identities"
			seen[reference] = true
	for actor_id: int in actor_runtime:
		var member: Dictionary = actor_runtime[actor_id]
		var type := int(member.get("source_type", 0))
		if type not in [83,224,357,368,679]: continue
		var handle: Variant = member.get("handle")
		var owned := int(member.get("owner_ref", 0)) != 0
		var in_party: bool = relations is PackedInt32Array and relations.has(member["reference"])
		if not owned and not in_party: continue
		var primary := type in [224,368]
		var expected_handle := "res:17433" if type == 679 else ("res:17807" if type == 368 else ("res:17790" if primary else "Res:18103"))
		if type == 357: expected_handle = "res:17818"
		var required := 24 if type == 368 else 22
		if not handle is String or handle.nocasecmp_to(expected_handle) != 0 \
				or member["owner_ref"] != leader_ref or (int(member["flags500"]) & 0x104) != (0x100 if primary else 4) \
				or not in_party or (primary and (not quest_log._owns_glorb_source() \
					or not snap["quest_entered"].any(func(q): return q == required))):
			return "saved companion lost its registered hero relation"
		if type == 357 and (member["source_offset"] != 76485 or not quest_log._owns_glorb_source() \
				or not snap["quest_entered"].any(func(q): return q == 33) \
				or not snap["dialogue"] is Dictionary or not snap["dialogue"].get("completed") is Array \
				or snap["dialogue"]["completed"].any(func(q): return q == 33)):
			return "saved navigator lost his active authored escort"
		if type == 679 and (member["source_offset"] != 1701594 or not quest_log.owns_class_opening("type_npc_vampirelady") \
				or not snap["quest_entered"].any(func(q): return q == 10)):
			return "saved novice lost the Vampiress Quest 10 recruitment"
	for actor_id: int in actor_runtime:
		var runtime: Dictionary = actor_runtime[actor_id]
		if runtime.has("bow_action"):
			var action: Variant = runtime["bow_action"]
			if not action is Dictionary or not action.get("target_ref") is int:
				return "Saved shortbow target binding is malformed."
			var target_id := int(actors[actor_id]["native_source"].get("target_id", 0))
			if not actors.has(target_id) or retired_ids.has(target_id) \
				or actors[target_id]["native_source"]["reference"] != action["target_ref"]:
				return "Saved shortbow lost its current target reference."
		if runtime.has("attack_art_approach"):
			var source: Dictionary = actors[actor_id]
			var target_id := int(source["native_source"].get("target_id", 0))
			if not runtime["attack_art_approach"] is bool or not runtime["attack_art_approach"] \
					or actor_id != int(snap["player_id"]) or source["native_type"] != 1 \
					or runtime.get("selected_art", 1071) != 1071 or source["native_movement"]["state252"] != 4 \
					or not actors.has(target_id) or retired_ids.has(target_id):
				return "Saved Attack approach lost its action or live target."
		if not runtime.has("art_action"): continue
		var art_error := AttackArt.validate(runtime["art_action"])
		if not art_error.is_empty(): return art_error
		var action: Dictionary = runtime["art_action"]
		var target_id := int(action["target"])
		if actor_id != int(snap["player_id"]) or not actors.has(target_id) \
				or retired_ids.has(target_id) or action["target_ref"] != actors[target_id]["native_source"]["reference"]:
			return "Saved Attack lost its current target/reference lifetime."
	var groups_error := _validate_source_groups(state["context"].get("groups29968"), expected_groups, state["transitions"])
	if groups_error != "": return groups_error
	if state["context"].has(VALOR_GROUP_COMPASS):
		var marker: Variant = state["context"][VALOR_GROUP_COMPASS]
		if campaign != "underworld" or not SaveState._keys(marker, ["reference", "start_ms", "duration_ms"]) \
				or not marker["reference"] is int or not _save_integer(marker["start_ms"], 0, 0xffffffff) \
				or not _save_integer(marker["duration_ms"], VALOR_GROUP_COMPASS_MS, VALOR_GROUP_COMPASS_MS):
			return "saved GroupDead compass lost its reference or lifetime framing"
		if marker["reference"] != 0:
			var guard := false
			for runtime: Dictionary in actor_runtime.values():
				if runtime["reference"] != marker["reference"]: continue
				guard = runtime.get("source_type") == 197 and runtime.get("origin") == "authored" \
					and runtime.get("source_offset") in [59333, 59381]
				guard = guard or (quest_log._owns_glorb_source() and snap["quest_entered"].any(func(q): return q == 32) \
					and runtime.get("origin") == "authored" \
					and QuestCast.pirate_fight_group(runtime.get("source_type",0), runtime.get("source_offset",-1)) == 3201)
				break
			if not guard: return "saved GroupDead compass lost its authored guard reference"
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
	var merchant_grids: Dictionary[Vector2i, PackedByteArray] = {}
	for item: ItemInstances.Instance in container.all_instances():
		if item.location == ItemInstances.Location.HERO_CHEST and (item.owner_id != int(snap["player_id"]) \
				or item.native_state.get("inventory_owner_ref") != CHEST_INVENTORY or item.source_relation != 0 \
				or not item.native_state.has(InventoryGrid.KEY) or item.definition_id in InventoryGrid.COSMETIC_HAIR):
			return "saved hero chest item lacks its hero, grid anchor or native inventory binding"
		if item.owner_id != 0 and item.location == ItemInstances.Location.INVENTORY \
				and actors.has(item.owner_id) \
				and _has_trade_service(int(actors[item.owner_id]["native_type"]), actor_runtime.get(item.owner_id, {})):
			var tab: Variant = item.native_state.get("inventory_owner_ref")
			if not tab is int or tab not in [20, 21, 22] or item.source_ref <= 0 or item.source_relation != 0:
				return "saved merchant stock lacks its tab or native instance binding"
			var key := Vector2i(item.owner_id, tab)
			var occupied: PackedByteArray = merchant_grids.get(key, PackedByteArray())
			if occupied.is_empty(): occupied.resize(InventoryGrid.SIZE.x * InventoryGrid.SIZE.y)
			if not MerchantStock.occupy(occupied, item, _native_items, _native_weapons):
				return "saved merchant stock anchor is invalid or overlaps another item"
			merchant_grids[key] = occupied
		if item.native_state.has("quest_ground_offset") and _ground_quest_take(item).is_empty():
			return "saved quest object has no authored Take binding"
		if item.location == ItemInstances.Location.SOURCE_UNPLACED:
			var bound := false
			for id: int in actor_runtime:
				var author: Dictionary = actor_runtime[id]
				if author.get("reference") != item.native_state["unplaced_birth"]: continue
				bound = campaign.is_empty() and start_class == START_CLASS and item.definition_id == 3094 \
					and actors[id]["native_type"] == 129 and author.get("origin") == "authored" \
					and author.get("source_offset") in [491392, 504179]
				break
			if not bound: return "saved unplaced item lost its original NPC constructor"
		if item.source_ref == 0: continue
		if references.has(item.source_ref) or item.source_ref >= int(state["next_reference"]):
			return "native item reference duplicates/would be reissued"
		if item.location == ItemInstances.Location.GROUND and not item.native_state.has("ground"):
			return "native ground item lacks raw source placement/support"
		references[item.source_ref] = item
	var door_save: Variant = state["context"].get(QuestCast.BELLEVUE_DOOR_KEY)
	var script_triggers: Variant = snap.get("script_triggers")
	var inn_names: Variant = script_triggers.get("names") if script_triggers is Dictionary else null
	for name: String in QuestCast.UNDERWORLD_DOORS:
		var source: Array = QuestCast.UNDERWORLD_DOORS[name]
		var pending: Variant = state["context"].get(source[6]) if not source[6].is_empty() else null
		var required := 22 if name == "83" else (26 if name == "94" else 23)
		if pending != null and (not pending is bool or not pending \
				or not quest_log._owns_glorb_source() or not snap["quest_entered"].any(func(q): return q == required)):
			return "saved Prutuk door pending state is malformed"
		if not inn_names is Dictionary or not inn_names.has(name): continue
		var store := sim.interior.triggers if sim.interior != null else null
		if store == null or not store.validate_script_triggers(script_triggers):
			return "saved Underworld door trigger table is invalid"
		var id: int = inn_names[name]
		var row: Dictionary = script_triggers["records"][id - store.count()]
		var reference := int(row["ref"])
		if reference != 0:
			if not quest_log._owns_glorb_source() or pending != null or row["flags"] != 0x81 \
					or reference <= 16 or reference >= int(state["next_reference"]) or references.has(reference):
				return "saved Underworld door lost its original object identity"
			for threshold: Vector2i in source[5]:
				if not script_triggers["patches"].any(func(patch: Array) -> bool:
						return Vector2i(int(patch[0]),int(patch[1])) == threshold \
							and int(patch[2]) == 0 and int(patch[3]) == id):
					return "saved Underworld door lost its original floor patch"
			references[reference] = true
	var deferred_door: Variant = state["context"].get(QuestCast.REGION22_DOOR_STATE)
	if deferred_door != null and (not campaign.is_empty() or start_class != START_CLASS \
			or not SaveState._keys(deferred_door, ["lock"]) or not deferred_door["lock"] is bool):
		return "saved Region22 door pending state is malformed"
	if inn_names is Dictionary and inn_names.has(QuestCast.REGION22_DOOR_TRIGGER):
		var store := sim.interior.triggers if sim.interior != null else null
		if store == null or not store.validate_script_triggers(script_triggers):
			return "saved Region22 door trigger table is invalid"
		var id: int = inn_names[QuestCast.REGION22_DOOR_TRIGGER]
		var row: Dictionary = script_triggers["records"][id - store.count()]
		var reference := int(row["ref"])
		if reference != 0:
			if deferred_door != null or not campaign.is_empty() or start_class != START_CLASS \
					or reference <= 16 or reference >= int(state["next_reference"]) or references.has(reference) \
					or row["flags"] != 0x81 or not script_triggers["patches"].any(func(patch: Array) -> bool:
						return Vector2i(int(patch[0]), int(patch[1])) == QuestCast.REGION22_DOOR_THRESHOLD \
							and int(patch[2]) == 0 and int(patch[3]) == id):
				return "saved Region22 door lost its exact trigger, state or object identity"
			references[reference] = true
	for name: String in [QuestCast.DAEMON_CHEST_TRIGGER,QuestCast.DAEMON_INNER_CHEST]:
		var opened: bool = snap.get("opened_containers",[]).has(name)
		if not inn_names is Dictionary or not inn_names.has(name):
			if opened: return "saved open Daemon chest has no constructor"
			continue
		var store := sim.interior.triggers if sim.interior != null else null
		if store == null or not store.validate_script_triggers(script_triggers) \
				or not quest_log.owns_class_opening("type_npc_daemonin"): return "saved Daemon chest trigger is invalid"
		var id: int = inn_names[name]
		var row: Dictionary = script_triggers["records"][id-store.count()]
		var ref := int(row["ref"])
		if ref <= 16 or ref >= int(state["next_reference"]) or references.has(ref) or row["flags"] != 0x81 \
				or (int(row["state"]) & 1) != int(opened):
			return "saved Daemon chest lost its live reference or open state"
		references[ref] = true
	if inn_names is Dictionary and inn_names.has(QuestCast.REGION_CHEST_TRIGGER):
		var store := sim.interior.triggers if sim.interior != null else null
		if store == null or not store.validate_script_triggers(script_triggers):
			return "saved Region7 chest has no valid trigger table"
		var id: int = inn_names[QuestCast.REGION_CHEST_TRIGGER]
		var row: Dictionary = script_triggers["records"][id - store.count()]
		var reference := int(row["ref"])
		if reference <= 16 or references.has(reference) or reference >= int(state["next_reference"]) \
				or row["flags"] != 0x81 or not campaign.is_empty() or start_class != START_CLASS \
				or (int(row["state"]) & 1) != int(snap.get("opened_containers", []).has(QuestCast.REGION_CHEST_TRIGGER)):
			return "saved Region7 chest lost its exact trigger and object identity"
		var trigger: int = inn_names.get("trigger701", -1)
		if not script_triggers["patches"].any(func(patch: Array) -> bool:
				return Vector2i(int(patch[0]), int(patch[1])) == QuestCast.REGION_CHEST_CELL \
					and int(patch[2]) == 0 and int(patch[3]) == trigger):
			return "saved Region7 chest lost its source cell patch"
		references[reference] = true
	elif snap.get("opened_containers", []).has(QuestCast.REGION_CHEST_TRIGGER):
		return "saved open Region7 chest has no constructor"
	if door_save != null or (inn_names is Dictionary and inn_names.has(QuestCast.BELLEVUE_DOOR_TRIGGER)):
		if sim.interior == null or sim.interior.triggers == null \
				or not sim.interior.triggers.validate_script_triggers(script_triggers):
			return "saved Bellevue trigger table is invalid"
		var inn_trigger := int(script_triggers["names"].get(QuestCast.BELLEVUE_DOOR_TRIGGER, -1))
		var inn_ref: int = int(script_triggers["records"][inn_trigger - sim.interior.triggers.count()]["ref"]) \
			if inn_trigger >= 0 else 0
		if door_save != null:
			if not campaign.is_empty() or start_class != START_CLASS or inn_trigger < 0 \
					or not SaveState._keys(door_save, ["reference", "trigger_id"]) \
					or not _save_integer(door_save["reference"], 17, int(state["next_reference"]) - 1) \
					or door_save["reference"] != inn_ref or door_save["trigger_id"] != inn_trigger \
					or references.has(inn_ref) or not snap["sector_lifecycle"]["visited"].any(func(pair: Array) -> bool:
						return Vector2i(int(pair[0]), int(pair[1])) == QuestCast.BELLEVUE_SECTOR) \
					or not script_triggers["patches"].any(func(patch: Array) -> bool:
						return Vector2i(int(patch[0]), int(patch[1])) == QuestCast.BELLEVUE_THRESHOLD \
							and patch[2] == 0 and patch[3] == inn_trigger):
				return "saved Bellevue door lost its source sector, object reference or patched trigger"
			references[inn_ref] = true
		elif inn_ref != 0:
			return "saved Bellevue trigger has no live door"
	var porto_door_sectors: Dictionary[int, Vector2i] = {}
	if inn_names is Dictionary and sim.interior != null and sim.interior.triggers != null:
		var porto_count := {}
		var expected_porto_count := {}
		for door: Array in QuestCast.PORTO_DOORS.values():
			var cell: Vector2i = door[2]
			var sector := cell / Sacred.SECT
			expected_porto_count[sector] = int(expected_porto_count.get(sector, 0)) + 1
			if not inn_names.has(door[1]): continue
			if not sim.interior.triggers.validate_script_triggers(script_triggers):
				return "saved Porto door trigger table is invalid"
			var trigger := int(inn_names[door[1]])
			var reference := int(script_triggers["records"][trigger - sim.interior.triggers.count()]["ref"])
			if reference == 0: continue # Older saves acquire real births only on reentry.
			var threshold: Vector2i = door[4]
			if not campaign.is_empty() or start_class != START_CLASS or reference >= int(state["next_reference"]) \
					or references.has(reference) or not snap["sector_lifecycle"]["visited"].any(func(pair: Array) -> bool:
						return Vector2i(int(pair[0]), int(pair[1])) == sector) \
					or not script_triggers["patches"].any(func(patch: Array) -> bool:
						return Vector2i(int(patch[0]), int(patch[1])) == threshold \
							and int(patch[2]) == 0 and int(patch[3]) == trigger):
				return "saved Porto door lost its sector, patch or object identity"
			references[reference] = true
			porto_door_sectors[reference] = sector
			porto_count[sector] = int(porto_count.get(sector, 0)) + 1
		for sector: Vector2i in porto_count:
			if int(porto_count[sector]) != expected_porto_count[sector]:
				return "saved Porto sector has a partial door index"
	for actor_id: int in actor_runtime:
		var runtime: Dictionary = actor_runtime[actor_id]
		if not runtime.has("door_target260"): continue
		var row: Dictionary = actors[actor_id]
		var movement: Dictionary = row["native_movement"]
		var ref: Variant = runtime["door_target260"]
		var cell := Movement.native_cell(Vector2i(movement["world_position"][0], movement["world_position"][1]))
		if not ref is int or porto_door_sectors.get(ref, Vector2i(-1, -1)) != cell / Sacred.SECT \
				or retired_ids.has(actor_id) or row["hp"] <= 0 or runtime.get("class") != 14 \
				or int(row["native_type"]) not in [260, 671] or int(movement["state252"]) != 4 \
				or row["native_source"]["target_id"] != 0:
			return "saved pursuit door target lost its live actor or source door"
	if inn_names is Dictionary and inn_names.has(QuestCast.REGION16_DOOR_TRIGGER):
		var trigger := int(inn_names[QuestCast.REGION16_DOOR_TRIGGER])
		var store := sim.interior.triggers if sim.interior != null else null
		if store == null or not store.validate_script_triggers(script_triggers):
			return "saved Region16 door trigger table is invalid"
		var row: Dictionary = script_triggers["records"][trigger - store.count()]
		var reference := int(row["ref"])
		if reference != 0:
			if not campaign.is_empty() or start_class != START_CLASS or reference <= 16 \
					or row["flags"] != 0x81 or reference >= int(state["next_reference"]) or references.has(reference) \
					or not snap["sector_lifecycle"]["visited"].any(func(pair: Array) -> bool:
						return Vector2i(pair[0], pair[1]) == QuestCast.REGION16_DOOR_CELL / Sacred.SECT):
				return "saved Region16 door lost its source sector or reference"
			for cell: Vector2i in QuestCast.REGION16_DOOR_PATCHES:
				if not script_triggers["patches"].any(func(patch: Array) -> bool:
					return Vector2i(patch[0], patch[1]) == cell and int(patch[2]) == 0 and int(patch[3]) == trigger):
					return "saved Region16 door lost an original trigger patch"
			references[reference] = true
	if state["context"].has(QuestCast.CAGE_KEY):
		var door: Variant = state["context"][QuestCast.CAGE_KEY]
		var triggers: Variant = snap.get("script_triggers")
		if not campaign.is_empty() or start_class != START_CLASS or dialogue_runtime == null \
				or sim.interior == null or sim.interior.triggers == null \
				or not SaveState._keys(door, ["reference", "trigger_id"]) \
				or not snap["sector_lifecycle"]["visited"].any(func(pair: Array) -> bool:
					return Vector2i(int(pair[0]), int(pair[1])) == QuestCast.CAGE_SECTOR) \
				or not _save_integer(door["reference"], 17, int(state["next_reference"]) - 1) \
				or references.has(int(door["reference"])) or not door["trigger_id"] is int \
				or not sim.interior.triggers.validate_script_triggers(triggers) \
				or triggers["names"].get(QuestCast.CAGE_TRIGGER, -1) != door["trigger_id"]:
			return "saved cage door lost its original source reference or named trigger"
		var trigger: Dictionary = triggers["records"][door["trigger_id"] - sim.interior.triggers.count()]
		if int(trigger["flags"]) != 0x81 or not triggers["patches"].any(func(patch: Array) -> bool:
			return int(patch[0]) == QuestCast.CAGE_CELL.x and int(patch[1]) == QuestCast.CAGE_CELL.y + 1 \
				and int(patch[2]) == 0 and int(patch[3]) == int(door["trigger_id"])):
			return "saved cage door lost its original trigger class or adjacent patch"
		references[int(door["reference"])] = true
	if state["context"].has(QuestCast.PRISON_KEY):
		var signed_ref: Variant = state["context"][QuestCast.PRISON_KEY]
		if not state["context"].has(QuestCast.CAGE_KEY) or not quest_log.owns_prison_source() \
				or not _save_integer(signed_ref, -2147483647, 2147483647):
			return "saved prison effect lacks its original bootstrap owner"
		var reference := absi(int(signed_ref))
		if reference <= 16 or reference >= int(state["next_reference"]) or references.has(reference):
			return "saved prison effect has an invalid or duplicate reference"
		references[reference] = true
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
	var delivered_callbacks := {}
	var generation_deliveries := {}
	var reward_deliveries := {}
	var victim_refs := {}
	for actor_id: int in actors:
		var reference := int(actors[actor_id]["native_source"]["reference"])
		if reference != 0:
			victim_refs[reference] = actor_id
	var recovery_rows: Array[Dictionary] = []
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
		elif transition["kind"] == "callback":
			var victim: Variant = transition.get("victim")
			if not victim is int or delivered_callbacks.has(victim) \
					or not transition.get("source_ref") is int or not transition.get("procedure") is String \
					or not transition.get("error") is String:
				return "invalid or duplicate native callback delivery"
			delivered_callbacks[victim] = transition
		elif transition["kind"] == "hero_recovery":
			recovery_rows.append(transition)
	var callback_actors := {}
	for row: Variant in state["callbacks"]:
		if not SaveState._keys(row, ["actor_id", "source_ref", "procedure", "source_offset"]) \
				or not _save_integer(row["actor_id"], 1, 2147483647) or not actors.has(int(row["actor_id"])) \
				or not row["procedure"] is String or not _save_integer(row["source_offset"], -1, 2147483647):
			return "native callback registration is malformed"
		var incoming: Dictionary = actors[int(row["actor_id"])]
		if not row["source_ref"] is int or row["source_ref"] <= 0 \
				or incoming["native_source"]["reference"] != row["source_ref"] \
				or incoming["native_source"].get("death_consumed") != false \
				or callback_actors.has(int(row["actor_id"])) or dialogue_runtime == null:
			return "native callback duplicates/targets a consumed or unidentified actor"
		callback_actors[int(row["actor_id"])] = row
	var authored_ids: Dictionary = {}
	var creation_identities: Dictionary = {}
	var expected_givers := {}
	var giver_deletions: Dictionary[int, Vector2i] = {}
	var dwarf_valor := campaign == "underworld" and start_class == "type_npc_zwerg"
	var guard_offsets := {}
	var valor_prunes_needing_witness: Array[int] = []
	var valor_prune_witness := 0
	var valor_landed := false
	var valor_ref := 0
	var saved_hero_id := int(snap["player_id"])
	for entry: Variant in snap["cast"]:
		if not entry is Dictionary: return "native cast is malformed"
		var declaration: Variant = ActorState.decode_source_data(entry.get("creation"))
		if not declaration is Dictionary: return "native creation metadata is malformed"
		var actor_id := int(entry["actor_id"])
		var runtime: Dictionary = actor_runtime.get(actor_id, {})
		var deleted: bool = entry.get("deleted") == true
		if dwarf_valor and (declaration.get("source_offset") == DWARF_VALOR_GHOST_OFFSET \
				or runtime.get("source_offset") == DWARF_VALOR_GHOST_OFFSET \
				or (entry.get("handle") == DWARF_VALOR_GHOST_HANDLE and entry.get("name") == DWARF_VALOR_GHOST_MARKER)):
			var spawn: Variant = entry.get("spawn_world")
			var origin := Movement.cell_center(Vector2i(2320, 1942))
			if not spawn is Array or spawn.size() != 2 or not _save_integer(spawn[0], origin.x, origin.x) \
					or not _save_integer(spawn[1], origin.y, origin.y) \
					or not _is_dwarf_valor_ghost_constructor(entry, declaration, origin) \
					or not state["context"].get(QuestCast.QUEST_SETUP, {}).has(11):
				return "saved Valor ghost lost its mounted setup frame or immutable cast origin"
			if actors.has(actor_id):
				if not _save_integer(actors[actor_id].get("native_type"), 223, 223) \
						or runtime.get("origin") != "authored" or runtime.get("source_type") != 223 \
						or int(actors[actor_id]["native_source"]["reference"]) <= 16 or _ambient_class_of(223) != 11 \
						or valor_ref != 0:
					return "saved Valor ghost lost its authored actor/reference"
				valor_ref = int(actors[actor_id]["native_source"]["reference"])
				valor_factions[actor_id] = 3
				if runtime.get("class") == 11:
					var hero_runtime: Dictionary = actor_runtime.get(saved_hero_id, {})
					var incoming: Dictionary = actors[actor_id]
					if deleted or retired_ids.has(actor_id) or incoming["native_source"].get("death_consumed") != false \
							or not _save_integer(incoming.get("hp"), 1, 2147483647) \
							or not _save_integer(incoming.get("flags"), 0, 0xffffffff) \
							or (int(incoming["flags"]) & ActorState.FLAG_ALIVE) == 0 \
							or runtime.get("secondary") == 6 or incoming["native_movement"].get("state252") == 9 \
							or incoming["native_movement"].get("positioned") != true \
							or runtime.get("multiplayer") != false or runtime.get("linked_ref") != 0 \
							or runtime.get("owner_ref") != 0 or callback_actors.has(actor_id) or delivered_callbacks.has(actor_id) \
							or not _save_integer(runtime.get("flags512"), 0, 0xffffffff) or (int(runtime["flags512"]) & 0x40) != 0 \
							or not _save_integer(runtime.get("flags500"), 0, 0xffffffff) or (int(runtime["flags500"]) & 0x08000000) == 0 \
							or actors.get(saved_hero_id, {}).get("native_type") != 8 \
							or hero_runtime.get("class") != 1 or snap["ambient_source"]["hero_source_class"] != 1 \
							or not _save_integer(hero_runtime.get("flags500"), 0, 0xffffffff) \
							or (int(hero_runtime["flags500"]) & 0x40000) != 0 \
							or not _native_factions.hostile(11, 1) or _native_factions.hostile(3, 1):
						return "saved old Valor ghost lost its living Dwarf allegiance owner"
					var fragment: Dictionary = snap["dialogue"]
					var binding_entry: Dictionary = fragment["cast_bindings"].get(DWARF_VALOR_GHOST_HANDLE, {})
					var binding := int(binding_entry.get("dialogue", -1))
					if binding < 0 or runtime.get("dialogue581") != binding or binding_entry.get("bootstrap") != false \
							or binding_entry.get("main") != 0 or binding_entry.get("off") != 0 or binding_entry.get("layer") != 0:
						return "saved old Valor ghost lost its authored dialogue binding"
					if binding > 0:
						if binding != dialogue_runtime.definition_index("dlg_valor_hq_11") \
								or int(fragment["definitions"][binding]["actor_id"]) != actor_id \
								or fragment["quest_targets"].get("11", {}).get("handle") != DWARF_VALOR_GHOST_HANDLE:
							return "saved old Valor ghost lost its landed handoff binding"
						valor_landed = true
		if actor_id == 0: continue
		if dwarf_valor and (DWARF_VALOR_BIRTHS.has(declaration.get("source_offset")) \
				or DWARF_VALOR_BIRTHS.has(runtime.get("source_offset")) \
				or declaration.get("group") == 1101 or runtime.get("group") == 1101):
			var offset: Variant = declaration.get("source_offset")
			if not _is_dwarf_valor_constructor(entry, declaration) \
					or not state["context"].get(QuestCast.QUEST_SETUP, {}).has(11) or guard_offsets.has(offset):
				return "saved Valor guard lost its exact mounted setup constructor"
			# The cast keeps its birth point when the live actor moves or is retired.
			var cell: Vector3i = DWARF_VALOR_BIRTHS[offset]
			var birth := Movement.cell_center(Vector2i(cell.x, cell.y))
			var spawn: Variant = entry.get("spawn_world")
			if not spawn is Array or spawn.size() != 2 or not _save_integer(spawn[0], birth.x, birth.x) \
					or not _save_integer(spawn[1], birth.y, birth.y):
				return "saved Valor guard birth position differs from its mounted constructor"
			guard_offsets[offset] = 0
			if actors.has(actor_id):
				var hero_runtime: Dictionary = actor_runtime.get(saved_hero_id, {})
				if not _save_integer(actors[actor_id].get("native_type"), 197, 197) \
						or runtime.get("origin") != "authored" or runtime.get("source_type") != 197 \
						or runtime.get("multiplayer") != false \
						or not _save_integer(runtime.get("flags512"), 0, 0xffffffff) \
						or (int(runtime["flags512"]) & 0x40) != 0 \
						or not _save_integer(runtime.get("flags500"), 0, 0xffffffff) \
						or (int(runtime["flags500"]) & 0x4ffff) != 1 \
						or actors.get(saved_hero_id, {}).get("native_type") != 8 \
						or hero_runtime.get("class") != 1 or snap["ambient_source"]["hero_source_class"] != 1 \
						or not _save_integer(hero_runtime.get("flags500"), 0, 0xffffffff) \
						or (int(hero_runtime["flags500"]) & 0x40000) != 0 \
						or _ambient_class_of(197) != 7:
					return "saved Valor guard lost its mounted Dwarf faction/flag owner"
				valor_factions[actor_id] = 14
				guard_offsets[offset] = int(actors[actor_id]["native_source"]["reference"])
		if runtime.get("origin") == "authored" or (deleted and not actors.has(actor_id)):
			if not declaration.get("tags") is Array: return "saved dynamic quest giver tags are malformed"
			var giver: Variant = ScriptVM.dynamic_quest_giver(declaration["tags"])
			if giver == null or (giver.x >= 0 and not quest_log.matches_giver_constructor(entry, declaration, giver)):
				return "saved dynamic quest giver lost its mounted constructor handle or operand: %s at %s" \
					% [entry.get("handle"), declaration.get("source_offset")]
			if giver.x >= 0 and giver.x != 0xffff:
				if deleted and (retired_ids.has(actor_id) or not actors.has(actor_id)):
					if not _save_integer(entry["actor_id"], 1, int(snap["next_actor_id"]) - 1):
						return "saved dynamic quest giver deletion lost its actor identity"
					var deletions: Vector2i = giver_deletions.get(giver.x, Vector2i(actor_id, 0))
					giver_deletions[giver.x] = Vector2i(mini(deletions.x, actor_id), deletions.y + 1)
				elif deleted:
					return "saved dynamic quest giver deletion retained its live actor"
				else:
					expected_givers[runtime["reference"]] = [giver, actor_id]
		if not actors.has(actor_id): continue
		var is_valor_guard: bool = valor_factions.get(actor_id) == 14
		if retired_ids.has(actor_id) and not entry.get("deleted", false):
			return "retired source actor retained a live cast binding"
		if runtime.get("origin") == "authored":
			var declared_group := _source_creation_group(declaration)
			if declared_group.has("error"): return str(declared_group["error"])
			var pruned: bool = runtime["group"] == 0 and declared_group["group"] == QuestCast.PRUTUK_GUARD_GROUP \
				and delivered_callbacks.get(actor_id, {}).get("error") == "" \
				and _is_prutuk_guard_callback(int(actors[actor_id]["native_type"]), declaration["source_offset"], declaration["death_callback"])
			var pruned_group: bool = campaign == "underworld" and declared_group["group"] == 1101 \
				and runtime["group"] == 0 and runtime.get("source_type") == 197 \
				and runtime.get("source_offset") in [59333, 59381] \
				and declaration.get("death_callback") == "gd_1101" \
				and (int(runtime["flags500"]) & 0x02000000 != 0 \
					or (delivered_callbacks.get(actor_id, {}).get("procedure") == "gd_1101" \
						and delivered_callbacks[actor_id].get("error") == ""))
			pruned_group = pruned_group or pruned
			var pirate_callback := "od_3201" if declared_group["group"] == 3201 else "od_3301"
			pruned_group = pruned_group or (runtime["group"] == 0 and declared_group["group"] in [3201,3301] \
				and delivered_callbacks.get(actor_id, {}).get("procedure") == pirate_callback \
				and delivered_callbacks[actor_id].get("error") == "" \
				and _is_pirate_fight_callback(actors[actor_id]["native_type"], declaration["source_offset"], declaration["death_callback"]))
			# The survivor's GroupDead can also prune a legacy corpse that never got its own callback.
			if not pruned_group and is_valor_guard and runtime["group"] == 0 \
					and actors[actor_id]["native_source"].get("death_consumed") == true \
					and not delivered_callbacks.has(actor_id):
				valor_prunes_needing_witness.append(actor_id)
				pruned_group = true
			if authored_ids.has(actor_id) or (not pruned_group and runtime["group"] != declared_group["group"]) \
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
		var mine := _is_mine_demon_state(int(actors[actor_id]["native_type"]), runtime)
		if runtime.has("mine_demon_state") and (not mine or not snap.get("quest_entered", []).any(func(q): return q == 14 or q == 14.0)):
			return "saved Ssskrak lost the authored Quest 14 state"
		var vernon := _is_vernon_duel(int(actors[actor_id]["native_type"]), runtime)
		if runtime.has("vernon_decline_state"):
			if not vernon or not snap.get("quest_entered", []).any(func(q): return q == 34 or q == 34.0) \
					or snap["dialogue"]["cast_bindings"].get(entry["handle"],{}).get("dialogue",-1) != 0:
				return "saved Vernon lost his original decline transition"
			var source: Array = dialogue_runtime.vm.decode(dialogue_runtime.code, QuestCast.VERNON_DECLINE_STATE, 60)
			if source.size() != 2 or source[0]["op"] != ScriptVM.OP_SET_NPC_STATE \
					or source[0]["args"] != QuestCast.VERNON_DECLINE_ARGS or source[1]["op"] != ScriptVM.OP_ATTACK \
					or source[1]["args"] != QuestCast.VERNON_ATTACK_ARGS:
				return "saved Vernon lost his installed state and attack records"
		var percy := _is_percy_betrayal(int(actors[actor_id]["native_type"]),runtime)
		if runtime.has("percy_betrayal_state") and (not percy or not snap.get("quest_entered",[]).any(func(q): return q == 35 or q == 35.0) \
				or snap["dialogue"]["cast_bindings"].get(entry["handle"],{}).get("dialogue",-1) != 0):
			return "saved Percy lost his volcano betrayal state"
		var callback := "od_pottypercy" if percy else ("od_vernon" if vernon else (MINE_DEMON_DEATH if mine else str(declaration.get("death_callback", ""))))
		var callback_offset := QuestCast.PERCY_BETRAYAL_STATE if percy else (QuestCast.VERNON_DECLINE_STATE if vernon else (MINE_DEMON_STATE if mine else int(declaration["source_offset"])))
		if callback.is_empty(): continue
		var procedure: Dictionary = dialogue_runtime.table.procedure(callback) if dialogue_runtime != null else {}
		if not is_valor_guard and (procedure.is_empty() or (int(procedure.get("quest", -1)) != int(state["encounter_quest"]) \
				and not mine and not vernon and not percy and not _is_sakkara_callback(entry["handle"], callback_offset, callback) \
				and not _is_prutuk_guard_callback(int(actors[actor_id]["native_type"]), callback_offset, callback) \
				and not _is_underworld_chain_callback(entry["handle"], int(actors[actor_id]["native_type"]), callback_offset, callback) \
				and not _is_pirate_fight_callback(int(actors[actor_id]["native_type"]), callback_offset, callback) \
				and not _is_wilbur_champion(entry["handle"], callback_offset, callback))): continue
		var incoming: Dictionary = actors[actor_id]
		var consumed: Variant = incoming["native_source"].get("death_consumed")
		if is_valor_guard:
			if procedure.is_empty() or procedure.get("quest") != 11 or procedure.get("offset") != 58160 \
					or procedure.get("length") != 169 or not consumed is bool or not runtime.get("secondary") is int \
					or not _save_integer(incoming.get("hp"), 0, 2147483647) \
					or not _save_integer(incoming.get("flags"), 0, 0xffffffff):
				return "saved Valor death callback lost its mounted endpoint or actor lifecycle"
			var native_dead: bool = incoming["hp"] == 0 and (int(incoming["flags"]) & ActorState.FLAG_ALIVE) == 0 \
				and incoming["native_movement"]["state252"] == 9 and runtime.get("secondary") == 6
			if consumed:
				if not native_dead: return "saved Valor callback consumption disagrees with native death"
				# No receipt existed for this old death. Do not replay it on admission.
				if not delivered_callbacks.has(actor_id): continue
			else:
				if delivered_callbacks.has(actor_id) or retired_ids.has(actor_id) or deleted \
						or incoming["hp"] == 0 or (int(incoming["flags"]) & ActorState.FLAG_ALIVE) == 0 \
						or incoming["native_movement"]["state252"] == 9 or runtime.get("secondary") == 6:
					return "saved Valor callback registration lacks a living, pre-delivery guard"
				if not callback_actors.has(actor_id):
					valor_callback_repairs.append({"actor_id": actor_id, "source_ref": int(incoming["native_source"]["reference"]),
						"procedure": callback, "source_offset": int(declaration["source_offset"])})
					continue
		if consumed == callback_actors.has(actor_id):
			return "selected source callback consumption/registration differs"
		if not consumed and (callback_actors[actor_id]["source_offset"] != callback_offset \
				or callback_actors[actor_id]["procedure"] != callback):
			return "selected source callback registration lost its original identity"
		if delivered_callbacks.has(actor_id) != consumed:
			return "native callback was lost or delivered more than once for its source identity"
		if consumed:
			var delivery: Dictionary = delivered_callbacks[actor_id]
			if delivery.get("source_ref") != actors[actor_id]["native_source"]["reference"] \
					or delivery["procedure"] != callback:
				return "consumed callback lost its original actor/source/procedure"
			if is_valor_guard:
				if not SaveState._keys(delivery, ["kind", "victim", "source_ref", "procedure", "error"]):
					return "saved Valor callback receipt is malformed"
				if delivery["error"] == "":
					if runtime["group"] != 0:
						return "successful Valor callback did not prune its own guard"
					valor_prune_witness = actor_id
	# Both frames share a one-time setup receipt and its increasing native allocator.
	var first_guard_ref: int = guard_offsets.get(59333, 0)
	var second_guard_ref: int = guard_offsets.get(59381, 0)
	if first_guard_ref != 0 and second_guard_ref != 0 and first_guard_ref >= second_guard_ref:
		return "saved Valor guards reverse their mounted constructor birth order"
	if valor_ref != 0 and ((first_guard_ref != 0 and valor_ref >= first_guard_ref) \
			or (second_guard_ref != 0 and valor_ref >= second_guard_ref)):
		return "saved Valor ghost and guards reverse their mounted constructor birth order"
	for actor_id: int in valor_prunes_needing_witness:
		var reference := int(actors[actor_id]["native_source"]["reference"])
		if valor_prune_witness == 0 \
				or not _valor_witness_follows_death(state["transitions"], actor_id, reference, valor_prune_witness):
			return "saved legacy Valor corpse pruning lacks a successful group callback after its proven death"
	if valor_landed and (valor_prune_witness == 0 or first_guard_ref == 0 or second_guard_ref == 0 \
			or not actors[victim_refs[first_guard_ref]]["native_source"]["death_consumed"] \
			or not actors[victim_refs[second_guard_ref]]["native_source"]["death_consumed"] \
			or state["context"]["groups29968"].has(1101)):
		return "saved old Valor ghost landed without the authored guard handoff"
	var previous_guard_ref := 0
	for row: Dictionary in callbacks:
		var actor_id := int(row["actor_id"])
		if valor_factions.get(actor_id) == 14:
			var source_ref: int = row["source_ref"]
			if source_ref <= previous_guard_ref:
				return "saved Valor callbacks reverse their mounted constructor birth order"
			previous_guard_ref = source_ref
			continue
		var procedure: Dictionary = dialogue_runtime.table.procedure(row["procedure"])
		var runtime: Dictionary = actor_runtime.get(actor_id, {})
		var type := int(actors[actor_id]["native_type"])
		var mine: bool = row["source_offset"] == MINE_DEMON_STATE and row["procedure"] == MINE_DEMON_DEATH \
			and _is_mine_demon_state(type, runtime)
		var vernon: bool = row["source_offset"] == QuestCast.VERNON_DECLINE_STATE and row["procedure"] == "od_vernon" \
			and _is_vernon_duel(type, runtime)
		var percy: bool = row["source_offset"] == QuestCast.PERCY_BETRAYAL_STATE and row["procedure"] == "od_pottypercy" \
			and _is_percy_betrayal(type,runtime)
		if procedure.is_empty() or (dwarf_valor and row["procedure"] == "gd_1101") \
				or (int(procedure.get("quest", -1)) != int(state["encounter_quest"]) \
					and not mine and not vernon and not percy \
					and not _is_prutuk_guard_callback(type, row["source_offset"], row["procedure"]) \
					and not _is_underworld_chain_callback(runtime.get("handle", ""), type, row["source_offset"], row["procedure"]) \
					and not _is_pirate_fight_callback(type, row["source_offset"], row["procedure"]) \
					and not _is_sakkara_callback(runtime.get("handle", ""), row["source_offset"], row["procedure"]) \
					and not _is_wilbur_champion(runtime.get("handle", ""), row["source_offset"], row["procedure"])):
			return "native callback lies outside its source quest or mounted Valor association"
	if dwarf_valor:
		for actor_id: int in delivered_callbacks:
			if delivered_callbacks[actor_id].get("procedure") == "gd_1101" and valor_factions.get(actor_id) != 14:
				return "saved Valor callback receipt lacks its original guard owner"
	for actor_id: int in actor_runtime:
		if actor_runtime[actor_id].get("origin") == "authored" and not authored_ids.has(actor_id):
			return "saved authored group actor has no original cast declaration"
		if dwarf_valor and actor_runtime[actor_id].get("source_offset") == DWARF_VALOR_GHOST_OFFSET \
				and valor_factions.get(actor_id) != 3:
			return "saved Valor ghost has no original cast declaration"
	if not QuestCast.valid_dynamic_quest_givers(state["context"].get(QuestCast.DYNAMIC_QUEST_GIVERS, {}),
			expected_givers, giver_deletions):
		return "saved dynamic quest giver vectors lost their region, operands, actor references or append order"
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
	for actor_id: int in actors:
		var source: Dictionary = actors[actor_id]["native_source"]
		if source["reference"] == 0:
			continue
		if (source["reward_consumed"] or source["generation_consumed"]) and not source["death_consumed"] \
				or int(generation_deliveries.get(actor_id, 0)) != (1 if source["generation_consumed"] else 0) \
				or int(reward_deliveries.get(actor_id, 0)) > (1 if source["reward_consumed"] else 0):
			return "native lethal generation/reward ledgers were lost or consumed more than once"
	var recovery_reason := _validate_hero_recovery_history(recovery_rows, actors, actor_runtime, int(snap["player_id"]))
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
				or not _save_integer(currency.get("definition"), 1, 65535) \
				or not _save_integer(currency.get("quantity"), 0, 2147483647) \
				or not _save_integer(currency.get("support_layer"), 0, 15) \
				or not _save_integer(currency.get("support_ref"), 0, 0xffffffff):
			return "native currency construction/ownership ledger differs"
		if currency.has("native_generated_placement") and (not currency["native_generated_placement"] is Dictionary \
				or not GroundLootMotion.valid(currency["native_generated_placement"], currency["position"])):
			return "malformed native currency flight"
		references[int(currency["reference"])] = true
		if int(currency["reference"]) == int(state["pending_currency_ref"]) and not currency["consumed"]:
			pending_currency_found = true
	if not pending_currency_found: return "pending currency refers to a consumed/absent construction"
	var arrows: Variant = state.get("bow_arrows", [])
	if not arrows is Array or arrows.size() > WoodElfBow.MAX_ACTIVE:
		return "Saved shortbow flight ledger is malformed."
	if not arrows.is_empty():
		var hero: Dictionary = actors.get(int(snap["player_id"]), {})
		if hero.get("native_type") != 5: return "Saved shortbow flight has the wrong hero."
		var hero_ref := int(hero["native_source"]["reference"])
		for arrow: Variant in arrows:
			if not WoodElfBow.valid_arrow(arrow, hero_ref, int(state["next_reference"])) \
					or references.has(arrow.reference):
				return "Saved shortbow projectile has invalid identity or trajectory."
			references[arrow.reference] = true
	var hero_id := int(snap["player_id"])
	return NativePistolGround.validate_save(state, actors.get(hero_id, {}), actor_runtime.get(hero_id, {}),
		references, container)

## The lethal consumer writes callback, reward, then generation. The reward
## carries the actual victim reference; the generation row carries its actor ID.
func _valor_witness_follows_death(transitions: Array, actor_id: int, reference: int, witness: int) -> bool:
	var reward_joined := false
	var death_joined := false
	for row: Dictionary in transitions:
		match row["kind"]:
			"reward":
				var event: Dictionary = row["event"]
				if event["source_ref"] == reference and event.get("action") is int and event["action"] == 269 \
						and event.get("word2") is int and event["word2"] == reference \
						and event.get("word6") is int and event["word6"] == reference:
					reward_joined = true
			"generation", "generation_refused":
				if row["victim"] == witness: return false
				if row["victim"] == actor_id: death_joined = reward_joined
			"callback":
				if row["victim"] == witness: return death_joined
	return false

## Episode receipts own spent healing/gold/events after the actor is live again.
## They do not reserve new identities and never stand in for source FX receipts.
func _validate_hero_recovery_history(recovery_rows: Array[Dictionary], actors: Dictionary,
		runtimes: Dictionary, hero_id: int) -> String:
	var receipts := {}
	for row in recovery_rows:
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
func _validate_retired_corpse(incoming: Variant, snap: Dictionary) -> String:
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
	# The shared actor pass checks receipt counts and profiles for live AND retired actors.
	return ""

func _validate_native_actor_profile(incoming: Dictionary, snap: Dictionary, container: ItemInstances,
		corrected_life: Dictionary, retained_ids: Dictionary, valor_faction: int) -> String:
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
	if runtime.has("source_listener8") and (runtime.get("origin") != "authored" \
			or not runtime["source_listener8"] is int or runtime["source_listener8"] not in [0, 0x80]):
		return "saved listener byte lacks its original authored actor"
	if not PositionedTeleport.valid(runtime, incoming["native_movement"], incoming.get("native_motion")):
		return "saved positioned Teleport lost its source cast or emitter owner"
	if runtime.has("main_quest_items"):
		var quest_items: Variant = runtime["main_quest_items"]
		if actor.id != int(snap["player_id"]) or not quest_items is Dictionary:
			return "saved main quest items lack their hero owner"
		for definition: Variant in quest_items:
			if not definition is int or not _ground_quest_category(definition) \
					or not quest_items[definition] is int or not _save_integer(quest_items[definition], 1, 0x7fffffff):
				return "saved main quest item differs from mounted metadata"
	if runtime.has("bow_action"):
		var bow: Variant = runtime["bow_action"]
		var motion: Variant = incoming.get("native_motion")
		if not SaveState._keys(bow, ["target_ref", "weapon_ref", "control", "released"]) or bow.size() != 4 \
			or not _save_integer(bow["target_ref"], 17, 2147483647) \
			or not _save_integer(bow["weapon_ref"], 1, 2147483647) \
			or not _save_integer(bow["control"], 1, 2147483647) or not bow["released"] is bool \
			or not motion is Dictionary or actor.native_type != 5 or actor.id != int(snap["player_id"]) \
			or int(incoming["hp"]) <= 0 or runtime.get("secondary") != 5 or runtime.get("state336") != 5:
			return "Saved shortbow control lost its living action owner."
		if not ((motion.get("active_identity") == bow.control and motion.get("active") == WoodElfBow.MOTION) \
				or (motion.get("queued_identity") == bow.control and motion.get("queued") == WoodElfBow.MOTION)):
			return "Saved shortbow lost its authored animation."
		var matched := false
		for item: ItemInstances.Instance in container.all_instances():
			if item.owner_id == actor.id and item.location == ItemInstances.Location.EQUIPPED and item.slot == 12:
				matched = item.source_ref == bow.weapon_ref and item.definition_id == WoodElfBow.BOW
		if not matched: return "Saved shortbow action lost its equipped bow."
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
	var old_valor_class := 7 if valor_faction == 14 else 11
	if valor_faction != 0 and (runtime["class"] not in [old_valor_class, valor_faction] \
			or runtime.get("hostile_to_current_hero") != _native_factions.hostile(runtime["class"], 1)):
		return "saved Valor faction cache differs from its owned source inputs"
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
	if runtime.has("life_recovery_fraction") and not _save_integer(runtime["life_recovery_fraction"], 0, 4095):
		return "native actor has an invalid life recovery fraction"
	var ambient_birth := {}
	var previous_ambient_max := 0
	if runtime.get("origin") == "ambient":
		ambient_birth = _ambient_profile(actor.native_type, int(runtime["level"]), int(snap["ambient_source"]["difficulty"]))
		if ambient_birth.has("error"): return str(ambient_birth["error"])
		if incoming["hp_max"] != ambient_birth["hp_max"]:
			var previous := ActorStats.ambient_profile(_native_creatures, actor.native_type,
				int(runtime["level"]), _native_balance, int(snap["ambient_source"]["difficulty"]), true)
			if not _can_upgrade_life(incoming, int(ambient_birth["hp_max"])) \
					or incoming["hp_max"] != previous.get("hp_max"):
				return "ambient native profile differs from source birth"
			previous_ambient_max = int(previous["hp_max"])
			previous["movement"] = ambient_birth["movement"]
			if cached == previous:
				corrected_life[actor.id] = _row_with_current_maximum(incoming, ambient_birth)
				return ""
		if cached == ambient_birth:
			return "" # Existing schema-17 birth-only cache rehydrates on demand.
		var hostile := _native_factions.hostile(int(runtime["class"]), int(snap["ambient_source"]["hero_source_class"]))
		# The MakeGroup equipment lane also births nonhostile members; either
		# standing owns its admission when the runtime records exactly it.
		if runtime.get("hostile_to_current_hero") != hostile:
			return "saved ambient combat profile does not own hostile admission"
	var equipment := _native_equipment(actor, container)
	if equipment.has("error"): return str(equipment["error"])
	var hero_id := int(snap["player_id"])
	var level := int(snap["hero_level"]) if actor.id == hero_id else int(runtime.get("level", 0))
	if actor.id == hero_id and (runtime.get("base_attributes") != PackedInt32Array(snap["hero_base_attributes"])
			or runtime.get("allocated") != PackedInt32Array(snap["hero_attribute_points"])):
		return "saved hero runtime disagrees with permanent native inputs"
	if runtime.get("reference") != actor.native_reference or runtime.get("flags") != actor.native_flags:
		return "saved native runtime/reference join differs"
	var current_mode := int(equipment["hand"]["mode"])
	var legacy_mode := int(_hand_mode.legacy_equipped_mode(int(equipment["first"]), int(equipment["second"])))
	var legacy := false
	if runtime.get("weapon_mode") != current_mode:
		# A pre-correction classifier save: admit ONLY when every cached signal
		# still matches the exact previous derivation of the same authoritative
		# item pair -- never a marker, and never the saved mode on its own.
		var saved_motion: Variant = incoming.get("native_motion")
		if runtime.get("weapon_mode") != legacy_mode or legacy_mode == current_mode \
				or saved_motion != null and (not saved_motion is Dictionary \
					or int(saved_motion.get("weapon_mode", -1)) != legacy_mode) \
				or runtime.get("ranged") != (legacy_mode in [1, 7]):
			return "saved native runtime/reference/equipment join differs"
		legacy = true
	var profile_runtime: Dictionary = runtime.duplicate()
	if _art_data != null and _art_data.found:
		profile_runtime["art_definitions"] = _art_data.profile_definitions()
		profile_runtime["art_skill_targets"] = _art_data.skill_art_targets()
	var difficulty := int(snap["ambient_source"]["difficulty"])
	var mounted := (int(runtime["flags512"]) & 12) != 0
	var profile := _unsaddled_mount_profile(actor.native_type, level, difficulty, equipment,
		profile_runtime, actor.id != hero_id) if mounted else ActorStats.native_profile(
		_native_creatures, actor.native_type, level, _native_balance, difficulty, equipment["equipped"], profile_runtime)
	if profile.has("error"): return str(profile["error"])
	if not ambient_birth.is_empty():
		profile["hp_max"] = ambient_birth["hp_max"]
		profile["movement"] = ambient_birth["movement"]
	var comparison := profile.duplicate()
	if not cached.has("combat_arts"):
		comparison.erase("combat_arts") # Legacy schema17 caches predate this derived art field.
	if legacy:
		# The cached profile must be the exact legacy-input derivation of the
		# same authoritative pair, or the save is mutated, not legacy.
		if cached != comparison or int(incoming["hp_max"]) != int(profile["hp_max"]):
			return "saved actor profile differs from its owned legacy source inputs"
		var in_flight: Variant = state.get("melee")
		if in_flight is Dictionary and int(in_flight.get("phase", 0)) == 3:
			# An in-flight action owns its committed control and staged packets:
			# retain the legacy mode for the action; the close boundary
			# (_apply_melee_result) then re-derives, and the corrected mode
			# refuses any NEW initiation meanwhile (MeleeAction.request).
			retained_ids[actor.id] = true
			pass
		else:
			# Quiescent/locomotion: stage the corrected profile and current
			# mode. Life must be untouched; the commit boundary stays atomic.
			profile_runtime["weapon_mode"] = current_mode
			profile_runtime["ranged"] = current_mode in [1, 7]
			var corrected_runtime: Dictionary = runtime.duplicate()
			corrected_runtime["weapon_mode"] = current_mode
			corrected_runtime["ranged"] = current_mode in [1, 7]
			var corrected := _unsaddled_mount_profile(actor.native_type, level, difficulty, equipment,
				profile_runtime, actor.id != hero_id) if mounted else ActorStats.native_profile(
				_native_creatures, actor.native_type, level, _native_balance, difficulty,
				equipment["equipped"], profile_runtime)
			if corrected.has("error"): return str(corrected["error"])
			if not ambient_birth.is_empty():
				corrected["hp_max"] = ambient_birth["hp_max"]
				corrected["movement"] = ambient_birth["movement"]
			if int(incoming["hp_max"]) != int(corrected["hp_max"]):
				return "hand-mode correction must not change the actor's life"
			corrected_life[actor.id] = _row_with_current_mode(incoming, corrected_runtime, corrected, current_mode)
			profile = corrected
	elif cached != comparison or incoming["hp_max"] != profile["hp_max"]:
		if not _can_upgrade_life(incoming, int(profile["hp_max"])):
			return "saved actor profile differs from its owned source inputs"
		var previous: Dictionary
		if previous_ambient_max > 0:
			previous = comparison.duplicate()
			previous["hp_max"] = previous_ambient_max
		elif ambient_birth.is_empty() and (actor.native_type in ActorStats.TRIPLED_BOSS_LIFE_TYPES \
				or _native_creatures.class_of(actor.native_type) == 10):
			previous = ActorStats.native_profile(_native_creatures, actor.native_type, level,
				_native_balance, int(snap["ambient_source"]["difficulty"]), equipment["equipped"], profile_runtime, true)
			if not cached.has("combat_arts"):
				previous.erase("combat_arts")
		if cached != previous or incoming["hp_max"] != previous.get("hp_max"):
			return "saved actor profile differs from its owned source inputs"
		corrected_life[actor.id] = _row_with_current_maximum(incoming, comparison)
	if incoming["native_motion"] == null:
		if not runtime.get("motion_admission_error") is String:
			return "saved actor lacks motion metadata without a source refusal"
		var probe := ActorState.new()
		var reason := _configure_native_actor(probe, actor.native_type, int(profile["movement"]), 1,
			int(equipment["first"]), int(equipment["second"]))
		if reason == "" or reason != runtime["motion_admission_error"]:
			return "saved motion metadata refusal differs from mounted source"
	elif incoming["native_movement"]["percentage"] != profile["movement"] \
			or (not legacy and int(incoming["native_motion"]["weapon_mode"]) != current_mode):
		# A legacy row keeps its saved control mode (verified above); the
		# corrected mode rides the staged row, never a live mutation.
		return "saved actor movement/control differs from owned source inputs"
	if state["profile_revision"] != container.equipment_revision(actor.id) or state["profile_level"] != level:
		return "saved actor stat cache is stale"
	if valor_faction != 0 and runtime["class"] == old_valor_class:
		# The original cache was admitted above; stage the new faction and derived values.
		var admitted: Dictionary = corrected_life.get(actor.id, incoming)
		var switched_runtime: Dictionary = ActorState.decode_source_data(admitted["native_source"]["runtime"])
		switched_runtime["class"] = valor_faction
		switched_runtime["hostile_to_current_hero"] = _native_factions.hostile(valor_faction, 1)
		profile_runtime["class"] = switched_runtime["class"]
		profile_runtime["hostile_to_current_hero"] = switched_runtime["hostile_to_current_hero"]
		var switched := ActorStats.native_profile(_native_creatures, actor.native_type, level,
			_native_balance, difficulty, equipment["equipped"], profile_runtime)
		if switched.has("error"): return str(switched["error"])
		if valor_faction == 14 and switched["hp_max"] != admitted["hp_max"] \
				and not _can_upgrade_life(admitted, int(switched["hp_max"])):
			return "saved Valor guard faction correction cannot preserve its life"
		if valor_faction == 3 and not _save_integer(admitted.get("hp"), 1, int(admitted["hp_max"])):
			return "saved Valor ghost life exceeds its admitted old maximum"
		if not cached.has("combat_arts"): switched.erase("combat_arts")
		var row := _row_with_current_maximum(admitted, switched)
		if valor_faction == 3 and int(switched["hp_max"]) < int(admitted["hp_max"]):
			# As in live profile refresh, only life above the corrected cap is reduced.
			row["hp"] = mini(int(admitted["hp"]), int(switched["hp_max"]))
			switched_runtime["hp_cache"] = mini(int(switched_runtime["hp_cache"]), int(switched["hp_max"]))
		row["native_source"]["runtime"] = var_to_bytes(switched_runtime).hex_encode()
		if switched["movement"] != profile["movement"]:
			var movement: Dictionary = row["native_movement"].duplicate()
			# Movement's prepared rate and accumulators belong to the saved path.
			movement["percentage"] = switched["movement"]
			row["native_movement"] = movement
		corrected_life[actor.id] = row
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
				_native_items,_native_creatures,_native_factions,sim.interior._statics,native_source_context,ambient)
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
	if not actor.is_attached_rider() and not runtime.has("ritual_carrier"):
		native_source_context["cell_entry_serial"] = int(native_source_context["cell_entry_serial"]) + 1
		runtime["cell_entry_order"] = int(native_source_context["cell_entry_serial"])
	runtime["occupancy_cell"] = cell
	runtime["occupancy_support"] = actor.support_ref
	runtime["occupancy_layer"] = actor.support_layer

func _after_native_actor_step(actor_id: int) -> void:
	var actor := registry.get_actor(actor_id)
	if actor != null and not actor.native_runtime.is_empty():
		var prior: Variant = actor.native_runtime.get("occupancy_cell")
		_stamp_native_cell(actor)
		_sync_native_runtime(actor)
		_sync_ritual_carry(actor)
		if actor_id == player_id:
			_dispatch_hero_cell_entry(actor, prior)
		elif actor.native_movement.is_horse and actor_id == sim.focus_actor_id and local_move_actor() == actor:
			var rider := registry.get_actor(player_id)
			var rider_prior: Variant = rider.native_runtime.get("occupancy_cell")
			rider.native_movement.world_position = actor.native_movement.world_position
			rider.cell = actor.cell
			rider.support_ref = actor.support_ref
			rider.support_layer = actor.support_layer
			_stamp_native_cell(rider)
			_dispatch_hero_cell_entry(rider, rider_prior)
		if game_active and not actor.native_runtime.is_empty() and _native_alive(actor):
			_advance_source_group_scheduler(actor, sim.last_elapsed)

## Native movement queries the rectangle only on a committed cell change (35586–35681).
func _dispatch_hero_cell_entry(hero: ActorState, prior: Variant) -> void:
	if game_active and _native_alive(hero) and prior is Vector2i \
			and prior != hero.native_runtime.get("occupancy_cell") and dialogue_runtime != null:
		var reason := quest_log.enter_runtime_base_trigger(hero.native_runtime["occupancy_cell"], hero.support_layer, hero.id)
		if not reason.is_empty(): error = reason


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

func _porto_market_pursuit(actor: ActorState, target: ActorState) -> bool:
	return campaign.is_empty() and start_class == START_CLASS and target.id == player_id \
		and ((actor.support_ref == 0 and actor.support_layer == 0 and target.support_layer == 1 \
			and NativePursuit.is_porto_market_support(actor.native_type,target.support_ref))
			or (target.support_ref == 0 and target.support_layer == 0 and actor.support_layer == 1 \
				and NativePursuit.is_porto_market_support(actor.native_type,actor.support_ref)))


## 8246046 joins class9 (base to child1) and class10 (child1 to base).
func _pursuit_door(actor: ActorState, target: ActorState) -> Vector2i:
	if (actor.native_type not in Sim.PURSUIT_TRANSITION_TYPES and not _porto_market_pursuit(actor,target)) \
			or target.id != player_id or sim.interior == null \
			or not ((actor.support_layer == 0 and target.support_layer == 1) \
			or (actor.support_layer == 1 and target.support_layer == 0)):
		return PathWindow.NO_GOAL
	var entering := actor.support_layer == 0
	var child := target.support_ref if entering else actor.support_ref
	if _porto_market_pursuit(actor,target):
		var door := porto_door("735")
		if door.is_empty() or (sim.interior.triggers.state(door["trigger_id"]) & 1) == 0:
			return PathWindow.NO_GOAL
		var threshold := Vector2i(3198,2799)
		var data := sim.interior.cell_data(threshold,actor.support_ref)
		if data.size() == Sacred.CELL and (data[31] & 15) == (Sacred.Regions.DOOR if entering else Sacred.Regions.STEP) \
				and sim.interior.support_ref_at(threshold,1) == child \
				and sim.walk.is_open_at_support(threshold.x,threshold.y,actor.support_ref,actor.support_layer):
			return Movement.cell_center(threshold)
		return PathWindow.NO_GOAL
	var region := sim.interior.support_region(child)
	if region.is_empty(): return PathWindow.NO_GOAL
	var bounds := Rect2i(region["cell"], region["size"])
	var from := Movement.native_cell(actor.native_movement.world_position)
	bounds = bounds.intersection(Rect2i(from - Vector2i(27, 27), Vector2i(55, 55)))
	var edge := PathWindow.NO_GOAL
	var best_cost := 0x7fffffff
	for y in range(bounds.position.y, bounds.end.y):
		for x in range(bounds.position.x, bounds.end.x):
			var cell := Vector2i(x, y)
			var data := sim.interior.cell_data(cell, actor.support_ref)
			if data.size() != Sacred.CELL or (data[31] & 15) != (Sacred.Regions.DOOR if entering else Sacred.Regions.STEP) \
					or sim.interior.support_ref_at(cell, 1) != child \
					or not sim.walk.is_open_at_support(x, y, actor.support_ref, actor.support_layer):
				continue
			var raw := Movement.cell_center(cell)
			# shortcut: rank adjacent authored threshold cells by travel distance;
			# separate competing entrances require the native layered search.
			var cost := HandMode.raw_distance(actor.native_movement.world_position, raw) \
				+ HandMode.raw_distance(raw, target.native_movement.world_position)
			if cost < best_cost:
				best_cost = cost
				edge = raw
	return edge


func _tick_native_pursuit(actor: ActorState, target: ActorState, radius: int, context: Dictionary) -> bool:
	var movement := actor.native_movement
	var pursuit := actor.native_pursuit
	if movement.state252 not in [4,8]: return false
	pursuit.target_xy = target.native_movement.world_position
	var different_support := actor.support_ref != target.support_ref or actor.support_layer != target.support_layer
	var market := different_support and _porto_market_pursuit(actor,target)
	if movement.is_horse or movement.linked_ref != 0 \
			or (different_support and not market and (actor.native_type not in Sim.PURSUIT_TRANSITION_TYPES or target.id != player_id)):
		error = "ordinary pursuit requires unmounted same-support operands; linked/support-transition families are not admitted"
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
		if not different_support and low <= distance and distance <= high:
			movement.substate254 = 2
		else:
			movement.substate254 = 1
			movement.mode = (2 if ambient.draw() % 11 >= 4 else 1)
		return false
	if distance > 2000:
		movement.state252 = 0
		movement.substate254 = 0
		return false
	if different_support:
		var door := pursuit.endpoint if not market and pursuit.moving() and pursuit.stop_mode == 0 and pursuit.radius == 0 \
				and not pursuit.inverted and pursuit.support == actor.support_ref \
				and pursuit.layer == actor.support_layer else _pursuit_door(actor, target)
		if door == PathWindow.NO_GOAL or movement.world_position == door:
			if market:
				cancel_attack(actor.id)
				return false
			error = "ordinary pursuit has no admitted support transition (%d type%d %s layer%d/%d to %d %s layer%d/%d via %s)" % [
				actor.id, actor.native_type, Movement.native_cell(movement.world_position), actor.support_layer, actor.support_ref,
				target.id, Movement.native_cell(pursuit.target_xy), target.support_layer, target.support_ref, door]
			return false
		if not pursuit.moving() or pursuit.endpoint != door:
			pursuit.approach(actor, target, radius, false)
			pursuit.endpoint = door
			pursuit.support = actor.support_ref
			pursuit.layer = actor.support_layer
			pursuit.stop_mode = 0
			pursuit.radius = 0
		movement.substate254 = 2
		return false
	if pursuit.moving() and pursuit.stop_mode == 0 and pursuit.radius == 0 \
			and pursuit.endpoint != pursuit.target_xy and not pursuit.inverted \
			and (actor.native_type in Sim.PURSUIT_TRANSITION_TYPES or NativePursuit.is_porto_market_support(actor.native_type, actor.support_ref) \
				or NativePursuit.is_porto_market_support(actor.native_type, pursuit.support)):
		pursuit.clear()
		movement.substate254 = 1
		actor.native_runtime["secondary"] = 0
		actor.native_runtime["state336"] = 0
		actor.native_runtime["state338"] = 0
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
			# 81D83E8 refreshes 344/348 and stop mode, not radius374 or
			# the one-shot occupancy exemption601 consumed by route admission.
			pursuit.endpoint = pursuit.target_xy
			pursuit.layer = target.support_layer
			pursuit.stop_mode = 15
			pursuit.inverted = false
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
	var door := _dispatch_porto_pursuit_door(actor)
	if door.has("error"):
		error = door["error"]
	elif int(door["reference"]) == 0:
		# 81D83E8 clears only primary252/254 on a zero result.
		movement.state252 = 0
		movement.substate254 = 0
	return false


func _initial_pursuit_door(actor: ActorState) -> Dictionary:
	var pursuit := actor.native_pursuit
	if actor.native_movement.state252 != 4 or pursuit.attempt != 0 or pursuit.retreat_attempt != 0 \
			or actor.native_target_id != player_id or not _native_alive(registry.get_actor(player_id)) \
			or (int(actor.native_runtime["flags500"]) & 4) != 0:
		return {"error": "81C7BCE initial pursuit retry or relationship successor is not admitted"}
	return _dispatch_porto_pursuit_door(actor)


func _dispatch_porto_pursuit_door(actor: ActorState) -> Dictionary:
	var chosen := _porto_pursuit_door(actor)
	if chosen.has("error") or chosen["reference"] == 0: return chosen
	var runtime := actor.native_runtime
	if actor.native_movement.state252 != 4 or runtime.has("door_target260") \
			or ((int(runtime["flags512"]) & 0x10) != 0 and (int(runtime["flags500"]) & 0x2000) == 0):
		return {"error": "event7 door retarget has no admitted ordinary primary4 owner"}
	# 8171ABF writes the noncreature reference to +260, not a registry ID.
	actor.native_target_id = 0
	runtime["door_target260"] = chosen["reference"]
	return chosen


func _consume_porto_door_target(actor: ActorState) -> void:
	var ref := int(actor.native_runtime["door_target260"])
	var xy := actor.native_pursuit.target_xy
	if sim.interior != null and sim.interior.triggers != null:
		var store := sim.interior.triggers
		for door: Array in QuestCast.PORTO_DOORS.values():
			var trigger := store.script_trigger_at(door[4], 0)
			if store.has_trigger(trigger) and int(store.record(trigger)["ref"]) == ref:
				xy = door[3]
				break
	# 81D83E8 resolves cObject XY, then the creature cast fails. It stops
	# this ordinary non-player pursuit without opening or attacking the door.
	cancel_attack(actor.id)
	actor.native_runtime["flags512"] = int(actor.native_runtime["flags512"]) & ~0x10
	actor.native_movement.stop()
	actor.native_pursuit.target_xy = xy


func _porto_pursuit_door(actor: ActorState) -> Dictionary:
	# Scope each result to the mounted census and reached actor family.
	var sector := Movement.native_cell(actor.native_movement.world_position) / Sacred.SECT
	var offset := (sector - _sector_current).abs()
	var actor_class := int(actor.native_runtime.get("class", -1))
	var garrison := sector in [Vector2i(53, 39), Vector2i(53, 40)] \
		and actor_class == 14 and actor.native_type in [260, 671]
	var porto_trader := sector == Vector2i(49, 43) and actor_class == 14 and actor.native_type == 669
	var doorless := (sector == Vector2i(51, 43) and actor_class == 14 and actor.native_type == 691) \
		or (sector == Vector2i(53, 41) and ((actor_class == 8 and actor.native_type == 76) \
			or (actor_class == 14 and actor.native_type == 671)))
	if not actor.native_movement.positioned or not (garrison or porto_trader or doorless) or maxi(offset.x, offset.y) > 1 \
			or not campaign.is_empty() or start_class != START_CLASS or not _sector_visited.has(sector) \
			or _content_identity.get("sha256") != "623e3d9a44eaf823f4af0f6d1ab3989921d60acb9ee4b984d9c4bde45845de3e" \
			or sim.interior == null or sim.interior.triggers == null:
		return {"error": "81C7BCE lacks an admitted door index: actor%d type%d class%d sector%s" % [
			actor.id, actor.native_type, actor_class, sector]}
	# Mounted 51043/53041 Init/Enter and the CreateObj census rule out kind10.
	if doorless:
		return {"ok": true, "reference": 0}
	var store := sim.interior.triggers
	var rows: Array[Dictionary] = []
	for door: Array in QuestCast.PORTO_DOORS.values():
		var cell: Vector2i = door[2]
		if cell / Sacred.SECT != sector: continue
		var trigger := store.script_trigger_at(door[4], 0)
		if not store.has_trigger(trigger):
			return {"error": "81C7BCE Porto door lacks its authored trigger patch"}
		var ref := int(store.record(trigger)["ref"])
		if ref <= 16:
			return {"error": "81C7BCE Porto door requires actual Enter birth on this sector; restore does not replay it"}
		rows.append({"type": door[0], "itembin52": trigger, "source_reference": ref,
			"layer": 0, "position": door[3]})
	return NativeObjectPopulation.select_door_rows(actor, rows, _native_items, store)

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
		_hud_resources = Sacred.Resources.for_install(install)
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
			if art_id != 1071 and actor.native_runtime.has("attack_art_approach"): cancel_attack(player_id)
			actor.native_runtime["selected_art"] = art_id
			return ""
	return "The hero has not learned that art."

## Portrait mini control:81EB176 summarizes worn item bonuses, not timers.
func hero_effect_lines() -> String:
	var actor := registry.get_actor(player_id)
	if actor == null or actor.native_runtime.is_empty(): return ""
	if _hud_resources == null:
		_hud_resources = Sacred.Resources.for_install(install)
	var equipment := _native_equipment(actor)
	if equipment.has("error"): return ""
	return preload("res://world/bonus_summary.gd").collect(equipment["equipped"],actor,_hud_resources,_art_data)

func hud_state() -> Dictionary:
	var actor := registry.get_actor(player_id)
	if actor == null: return {}
	var potions: Array[Dictionary] = []
	for name: String in HUD_POTION_NAMES: potions.append({"name": name, "count": 0})
	var weapon: ItemInstances.Instance
	var shield := 0
	for item: ItemInstances.Instance in items.all_instances():
		if item.owner_id != player_id: continue
		if item.location == ItemInstances.Location.EQUIPPED and item.slot in [12, 13] \
				and _native_items.category_of(item.definition_id) == 5:
			if weapon == null or item.slot == 12: weapon = item
		if item.location == ItemInstances.Location.EQUIPPED and item.slot == 12 \
				and _native_items.category_of(item.definition_id) == 13:
			shield = item.definition_id
		if item.location != ItemInstances.Location.INVENTORY: continue
		for index in HUD_POTIONS.size():
			if HUD_POTIONS[index].has(item.definition_id):
				potions[index]["count"] = int(potions[index]["count"]) + 1
				break
	var weapon_damage := Vector4i.ZERO
	if weapon != null and weapon.native_inline.size() == 130:
		var data := weapon.native_inline
		for channel in 4:
			weapon_damage[channel] = data.decode_s16(28 + channel * 2) + data.decode_s16(36 + channel * 2)
	var arts := learned_arts()
	var selected := int(actor.native_runtime.get("selected_art", int(arts[0]["id"]) if not arts.is_empty() else 0))
	var chosen := {}
	for art: Dictionary in arts:
		if int(art["id"]) == selected: chosen = art
	return {"hp": actor.hp, "hp_max": actor.hp_max, "level": hero_level, "xp": hero_xp,
		"next_xp": Progression.xp_threshold(hero_level), "gold": hero_gold, "potions": potions,
		"arts": arts, "art": chosen, "selected_art": selected,
		"weapon": weapon.definition_id if weapon != null else 0, "weapon_damage": weapon_damage,
		"shield": shield,
		"learn_points": int(actor.native_runtime.learn_points),
		"free_attributes": int(actor.native_runtime["free_attribute_points"])}

func character_text() -> String:
	var actor := registry.get_actor(player_id)
	var profile := actor.native_profile
	var text := "Level %d   Health %d / %d\nXP %d / %d   Gold %d\n\n" % [
		hero_level, actor.hp, actor.hp_max, hero_xp, Progression.xp_threshold(hero_level), hero_gold]
	for i in 6: text += "%s: %d\n" % [ATTRIBUTE_NAMES[i], profile["attributes"][i]]
	text += "\nAttack: %.1f   Defence: %.1f\n" % [profile["attack_rating"], profile["defence_rating"]]
	for channel in 4:
		text += "%s: damage %.1f – %.1f   armour %.1f   resistance %d%%\n" % [
			["Physical", "Fire", "Magic", "Poison"][channel],
			profile["damage_lower"][channel], profile["damage_upper"][channel],
			profile["armour"][channel], profile["resistance"][channel]]
	text += "\nAvailable attribute points: %d\nUnspent skill points: %d\n" % [actor.native_runtime["free_attribute_points"], hero_skill_points]
	for skill: Dictionary in profile["skills"]:
		if skill["total"] != skill["level"]:
			text += "%s: effective rank %d\n" % [skill_name(skill["id"]), skill["total"]]
	return text

func journal_entries() -> Array[Dictionary]:
	if _hud_resources == null: _hud_resources = Sacred.Resources.for_install(install)
	var grouped := {}
	var entries: Array[Dictionary] = []
	for line: Dictionary in quest_log.lines:
		var value := str(line["text"])
		if value.is_empty(): value = _hud_resources.resolve(str(line["key"]))
		var id := int(line["quest"])
		if not grouped.has(id):
			var entry := {"id": id, "title": "Quest %d" % id, "pages": [], "done": quest_log.is_done(id)}
			if quest_log.is_failed(id): entry["failed"] = true
			grouped[id] = entry
			entries.append(entry)
		value = Sacred.Resources.presentation_text(value)
		if int(line["kind"]) == 0: grouped[id]["title"] = value
		elif not value.is_empty(): grouped[id]["pages"].append(value)
	var hero := registry.get_actor(player_id)
	if hero != null and hero.native_runtime.has("main_quest_items"):
		var names := PackedStringArray()
		var quest_items: Dictionary = hero.native_runtime["main_quest_items"]
		for definition: int in quest_items:
			var name := Sacred.Resources.presentation_text(_hud_resources.by_id(quest_items[definition]))
			names.append(name if not name.is_empty() else definition_label(definition))
		var title := Sacred.Resources.presentation_text(_hud_resources.by_id(9033))
		entries.append({"id": -2, "title": title, "pages": ["\n".join(names)], "done": false})
	if hero != null:
		for definition in hero.native_runtime.get("read_books", []):
			var ref := _native_items.book_reference(int(definition))
			if ref == 0: continue
			entries.append({"id": -int(definition), "title": _pickup_resource(ref),
				"pages": [_pickup_resource(ref + 1)], "done": false})
	return entries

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
	return drink_item(selected.instance_id)

func _inventory_rune_id(definition: int) -> int:
	return _native_items.native_rune_descriptor(definition) if _native_items.category_of(definition) == 28 else 0


func use_inventory_item(id: int) -> String:
	var actor := registry.get_actor(player_id)
	var item := items.instance(id)
	if not game_active or not _native_alive(actor): return "Using items requires a living active hero."
	if item == null or item.location != ItemInstances.Location.INVENTORY or item.owner_id != player_id:
		return "That item is not in your backpack."
	if potion_slot(item.definition_id) >= 0: return drink_item(id)
	var book := _native_items.book_reference(item.definition_id)
	if book != 0:
		if _pickup_resource(book).is_empty() or _pickup_resource(book + 1).is_empty():
			return "This book's text is missing from the installed resources."
		var read: Array = actor.native_runtime.get_or_add("read_books", [])
		if not read.has(item.definition_id): read.append(item.definition_id)
		if (item.source_flags & 0x08000000) != 0: items.despawn(id)
		return ""
	var art_id := _inventory_rune_id(item.definition_id)
	if art_id <= 0 or not _art_data.can_learn(art_id, actor.native_type):
		return "This hero cannot learn that art."
	var problem := _item_admission(actor, item)
	if not problem.is_empty(): return problem
	var equipment := _native_equipment(actor)
	if equipment.has("error"): return str(equipment["error"])
	var inputs := _profile_inputs(actor, equipment)
	var arts: Array = inputs["combat_arts"]
	var upgraded: Dictionary = {}
	var partner := _rune_partner(art_id, actor.native_type, arts)
	for target in [art_id, partner]:
		if target == 0: continue
		var rank := {}
		for art: Dictionary in arts:
			if art.id == target:
				rank = art
				break
		if rank.is_empty():
			rank = {"id": target, "level": 0, "temp": 0, "total": 0.0, "remaining": 0.0}
			arts.append(rank)
		if rank.level == 255:
			if target == art_id: return "This combat art is already at maximum rank."
			continue
		upgraded[target] = Vector2(rank.total, rank.remaining)
		rank.level += 1
	var profile := ActorStats.native_profile(_native_creatures, actor.native_type, hero_level,
		_native_balance, ambient.difficulty, equipment["equipped"], inputs)
	if profile.has("error"): return str(profile["error"])
	for art: Dictionary in profile["combat_arts"]:
		if not upgraded.has(art.id): continue
		var old: Vector2 = upgraded[art.id]
		art.remaining = minf(art.total, old.y + maxf(0.0, art.total - old.x))
	items.despawn(id)
	actor.native_runtime["combat_arts"] = profile["combat_arts"]
	actor.native_profile["combat_arts"] = profile["combat_arts"]
	return ""


func _rune_partner(id: int, hero_type: int, arts: Array) -> int:
	# 8217FB6/8219FCE share ranks with the matching transformation art.
	const FORM_PAIRS := [[1022, 1023], [1024, 1025], [1026, 1027], [1028, 1029],
		[1073, 1038], [1074, 1039], [1075, 1040], [1076, 1041]]
	const DEMON_PAIRS := [[1094, 1091], [1097, 1092], [1099, 1101], [1098, 1102], [1100, 1103]]
	if hero_type in [6, 7, 9]:
		for pair: Array in DEMON_PAIRS if hero_type == 9 else FORM_PAIRS:
			if id == pair[0]: return pair[1]
			if id == pair[1]: return pair[0]
	var existing := int(preload("res://world/art_profile.gd").PAIRED.get(id, 0))
	for row: Dictionary in arts:
		if row.id == existing: return existing
	return 0


func drink_item(id: int) -> String:
	var actor := registry.get_actor(player_id)
	var selected := items.instance(id)
	if not game_active or not _native_alive(actor): return "Potions require a living active hero."
	if selected == null or selected.location != ItemInstances.Location.INVENTORY or selected.owner_id != player_id:
		return "That bottle is not in your backpack."
	var index := potion_slot(selected.definition_id)
	if index < 0: return "That item is not a potion."
	var size := clampi(HUD_POTIONS[index].find(selected.definition_id), 0, 2)
	if index == 0:
		size = 0 if selected.definition_id in [5171, 5056] else (1 if selected.definition_id in [5145, 5057] else 2)
		if actor.hp >= actor.hp_max: return "Health is already full."
		var problem := _heal(actor, size)
		if not problem.is_empty(): return problem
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


func _heal(actor: ActorState, size: int) -> String:
	var divisor := _native_balance.i32(4608 + ambient.difficulty * 4)
	if divisor <= 0: return "The owned healing divisor is invalid."
	var strength := mini(100, _native_balance.i32(4596 + size * 4) / divisor)
	actor.hp = mini(actor.hp_max, actor.hp + strength * actor.hp_max / 100)
	player_hp = actor.hp
	return ""

func _tick_hero_recovery(elapsed: float) -> void:
	var actor := registry.get_actor(player_id)
	if not _native_alive(actor) or not game_active: return
	var dt := minf(elapsed, 0.3)
	_tick_hero_life(actor, dt)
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


func _tick_hero_life(actor: ActorState, elapsed: float) -> void:
	# 81F118A advances live life with a Q12 accumulator, then retains only
	# the low ten bits after a gain. The eased HP cache is a separate lane.
	if actor.hp >= actor.hp_max:
		actor.native_runtime.erase("life_recovery_fraction")
		return
	var tuning := 2296 # RegNoEnemy
	if (int(actor.native_runtime["flags512"]) & 0x8000) != 0:
		tuning = 2288 # RegInFight
	else:
		for id: int in registry.ids():
			var other := registry.get_actor(id)
			if (other.native_target_id == player_id or id == actor.native_target_id) \
					and is_hostile(id) and HandMode.raw_distance(actor.native_movement.world_position,
						other.native_movement.world_position) <= 1000:
				tuning = 2292 # RegEnemyNear
				break
	var pool := 2 * int(actor.native_profile["attributes"][3])
	var constitution := _skill_total(actor, 33)
	if constitution > 0:
		var bonus := Combat.skill_rating(_native_balance.f32(404), constitution,
			_native_balance.f32(408), _native_balance.f32(412))
		pool = int(pool + pool * bonus * 0.0099999998)
	for effect: Dictionary in actor.native_runtime["effects"]:
		if int(effect["id"]) == 12:
			pool = int(pool + pool * float(effect["value20"]))
	var fraction := int(int(actor.native_runtime.get("life_recovery_fraction", 0))
		+ pool * _native_balance.i32(tuning) * elapsed)
	if fraction >= 4096:
		actor.hp = mini(actor.hp_max, actor.hp + (fraction >> 12))
		player_hp = actor.hp
		fraction &= 0x3ff
	actor.native_runtime["life_recovery_fraction"] = fraction

## Shared read-only admission for casting and cursor glow; never spends recovery.
func selected_art_target(target_id: int) -> Dictionary:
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
	var context := _native_los(actor, target)
	if context.has("error"): return {"ok": false, "error": context["error"]}
	if not context["los"] or actor.support_layer != target.support_layer or actor.support_ref != target.support_ref:
		return {"ok": false, "error": "The selected enemy is not visible on the same floor."}
	if actor.native_motion == null or target.native_motion == null:
		return {"ok": false, "error": "native art requires both actors' authored motion metadata"}
	var controller := AttackArt.admission(self, actor, selected)
	if not controller["ok"]:
		return controller
	if selected == 1071 and HandMode.raw_distance(actor.native_movement.world_position, target.native_movement.world_position) > 2000:
		return {"ok": false, "error": "The selected enemy is outside pursuit range."}
	return {"ok": true, "actor": actor, "target": target, "id": selected}

func cast_selected_art(target_id: int) -> Dictionary:
	var selection := selected_art_target(target_id)
	if not selection["ok"]:
		return selection
	var actor: ActorState = selection["actor"]
	var target: ActorState = selection["target"]
	var selected: int = selection["id"]
	if selected == 1071 and not AttackArt._within_melee_reach(actor, target):
		var approach := request_attack(target_id)
		if approach["ok"]:
			actor.native_runtime["attack_art_approach"] = true
		return approach
	var reason := _refresh_actor_profile(actor)
	if reason.is_empty(): reason = _refresh_actor_profile(target)
	if not reason.is_empty():
		return {"ok": false, "error": reason}
	_bind_sim_hooks()
	return AttackArt.begin(self, actor, target, selected)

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
	# Service markers do not depend on a quest dialogue. The ordinary
	# market and inn trader share the same admission as click-to-trade.
	for id: int in registry.ids():
		if not out.has(id) and _is_merchant(registry.get_actor(id)):
			out[id] = 33
	return out
