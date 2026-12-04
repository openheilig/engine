extends "res://checks/check.gd"

const Dialogue := preload("res://world/dialogue.gd")
const HANDLE := "Res:17028"

func _init() -> void:
	super()
	allow_frames(30000)
	_run.call_deferred()

func _run() -> void:
	var install := Sacred.find_install()
	var manifest := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(manifest).is_empty(), manifest.error_text()):
		finish()
		return
	var source := _session(install)
	if source == null:
		finish()
		return
	var runtime = source.dialogue_runtime
	if not expect(runtime.vm.run(runtime.code, 374599, 46, source.quest_log), "Region7Init's mounted CreateNPC decodes"):
		finish()
		return
	var entry := source.quest_log.entry(HANDLE)
	var reason := source._materialize_source_entry(entry, false)
	if not expect(reason.is_empty(), "the original horse declaration produces a live actor: " + reason):
		finish()
		return
	var horse := source.registry.get_actor(int(entry["actor_id"]))
	var rider := source.registry.get_actor(source.player_id)
	var raw := Movement.cell_center(Vector2i(3230, 2546))
	# Position both bodies at a qualified base-ground approach fixture. Actor
	# identities, stats and cast provenance still come from the actual birth.
	for actor: ActorState in [rider, horse]:
		actor.native_movement.bind_native_position(raw, Vector2.RIGHT)
		actor.cell = Movement.world_to_cell(raw)
		actor.facing = Vector2.RIGHT
		actor.support_ref = 0
		actor.support_layer = 0
		source._stamp_native_cell(actor)
	var models := source.native_models()
	var horse_rig := PlayerView.new(models, source.native_items().name_of(horse.native_type))
	if not expect(horse_rig.node != null, "owned parked horse has a view rig"):
		finish()
		return
	root.add_child(horse_rig.node)
	var anchor := horse_rig.native_projectile_anchor(models, horse, "start_bone", 0.0,
		source._native_balance.f32(1792))
	expect(anchor.is_finite() and horse.native_motion == null and not horse.native_movement.ready(),
		"an authored parked horse exposes a real pose without acquiring movement")
	horse_rig.node.free()
	var native_xy := PlayerView.NativeActorShadow.lattice_to_native(Vector2(raw))
	source.native_pose_anchor = func(_actor: ActorState, _bone: String) -> Vector3:
		return Vector3(native_xy.x, native_xy.y, 0)
	var approach_start := Movement.cell_center(Vector2i(3228, 2546))
	rider.native_movement.bind_native_position(approach_start, Vector2.RIGHT)
	rider.cell = Movement.world_to_cell(approach_start)
	var request := source.request_mount_interaction(horse.id)
	expect(request.get("queued") == true and not rider.is_attached_rider(),
		"an out-of-reach ordinary interaction queues the authored mount point")
	source.move_command(Vector2i(3227, 2546))
	source._complete_mount_approach()
	expect(source._mount_approach_id == ActorRegistry.INVALID_ID and not rider.is_attached_rider(),
		"a new move cancels the previous mount approach")
	request = source.request_mount_interaction(horse.id)
	if not expect(request.get("queued") == true, "a new mount request can start after cancelling"):
		finish()
		return
	for step in 120:
		source.sim.tick_once(source.registry, rider.cell, 1.0 / 60.0)
		source._complete_mount_approach()
		if rider.is_attached_rider(): break
	if not expect(source.local_move_actor() == horse, "ordinary approach reaches and mounts the owned horse"):
		finish()
		return
	source.move_command(Vector2i(3232, 2546))
	var snap := source.snapshot()
	if not expect(not snap.is_empty(), "mounted pair serializes via the production snapshot: " + source.error):
		finish()
		return
	var resumed := _session(install)
	if resumed == null:
		finish()
		return
	reason = resumed.restore(JSON.parse_string(JSON.stringify(snap)))
	if not expect(reason.is_empty(), "fresh session restores linked pose, movement and profile: " + reason):
		finish()
		return
	var loaded := resumed.local_move_actor()
	if not expect(loaded != null and loaded.id == horse.id and resumed.player_id == rider.id,
			"restore retains horse movement focus and rider ownership"):
		finish()
		return
	expect(loaded.native_movement.snapshot() == horse.native_movement.snapshot(), "cold restore retains horse control")
	var before := resumed.snapshot()
	var broken := snap.duplicate(true)
	for row: Dictionary in broken["actors"]:
		if int(row["id"]) != horse.id: continue
		var fields: Dictionary = ActorState.decode_source_data(row["native_source"]["runtime"])
		fields["linked_ref"] = 0
		row["native_source"]["runtime"] = var_to_bytes(fields).hex_encode()
	expect(resumed.restore(broken).contains("reciprocal") and resumed.snapshot() == before,
		"one-sided mounted restore cannot replace a live pair")
	var restored_rider := resumed.registry.get_actor(resumed.player_id)
	_check_seated_rider(resumed, restored_rider, loaded)
	for step in 120:
		resumed.sim.tick_once(resumed.registry, restored_rider.cell, 1.0 / 60.0)
		if Movement.native_cell(loaded.native_movement.world_position) == Vector2i(3232, 2546): break
	expect(Movement.native_cell(loaded.native_movement.world_position) == Vector2i(3232, 2546)
		and loaded.native_movement.world_position == restored_rider.native_movement.world_position,
		"mounted destination resumes after a fresh load and mirrors the rider")
	var hoofbeats: Array[Vector2i] = []
	resumed.hero_footstep.connect(func(profile: int, slot: int, _raw: Vector2i) -> void:
		hoofbeats.append(Vector2i(profile, slot)))
	resumed.move_command(Vector2i(3223, 2546))
	for step in 360:
		resumed.sim.tick_once(resumed.registry, restored_rider.cell, 1.0 / 60.0)
		if Movement.native_cell(loaded.native_movement.world_position) == Vector2i(3223, 2546): break
	expect(not hoofbeats.is_empty() and hoofbeats.all(func(cue: Vector2i) -> bool:
		return cue.x == 105 and cue.y in [1, 2, 5]),
		"actual mounted motion produces only the owned profile-105 hoofbeat cues: %s" % [hoofbeats])
	resumed.native_pose_anchor = source.native_pose_anchor
	reason = resumed.dismount_on_ground()
	if not expect(reason.is_empty(), "the cold-loaded pair can dismount: " + reason):
		finish()
		return
	var detached := resumed.snapshot()
	if not expect(not detached.is_empty(), "dismounted pair serializes: " + resumed.error):
		finish()
		return
	reason = source.restore(JSON.parse_string(JSON.stringify(detached)))
	expect(reason.is_empty(), "fresh restore accepts both dismounted actors: " + reason)
	if reason.is_empty():
		var parked := source.registry.get_actor(horse.id)
		expect(source.local_move_actor().id == source.player_id and parked.native_motion == null
			and parked.native_runtime["linked_ref"] == 0 and parked.native_runtime["horse_relation1384"] == rider.native_reference,
			"dismounted save keeps horse ownership but does not restore riding controls")
	finish()


