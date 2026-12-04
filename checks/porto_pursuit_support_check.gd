extends "res://checks/check.gd"
## Does the source-proven single-threshold support crossing work for the
## actual Porto mounted families on the genuine open class9, through the
## existing ordinary mover, primary and Sim consumers — and do unqualified
## cases still refuse without damage?
##
##   godot --headless --path . --script res://checks/porto_pursuit_support_check.gd
##
## Positive: real type76/class8 and type669/class14 pursuers chase the hero
## while the hero physically crosses the genuinely open class9 at
## (3179,2786/2787) into child support 741092/1 via the existing ordinary
## mover (directed starting placement, honestly distinguished: the hero
## starts 4 cells east rather than at the well). Each pursuer retains its
## target, never hits across the support, physically crosses the class9
## itself, is quiescent on its first frame after support publication (the
## boundary save cold-restores exactly), and only same support+layer admits
## normal melee. The hero then walks back out through the class10 exit and
## the pursuers follow to base support with the same wrong-floor and quiesce
## guarantees. Warm restore before the crossing and a cold restore after the
## exit retain route/identity. Negative: a closed threshold (child 740808 of
## the script door 732) and an unsupported type313 at the open child both
## refuse without damage or teleport, while the prior 38/67 family keeps its
## door edge.

const CHILD := 741092
const CLOSED_CHILD := 740808
const DOOR_EDGE_A := Vector2i(3179, 2786)
const DOOR_EDGE_B := Vector2i(3179, 2787)

func _init() -> void:
	super()
	var install := Sacred.find_install()
	if not expect(not install.is_empty(), "retail install is required"):
		finish(1)
		return
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish(1)
		return
	if not _mounted_crossing(install):
		finish(1)
		return
	_refusals(install)
	finish()


