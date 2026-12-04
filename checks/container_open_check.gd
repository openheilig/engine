extends "res://checks/check.gd"
## Authored containers: the installed Seraphim start chest (two FillChest item
## records), a value-budget chest and a book stand open once through the
## session, drop real ground instances the hero can pick up, and stay empty
## across a snapshot round trip.
const Dialogue := preload("res://world/dialogue.gd")
const Fixture := preload("res://checks/native_item_fixture.gd")

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish(1)
		return
	var s := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	if not expect(Fixture.bind(s).is_empty(), "real world/source owners bind"):
		finish(1)
		return
	var dir := install.path_join("bin/type_npc_seraphim")
	var runtime := Dialogue.new(dir, s.quest_log, Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	s.dialogue_runtime = runtime
	var start := Sacred.Startcode.new(dir)
	s._source_bootstrap = start
	var bound := s._bind_source_adapters(true)
	if not expect(bound == "", "session source adapters bind: " + bound):
		finish(1)
		return
	var records := {}
	for object: Dictionary in start.objects:
		records[str(object["trigger"])] = object
	for trigger in ["chest_sera2", "chestR1_31", "buecher_01"]:
		if not expect(records.has(trigger), "installed startcode declares %s" % trigger):
			finish(1)
			return
	var chest_cell: Vector2i = records["chestR1_09"]["cell"]
	var walk := s.sim.walk
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(chest_cell - Vector2i.ONE, Vector2i(3, 3))
	grid.update()
	walk.fill_navigation_grid(grid)
	expect(not walk.is_open(chest_cell.x, chest_cell.y) and grid.is_point_solid(chest_cell),
		"Bellevue chest blocks steering and pathfinding at its authored cell")
	var beside := chest_cell + Vector2i.LEFT
	expect(walk.is_open(beside.x, beside.y) and not grid.is_point_solid(beside),
		"the walkable neighbour remains available for interaction")

	var launches := {}
	if not expect(s.has_signal("ground_item_emitted"), "ground items announce their actual launch origin"):
		finish(1)
		return
	s.connect("ground_item_emitted", func(id: int, origin: Vector2): launches[id] = origin)
	var notices: Array[String] = []
	s.item_picked_up.connect(func(text: String, _raw: Vector2i, _layer: int, _tint: Color, _gold: bool):
		notices.append(text))
	var ground_before := _ground(s).size()
	# Replay the retained chapel name outcome without forcing live-game rolls.
	s.ambient.rng_state = 12
	var opened := s.open_container(records["chest_sera2"])
	expect(opened == "", "start chest opens: " + opened)
	var dropped := _ground(s)
	var definitions := []
	for item: ItemInstances.Instance in dropped:
		definitions.append(item.definition_id)
		expect(launches.get(item.instance_id) == Vector2(records["chest_sera2"]["cell"]) + Vector2(0.5, 0.5),
			"launch starts at the opened chest, not at the hero")
		if item.definition_id == 2149:
			expect(s.item_label(item) == "Broken Wings of Battle" and item.native_inline.decode_u32(0) == 4006,
				"authored wings keep their world type but use the realized retail equipment name")
			var armour := Sacred.Armour.new(install, s.native_items())
			var appearance := armour.worn_record(item.definition_id, item.native_inline, 1)
			expect(appearance > 0 and s.native_models().index_of(s.native_items().name_of(appearance)) >= 0,
				"realized chapel wings keep a wearable model even when their stat descriptor is inherited")
			var owner := item.owner_id
			item.owner_id = s.player_id
			item.location = ItemInstances.Location.INVENTORY
			var rows := s.inventory_rows().filter(func(row): return row.instance_id == item.instance_id)
			expect(rows.size() == 1 and rows[0].name == "Broken Wings of Battle",
				"inventory shows the same generated name as pickup")
			item.location = ItemInstances.Location.GROUND
			item.owner_id = owner
	definitions.sort()
	expect(definitions == [2149, 5394], "start chest yields exactly its two FillChest items, got %s" % str(definitions))
	expect(dropped.size() == ground_before + 2, "no extra start-chest output")

	var count := s.items.count()
	expect(s.open_container(records["chest_sera2"]) == "" and s.items.count() == count,
		"an opened chest never refills")
	expect(s.request_open_container(records["chest_sera2"]) != "", "reopening is refused with a notice")

	var picked: ItemInstances.Instance = dropped[0]
	var ground: Dictionary = picked.native_state["ground"]
	var launch: Vector3i = ground["position"]
	var next := s.snapshot()
	expect(not next.is_empty(), "a launched drop can be saved before its first physics step")
	# The native player-open fling arcs toward the opener, not away from the chest.
	for step in 4:
		s.sim.tick_once(s.registry, s.player_cell, 0.1)
		s.after_tick()
	var airborne: Vector3i = picked.native_state["ground"]["position"]
	expect(airborne.z > launch.z and Vector2i(airborne.x, airborne.y) != Vector2i(launch.x, launch.y),
		"the physical flight moves the same world item, not just its artwork")
	var midair := s.snapshot()
	var restore_flight := s.restore(JSON.parse_string(JSON.stringify(midair)))
	var resumed := s.snapshot()
	expect(restore_flight.is_empty() and resumed["items"] == midair["items"], "save/load preserves in-flight item rows: " + restore_flight)
	var picked_id := picked.instance_id
	for tick in 160:
		s.sim.tick_once(s.registry, s.player_cell, 0.016)
		s.after_tick()
		if not s.items.instance(picked_id).native_state["ground"]["placement"].get("flight", {}).get("airborne", true): break
	picked = s.items.instance(picked_id)
	ground = picked.native_state["ground"]
	var landed: Vector3i = ground["position"]
	expect(not ground["placement"].get("flight", {}).get("airborne", true),
		"loot comes to rest on terrain instead of the launch timer expiring")
	var collector := s.registry.get_actor(s.player_id)
	var collector_raw := Vector2i(landed.x, landed.y)
	s.sim.walk.interior = s.sim.interior
	for offset: Vector2i in [Vector2i.ZERO, Vector2i.RIGHT, Vector2i.LEFT, Vector2i.UP, Vector2i.DOWN]:
		var cell := picked.cell + offset
		if s.sim.walk.is_open_at_support(cell.x, cell.y, int(ground["support"]), int(ground["layer"])):
			collector_raw = Movement.cell_center(cell)
			break
	collector.native_movement.bind_native_position(collector_raw)
	collector.cell = Movement.world_to_cell(collector.native_movement.world_position)
	collector.support_ref = int(ground["support"])
	collector.support_layer = int(ground["layer"])
	s.sim.interior.bind_focus_support(collector.support_ref, collector.support_layer)
	s._stamp_native_cell(collector)
	expect(s.request_pickup(picked_id).is_empty(), "the settled item is targetable at its landing point")
	s._complete_ground_pickup()
	if not expect(s.pickup_motion != null and s.items.instance(picked_id).location == ItemInstances.Location.GROUND,
			"an admitted pickup starts motion 172 without taking the item immediately: %s %s" % [
				s._pickup_ready(collector, picked), s.error]):
		finish()
		return
	var motion := s.pickup_motion
	expect(motion.active != 172 and motion.queued == 172,
		"the previous pose remains active while the reach blends in")
	var rate := float(collector.native_movement.percentage) * 0.01 * pow(motion.multiplier, 2.0)
	var descriptor := float(motion.descriptor(172)["descriptor_rate"])
	if descriptor < 0.8 or descriptor >= 5.0: descriptor = 1.0
	expect(is_equal_approx(motion.queued_rate, 1.8 * rate * descriptor * motion.game_speed)
		and is_equal_approx(motion.blend_duration, minf(0.2, 0.25 / (1.8 * rate))),
		"reach uses the native 1.8× rate and quarter-second scaled blend")
	var blending := s.snapshot()
	var restore_pickup := s.restore(JSON.parse_string(JSON.stringify(blending)))
	if not expect(restore_pickup.is_empty(), "reload during the blend preserves the pickup control: " + restore_pickup):
		finish()
		return
	motion = s.pickup_motion
	motion.advance(motion.blend_left)
	var window := motion.control_window(true)
	var half := float(window["start"]) + float(window["duration"]) * 0.5
	motion.advance(maxf(0.0, half - motion.elapsed - 0.00001))
	s._complete_ground_pickup()
	expect(s.items.instance(picked_id).location == ItemInstances.Location.GROUND,
		"motion 172 does not transfer before its halfway point")
	motion.advance(half - motion.elapsed)
	s._complete_ground_pickup()
	expect(s.items.instance(picked_id).location == ItemInstances.Location.GROUND,
		"motion 172 does not transfer at exactly half duration")
	expect(notices.is_empty(), "the name does not appear before acquisition")
	collector = s.registry.get_actor(s.player_id)
	for tick in 160:
		s.sim.tick_once(s.registry, collector.cell)
		s.after_tick()
		if s.pending_pickup_id == 0: break
	expect(s.items.instance(picked_id).location != ItemInstances.Location.GROUND,
		"pickup transfers the same instance after landing")
	expect(notices == ["Irritation"], "acquiring the rune emits its retail name once after the transfer")
	var before_rank := 0
	for art: Dictionary in collector.native_runtime["combat_arts"]:
		if art.id == 18: before_rank = art.level
	var inventory := Sacred.InventoryPanel.new()
	root.add_child(inventory)
	inventory.refresh(s.inventory_rows(), s.player_id)
	var use_errors: Array[String] = []
	inventory.use_requested.connect(func(id: int) -> void: use_errors.append(s.use_inventory_item(id)))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	click.position = inventory._cells.position + Vector2(inventory._placed[picked_id].position * 32) + Vector2(16, 16)
	inventory._backpack_input(click)
	expect(use_errors == [""] and s.items.instance(picked_id) == null,
		"right-click consumes exactly the acquired Irritation rune: %s" % [use_errors])
	expect(collector.native_runtime["combat_arts"].any(func(art: Dictionary) -> bool:
		return art.id == 18 and art.level == before_rank + 1), "the used rune increases Irritation by one rank")
	inventory.free()

	var gold := s.hero_gold
	var revision := s.items.revision
	var coins := s.native_currency.size()
	expect(s.open_container(records["chestR1_31"]) == "", "value chest opens: " + s.error)
	expect(s.hero_gold == gold, "opening does not acquire gold")
	expect(s.items.revision != revision or s.native_currency.size() > coins, "value chest produces ground loot")
	var book := s.open_container(records["buecher_01"])
	expect(book == "", "book stand opens: " + book)

	var snap := s.snapshot()
	expect(snap.get("opened_containers", []).has("chest_sera2"), "snapshot records opened containers")
	s.opened_containers.clear()
	launches.clear()
	var problem := s.restore(snap)
	expect(problem == "", "snapshot restores: " + problem)
	expect(launches.is_empty(), "restore does not launch existing loot again")
	expect(s.opened_containers.has("chest_sera2") and s.opened_containers.has("chestR1_31"),
		"opened containers persist through the session snapshot")
	var wells: Variant = start.get("wells")
	var center := Vector2i(3252, 2524)
	if expect(wells is Array, "authored well triggers are exposed by the selected bootstrap"):
		var available: Array = wells.filter(func(row: Dictionary) -> bool: return row["cell"] == center)
		if expect(available.size() == 1, "the Seraphim village well has one authored trigger"):
			var hero := s.registry.get_actor(s.player_id)
			var before := s.items.snapshot()
			hero.hp = 1
			hero.native_runtime["hp_cache"] = 1
			s.ambient.rng_state = 1
			var reason := s.request_open_container(available[0])
			s._complete_container_open()
			expect(reason.is_empty() and hero.hp == 1, "the well cannot heal before arrival")
			var approach := Vector2i.ZERO
			s.sim.walk.interior = s.sim.interior
			for offset: Vector2i in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.UP, Vector2i.DOWN]:
				var cell := center + offset
				if s.sim.walk.is_open_at_support(cell.x, cell.y, 0, 0):
					approach = cell
					break
			expect(approach != Vector2i.ZERO, "the well has a real walkable neighbour")
			hero.native_movement.rebind_position(Vector2(approach) + Vector2(0.5, 0.5))
			hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
			hero.support_layer = 0
			hero.support_ref = 0
			s._stamp_native_cell(hero)
			s._complete_container_open()
			var bottle: ItemInstances.Instance
			for item: ItemInstances.Instance in _ground(s):
				if not before.any(func(row: Dictionary) -> bool: return row["instance_id"] == item.instance_id):
					bottle = item
			if expect(s.pending_container.is_empty() and hero.hp == 1 and bottle != null
					and bottle.definition_id in [5171, 5145, 5140], "the well puts one real healing bottle at the hero"):
				var id := bottle.instance_id
				expect(s.request_open_container(available[0]) != "", "the starter well cannot dispense twice")
				var pickup := s.pickup_item(id)
				if expect(pickup.is_empty() and s.items.instance(id).location == ItemInstances.Location.INVENTORY,
						"the spawned bottle follows normal pickup and inventory ownership: " + pickup):
					expect(s.drink_item(id).is_empty() and hero.hp > 1, "using that bottle heals the hero")
	_check_region_chest(s, runtime)
	finish()