func _check_seated_rider(session: GameSession, rider: ActorState, horse: ActorState) -> void:
	var models := session.native_models()
	var rider_view := PlayerView.new(models, session.native_items().name_of(rider.native_type))
	var horse_view := PlayerView.new(models, session.native_items().name_of(horse.native_type))
	if not expect(rider_view.node != null and horse_view.node != null, "owned riding rigs exist"):
		if rider_view.node != null: rider_view.node.free()
		if horse_view.node != null: horse_view.node.free()
		return
	root.add_child(rider_view.node)
	root.add_child(horse_view.node)
	horse_view.node.transform = Transform3D(Basis(Vector3.UP, 0.4), Vector3(12, 34, 56))
	var physical := rider.native_movement.snapshot()
	if expect(rider_view.apply_native_motion(models, rider.native_motion)
			and horse_view.apply_native_motion(models, horse.native_motion)
			and rider_view.seat_on_horse(horse_view), "owned rider and horse can bind the retail seat"):
		var rider_seat := rider_view.node.global_transform * (rider_view.node as ModelView).native_bone_transform("Bip01")
		var horse_seat := horse_view.node.global_transform * (horse_view.node as ModelView).native_bone_transform("horse_bone")
		expect(rider_seat.is_equal_approx(horse_seat) and rider.native_movement.snapshot() == physical,
			"seat aligns both authored bone frames without moving the collision body")
	rider_view.node.free()
	horse_view.node.free()


func _session(install: String) -> GameSession:
	var session := GameSession.new_game(install, Vector2(3230.5, 2546.5))
	if not expect(session.error.is_empty(), session.error): return null
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var interior := Interior.new(world, statics, Interior.Triggers.new(install.path_join("world/triggers.pak")))
	var walk := Walkable.new(world)
	walk.interior = interior
	session.sim.walk = walk
	session.sim.interior = interior
	session.sim.path_window = PathWindow.new(walk)
	session.sim.focus_actor_id = session.player_id
	session.quest_log.bind_runtime(session)
	var dir := install.path_join("bin/type_npc_seraphim")
	var runtime := Dialogue.new(dir, session.quest_log, Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	if not expect(runtime.bootstrap(Sacred.Startcode.new(dir)), runtime.last_error): return null
	session.dialogue_runtime = runtime
	return session
