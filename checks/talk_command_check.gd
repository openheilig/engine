extends "res://checks/check.gd"
## Native exact boundaries, real Romata descriptor modes, queued approach and
## save/restore of pending identity. Parent runs once after integration.
const Talk := preload("res://world/talk_command.gd")
const Registry := preload("res://world/actor_registry.gd")
const Weapons := preload("res://formats/weapons.gd")
const Pak := preload("res://formats/pak.gd")

class GridAdmission extends Walkable:
	var blocked: Array[Vector2i] = []
	func _init() -> void:
		super(null)
	func is_open(x: int, y: int) -> bool:
		return not blocked.has(Vector2i(x, y))

func _init() -> void:
	super()
	var install := Sacred.find_install()
	assert(not install.is_empty(), "requires retail install")
	var weapons := Weapons.new(install.path_join("pak/weapon.pak"))
	var talk := Talk.new(weapons)
	var pak := Pak.new(install.path_join("pak/items.pak"))
	var definitions: Array[PackedByteArray] = []
	for i in pak.count():
		definitions.append(pak.blob(i))
	weapons.apply_to(definitions)
	expect(talk.bind_definition(1729, definitions[1729]) == "" and talk.bind_definition(1200, definitions[1200]) == "", "actual normalized equipment could not bind")
	expect(weapons.mode(weapons.row_for_type(1729)) == 1, "installed sword descriptor mode moved")
	expect(weapons.mode(weapons.row_for_type(1200)) == 0, "installed off-hand descriptor mode moved")
	# 81988EC: the shield (family13) does not survive the cWeapon3D cast, so
	# either slot order is the sword's single mode, never dual mode8.
	expect(talk.equipped_mode(1729, 1200) == {"ok": true, "mode": 1}, "native two-object mode mapping differs")
	expect(talk.equipped_mode(1729, 1729) == {"ok": true, "mode": 8}, "two surviving cWeapon3D casts still form dual mode8")
	expect(talk.equipped_mode(1200, 1729) == {"ok": true, "mode": 1}, "native shield order no longer changes the single mode")
	expect(Talk.body_radius(8, 0) == 130 and Talk.body_radius(297, 0) == 80 and Talk.body_radius(297, 1) == 110, "native body radius table differs")
	expect(Talk.raw_distance(Vector2i.ZERO, Vector2i(3, 4)) == 5, "native 3-4-5 distance differs")
	expect(Talk.raw_distance(Vector2i.ZERO, Vector2i(1, 1)) == 1 and Talk.raw_distance(Vector2i.ZERO, Vector2i(2, 2)) == 3, "native nearest-integer square root differs")
	expect(Talk.raw_distance(Vector2i.ZERO, Vector2i(32001, 0)) == 32000, "native coordinate saturation differs")
	var registry := Registry.new()
	var hero_id := registry.spawn(8, _cell(26), 100, 100)
	var target_id := registry.spawn(297, _cell(206), 100, 100)
	var hero := registry.get_actor(hero_id)
	var npc := registry.get_actor(target_id)
	_position(hero, 26)
	_position(npc, 206)
	var queued := talk.request(hero, npc, 8, 297, 0, 0, 1729, 1200)
	expect(queued["outcome"] == "approach" and not queued["move"], "input event remotely opened or started unadmitted movement")
	expect(talk.tick(registry, "idle", true)["outcome"] == "open", "exact initial distance180 should admit on simulation tick")
	_position(npc, 207)
	talk.request(hero, npc, 8, 297, 0, 0, 1729, 1200)
	var far := talk.tick(registry, "idle", true)
	expect(far["outcome"] == "approach" and far["stop_radius_raw"] == 120, "distance181 must approach with native radius120")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(talk.snapshot()))
	var restored := Talk.new(weapons)
	restored.bind_definition(1729, definitions[1729])
	restored.bind_definition(1200, definitions[1200])
	expect(restored.restore(saved, registry.ids()) == "", "pending command JSON restore failed")
	var retained_state := restored.snapshot()
	var fractional_endpoint := saved.duplicate(true)
	fractional_endpoint["endpoint"] = [207.5, 0]
	expect(restored.restore(fractional_endpoint, registry.ids()) != ""
		and restored.snapshot() == retained_state,
		"fractional retained raw endpoint refuses before mutating the pending command")
	var absent_endpoint := saved.duplicate(true)
	absent_endpoint["endpoint"] = null
	expect(restored.restore(absent_endpoint, registry.ids()) != ""
		and restored.snapshot() == retained_state,
		"saved active secondary approach cannot lose its retained endpoint")
	_position(npc, 146)
	expect(restored.tick(registry, "moving", true)["outcome"] == "approach", "exact distance120 must continue active approach")
	_position(npc, 145)
	expect(restored.tick(registry, "moving", true)["outcome"] == "open", "distance119 should complete approach")
	_position(npc, 207)
	talk.request(hero, npc, 8, 297, 0, 0, 1729, 1200)
	talk.tick(registry, "moving", true)
	_position(npc, 146)
	expect(talk.tick(registry, "idle", true)["outcome"] == "open", "case1 hands off when secondary movement is inactive, without fabricated arrived/admission clamp")
	_position(npc, 183)
	talk.request(hero, npc, 8, 297, 0, 0, 0, 0)
	expect(talk.tick(registry, "idle", true)["outcome"] == "open", "unarmed pair radius105 must admit integer distance157")
	_position(npc, 184)
	talk.request(hero, npc, 8, 297, 0, 0, 0, 0)
	expect(talk.tick(registry, "idle", true)["outcome"] == "approach", "odd-radius integer division admitted distance158")
	expect(talk.tick(registry, "moving", false)["outcome"] == "cancelled", "cleared NPC binding did not cancel")
	_position(npc, 1000)
	talk.request(hero, npc, 8, 297, 0, 0, 1729, 1200)
	var retained_endpoint := talk.tick(registry, "queued", true)
	_position(npc, 1100)
	expect(retained_endpoint.get("endpoint") == Vector2i(1000, 0)
		and talk.tick(registry, "moving", true).get("endpoint") == Vector2i(1000, 0),
		"ordinary approach retains raw endpoint rather than retargeting every poll")
	expect(talk.tick(registry, "move_failed", true)["outcome"] == "approach",
		"failed path substate2 still waits while secondary state1 awaits its terminal invocation")
	expect(talk.tick(registry, "failed", true)["outcome"] == "open",
		"failed secondary movement permits primary handoff rather than cancelling talk")
	var secondary_save: Dictionary = JSON.parse_string(JSON.stringify(talk.snapshot()))
	var secondary_restored := Talk.new(weapons)
	expect(secondary_restored.restore(secondary_save, registry.ids()) == ""
		and secondary_restored.pending(),
		"handoff retains primary identity through JSON restore rather than completing on enqueue")
	secondary_restored.dialogue_tick(true, false)
	expect(secondary_restored.tick(registry, "idle", true)["outcome"] == "wait"
		and secondary_restored.pending(), "queued secondary dialogue retains its primary owner")
	secondary_restored.dialogue_tick(false, true)
	secondary_restored.dialogue_tick(false, false)
	expect(secondary_restored.tick(registry, "idle", true)["outcome"] == "wait"
		and secondary_restored.pending(), "secondary completion advances primary2 to3 without clearing early")
	expect(secondary_restored.tick(registry, "idle", true)["outcome"] == "completed"
		and not secondary_restored.pending(), "following primary3 invocation retires completed talk")
	talk.request(hero, npc, 8, 297, 0, 0, 1729, 1200)
	talk.tick(registry, "idle", true)
	expect(talk.tick(registry, "cancelled", true)["outcome"] == "cancelled",
		"explicit supersession remains cancellation, distinct from failed path")
	talk.request(hero, npc, 8, 297, 0, 0, 1729, 1200)
	npc.hp = 0
	expect(talk.tick(registry, "moving", true)["outcome"] == "cancelled", "dead target retained pending talk")
	npc.hp = 100
	talk.request(hero, npc, 8, 297, 0, 0, 1729, 1200)
	npc.flags = 0
	expect(talk.tick(registry, "moving", true)["outcome"] == "cancelled", "nonliving target with remaining HP retained talk")
	npc.flags = 1
	talk.request(hero, npc, 8, 297, 0, 0, 1729, 1200)
	registry.despawn(target_id)
	registry.spawn(297, _cell(26), 100, 100)
	expect(talk.tick(registry, "idle", true)["outcome"] == "cancelled", "retired target aliased a newer actor")
	var before := restored.snapshot()
	var bad := saved.duplicate(true)
	bad["target_id"] = 1.5
	expect(not restored.restore(bad, registry.ids()).is_empty() and restored.snapshot() == before, "fractional pending ID mutated state")
	expect(not restored.validate_snapshot(saved, registry.ids()).is_empty(), "missing pending actor accepted in save")
	print("talk_command_check OK native modes/radii/boundaries, queued approach and persistent target")
	_check_raw_coordinate_rounding(talk, registry, hero)
	_check_raw_final_target_traversal()
	_check_straight_approach()
	finish()