## The positive mounted case, on one standard interior transition into (49,43)
## with both real pursuer families, mirroring the retained well session.
func _mounted_crossing(install: String) -> bool:
	var session := _session(install)
	var vec := Sacred.Vectoren.new(install.path_join("bin/type_npc_seraphim"))
	var code := FileAccess.get_file_as_bytes(install.path_join("bin/type_npc_seraphim/funkcode.bin"))
	var entered: Dictionary = session.enter_sector(Vector2i(49, 43), vec, code)
	if not expect(entered.get("ok", false), "standard interior transition into Porto (49,43): %s" % entered.get("error", "")):
		return false
	var hero: ActorState = session.registry.get_actor(session.player_id)
	var foes: Array[ActorState] = []
	for kind in [[76, Vector2i(3191, 2786)], [669, Vector2i(3192, 2787)]]:
		var foe := _mounted_foe(session, int(kind[0]), kind[1])
		if foe == null:
			return false
		foes.append(foe)
	# Directed starting placement, honestly distinguished: the hero starts 4
	# cells east of the genuinely open class9 and crosses it physically with
	# the existing ordinary mover, not by relocation.
	var start := Movement.cell_center(Vector2i(3183, 2786))
	hero.native_movement.bind_native_position(start, hero.facing)
	hero.cell = Movement.world_to_cell(start)
	session._stamp_native_cell(hero)
	session.sim.path_window = PathWindow.new(session.sim.walk)
	session.sim.focus_actor_id = session.player_id
	for foe in foes:
		foe.native_target_id = hero.id
		foe.native_movement.state252 = 4
		foe.native_movement.substate254 = 0
	session.move_command(DOOR_EDGE_A)
	var crossed := false
	for _step in 900:
		session.sim.tick_once(session.registry, hero.cell, 1.0 / 60.0)
		if hero.support_ref == CHILD and hero.support_layer == 1:
			crossed = true
			break
	if not expect(crossed and Movement.native_cell(hero.native_movement.world_position) == DOOR_EDGE_A,
			"the hero physically reaches the open class9 edge via the ordinary mover and derives child support %d/1" % CHILD):
		return false
	# Step deeper onto the child so the authored threshold cell stays free for
	# the pursuers' own physical crossing.
	session.move_command(Vector2i(3176, 2786))
	var deeper := false
	for _step in 900:
		if Movement.native_cell(hero.native_movement.world_position) == Vector2i(3176, 2786):
			deeper = true
			break
		session.sim.tick_once(session.registry, hero.cell, 1.0 / 60.0)
	if not expect(deeper, "the hero walks deeper onto the child support through its ordinary interior"):
		return false
	for foe in foes:
		if not expect(foe.native_pursuit.moving() and foe.native_target_id == hero.id,
				"type%d pursuer is actively chasing before any crossing" % foe.native_type):
			return false
	# Warm restore before the supported transition retains the live route.
	var warm := session.snapshot()
	var warm_error := session.restore(warm)
	if not expect(warm_error.is_empty() and session.snapshot() == warm,
			"warm restore before the crossing retains the live session exactly"):
		return false
	hero = session.registry.get_actor(session.player_id)
	foes.clear()
	for id in session.registry.ids():
		var candidate: ActorState = session.registry.get_actor(int(id))
		if candidate.native_type in [76, 669]:
			foes.append(candidate)
	if not expect(foes.size() == 2 and hero.support_ref == CHILD and hero.support_layer == 1,
			"the warm-restored session retains the hero and both pursuer identities"):
		return false
	for foe in foes:
		if not expect(foe.native_target_id == hero.id and foe.native_pursuit.moving(),
				"the warm-restored type%d keeps its target and live route" % foe.native_type):
			return false
	var hp_at_cross := hero.hp
	var hit_across := false
	for _step in 1500:
		var all_different := true
		for foe in foes:
			if foe.support_ref == CHILD and foe.support_layer == 1:
				all_different = false
		if hero.hp != hp_at_cross and all_different:
			hit_across = true
			break
		if not all_different:
			break
		session.sim.tick_once(session.registry, hero.cell, 1.0 / 60.0)
	if not expect(not hit_across, "no hit lands while every pursuer is still on the base support"):
		return false
	# The arrival frame itself must be quiescent: Movement publishes the new
	# support inside the travel step, so the post-cross replan completes on
	# that same frame and a save taken at the boundary is readable.
	var boundary: Dictionary = {}
	for foe in foes:
		var arrived := false
		for _step in 1500:
			if foe.support_ref == CHILD and foe.support_layer == 1:
				arrived = true
				break
			session.sim.tick_once(session.registry, hero.cell, 1.0 / 60.0)
		if not expect(arrived and foe.native_target_id == hero.id,
				"type%d physically crosses the genuine class9 and retains its target on child support" % foe.native_type):
			return false
		if not expect(foe.native_pursuit.live_reference == 0
				or foe.native_pursuit.support == foe.support_ref and foe.native_pursuit.layer == foe.support_layer,
				"type%d is quiescent on its first frame after support publication" % foe.native_type):
			return false
		if boundary.is_empty():
			boundary = session.snapshot()
	# Exact cold round-trip of the first quiescent boundary frame.
	var quiescent := _session(install)
	quiescent.sim.path_window = PathWindow.new(quiescent.sim.walk)
	var boundary_error := quiescent.restore(JSON.parse_string(JSON.stringify(boundary)))
	if not expect(boundary_error.is_empty(), "the first quiescent frame cold-restores exactly: " + boundary_error):
		return false
	var quiescent_hero: ActorState = quiescent.registry.get_actor(quiescent.player_id)
	var quiescent_foes := 0
	for id in quiescent.registry.ids():
		var candidate: ActorState = quiescent.registry.get_actor(int(id))
		if candidate.native_type in [76, 669]:
			quiescent_foes += 1
			if not expect(candidate.native_target_id == quiescent_hero.id
					and (candidate.native_pursuit.live_reference == 0
						or candidate.native_pursuit.layer == candidate.support_layer),
					"the boundary-restored type%d keeps its target and same-layer route" % candidate.native_type):
				return false
	if not expect(quiescent_hero.support_ref == CHILD and quiescent_foes == foes.size(),
			"the boundary restore keeps the hero and every mounted pursuer identity"):
		return false
	# Same support and layer admit normal melee again on the child.
	var meleed := false
	for _step in 1500:
		for foe in foes:
			if foe.native_melee.active() and foe.support_ref == CHILD:
				meleed = true
		if meleed or hero.hp != hp_at_cross:
			meleed = true
			break
		session.sim.tick_once(session.registry, hero.cell, 1.0 / 60.0)
	if not expect(meleed, "same support+layer on the child admits normal melee after the crossing"):
		return false
	# Genuine mounted class10 exit: the hero walks back out through the same
	# authored threshold, and the widened gate must follow without wrong-floor
	# damage.
	session.move_command(Vector2i(3183, 2786))
	var exited := false
	for _step in 900:
		if hero.support_ref == 0 and hero.support_layer == 0 \
				and Movement.native_cell(hero.native_movement.world_position) == Vector2i(3183, 2786):
			exited = true
			break
		session.sim.tick_once(session.registry, hero.cell, 1.0 / 60.0)
		if not session.error.is_empty():
			return expect(false, "melee-to-pursuit handoff during the exit must not refuse: " + session.error)
		for foe in foes:
			if foe.support_ref != hero.support_ref and foe.native_pursuit.moving():
				if not expect(foe.native_pursuit.support == foe.support_ref and foe.native_pursuit.layer == foe.support_layer,
						"a pursuer cannot route on the target's floor before crossing the threshold"): return false
	if not expect(exited, "the hero walks back out through the class10 threshold to base support"):
		return false
	var hp_at_exit := hero.hp
	var exit_hit := false
	for _step in 1500:
		var all_inside := true
		for foe in foes:
			if foe.support_ref == 0 and foe.support_layer == 0:
				all_inside = false
		if hero.hp != hp_at_exit and all_inside:
			exit_hit = true
			break
		if not all_inside:
			break
		session.sim.tick_once(session.registry, hero.cell, 1.0 / 60.0)
	if not expect(not exit_hit, "no hit lands across the floor while the pursuers are still on the child"):
		return false
	for foe in foes:
		var returned := false
		for _step in 1500:
			if foe.support_ref == 0 and foe.support_layer == 0:
				returned = true
				break
			session.sim.tick_once(session.registry, hero.cell, 1.0 / 60.0)
		if not expect(returned and foe.native_target_id == hero.id,
				"type%d physically exits the class10 threshold and retains its target on base support" % foe.native_type):
			return false
		if not expect(foe.native_pursuit.live_reference == 0
				or foe.native_pursuit.support == foe.support_ref and foe.native_pursuit.layer == foe.support_layer,
				"type%d is quiescent on its first frame after the exit support publication" % foe.native_type):
			return false
	var exit_melee := false
	for _step in 1500:
		for foe in foes:
			if foe.native_melee.active() and foe.support_ref == 0:
				exit_melee = true
		if exit_melee or hero.hp != hp_at_exit:
			exit_melee = true
			break
		session.sim.tick_once(session.registry, hero.cell, 1.0 / 60.0)
	if not expect(exit_melee, "same support+layer on the base admits normal melee after the exit"):
		return false
	# Cold restore across the supported transition retains route/identity.
	var saved := session.snapshot()
	var cold := _session(install)
	cold.sim.path_window = PathWindow.new(cold.sim.walk)
	var error := cold.restore(JSON.parse_string(JSON.stringify(saved)))
	if not expect(error.is_empty(), "cold restore across the crossing mounts: " + error):
		return false
	var cold_hero: ActorState = cold.registry.get_actor(cold.player_id)
	if not expect(cold_hero.support_ref == 0 and cold_hero.support_layer == 0,
			"the cold-restored hero keeps its base support identity"):
		return false
	var cold_foes := 0
	for id in cold.registry.ids():
		var candidate: ActorState = cold.registry.get_actor(int(id))
		if candidate.native_type in [76, 669] and candidate.support_ref == 0:
			cold_foes += 1
			if not expect(candidate.native_target_id == cold_hero.id,
					"the cold-restored type%d keeps the hero as its target" % candidate.native_type):
				return false
	if not expect(cold_foes == foes.size(), "every exited pursuer cold-restores onto the base support"):
		return false
	var cold_hp := cold_hero.hp
	var cold_melee := false
	for _step in 1500:
		for id in cold.registry.ids():
			var candidate: ActorState = cold.registry.get_actor(int(id))
			if candidate.native_type in [76, 669] and candidate.native_melee.active():
				cold_melee = true
		if cold_melee or cold_hero.hp != cold_hp:
			cold_melee = true
			break
		cold.sim.tick_once(cold.registry, cold_hero.cell, 1.0 / 60.0)
	return expect(cold_melee, "the cold-restored pursuit resumes normal melee on the base")


