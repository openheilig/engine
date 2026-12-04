extends "res://checks/check.gd"
## Actual installed quest1 exterior->chapel Goto, retained across disk restart.
## Actor-owned door entry is distinct from prospective collision admission.
const START := Vector2i(3236, 2511)
const SPAWN := Vector2i(3239, 2525)
const TARGET := Vector2i(3237, 2514)
const HANDLE := "res:17095"
var install := ""

class GridAdmission extends Walkable:
	func _init() -> void:
		super(null)
	func is_open(_x: int, _y: int) -> bool:
		return true

func _init() -> void:
	super()
	install = Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish()
		return
	var session := _session()
	var hero := session.registry.get_actor(session.player_id)
	var hero_support := hero.support_ref
	var hero_layer := hero.support_layer
	var focus_parent := session.sim.interior.parent_for_cell(START)
	var focus_trigger: int = focus_parent.get("trigger", 0)
	var trigger_state := session.sim.interior.state(focus_trigger)
	var cast := session.quest_log
	cast.bind_runtime(session)
	if not expect(session.dialogue_runtime.start_quest(1),
			"actual quest1 OnEnter executes: %s" % session.dialogue_runtime.last_error):
		finish()
		return
	var entry := cast.entry(HANDLE)
	if not expect(not entry.is_empty(), "actual quest1 creates the novice handle"):
		finish()
		return
	var origin: Vector2i = entry["spawn_world"]
	expect(Movement.native_cell(origin) == SPAWN and origin == Movement.cell_center(SPAWN),
		"named creation point stays exterior, not hero origin or Goto destination")
	expect(entry["goto_set"] and entry["cell"] == TARGET and entry["actor_id"] == 0,
		"installed Goto is retained before production actor binding")
	var vm := ScriptVM.new()
	var named_goto := {"op": ScriptVM.OP_NPC_GOTO, "args": [[1, HANDLE], [4, "TestCourtDestination"]]}
	var admitted := vm.prepare_records([named_goto], cast)
	expect(not admitted["ok"] and cast.entry(HANDLE)["cell"] == TARGET,
		"a missing named Goto destination refuses before changing the current target")
	named_goto["args"][1][1] = "posValorsWache1_2"
	admitted = vm.prepare_records([named_goto], cast)
	expect(admitted["ok"] and vm.run_prepared(admitted["records"], cast)
		and cast.entry(HANDLE)["cell"] == Vector2i(2907, 3302),
		"a named destination issues the same pending Goto as a literal cell")
	cast.npc_goto(HANDLE, TARGET)
	var creatures := Sacred.Creatures.new(install.path_join("pak"))
	var base := creatures.base_all(679)
	var hp := ActorStats.max_hp(base[0], base[3], base[0], base[3], 1)
	var id := session.registry.spawn(679, Movement.world_to_cell(origin), hp, hp)
	var npc := session.registry.get_actor(id)
	var layer := int(entry.get("layer", 0))
	npc.support_ref = session.sim.interior.initial_support_ref(Movement.native_cell(origin), 679, layer)
	npc.support_layer = layer if layer != 0 else (1 if npc.support_ref != 0 else 0)
	expect(npc.support_ref == 0 and npc.support_layer == 0, "actual novice starts on exterior base support")
	# Match production's pending-command binding before native profile binding.
	expect(cast.bind_actor(HANDLE, id), "pending destination binds to its real actor")
	expect(session.bind_native_actor(npc, 679) == "", "actual novice native profile configures")
	expect(npc.native_movement.world_position == origin and not npc.local_command_direct,
		"binding cannot teleport to Goto or reinterpret it as held steering")
	expect(npc.native_movement.mode == 1 and npc.native_movement.rate == 97,
		"ordinary request preference2 cannot replace the selected native physical walk mode")
	expect(cast.entry(HANDLE)["cell"] == TARGET
		and Movement.cell_to_world(npc.native_movement.local_target) == Vector2i(173796, 135156),
		"blocked authored request remains separate from the observed native partial action endpoint")
	for tick in 10:
		session.sim.tick_once(session.registry, session.registry.get_actor(session.player_id).cell)
	expect(npc.native_movement.world_position != origin and npc.heading != Vector2.ZERO
		and npc.native_motion.action_name() == "WALK", "bound Goto actually walks its authored clip")
	var exterior := session.snapshot()
	_until_entry(session, id)
	var mid := session.snapshot()
	var parent := session.sim.interior.parent_for_cell(Movement.native_cell(npc.native_movement.world_position))
	expect(not parent.is_empty() and npc.support_ref == int(parent["child_head"])
		and session.sim.interior.support_is_valid(npc.support_ref, npc.support_layer),
		"reached authored door selects its actual parent child and source-derived ordinal")
	var forged := mid.duplicate(true)
	for incoming: Dictionary in forged["actors"]:
		if int(incoming["id"]) == id:
			incoming["native_motion"]["weapon_mode"] = 1
	var retained := session.registry.get_actor(id)
	expect(session.restore(forged) != "" and session.registry.get_actor(id) == retained,
		"NPC hand mode must derive from durable equipment rather than saved control metadata")
	var path := "user://_npc_goto_check/save.json"
	expect(SaveStore.save(path, mid) == "", "mid-Goto session writes to disk")
	_arrive(session, id)
	var expected := session.snapshot()
	var restored := _session()
	restored.quest_log.bind_runtime(restored)
	var reason := restored.restore(SaveStore.load(path, GameSession.SCHEMA))
	expect(reason == "", "fresh session restores pending native Goto: %s" % reason)
	if reason != "":
		finish()
		return
	expect(restored.quest_log.entry(HANDLE)["actor_id"] == id
		and restored.quest_log.entry(HANDLE)["spawn_world"] == origin
		and not restored.registry.get_actor(id).local_command_direct,
		"restart keeps handle identity and ordinary command semantics")
	_arrive(restored, id)
	_diff("restored", expected, restored.snapshot())
	expect(restored.snapshot() == expected, "restored Goto reaches the identical complete state once")
	var before_rebind := restored.snapshot()
	expect(restored.quest_log.bind_actor(HANDLE, id) and restored.snapshot() == before_rebind,
		"restored production binding cannot repeat the completed Goto")
	expect(hero.support_ref == hero_support and hero.support_layer == hero_layer
		and session.sim.interior.state(focus_trigger) == trigger_state,
		"nonfocus entry preserves focus support and raw trigger state")
	expect(SaveStore.save(path, exterior) == "", "pre-entry Goto session writes to disk")
	var from_exterior := _session()
	expect(from_exterior.restore(SaveStore.load(path, GameSession.SCHEMA)) == "",
		"fresh session restores exterior origin and pending command before support entry")
	_arrive(from_exterior, id)
	_diff("pre-entry", expected, from_exterior.snapshot())
	expect(from_exterior.snapshot() == expected,
		"pre-entry restart traverses the same physical boundary and complete state")
	var actor := restored.registry.get_actor(id)
	var before := actor.native_movement.world_position
	restored.quest_log.npc_goto(HANDLE, Vector2i(3237, 2515))
	expect(actor.native_movement.world_position == before and actor.heading != Vector2.ZERO,
		"later bound Goto issues movement without a synchronous placement")
	_arrive(restored, id, Vector2i(3237, 2515))
	_blocked(restored, id)
	_scripted_rate_cache(restored, id)
	print("npc_goto_check\tOK\tcell=%s\tphase=%d" % [actor.cell, actor.movement_phase])
	finish()

