extends "res://checks/check.gd"
## Real source movement and Main's hardware reconciliation across a released gesture.
const Driver := preload("res://drive.gd")
var owner: Node

func _init() -> void:
	super()
	_exercise.call_deferred()

func _exercise() -> void:
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish(1)
		return
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	if not expect(session.error.is_empty(), session.error):
		finish(1)
		return
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var interior := Interior.new(world, statics, Interior.Triggers.new(install.path_join("world/triggers.pak")))
	var walk := Walkable.new(world)
	walk.interior = interior
	session.sim.interior = interior
	session.sim.walk = walk
	session.sim.path_window = PathWindow.new(walk)
	session.sim.focus_actor_id = session.player_id
	var hero := session.registry.get_actor(session.player_id)
	interior.place_focus(hero.cell, hero.native_type, 1)
	hero.support_ref = interior.support_ref()
	hero.support_layer = interior.support_layer()
	owner = load("res://main.gd").new()
	owner._session = session
	owner._registry = session.registry
	owner._sim = session.sim
	owner._player_id = session.player_id
	owner._startup_ready = true
	owner._ui_paused = false
	owner._cam = IsoCamera.new()
	owner.add_child(owner._cam)
	Driver._mouse(Vector2(512, 512), MOUSE_BUTTON_LEFT, true, MOUSE_BUTTON_MASK_LEFT)
	Input.flush_buffered_events()
	session.steer_command(Vector2.DOWN, hero.cell + Vector2.DOWN)
	owner._release_restored_hardware()
	expect(hero.heading == Vector2.DOWN, "actual held hardware retains its live direct command")
	var origin := hero.native_movement.world_position
	for tick in 10:
		session.sim.tick_once(session.registry, hero.cell, 1.0 / 60.0)
	expect(hero.native_movement.world_position != origin and hero.direct_movement,
		"owned support permits actual direct movement before releasing")
	Driver._mouse(Vector2(512, 512), MOUSE_BUTTON_LEFT, false, 0)
	Input.flush_buffered_events()
	owner._on_steer_released()
	var released := hero.native_movement.world_position
	for tick in 3:
		owner._release_restored_hardware()
		session.sim.tick_once(session.registry, hero.cell, 1.0 / 60.0)
	expect(hero.native_movement.world_position == released and hero.movement_phase == 0,
		"released steering stays physically idle after winddown")
	owner._on_move_click(Vector2i(3238, 2516))
	for tick in 360:
		owner._release_restored_hardware()
		session.sim.tick_once(session.registry, hero.cell, 1.0 / 60.0)
	expect(Movement.native_cell(hero.native_movement.world_position) == Vector2i(3238, 2516),
		"a new short-click destination survives release reconciliation and physically arrives")
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1024, 768)
	root.add_child(viewport)
	owner._cam.reparent(viewport, false)
	var endpoint := hero.native_movement.world_position + Vector2i(9, -11)
	owner._cam.look_at_cell(hero.cell)
	owner._cam.set_input_clock(2.0)
	owner._cam.move_click.connect(owner._on_move_click)
	var projected := IsoCamera.cell_to_world(Movement.world_to_cell(endpoint))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = owner._cam.unproject_position(Vector3(projected.x, projected.y, 0.0))
	click.pressed = true
	owner._cam._unhandled_input(click)
	click.pressed = false
	owner._cam._unhandled_input(click)
	for _tick in 20:
		session.sim.tick_once(session.registry, hero.cell, 1.0 / 60.0)
	expect(hero.native_movement.world_position == endpoint,
		"same-cell point click reaches the exact raw endpoint, not the old cell centre")
	owner._cam.reparent(owner, false)
	viewport.free()
	expect(session.error.is_empty(), session.error)
	_check_uncommitted_cold_mount(session, hero)
	_check_linked_movement_input(session, hero)
	_check_dismount_terrain(session, hero, interior, walk, statics)
	_check_mouse_up_point()
	owner.free()
	finish()