## Negative: a closed threshold and an unsupported family refuse without
## damage or teleport, while the prior 38/67 family keeps its door edge.
func _refusals(install: String) -> void:
	var session := _session(install)
	var vec := Sacred.Vectoren.new(install.path_join("bin/type_npc_seraphim"))
	var code := FileAccess.get_file_as_bytes(install.path_join("bin/type_npc_seraphim/funkcode.bin"))
	# The shut script door 732 owns the closed threshold, and its authored
	# trigger state exists only after the standard interior transition.
	if not expect(session.enter_sector(Vector2i(49, 43), vec, code).get("ok", false),
			"the closed-threshold control enters Porto (49,43) first"):
		return
	var hero: ActorState = session.registry.get_actor(session.player_id)
	# Directed placement on the closed child 740808 of script door 732: its
	# only threshold (3191,2759) is shut at both layers, so no open edge exists.
	var inside := Movement.cell_center(Vector2i(3191, 2758))
	hero.native_movement.bind_native_position(inside, hero.facing)
	hero.cell = Movement.world_to_cell(inside)
	session.sim.interior.place_focus(hero.cell, 1, 1)
	hero.support_ref = session.sim.interior.support_ref()
	hero.support_layer = session.sim.interior.support_layer()
	session._stamp_native_cell(hero)
	if not expect(hero.support_ref == CLOSED_CHILD and hero.support_layer == 1,
			"the directed hero honestly stands on the closed child support %d/1" % CLOSED_CHILD):
		return
	var foe := _mounted_foe(session, 76, Vector2i(3195, 2758))
	if foe == null:
		return
	foe.native_target_id = hero.id
	foe.native_movement.state252 = 4
	foe.native_movement.substate254 = 0
	var refused := false
	var hp := hero.hp
	var frozen := foe.native_movement.world_position
	for _step in 240:
		session.sim.tick_once(session.registry, hero.cell, 1.0 / 60.0)
		if session.error.begins_with("ordinary pursuit has no admitted support transition"):
			refused = true
			break
	expect(refused and foe.native_movement.world_position == frozen and hero.hp == hp,
		"a closed threshold refuses the qualified pursuer without damage or teleport")
	# An unsupported family at the genuinely open child still refuses, while
	# the prior 38/67 follower family keeps its door edge there.
	var open_child := _session(install)
	hero = open_child.registry.get_actor(open_child.player_id)
	var edge := Movement.cell_center(Vector2i(3177, 2786))
	hero.native_movement.bind_native_position(edge, hero.facing)
	hero.cell = Movement.world_to_cell(edge)
	open_child.sim.interior.place_focus(hero.cell, 1, 1)
	hero.support_ref = open_child.sim.interior.support_ref()
	hero.support_layer = open_child.sim.interior.support_layer()
	open_child._stamp_native_cell(hero)
	if not expect(hero.support_ref == CHILD and hero.support_layer == 1,
			"the directed hero honestly stands on the open child support %d/1" % CHILD):
		return
	var unsupported := _mounted_foe(open_child, 313, Vector2i(3183, 2786))
	if unsupported == null:
		return
	unsupported.native_target_id = hero.id
	unsupported.native_movement.state252 = 4
	unsupported.native_movement.substate254 = 0
	var unsupported_refused := false
	var open_hp := hero.hp
	var open_frozen := unsupported.native_movement.world_position
	for _step in 240:
		open_child.sim.tick_once(open_child.registry, hero.cell, 1.0 / 60.0)
		if open_child.error.begins_with("ordinary pursuit requires unmounted same-support operands"):
			unsupported_refused = true
			break
	expect(unsupported_refused and unsupported.native_movement.world_position == open_frozen and hero.hp == open_hp
		and open_child._pursuit_door(unsupported, hero) == PathWindow.NO_GOAL,
		"an unsupported type313 at the open child refuses without damage, teleport or a door edge")
	var follower := _mounted_foe(open_child, 67, Vector2i(3185, 2786))
	if follower == null:
		return
	var door := open_child._pursuit_door(follower, hero)
	expect(door == Movement.cell_center(DOOR_EDGE_A) or door == Movement.cell_center(DOOR_EDGE_B),
		"the prior 38/67 follower family keeps its authored door edge at the open child")


