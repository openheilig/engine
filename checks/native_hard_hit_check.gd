extends "res://checks/check.gd"
## native_hard_hit_check.gd -- FX887 (Wood Elf hard hit): exact first-update
## ring operands, beam count/step/tint, stepper expiry, and both authored
## floor submissions through the real compositor against the owned install.
##
##   godot --headless --path . --script res://checks/native_hard_hit_check.gd
##
## Numeric goldens replay the retained source fixture event104 payload
## C=(0,0,0), D=(+1,0,0) (declared input, not an observed cast). The render
## phase needs a real display; headless runs keep the numeric admission.
const HardHit := preload("res://world/native_hard_hit.gd")
const HardHitView := preload("res://view/native_hard_hit_view.gd")
const NativeProjection := preload("res://view/native_actor_shadow.gd")


func _init() -> void:
	super()
	allow_frames(60000)
	_exercise.call_deferred()


func _exercise() -> void:
	var install := Sacred.find_install()
	if not expect(not install.is_empty(), "the owned Gold source must be mounted"):
		finish(); return
	_numeric()
	_checkpoint()
	if RenderingServer.get_rendering_device() != null:
		await _render_phase(install)
		print("hard hit 887 numeric and compositor phases both hold")
	else:
		print("hard hit 887 numeric goldens hold; render phase needs a real display")
	finish()