func _cell(raw_x: int) -> Vector2:
	# Authored directly in native raw space, independently of Talk conversion.
	# The port's continuous actor position already contains its cell centre.
	# Quarter-unit interior avoids float32 straddling an integer raw boundary.
	return Vector2((float(raw_x) + 0.25) / 53.66563, 0.0)

func _position(actor: ActorState, raw_x: int) -> void:
	actor.native_movement.bind_native_position(Vector2i(raw_x, 0))
	actor.cell = Movement.world_to_cell(actor.native_movement.world_position)

func _check_raw_coordinate_rounding(talk: RefCounted, registry: ActorRegistry, hero: ActorState) -> void:
	# At this magnitude float32 cell adapters lose an integer raw unit. Native
	# reads stored XY; substituting int(cell*53.66563) changes radius admission.
	var id := registry.spawn(679, Vector2.ZERO, 100, 100)
	var npc := registry.get_actor(id)
	_position(hero, 173697)
	_position(npc, 173870)
	talk.request(hero, npc, 1, 679, 0, 0, 0, 0)
	expect(talk.tick(registry, "idle", true)["outcome"] == "approach",
		"raw-coordinate rounding cannot admit stored distance173 at radius115 admission172")
	registry.despawn(id)

func _check_raw_final_target_traversal() -> void:
	var sim := Sim.new()
	var registry := Registry.new()
	var id := registry.spawn(1, Vector2(0.5, 0.5), 100, 100)
	var hero := registry.get_actor(id)
	hero.native_movement.configure(1000, 1000, 100, 1.0, 1.0, 1)
	hero.native_movement.configure_steering(0, false, 0)
	hero.native_movement.bind_native_position(Vector2i(26, 26))
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	sim.walk = GridAdmission.new()
	sim.path_window = PathWindow.new(sim.walk)
	sim.focus_actor_id = id
	var terminal: Array[String] = []
	if sim.get("destination_command") is Callable:
		sim.set("destination_command", func(_id: int) -> Dictionary:
			return {"endpoint": Vector2i(117, 37), "layer": 0, "radius": 0,
				"live_endpoint": Vector2i(117, 37)})
		sim.set("destination_result", func(_id: int, state: String) -> void:
			terminal.append(state))
	sim.pending_goal_actor_id = id
	sim.pending_goal = Vector2i(2, 0)
	sim.tick_once(registry, hero.cell, 0.25)
	expect(hero.native_movement.world_position == Vector2i(117, 37)
		and not terminal.is_empty() and terminal.back() == "move_completed" and not sim.path_window.has_goal(),
		"raw-final-target traversal consumes authored intermediate centres then exact requested integer XY")
	var refused_walk := GridAdmission.new()
	refused_walk.blocked = [Vector2i(2, 0)]
	sim.walk = refused_walk
	sim.path_window = PathWindow.new(refused_walk)
	hero.native_movement.bind_native_position(Vector2i(26, 26))
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	terminal.clear()
	var lifecycle := {"state": ""}
	if sim.get("destination_command") is Callable:
		sim.set("destination_command", func(_id: int) -> Dictionary:
			return {"endpoint": Vector2i(117, 37), "layer": 0, "radius": 0,
				"live_endpoint": Vector2i(117, 37),
				"terminal_pending": lifecycle["state"] if lifecycle["state"] == "move_failed" else ""})
		sim.set("destination_result", func(_id: int, state: String) -> void:
			lifecycle["state"] = state
			terminal.append(state))
	sim.pending_goal_actor_id = id
	sim.pending_goal = Vector2i(2, 0)
	sim.tick_once(registry, hero.cell, 0.25)
	expect(hero.native_movement.world_position == Vector2i(26, 26)
		and lifecycle["state"] == "move_failed",
		"ordinary failed path retains secondary state1/substate2, never fabricated arrival or cancellation")
	sim.tick_once(registry, hero.cell, 0.25)
	expect(lifecycle["state"] == "failed" and hero.native_movement.world_position == Vector2i(26, 26),
		"following secondary invocation retires failed movement without cancelling its primary owner")