func _mounted_foe(session: GameSession, type: int, cell: Vector2i) -> ActorState:
	var foe := session.registry.get_actor(session.registry.spawn(0, Movement.world_to_cell(Movement.cell_center(cell)), 50, 50))
	foe.native_reference = session._allocate_native_reference()
	foe.native_flags = 0x10400000
	foe.native_type = type
	foe.native_runtime = session._constructor_runtime(foe.native_reference, type,
		session._ambient_class_of(type), foe.native_flags, 0, 0)
	foe.native_runtime["level"] = 3
	foe.native_runtime["hostile_to_current_hero"] = true
	if not expect(session.bind_native_actor(foe, type).is_empty(),
			"pursuer type%d owns the real creature rate and authored model" % type):
		return null
	if not expect(session._refresh_actor_profile(foe).is_empty(),
			"pursuer type%d has actual native stats rather than an empty combat profile" % type):
		return null
	foe.native_movement.bind_native_position(Movement.cell_center(cell), foe.facing)
	foe.cell = Movement.world_to_cell(foe.native_movement.world_position)
	session._stamp_native_cell(foe)
	return foe


func _session(install: String) -> GameSession:
	var session := GameSession.new_game(install, Vector2(3187.5, 2771.5))
	session.quest_log.bind_runtime(session)
	expect(session.error.is_empty(), "new game at the Porto well: " + session.error)
	if not session.error.is_empty():
		finish(1)
		return null
	var dir := install.path_join("bin/type_npc_seraphim")
	session.dialogue_runtime = preload("res://world/dialogue.gd").new(dir, session.quest_log,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	session._source_bootstrap = Sacred.Startcode.new(dir)
	expect(session.dialogue_runtime.bootstrap(session._source_bootstrap),
		"installed passive bootstrap declarations bind the canonical script owner")
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var definitions := Sacred.Items.new(Sacred.Pak.new(install.path_join("pak/items.pak")))
	var creatures := Sacred.Creatures.new(install.path_join("pak"))
	session.sim.interior = Interior.new(world, statics,
		Interior.Triggers.new(install.path_join("world/triggers.pak")), definitions, creatures)
	session.sim.walk = Walkable.new(world)
	session.sim.walk.interior = session.sim.interior
	var hero := session.registry.get_actor(session.player_id)
	session.sim.interior.place_focus(hero.cell, 1, 0)
	hero.support_ref = session.sim.interior.support_ref()
	hero.support_layer = session.sim.interior.support_layer()
	session._bind_sim_hooks()
	var binding := session._bind_source_adapters(true)
	if not expect(binding.is_empty(), "source adapters bind the native route admission owner: " + binding):
		finish(1)
		return null
	return session