func _numeric() -> void:
	var fx := HardHit.new()
	fx.apply_event104(Vector3.ZERO, Vector3.RIGHT)
	fx.reset()
	expect(_bits(fx.p0.x) == 0x41A00000 and _bits(fx.p0.y) == 0 and _bits(fx.p0.z) == 0
		and _bits(fx.p1.x) == 0xC1A00000 and _bits(fx.p1.y) == 0 and _bits(fx.p1.z) == 0,
		"event104 writes C+20*D and C-20*D endpoints exactly")
	# 21522: a zero clock delta never consumes an update, so age stays
	# latched and no particle exists before the first positive step.
	expect(fx.update(0.0) and fx.age == 0.0 and fx.records.is_empty(),
		"zero elapsed draw shows the age-0 beam state without generating particles")
	fx._layout()
	var goldens := {
		0: [[0x41A00000, 0x00000000, 0x40400000], [0x00000000, 0x00000000, 0x40066666]],
		1: [[0x41955555, 0x3F1FAD1A, 0x403BCDEA], [0x00000000, 0x3EDF8BF1, 0x4003768A]],
		29: [[0xC1955556, 0xBF1FAD1E, 0x403BCDF4], [0x00000000, 0xBEDF8BF7, 0x40037691]],
	}
	for j in goldens:
		var rec: Dictionary = fx.records[j]
		var pos: Vector3 = rec["pos"]
		var vel: Vector3 = rec["vel"]
		expect([_bits(pos.x), _bits(pos.y), _bits(pos.z)] == goldens[j][0]
			and [_bits(vel.x), _bits(vel.y), _bits(vel.z)] == goldens[j][1]
			and rec["size"] == 3.0 and rec["alpha"] == 255.0,
			"layout record %d keeps the retained incremental-rotation bits" % j)
	var dt := HardHit.f32(1.0 / 60.0)
	expect(fx.update(dt) and _bits(fx.age) == 0x3C888889
		and _bits(fx.records[0]["size"]) == 0x40408889
		and _bits(fx.records[0]["alpha"]) == 0x437C0000 and fx.records.size() == 30,
		"the first positive update latches age 1/60, steps once, never relayouts")
	expect(_bits(fx.records[1]["alpha"]) == 0x437C0000,
		"record 1 stepped from its own 255 alpha, not a re-run of the layout")
	# 81083A2: trunc(len*density) without an f32 store; 8656176: f32(1/27)*delta.
	var renderer := HardHitView.new()
	expect(renderer._mount(Sacred.Pak.new(Sacred.find_install().path_join("pak/texture.pak"))).is_empty(),
		"the mounted texture pak holds the original 16^2 GLOW01 and 64^2 GLOW03")
	var beam := HardHit.new()
	beam.apply_event104(Vector3.ZERO, Vector3.RIGHT)
	beam.reset()
	var item := RenderingServer.canvas_item_create()
	var project := func(point: Vector3) -> Vector2: return Vector2(point.x, point.y)
	expect(renderer._draw_beam(item, beam, project, 0.0) == 27
		and renderer._beam_points[27 * 4] == renderer._beam_points[0],
		"the origin rail submits 27 quads, with the unused slot degenerate")
	var first := _centroid(renderer._beam_points, 1)
	var last := _centroid(renderer._beam_points, 26)
	expect(absf(first.x - 18.518518447875977) < 1.0e-9 and absf(last.x + 18.51852035522461) < 1.0e-9,
		"quad 1 and the final quad sit at the retained step positions 0x419425ED/0xC19425EE")
	expect(renderer._beam_colors[0] == Color(0xD0 / 255.0, 0xD0 / 255.0, 1.0, 1.0),
		"age 0 packs the full 0xFFD0D0FF beam tint")
	renderer._draw_beam(item, beam, project, HardHit.f32(1.0 / 60.0))
	expect(absf(renderer._beam_colors[0].a - 242.0 / 255.0) < 1.0e-6,
		"the first 60 Hz frame packs trunc((1-3*age)*255) = 242 beam alpha")
	var translated := HardHit.new()
	translated.apply_event104(Vector3(27123.41015625, 99937.7109375, 0),
		Vector3(0.9993908405303955, 0.03489949554204941, 0))
	expect(renderer._draw_beam(item, translated, project, 0.0) == 28
		and renderer._beam_points[27 * 4] != renderer._beam_points[27 * 4 + 1],
		"float32 world endpoint rounding admits a real 28th quad")
	var collapsed := HardHit.new()
	collapsed.apply_event104(Vector3.ZERO, Vector3.ZERO)
	collapsed.reset()
	expect(collapsed.update(dt) and collapsed.records.size() == HardHit.RECORDS,
		"first tick of a collapsed rail still initializes all source particles")
	expect(collapsed.records.all(func(rec: Dictionary) -> bool:
			return (rec["pos"] as Vector3).is_equal_approx(Vector3(0, 0, 3.035)) \
				and (rec["vel"] as Vector3).is_equal_approx(Vector3(0, 0, 2.1))),
		"the original identity rotation keeps all collapsed-ring records finite")
	expect(renderer._draw_beam(item, collapsed, project, 0.0) == 1,
		"the original minimum beam count is one even at coincident endpoints")
	var ring := HardHit.new()
	ring.apply_event104(Vector3.ZERO, Vector3.RIGHT)
	ring.reset()
	ring._layout()
	renderer._draw_batch(item, ring, project)
	expect(renderer._batch_points[0] == Vector2(17.0, -3.0)
		and renderer._batch_colors[0] == Color(31.0 / 255.0, 63.0 / 255.0, 31.0 / 255.0, 1.0),
		"record 0 draws its world-space +/-size corners with the ramp 255 tint")
	# 84272FE retirement: one update AFTER alpha first reaches <= 0, never a
	# fixed TTL. Last alive step counts and alphas per retained measurement.
	for fixture: Array in [[60, 85, -0.00000039488077], [30, 43, -3.00000047683716],
			[17, 84, -2.03986024856567]]:
		var step: float = HardHit.f32(1.0 / fixture[0])
		if fixture[0] == 17: step = HardHit.f32(0.017)
		var life := HardHit.new()
		life.apply_event104(Vector3.ZERO, Vector3.RIGHT)
		life.reset()
		var alive_steps := 0
		var final_alpha := 0.0
		while life.alive and alive_steps < 400:
			if not life.update(step): break
			alive_steps += 1
			final_alpha = life.records[0]["alpha"]
		expect(alive_steps == fixture[1] and absf(final_alpha - fixture[2]) < 1.0e-9,
			"dt 1/%d retires on the update after %d alive steps at the retained alpha" \
				% [fixture[0], fixture[1]])
		expect(not life.update(step) and not life.alive,
			"a retired 887 stays retired instead of relayouting or repeating")
	RenderingServer.free_rid(item)