func _check_dismount_terrain(session: GameSession, hero: ActorState, interior: Interior,
		walk: Walkable, statics: Sacred.Statics) -> void:
	var adapter := SourceEventMetadata.new(session.registry, interior, walk, session.native_items(),
		session._native_creatures, session._native_factions, statics, session.native_source_context)
	hero.support_ref = 0
	hero.support_layer = 0
	var before := hero.native_movement.snapshot()
	expect(adapter.dismount_release(hero, Movement.cell_center(Vector2i(3230, 2546))).get("open") == true,
		"release admits the authored bridge deck despite its water material")
	expect(adapter.dismount_release(hero, Movement.cell_center(Vector2i(3229, 2548))).get("open") == false,
		"release refuses neighboring authored water")
	expect(hero.native_movement.snapshot() == before, "release planning does not move the rider")
	expect(session.prepare_dismount_release(true).has("error"),
		"even a valid release position cannot authorize a broken riding pair")
	var horse := session.registry.get_actor(session.sim.focus_actor_id)
	horse.native_runtime["linked_ref"] = hero.native_reference
	horse.native_movement.bind_native_position(Movement.cell_center(Vector2i(3230, 2546)), Vector2.RIGHT)
	horse.cell = Movement.world_to_cell(horse.native_movement.world_position)
	horse.support_ref = 0
	horse.support_layer = 0
	horse.facing = Vector2.RIGHT
	var models := session.native_models()
	var body := session.native_items().name_of(horse.native_type)
	horse.native_motion = ActorMotion.new()
	var rig := PlayerView.new(models, body)
	if not expect(rig.node != null and horse.native_motion.configure(models, models.index_of(body), 0, 1, 1.0, 1.0) == "",
			"owned horse mesh and native idle can sample a live release pose"):
		if rig.node != null: rig.node.free()
		return
	root.add_child(rig.node)
	session._source_event_adapter = adapter
	session.native_pose_anchor = func(actor: ActorState, bone: String) -> Vector3:
		return rig.native_projectile_anchor(models, actor, bone, 0.0)
	var result := session.prepare_dismount_release(true)
	expect(result.get("position") == horse.native_movement.world_position and hero.native_movement.snapshot() == before,
		"live horse start_bone qualifies the exact-position release without changing rider state: %s" % result)
	# Use independently selected ground points for the commit/refusal tests;
	# the real bone sampler above is tested separately from collision.
	var blocked := Movement.cell_center(Vector2i(3229, 2548))
	session.native_pose_anchor = func(_actor: ActorState, _bone: String) -> Vector3:
		var xy := PlayerView.NativeActorShadow.lattice_to_native(Vector2(blocked))
		return Vector3(xy.x, xy.y, 0)
	var rider_before := hero.native_snapshot()
	var horse_before := horse.native_snapshot()
	expect(not session.dismount_on_ground().is_empty() and hero.native_snapshot() == rider_before
		and horse.native_snapshot() == horse_before and session.sim.focus_actor_id == horse.id,
		"a blocked release does not clear either attachment")
	var deck := Movement.cell_center(Vector2i(3230, 2546))
	session.native_pose_anchor = func(_actor: ActorState, _bone: String) -> Vector3:
		var xy := PlayerView.NativeActorShadow.lattice_to_native(Vector2(deck))
		return Vector3(xy.x, xy.y, 0)
	var order: int = hero.native_runtime["cell_entry_order"]
	var life := hero.hp
	var problem := session.dismount_on_ground()
	expect(problem.is_empty() and not hero.is_attached_rider() and horse.native_movement.linked_ref == 0
		and session.local_move_actor() == hero and session.sim.focus_actor_id == hero.id,
		"an open release clears links and returns input to the rider: %s" % problem)
	expect(hero.hp == life and int(hero.native_runtime["cell_entry_order"]) > order
		and Movement.native_cell(hero.native_movement.world_position) == Vector2i(3230, 2546),
		"release retains life and reinserts the rider into the admitted cell")
	horse.native_runtime["origin"] = "authored"
	horse.native_runtime["creation_tags"] = [[0x90, 9]]
	var mount := session.prepare_mount_approach(horse.id)
	expect(mount.get("within_reach") == true and mount.get("movement") == 175,
		"approach at the projected anchor resolves the authored key-9 movement baseline: %s" % mount)
	# Keep the horse origin fixed: only separation from start_bone matters.
	var contact: Vector2i = mount.get("position", deck)
	for distance in [24, 25]:
		hero.native_movement.world_position = contact + Vector2i(distance, 0)
		var reach := session.prepare_mount_approach(horse.id)
		expect(reach.get("within_reach") == (distance == 24),
			"the mount anchor uses retail's inclusive 24-unit local reach")
	horse.native_runtime["flags512"] = 16
	expect(session.prepare_mount_approach(horse.id).has("error"),
		"a horse in another attachment transition cannot be mounted")
	horse.native_runtime["flags512"] = 0
	expect(session.prepare_mount_controls(horse.id).has("error"), "a horse outside anchor reach cannot stage controls")
	hero.native_movement.world_position = contact
	var movement_before := horse.native_movement.snapshot()
	var controls := session.prepare_mount_controls(horse.id)
	if expect(not controls.has("error"), "authored horse controls are available before attachment: %s" % controls):
		var movement: Movement = controls["movement"]
		var motion: ActorMotion = controls["motion"]
		expect(movement.is_horse and movement.linked_ref == hero.native_reference and movement.percentage == 175
			and movement.world_position == horse.native_movement.world_position
			and motion.model_entry == models.index_of(body),
			"prepared controls bind the owned horse body, origin and selected HorseData rate")
		var riding: ActorMotion = controls["rider_motion"]
		var expected_pose := 169 if models.native_motion_entry(hero.native_motion.model_entry, 169) >= 0 else 166
		expect(riding.active == expected_pose and hero.native_motion != riding,
			"the staged rider uses the authored riding pose without changing its live control")
	expect(horse.native_movement.snapshot() == movement_before and not hero.is_attached_rider(),
		"staging native controls does not change either live attachment")
	var attach := session.mount_on_ground(horse.id)
	expect(attach.is_empty() and session.local_move_actor() == horse and hero.is_attached_rider()
		and hero.native_runtime["linked_ref"] == horse.native_reference
		and horse.native_runtime["linked_ref"] == hero.native_reference,
		"mount commits the actual prepared controls and both active slot18 links: %s" % attach)
	if attach.is_empty():
		var mounted_origin := horse.native_movement.world_position
		var rider_entry: int = hero.native_runtime["cell_entry_order"]
		var goal := Vector2i(3232, 2546)
		session.move_command(goal)
		for tick in 120:
			session.sim.tick_once(session.registry, hero.cell, 1.0 / 60.0)
			if Movement.native_cell(horse.native_movement.world_position) == goal:
				break
		expect(Movement.native_cell(horse.native_movement.world_position) == goal
			and mounted_origin != horse.native_movement.world_position
			and hero.native_movement.world_position == horse.native_movement.world_position
			and hero.native_runtime["cell_entry_order"] == rider_entry,
			"mounted input crosses a real bridge cell without a second rider insertion")
		var mounted := SaveState.snapshot(session._as_session_dict())
		var rows := {hero.id: SaveState.actor_snapshot(hero), horse.id: SaveState.actor_snapshot(horse)}
		var live := {hero.id: hero.native_runtime.duplicate(), horse.id: horse.native_runtime.duplicate()}
		var pair := PackedInt64Array([hero.id, horse.id])
		var validation := session._validate_mounted_pair(mounted, rows, live, pair, session.items)
		expect(validation.is_empty(), "saved bridge traversal carries a valid reciprocal mounted placement: %s" % validation)
		rows[horse.id]["native_movement"]["percentage"] = 140
		expect(session._validate_mounted_pair(mounted, rows, live, pair, session.items).contains("HorseData"),
			"the default rate cannot replace an authored explicit selector")
		rows[horse.id]["native_movement"]["percentage"] = 175
		live[horse.id]["linked_ref"] = 0
		expect(session._validate_mounted_pair(mounted, rows, live, pair, session.items).contains("reciprocal"),
			"the durable ownership link does not substitute for a missing active link")
	var detach := session.dismount_on_ground()
	expect(detach.is_empty() and not hero.is_attached_rider()
		and (hero.native_flags & 2) == 0 and hero.native_runtime.get("horse_relation1384") == horse.native_reference,
		"dismount restores spatial control without clearing horse ownership: %s" % detach)
	session.native_pose_anchor = Callable()
	rig.node.free()