## Name the differing top-level keys when two complete states disagree, so a
## failure report says what changed instead of only that something did.
func _diff(label: String, want: Dictionary, got: Dictionary) -> void:
	if want == got:
		return
	var shown := 0
	for key: String in want.keys():
		if want[key] == got.get(key):
			continue
		var w: Variant = want[key]
		var g: Variant = got.get(key)
		if w is Array and g is Array:
			for index in mini(w.size(), g.size()):
				if w[index] == g[index]:
					continue
				if w[index] is Dictionary and g[index] is Dictionary:
					for sub: String in (w[index] as Dictionary).keys():
						if (w[index] as Dictionary)[sub] != (g[index] as Dictionary).get(sub):
							print("npc_goto_diff\t%s\t%s[%d].%s\twant=%s\tgot=%s" % [label, key, index, sub,
								str((w[index] as Dictionary)[sub]).substr(0, 60),
								str((g[index] as Dictionary).get(sub)).substr(0, 60)])
			shown += 1
			continue
		print("npc_goto_diff\t%s\t%s\twant=%s\tgot=%s" % [label, key,
			str(w).substr(0, 120), str(g).substr(0, 120)])
		shown += 1
		if shown >= 8:
			print("npc_goto_diff\t%s\t...more" % label)
			break

func _session() -> GameSession:
	var session := GameSession.new_game(install, Vector2(START) + Vector2(0.5, 0.5))
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var items := Sacred.Items.new(Sacred.Pak.new(install.path_join("pak/items.pak")))
	var creatures := Sacred.Creatures.new(install.path_join("pak"))
	session.sim.interior = Interior.new(world, statics,
		Interior.Triggers.new(install.path_join("world/triggers.pak")), items, creatures)
	session.sim.walk = Walkable.new(world)
	session.sim.focus_actor_id = session.player_id
	var hero := session.registry.get_actor(session.player_id)
	session.sim.interior.place_focus(hero.cell, 1, 1)
	hero.support_ref = session.sim.interior.support_ref()
	hero.support_layer = session.sim.interior.support_layer()
	session.quest_log.bind_runtime(session)
	var dir := install.path_join("bin/type_npc_seraphim")
	session.dialogue_runtime = preload("res://world/dialogue.gd").new(dir, session.quest_log,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	expect(session.dialogue_runtime.bootstrap(Sacred.Startcode.new(dir)),
		"installed named positions and dialogue bootstrap configure the real quest host")
	return session

func _until_entry(session: GameSession, id: int) -> void:
	var actor := session.registry.get_actor(id)
	for tick in _travel_updates(actor, TARGET):
		if actor.support_ref != 0:
			break
		session.sim.tick_once(session.registry, session.registry.get_actor(session.player_id).cell)
	var cell := Movement.native_cell(actor.native_movement.world_position)
	expect(actor.support_ref != 0 and actor.support_layer > 0 and actor.heading != Vector2.ZERO,
		"exterior novice physically crosses authored entry before reaching Goto")
	var base := session.sim.interior.cell_data(cell)
	expect(base.size() == Sacred.CELL and (base[30] & 1) != 0
		and (base[31] & 15) == Sacred.Regions.DOOR,
		"support entry occurs on the real class9 parent record, not nearest-floor correction")
	var walk := session.sim.walk
	walk.interior = session.sim.interior
	expect(not walk.is_open_at_support(START.x, START.y, 0, 0),
		"ordinary base actor still cannot inherit chapel support by coverage")
	expect(not walk.is_open_at_support(-1, -1, actor.support_ref, actor.support_layer),
		"missing child coverage remains rejected after native entry")
	var noncreature := ActorState.new()
	noncreature.native_type = 5201
	noncreature.cell = actor.cell
	session.sim.interior.refresh_actor_support(noncreature)
	expect(noncreature.support_ref == 0 and noncreature.support_layer == 0,
		"real chest definition cannot acquire creature-only door support")

func _blocked(session: GameSession, id: int) -> void:
	var actor := session.registry.get_actor(id)
	var wall := Vector2i(3242, 2509)
	expect(not session.sim.walk.is_open_at_support(wall.x, wall.y,
		actor.support_ref, actor.support_layer), "actual authored wall is a blocked negative")
	var origin := actor.native_movement.world_position
	session.quest_log.npc_goto(HANDLE, wall)
	expect(actor.native_movement.world_position == origin, "blocked Goto cannot place an actor synchronously")
	for tick in _travel_updates(actor, wall):
		session.sim.tick_once(session.registry, session.registry.get_actor(session.player_id).cell)
	expect(actor.native_movement.world_position != Movement.cell_center(wall)
		and actor.heading == Vector2.ZERO and not actor.native_movement.local_target.is_finite(),
		"blocked authored request cannot become false wall arrival or a retained walking command")
	for tick in 15:
		session.sim.tick_once(session.registry, session.registry.get_actor(session.player_id).cell)
	expect(actor.movement_phase == 0 and actor.native_motion.action_name() == "IDLE",
		"completed partial action winds down instead of rendering walk-in-place")

## Test watchdog, not movement timing: derive a bounded allowance from the
## real actor rate and route distance instead of reusing the short-route cap.
func _travel_updates(actor: ActorState, target: Vector2i) -> int:
	var distance := Vector2(actor.native_movement.world_position).distance_to(Vector2(Movement.cell_center(target)))
	return Sim.TICK_HZ + ceili(2.0 * distance * float(Sim.TICK_HZ) / float(maxi(1, actor.native_movement.rate)))

func _arrive(session: GameSession, id: int, target: Vector2i = TARGET) -> void:
	var actor := session.registry.get_actor(id)
	var action_endpoint := Movement.cell_to_world(actor.native_movement.local_target)
	for tick in _travel_updates(actor, target):
		if actor.heading == Vector2.ZERO:
			break
		session.sim.tick_once(session.registry, session.registry.get_actor(session.player_id).cell)
	expect(actor.native_movement.world_position == action_endpoint and actor.heading == Vector2.ZERO
		and session.quest_log.entry(HANDLE)["cell"] == target,
		"native Goto completes its admitted action endpoint without overwriting the authored request")
	for tick in 15:
		session.sim.tick_once(session.registry, session.registry.get_actor(session.player_id).cell)
	expect(actor.movement_phase == 0 and actor.native_motion.action_name() == "IDLE",
		"arrived Goto finishes its wind-down instead of walking in place")

func _scripted_rate_cache(session: GameSession, id: int) -> void:
	var saved := session.snapshot()
	var original_walk := session.sim.walk
	var original_interior := session.sim.interior
	session.sim.walk = GridAdmission.new()
	session.sim.interior = null
	var actor := session.registry.get_actor(id)
	actor.heading = Vector2.ZERO
	actor.native_movement.local_target = Vector2(INF, INF)
	var before := actor.native_movement.world_position
	session.quest_log.script_mode |= 1
	session.quest_log.npc_goto(HANDLE, Movement.native_cell(before) + Vector2i(8, 0))
	session.after_tick()
	session.sim.tick_once(session.registry, session.registry.get_actor(session.player_id).cell, 0.25)
	expect(actor.native_movement.rate == 276
		and actor.native_movement.world_position == before + Vector2i(69, 0),
		"queued source Goto prepares the native run budget independently of motion selection: rate=%d before=%s after=%s" \
		% [actor.native_movement.rate, before, actor.native_movement.world_position])
	session.sim.walk = original_walk
	session.sim.interior = original_interior
	var reason := session.restore(JSON.parse_string(JSON.stringify(saved, "", true, true)))
	var restored := session.snapshot()
	if reason == "" and restored != saved:
		for key: String in saved:
			if restored.get(key) != saved[key]:
				print("source-task restore differs: ", key)
		for key: String in saved["sim"]:
			if restored["sim"].get(key) != saved["sim"][key]:
				print("source-task sim ", key, " before=", saved["sim"][key], " after=", restored["sim"].get(key))
		for prior: Dictionary in saved["actors"]:
			for current: Dictionary in restored["actors"]:
				if prior["id"] == current["id"]:
					for key: String in prior:
						if prior[key] != current.get(key):
							print("source-task actor ", prior["id"], " differs: ", key, " before=", prior[key], " after=", current.get(key))
	expect(reason == "" and session.snapshot() == saved,
		"source-task rate consumer restores prior mounted owners and complete state: %s" % reason)