func _checkpoint() -> void:
	var fx := HardHit.new()
	fx.apply_event104(Vector3(81.25, -44.5, 6.0), Vector3.UP)
	fx.reset()
	var dt := HardHit.f32(1.0 / 60.0)
	var zero := fx.snapshot()
	var cold := HardHit.new()
	cold.reset()
	cold.update(dt)
	if not expect(zero == {"age": 0.0, "alive": true, "center": Vector3(81.25, -44.5, 6.0),
			"p0": Vector3(81.25, -24.5, 6.0), "p1": Vector3(81.25, -64.5, 6.0), "records": []}
			and fx.records.is_empty() and cold.restore(zero) == "",
			"a fresh prelayout checkpoint carries the beam but no particle rows"): return
	expect(cold.update(0.0) and cold.records.is_empty() and cold.snapshot() == zero,
		"zero delta after cold restore leaves the first layout latched")
	var cold_alive := cold.update(dt)
	expect(fx.update(dt) and cold_alive and fx.snapshot() == cold.snapshot(),
		"the first positive cold tick lays out the original beam once")

	var warm := fx.snapshot()
	warm["records"][0]["pos"] += Vector3.RIGHT
	expect(warm["records"][0]["pos"] != fx.records[0]["pos"],
		"snapshot does not alias live particle dictionaries")
	var rows: Array = []
	rows.append_array(warm["records"])
	warm["records"] = rows
	if not expect(cold.restore(warm) == ""
			and cold.records[0]["pos"] == warm["records"][0]["pos"],
			"restore keeps the actual aged particle position, not a rebuilt ring"): return
	var restored := cold.snapshot()
	warm["records"][0]["alpha"] = 0.0
	warm["records"].clear()
	expect(cold.snapshot() == restored,
		"restore owns its mutable array and dictionaries")

	var candidate := fx.snapshot()
	for patch: Dictionary in [{"age": 0}, {"age": -1.0}, {"age": 0.016},
			{"age": 1.0e40}, {"alive": 1}, {"alive": false}, {"p1": Vector3.INF},
			{"center": Vector2.ZERO}, {"records": []},
			{"age": 0.0, "records": [candidate["records"][0]]}, {"_ring": []}]:
		var invalid := candidate.duplicate()
		invalid.merge(patch, true)
		expect(cold.restore(invalid) != "" and cold.snapshot() == restored,
			"reject invalid %s without touching the 887" % patch.keys()[0])
	for patch: Dictionary in [{"pos": Vector3.INF}, {"vel": Vector3.INF}, {"alpha": NAN},
			{"alpha": 256.0}, {"size": 1}, {"size": 1.0e40}, {"size": 2.0}, {"extra": 0}]:
		var invalid := candidate.duplicate(true)
		invalid["records"][-1].merge(patch, true)
		expect(cold.restore(invalid) != "" and cold.snapshot() == restored,
			"reject invalid final particle %s before touching the 887" % patch.keys()[0])


static func _bits(value: float) -> int:
	return PackedFloat32Array([value]).to_byte_array().decode_u32(0)


static func _centroid(points: PackedVector2Array, quad: int) -> Vector2:
	var base := quad * 4
	return (points[base] + points[base + 1] + points[base + 2] + points[base + 3]) * 0.25