func _check_region_chest(session: GameSession, runtime: Dialogue) -> void:
	var cast := session.quest_log
	cast.bind_runtime(session)
	cast.source_live_births = true
	var before := session.snapshot()
	var records := runtime.vm.decode(runtime.code, 374414, 111)
	var malformed := records.duplicate(true)
	malformed[-1]["args"][-1][1] = "unbound_chest_callback"
	if not expect(not runtime.vm.prepare_records(malformed, cast)["ok"] and session.snapshot() == before,
			"missing chest callback leaves both triggers and the native allocator untouched"): return
	var ready := runtime.vm.prepare_records(records, cast)
	if not expect(ready["ok"] and runtime.vm.run_prepared(ready["records"], cast),
			"the installed Region7 declaration creates the chest and binds its own trigger: " + str(ready.get("error", ""))): return
	cast.source_live_births = false
	var chest := session.region_chest()
	if not expect(chest.get("cell") == Vector2i(5648, 354) and chest.get("model") == 5201
			and chest.get("trigger") == "chest701" and chest.get("kind") == "fillchest701",
			"the Region7 chest has its original position, model, trigger and Take callback"): return
	var hero := session.registry.get_actor(session.player_id)
	hero.native_movement.bind_native_position(Movement.cell_center(chest["cell"] + Vector2i.RIGHT), Vector2.LEFT)
	hero.cell = Movement.world_to_cell(hero.native_movement.world_position)
	hero.support_layer = 0
	hero.support_ref = 0
	session._stamp_native_cell(hero)
	var ground := _ground(session).size() + session.native_currency.size()
	var gold := session.hero_gold
	if not expect(session.request_open_container(chest).is_empty(), "the real Region7 chest can be approached normally"): return
	session._complete_container_open()
	if not expect(session.opened_containers.has("chest701") and session.hero_gold == gold
			and _ground(session).size() + session.native_currency.size() > ground,
			"opening the Region7 chest dispatches its callback into real ground loot"): return
	var saved := session.snapshot()
	var error := session.restore(JSON.parse_string(JSON.stringify(saved)))
	if not expect(error.is_empty(), "cold restore loads the actual chest: " + error): return
	expect(session.region_chest() == chest and not session.request_open_container(chest).is_empty(),
		"cold restore preserves and refuses a second opening of the same chest")
	var restored := session.snapshot()
	expect(restored["items"] == saved["items"] and restored["native_world"] == saved["native_world"]
		and restored["opened_containers"] == saved["opened_containers"],
		"reload and repeated opening do not change the loot or trigger state")


func _ground(s: GameSession) -> Array:
	var out := []
	for item: ItemInstances.Instance in s.items.all_instances():
		if item.location == ItemInstances.Location.GROUND:
			out.append(item)
	return out
