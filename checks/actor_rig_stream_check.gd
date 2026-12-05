extends "res://checks/check.gd"

class Host extends "res://main.gd":
	func _ready() -> void: set_process(false)

func _init() -> void:
	super()
	allow_frames(8000)
	_exercise.call_deferred()

func _exercise() -> void:
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile).is_empty(), profile.error_text()):
		finish()
		return
	var near := Vector2(3256.5, 2579.5)
	var far := near + Vector2(70, 0)
	var s := GameSession.new_game(install, near)
	var host := Host.new()
	root.add_child(host)
	host._session = s
	host._sim = s.sim
	host._registry = s.registry
	host._player_id = s.player_id
	host._startup_ready = true
	host._scripted_models = s.native_models()
	host._shadow_items = s.native_items()
	host._shadow_creatures = Sacred.Creatures.new(install.path_join("pak"))
	host._tex_pak_ref = Sacred.Pak.new(install.path_join("pak/texture.pak"))
	host._cam = IsoCamera.new()
	host.add_child(host._cam)
	host._cam.look_at_cell(near)
	var visible := host._cam.visible_cells(Host.ACTOR_VIEW_MARGIN)
	expect(visible.has_point(near) and not visible.has_point(far), "Bellevue camera excludes the distant square")
	var distant_ids: Array[int] = []
	for i in 8:
		distant_ids.append(_trader(s, far + Vector2(0, i)))
	var nearby_id := _trader(s, near)
	host._startup_ready = false
	host._restored_on_boot = true
	host._cam.look_at_cell(far)
	host._reconcile_restored_session()
	expect(host._scripted_views.has(nearby_id) and not distant_ids.any(func(id): return host._scripted_views.has(id)),
		"cold restore builds against the restored hero's view, not the old camera or every saved actor")
	expect(distant_ids.all(func(id): return s.registry.get_actor(id) != null),
		"culling restored rigs preserves all offscreen actor identities")
	host._startup_ready = true
	var started := Time.get_ticks_usec()
	host._spawn_sector_views(s.registry.ids(), host._scripted_models, host._shadow_items, host._tex_pak_ref)
	print("Bellevue first rig slice: ", Time.get_ticks_usec() - started, " us; rigs=", host._scripted_views.size())
	expect(host._scripted_views.has(nearby_id), "visible trader can render despite older distant actors")
	expect(not distant_ids.any(func(id): return host._scripted_views.has(id)), "ordinary distant traders do not consume frame work")
	# Mounted source setup and the synchronous builds precede each frame wait.
	allow_frames(8000)
	await process_frame
	host._cam.look_at_cell(far)
	host._spawn_sector_views(s.registry.ids(), host._scripted_models, host._shadow_items, host._tex_pak_ref)
	if host._scripted_views.has(nearby_id) and host._scripted_views.has(distant_ids[0]):
		var first: PlayerView = host._scripted_views[nearby_id]
		var second: PlayerView = host._scripted_views[distant_ids[0]]
		expect(first._mesh.mesh == second._mesh.mesh and first._skeleton != second._skeleton
			and first._mesh.skin != second._mesh.skin, "repeated NPCs reuse geometry but keep independent pose owners")
		expect(first._mesh.get_surface_override_material(0) != second._mesh.get_surface_override_material(0),
			"changing one NPC's material cannot recolor another")
	expect(host._scripted_views.has(distant_ids[0]), "previously deferred trader renders when approached")
	allow_frames(8000)
	await process_frame
	host._cam.look_at_cell(near)
	var staged := _trader(s, near + Vector2(1, 0))
	host._sector_rig_deadline = 0
	host._spawn_sector_views(s.registry.ids(), host._scripted_models, host._shadow_items, host._tex_pak_ref, true)
	expect(not host._scripted_views.has(staged), "an expired rig slice publishes no partially built body")
	host._sector_rig_deadline = Time.get_ticks_usec() + 1000000
	host._sector_rig_slice.emit()
	expect(host._scripted_views.has(staged), "resuming rig preparation mounts the complete body")
	var retired := _trader(s, near + Vector2(0, 1))
	host._sector_rig_deadline = 0
	host._spawn_sector_views(s.registry.ids(), host._scripted_models, host._shadow_items, host._tex_pak_ref, true)
	s.registry.despawn(retired)
	host._sector_rig_deadline = Time.get_ticks_usec() + 1000000
	host._sector_rig_slice.emit()
	expect(not host._scripted_views.has(retired), "an actor retired during preparation is never mounted")
	await process_frame
	host.free()
	finish()

func _trader(s: GameSession, cell: Vector2) -> int:
	var id := s.registry.spawn(692, cell, 75, 75)
	s.registry.get_actor(id).native_type = 692
	return id