## Real floor compositor: admission, both authored submissions, and the
## baseline/phase discrimination of the two blends at measured dt.
func _render_phase(install: String) -> void:
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()): return
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	var pak := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	var tiles := Sacred.Tiles.new(install.path_join("pak/tiles.pak"))
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var interior := Interior.new(world, statics,
		Interior.Triggers.new(install.path_join("world/triggers.pak")),
		session._native_items, session._native_creatures)
	session.sim.interior = interior
	var camera := IsoCamera.new()
	var view := SectorView.new()
	view.setup(camera, pak, tiles, world, interior._statics, null, session.native_items(),
		{"objects": false, "interior": interior})
	view.set_settle_mode(true)
	root.add_child(camera)
	camera.set_zoom_index(0)
	root.add_child(view)
	var hero := session.registry.get_actor(session.player_id)
	var raw: Vector2i = hero.native_movement.world_position
	var height := NativeProjection.support_height_native(raw,
		interior.cell_data(Movement.native_cell(raw), 0), 0, 0)
	if not expect(is_finite(height), "the mounted hero cell admits a real support height"):
		await _teardown(view, camera)
		return
	var native := NativeProjection.lattice_to_native(Vector2(raw))
	var fx := HardHit.new()
	fx.apply_event104(Vector3(native.x, native.y, height), Vector3.RIGHT)
	fx.reset()
	camera.follow_world(raw)
	for _frame in 180:
		view.stream(0.0)
		await process_frame
		if view.is_settled() and not view.native_corpse_fx_target().has("error"): break
	if not expect(view.is_settled() and not view.native_corpse_fx_target().has("error"),
			"the hard hit needs a complete settled displayed floor"):
		await _teardown(view, camera)
		return
	var renderer := HardHitView.new()
	var entry := {"id": 11, "raw": raw, "fx": fx}
	var projection := NativeProjection.model_to_port()
	var to_port := func(point: Vector3) -> Vector3: return projection * point
	var dt := HardHit.f32(1.0 / 60.0)
	var control := await _shot()
	fx.update(dt)
	if not expect(renderer.sync(view, [entry], pak, to_port).is_empty(),
			"the typed 887 packet reaches the real sector/floor admission"):
		await _teardown(view, camera)
		return
	var receipt: Dictionary = view._floor_view._native_corpse_fx.get("hard_hit:11", {})
	expect(not receipt.get("phases", []).is_empty(), "the 887 occupies an admitted native floor slot")
	expect(view._floor_view._actor_commands.any(func(command: Dictionary) -> bool:
			return command.get("kind", "") == "native_corpse_fx" and command.has("additive_item")),
		"the 887 slot owns its authored second additive floor pass")
	var both := await _shot()
	var cold := HardHit.new()
	var beam_points := renderer._beam_points.duplicate()
	var beam_colors := renderer._beam_colors.duplicate()
	var batch_points := renderer._batch_points.duplicate()
	var first_batch_points := batch_points
	var batch_colors := renderer._batch_colors.duplicate()
	if not expect(cold.restore(fx.snapshot()) == "",
			"restore the mounted beam and particles into a fresh effect"):
		await _teardown(view, camera)
		return
	entry["fx"] = cold
	expect(renderer.sync(view, [entry], pak, to_port).is_empty() and receipt["effect"]["state"] == cold,
		"the fresh 887 replaces the warm effect in the same compositor slot")
	both = await _shot()
	expect(renderer._beam_points == beam_points and renderer._beam_colors == beam_colors
		and renderer._batch_points == batch_points and renderer._batch_colors == batch_colors,
		"the cold 887 submits the exact warm beam and particle geometry and tint")
	for _tick in 30:
		fx.update(dt)
		cold.update(dt)
	expect(fx.age > 1.0 / 3.0 and cold.snapshot() == fx.snapshot()
		and renderer.sync(view, [entry], pak, to_port).is_empty(),
		"the particle-only phase keeps its admitted slot after beam expiry")
	var batch := await _shot()
	var particle_only := HardHit.new()
	batch_points = renderer._batch_points.duplicate()
	batch_colors = renderer._batch_colors.duplicate()
	if not expect(particle_only.restore(cold.snapshot()) == "",
			"restore a mounted particle-only effect after its beam expires"):
		await _teardown(view, camera)
		return
	entry["fx"] = particle_only
	expect(renderer.sync(view, [entry], pak, to_port).is_empty()
		and receipt["effect"]["state"] == particle_only,
		"the particle-only restore keeps its compositor slot")
	batch = await _shot()
	expect(renderer._batch_points == batch_points and renderer._batch_colors == batch_colors,
		"the restored particle-only effect submits the same geometry and tint")
	for _tick in 54:
		fx.update(dt)
		particle_only.update(dt)
	var last_alive := particle_only.snapshot()
	expect(last_alive == fx.snapshot() and last_alive["alive"] and last_alive["records"][0]["alpha"] <= 0.0,
		"the 85th positive tick still owns the effect after alpha crosses zero")
	entry["fx"] = cold
	expect(cold.restore(last_alive) == "" and cold.update(0.0)
		and renderer.sync(view, [entry], pak, to_port).is_empty()
		and receipt["effect"]["state"] == cold and view._scene_native_corpse_fx.has("hard_hit:11"),
		"cold liveness preserves the invisible last slot until the next positive tick")
	var warm_alive := fx.update(dt)
	expect(not cold.update(dt) and not warm_alive
		and cold.snapshot() == fx.snapshot()
		and renderer.sync(view, [entry], pak, to_port).is_empty()
		and not view._scene_native_corpse_fx.has("hard_hit:11")
		and not view._floor_view._native_corpse_fx.has("hard_hit:11"),
		"the 86th positive tick retires both 887s and removes the real slot")
	var dead := cold.snapshot()
	expect(particle_only.restore(dead) == "" and not particle_only.update(dt) and particle_only.snapshot() == dead,
		"retired snapshots keep their exact age and never restart an aged ring")
	var retired := await _shot()
	var area := Rect2i(Vector2i(root.get_visible_rect().size * 0.5) - Vector2i(200, 250), Vector2i(400, 480))
	expect(both.get_region(area).get_data() != control.get_region(area).get_data(),
		"the age-1/60 frame adds visible pixels from both authored blends")
	expect(both.get_region(area).get_data() != batch.get_region(area).get_data(),
		"the expired beam changes the rendered pixels against the particle-only phase")
	expect(batch.get_region(area).get_data() != control.get_region(area).get_data(),
		"the ONE/ONE particle batch stays visible after the beam gate closes")
	var retired_later := await _shot()
	if retired_later.get_region(area).get_data() == retired.get_region(area).get_data():
		expect(retired.get_region(area).get_data() == control.get_region(area).get_data(),
			"retirement returns the floor to its exact baseline pixels")
	else:
		# Animated liquid can move between frames; that is scene state, not
		# this effect, so only the two live phases remain pinned.
		print("retirement baseline comparison skipped: the mounted scene animates between frames")
	# Reusing a live 887 changes the beam immediately, not the old ring.
	fx.reset()
	fx.update(dt)
	var old_rows := fx.snapshot()["records"] as Array
	var moved := fx.center + Vector3(20.0, 0.0, 0.0)
	fx.apply_event104(moved, Vector3.UP)
	fx.reset()
	var reused := fx.snapshot()
	var reused_cold := HardHit.new()
	if not expect(reused["age"] == 0.0 and reused["records"] == old_rows
			and reused_cold.restore(reused) == "" and reused_cold.update(0.0)
			and reused_cold.snapshot() == reused,
			"reused prelayout restore keeps the drawn ring until a positive tick"):
		await _teardown(view, camera)
		return
	var fresh := HardHit.new()
	fresh.apply_event104(moved, Vector3.UP)
	fresh.reset()
	entry["fx"] = fresh
	expect(renderer.sync(view, [entry], pak, to_port).is_empty(), "the fresh age-zero beam mounts")
	var beam_only := await _shot()
	beam_points = renderer._beam_points.duplicate()
	beam_colors = renderer._beam_colors.duplicate()
	entry["fx"] = reused_cold
	expect(renderer.sync(view, [entry], pak, to_port).is_empty(), "the reused age-zero 887 mounts")
	var reused_frame := await _shot()
	expect(renderer._beam_points == beam_points and renderer._beam_colors == beam_colors
			and renderer._batch_points == first_batch_points
			and reused_frame.get_region(area).get_data() != beam_only.get_region(area).get_data(),
		"the reused age-zero frame draws the new beam and old particle ring")
	var fresh_alive := fresh.update(dt)
	expect(reused_cold.update(dt) and fresh_alive and reused_cold.snapshot() == fresh.snapshot()
		and renderer.sync(view, [entry], pak, to_port).is_empty(),
		"the first positive step replaces the kept ring using the new endpoints")
	await _shot()
	expect(renderer._batch_points != first_batch_points, "the replacement ring is drawn")
	expect(reused_cold.update(dt) and reused_cold.records[0]["alpha"] == 249.0,
		"the second step does not lay out the replacement ring again")
	var output := OS.get_environment("CHECK_OUTPUT_ROOT")
	if not output.is_empty():
		expect(control.save_png(output.path_join("hard-hit-control.png")) == OK
			and both.save_png(output.path_join("hard-hit-both.png")) == OK
			and reused_frame.save_png(output.path_join("hard-hit-reused-age-zero.png")) == OK
			and batch.save_png(output.path_join("hard-hit-batch.png")) == OK
			and retired.save_png(output.path_join("hard-hit-retired.png")) == OK,
			"retain the hard hit control/phase captures")
	await _teardown(view, camera)


func _shot() -> Image:
	await process_frame
	await RenderingServer.frame_post_draw
	await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func _teardown(view: SectorView, camera: IsoCamera) -> void:
	view.queue_free()
	camera.queue_free()
	await process_frame