func _check_uncommitted_cold_mount(session: GameSession, rider: ActorState) -> void:
	var before := session.snapshot()
	var candidate: Dictionary = JSON.parse_string(JSON.stringify(before))
	for row: Dictionary in candidate["actors"]:
		if int(row["id"]) != rider.id:
			continue
		var runtime: Dictionary = ActorState.decode_source_data(row["native_source"]["runtime"])
		runtime["flags512"] = int(runtime["flags512"]) | 4
		row["native_source"]["runtime"] = var_to_bytes(runtime).hex_encode()
		break
	expect(session.restore(candidate) == "saved mounted actor requires its reciprocal placement transaction"
		and session.snapshot() == before, "cold restore rejects a lone rider flag without changing the live session")


func _check_linked_movement_input(session: GameSession, rider: ActorState) -> void:
	# Focused command fixture, not a substitute for the native mount transaction.
	var horse_id := session.registry.spawn(551, rider.cell, 100, 100)
	var horse := session.registry.get_actor(horse_id)
	horse.native_type = 551
	horse.native_reference = 3000
	horse.native_runtime = session._constructor_runtime(horse.native_reference, horse.native_type, 4, 0, 0, 8)
	var profile := ActorStats.native_profile(session._native_creatures, horse.native_type, 1,
		session._native_balance, session.ambient.difficulty, [], horse.native_runtime)
	if not expect(not profile.has("error"), "fixture horse has an owned ordinary maximum life"):
		return
	horse.hp_max = int(profile["hp_max"])
	horse.hp = horse.hp_max
	horse.native_runtime["linked_ref"] = rider.native_reference
	horse.native_movement.configure(100, 200, 175, 1.0, 1.0, 2)
	horse.native_movement.configure_steering(0, true, rider.native_reference)
	horse.native_movement.bind_position(rider.cell)
	rider.native_runtime["flags512"] = int(rider.native_runtime["flags512"]) | 4
	rider.native_runtime["linked_ref"] = horse.native_reference
	var goal := Vector2i(3239, 2516)
	session.move_command(goal)
	expect(session.sim.pending_goal_actor_id != horse_id,
		"reciprocal flags alone do not grant movement before the horse owns focus")
	session.sim.focus_actor_id = horse_id
	session.move_command(goal)
	expect(session.sim.pending_goal_actor_id == horse_id and session.sim.pending_goal == goal
		and session.player_id == rider.id, "queued movement targets the horse, not hero identity")
	session.steer_command(Vector2.RIGHT)
	expect(horse.heading == Vector2.RIGHT and rider.heading == Vector2.ZERO
		and session.sim.pending_goal_actor_id == 0, "steering cancels the route and drives only the horse")
	owner._release_restored_hardware()
	expect(horse.heading == Vector2.ZERO, "releasing hardware clears the horse's held movement")
	var rider_mode := rider.native_movement.mode
	expect(session.set_hero_rate_mode(1) == "" and horse.native_movement.mode == 1
		and rider.native_movement.mode == rider_mode, "walk modifier changes only the horse's gait")
	var rider_order: int = rider.native_runtime["cell_entry_order"]
	var previous_serial: int = session.native_source_context["cell_entry_serial"]
	horse.native_movement.world_position = Movement.cell_center(goal)
	horse.cell = Movement.world_to_cell(horse.native_movement.world_position)
	horse.support_ref = rider.support_ref
	horse.support_layer = rider.support_layer
	session._after_native_actor_step(horse_id)
	expect(rider.cell == horse.cell and rider.native_movement.world_position == horse.native_movement.world_position,
		"the committed horse position is projected onto the hero")
	expect(rider.native_runtime["occupancy_cell"] == goal and rider.native_runtime["cell_entry_order"] == rider_order
		and session.native_source_context["cell_entry_serial"] == previous_serial + 1,
		"a mounted cell crossing inserts the horse once, not both bodies")
	horse.native_runtime["linked_ref"] = 0
	session.steer_command(Vector2.LEFT)
	expect(horse.heading == Vector2.ZERO and rider.heading == Vector2.ZERO,
		"a broken back-link cannot return positional control to either actor")


func _check_mouse_up_point() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1024, 768)
	root.add_child(viewport)
	var camera := IsoCamera.new()
	viewport.add_child(camera)
	camera.look_at_cell(Vector2(3253, 2488))
	camera.set_input_clock(1.0)
	var goals: Array[Vector2i] = []
	camera.move_click.connect(func(cell: Vector2i, _raw: Vector2i) -> void: goals.append(cell))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = Vector2(512, 384)
	camera._unhandled_input(click)
	# The release can carry a newer pointer position than the last motion.
	click.pressed = false
	click.position += Vector2(96, 0)
	camera.set_input_clock(1.2)
	var released := camera.viewport_to_cell(click.position)
	camera._unhandled_input(click)
	expect(goals.size() == 2 and goals[0] != released and goals[-1] == released,
		"short mouse-up commits its actual position, not the stale press position")
	viewport.free()