func _check_straight_approach() -> void:
	# Native path preparation admits a clear cell ray before obstacle routing.
	# Translation still consumes the requested raw endpoint and Q16/Q10 budget.
	for corner_blocked in [false, true]:
		var sim := Sim.new()
		var registry := Registry.new()
		var id := registry.spawn(1, Vector2(0.5, 0.5), 100, 100)
		var hero := registry.get_actor(id)
		hero.native_movement.configure(296, 296, 100, 1.0, 1.0, 1)
		hero.native_movement.configure_steering(0, false, 0)
		hero.native_movement.bind_native_position(Vector2i(26, 26))
		hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
		var admission := GridAdmission.new()
		if corner_blocked:
			admission.blocked = [Vector2i(1, 1)]
		sim.walk = admission
		sim.path_window = PathWindow.new(admission)
		sim.focus_actor_id = id
		sim.destination_command = func(_actor_id: int) -> Dictionary:
			return {"endpoint": Vector2i(117, 413), "layer": 0, "radius": 115,
				"live_endpoint": Vector2i(117, 413)}
		sim.pending_goal_actor_id = id
		sim.pending_goal = Vector2i(2, 7)
		sim.tick_once(registry, hero.cell, 0.25)
		var position := hero.native_movement.world_position
		if corner_blocked:
			expect(position != Vector2i(42, 97) and position != Vector2i(26, 26),
				"blocked adjacent corner retains moving obstacle route instead of cutting the straight ray")
		else:
			expect(position == Vector2i(42, 97),
				"clear approach follows raw diagonal with the native integer displacement budget")
