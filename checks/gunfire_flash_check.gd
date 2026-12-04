extends "res://checks/check.gd"
## Direct Forward+/Vulkan gate for the type1172 FX_GUNFIRE painter through the
## actual SectorView/FloorView kind12 admission: one additive 24-vertex
## 8-triangle flash from the authored vertex table, mounted GUNFIRE01-04
## texture, zero-direction identity, hard 0.1 s window with no fade,
## retirement just after, and corrupt/foreign packet refusal.
## The packet is authored here; no muzzle producer, audio or light is claimed.
const NativeProjection := preload("res://view/native_actor_shadow.gd")
const GunfireView := preload("res://view/native_gunfire_view.gd")

func _init() -> void:
	super()
	allow_frames(120000)
	_run.call_deferred()


func _run() -> void:
	if not expect(RenderingServer.get_rendering_device() != null,
			"the gunfire flash requires actual RenderingDevice/Vulkan pixels"):
		finish()
		return
	var install := Sacred.find_install()
	if not expect(not install.is_empty()
			and Sacred.Pak.configure_profile(preload("res://formats/mod_manifest.gd").new(install)).is_empty(),
			"mount the owned Gold source"):
		finish()
		return
	var up := Vector3(0.8, 0.6, 0.0).normalized()
	expect(GunfireView.orientation(Vector3.ZERO) == Basis.IDENTITY
		and GunfireView.orientation(Vector3.DOWN) == Basis.IDENTITY,
		"zero and antiparallel directions keep the source's identity matrix")
	expect((GunfireView.orientation(up) * Vector3.UP - up).length() < 1.0e-6
		and (GunfireView.orientation(up * 7.0) * Vector3.UP - up).length() < 1.0e-6,
		"the shortest-arc basis maps (0,1,0) onto the normalized event direction")
	var pak := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	for index in 4:
		expect(Sacred.TextureFormat.find_model_texture(pak,
				"particle_gunfire0%d.tga" % (index + 1)) == 14898 + index,
			"the mounted GUNFIRE0%d texture keeps its source entry" % (index + 1))
	await _mounted_flash(install, pak)
	finish()


func _mounted_flash(install: String, pak: Sacred.Pak) -> void:
	var manifest := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(manifest).is_empty(), manifest.error_text()):
		return
	seed(823)
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	var issue := preload("res://checks/native_item_fixture.gd").bind(session)
	if not expect(issue.is_empty(), "the flash fixture requires the original world and interior: " + issue):
		return
	var tiles := Sacred.Tiles.new(install.path_join("pak/tiles.pak"))
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var interior := session.sim.interior
	var camera := IsoCamera.new()
	var view := SectorView.new()
	view.setup(camera, pak, tiles, world, statics, null, session.native_items(),
		{"objects": false, "interior": interior})
	view.set_settle_mode(true)
	root.add_child(camera)
	camera.set_zoom_index(1)
	root.add_child(view)
	var painter := GunfireView.new()
	var projection := NativeProjection.model_to_port()
	var to_port := func(point: Vector3) -> Vector3: return projection * point
	var hero := session.registry.get_actor(session.player_id)
	var raw: Vector2i = hero.native_movement.world_position
	camera.follow_world(raw)
	var height := NativeProjection.support_height_native(raw,
		interior.cell_data(Movement.native_cell(raw), 0), 0, 0)
	var native := NativeProjection.lattice_to_native(Vector2(raw))
	var center := Vector3(native.x, native.y, height)
	var direction := Vector3(0.8, 0.6, 0.0).normalized()
	for _frame in 300:
		view.stream(0.0)
		await process_frame
		if view.is_settled() and not view.native_corpse_fx_target().has("error"):
			break
	if not expect(view.is_settled() and not view.native_corpse_fx_target().has("error")
			and is_finite(height), "the flash requires a settled displayed floor generation"):
		view.queue_free()
		camera.queue_free()
		await process_frame
		return
	var floor := view._floor_view
	floor._target.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	await process_frame
	await RenderingServer.frame_post_draw
	var control := floor._target.get_texture().get_image()

	# Corrupt and foreign packets are refused before any live state exists.
	var flash := {"id": "gunfire:probe", "raw_position": raw, "position": center,
		"direction": direction, "weapon": 1856, "texture_index": 0, "age": 0.05, "alive": true}
	var bad := flash.duplicate(true)
	bad.erase("direction")
	expect(not painter.sync(view, [bad], pak, to_port).is_empty(),
		"a packet without a direction is refused")
	bad = flash.duplicate(true)
	bad["texture_index"] = 4
	expect(not painter.sync(view, [bad], pak, to_port).is_empty(),
		"a texture index outside GUNFIRE01-04 is refused")
	bad = flash.duplicate(true)
	bad["age"] = -0.01
	expect(not painter.sync(view, [bad], pak, to_port).is_empty(),
		"a packet aged before birth is refused")
	bad = flash.duplicate(true)
	bad["direction"] = Vector3(NAN, 0.0, 0.0)
	expect(not painter.sync(view, [bad], pak, to_port).is_empty(),
		"a non-finite direction is refused")
	bad = flash.duplicate(true)
	bad["alive"] = false
	expect(painter.sync(view, [bad], pak, to_port).is_empty(),
		"an unstarted packet is not admitted and draws nothing")
	expect(view.register_native_corpse_fx({"id": "gunfire:foreign", "type": 1856,
			"raw_position": raw, "support_ref": 0, "layer": 0, "phase_flags20": 0},
			Callable(painter, "draw"), to_port).has("error"),
		"a non-FX item type is refused at the kind12 admission")
	expect(view.register_native_corpse_fx({"id": "gunfire:mangled", "type": 1172,
			"raw_position": raw, "support_ref": 0, "layer": 0, "phase_flags20": 0x10000000},
			Callable(painter, "draw"), to_port).has("error"),
		"a 1172 packet without its event position is refused")
	expect(floor._native_corpse_fx.is_empty() and view._scene_native_corpse_fx.is_empty(),
		"refused packets leave no live floor or admission state")

	# The authored flash, admitted exactly once.
	var admitted := painter.sync(view, [flash], pak, to_port)
	if not expect(admitted.is_empty(), "the authored flash admits through the actual kind12 floor seam: " + admitted):
		view.queue_free()
		camera.queue_free()
		await process_frame
		return
	var receipt: Dictionary = floor._native_corpse_fx.get("gunfire:probe", {})
	expect(receipt.get("phases") == [Vector3i(3, -1, 1)],
		"type1172 admits exactly one base pass-3 phase, never the support fan-out")
	var slots := 0
	for entry: Dictionary in floor._actor_commands:
		if entry.get("kind", "") == "native_corpse_fx" \
				and entry["actor"]["effect"]["id"] == "gunfire:probe":
			slots += 1
	expect(slots == 1 and floor._native_corpse_fx.size() == 1 and painter._textures.size() == 4,
		"one canvas item draws the flash from all four mounted GUNFIRE textures, with no doubled item")
	await process_frame
	await RenderingServer.frame_post_draw
	var lit := floor._target.get_texture().get_image()

	var basis := GunfireView.orientation(direction)
	var scale := 0.7
	var samples := PackedVector3Array([Vector3.ZERO])
	for triangle in range(0, 24, 3):
		samples.append(_visible_local(painter, 0, triangle) * scale)
	var misses := 0
	for offset: Vector3 in samples:
		if not _differs(control, lit, floor._project_native_corpse_fx(center + basis * offset, to_port)):
			misses += 1
	expect(misses == 0, "every one of the 8 authored triangles changes the rendered floor pixels")
	expect(_differs(control, lit, floor._project_native_corpse_fx(center + basis * _visible_local(painter, 0, 12) * scale, to_port)),
		"the flash is drawn at its event world translation")
	# Local (4.3, 26, 0) is covered only by a weapon scale >= 1.04, so staying
	# clear excludes the 1.4/2.0 scales while the 1856 pistol keeps 0.7.
	expect(not _differs(control, lit, floor._project_native_corpse_fx(center + basis * Vector3(4.3, 26, 0), to_port)),
		"the 1856 pistol keeps its authored 0.7 scale, not 1.4 or 2.0")
	expect(not _differs(control, lit, floor._project_native_corpse_fx(center + Vector3(3000, 0, 0), to_port)),
		"nothing is drawn far outside the flash")
	var output := OS.get_environment("CHECK_OUTPUT_ROOT")
	if not output.is_empty():
		expect(control.save_png(output.path_join("gunfire-control.png")) == OK
			and lit.save_png(output.path_join("gunfire-flash.png")) == OK,
			"retain the control and flash frames")

	# Poisoned batches against the already visibly admitted flash: refusal
	# must leave both the live state and the rendered pixels untouched.
	expect(not painter.sync(view, [flash, "not-a-packet"], pak, to_port).is_empty(),
		"a non-dictionary batch element is refused, not coerced by the typed loop")
	var conflict := flash.duplicate(true)
	conflict["direction"] = Vector3.UP
	expect(not painter.sync(view, [flash, conflict], pak, to_port).is_empty(),
		"two conflicting packets for one id are refused before registration")
	var nan_age := flash.duplicate(true)
	nan_age["age"] = NAN
	expect(not painter.sync(view, [nan_age], pak, to_port).is_empty(),
		"a NaN age is refused instead of comparing false everywhere")
	var inf_age := flash.duplicate(true)
	inf_age["age"] = INF
	expect(not painter.sync(view, [inf_age], pak, to_port).is_empty(),
		"an infinite age is refused instead of reading as retirement")
	expect(floor._native_corpse_fx.size() == 1 and view._scene_native_corpse_fx.size() == 1,
		"refused batches leave the admitted flash's live state intact")
	await process_frame
	await RenderingServer.frame_post_draw
	var untouched := floor._target.get_texture().get_image()
	var drift := 0
	for offset: Vector3 in samples:
		var at := floor._project_native_corpse_fx(center + basis * offset, to_port)
		if untouched.get_pixel(int(at.x), int(at.y)) != lit.get_pixel(int(at.x), int(at.y)):
			drift += 1
	expect(drift == 0, "refused batches leave the admitted flash's pixels untouched")

	# The x87 tick compares against the packed f32 0.1 at ds:0x8709C1C
	# (0x3DCCCCCD), strict >: a stored f32(0.1) is still inside the window.
	flash["age"] = 0.1
	expect(painter.sync(view, [flash], pak, to_port).is_empty(),
		"the double 0.1 boundary is still inside the source window")
	flash["age"] = 0.100000001490116119384765625
	expect(painter.sync(view, [flash], pak, to_port).is_empty(),
		"a stored f32(0.1) age is still inside the window, not cut by a hard-coded double")
	await process_frame
	await RenderingServer.frame_post_draw
	var cutoff := floor._target.get_texture().get_image()
	var faded := 0
	for offset: Vector3 in samples:
		var at := floor._project_native_corpse_fx(center + basis * offset, to_port)
		if cutoff.get_pixel(int(at.x), int(at.y)) != lit.get_pixel(int(at.x), int(at.y)):
			faded += 1
	expect(faded == 0, "the flash neither fades nor doubles at the 0.1 s boundary")

	# The first f32 above the packed constant retires without a residue frame.
	flash["age"] = 0.10000000894069671630859375
	expect(painter.sync(view, [flash], pak, to_port).is_empty(),
		"a flash aged past the cutoff leaves the live set")
	expect(not floor._native_corpse_fx.has("gunfire:probe")
		and not view._scene_native_corpse_fx.has("gunfire:probe"),
		"retirement just past the packed f32 cutoff removes the admitted flash")
	await process_frame
	await RenderingServer.frame_post_draw
	var retired := floor._target.get_texture().get_image()
	var residue := 0
	for offset: Vector3 in samples:
		if _differs(control, retired, floor._project_native_corpse_fx(center + basis * offset, to_port)):
			residue += 1
	expect(residue == 0, "nothing is drawn after the source's strict f32 0.1 cutoff")

	# A zero-length direction is reproduced as identity orientation.
	var zero := {"id": "gunfire:zero", "raw_position": raw, "position": center,
		"direction": Vector3.ZERO, "weapon": 1856, "texture_index": 1, "age": 0.05, "alive": true}
	expect(painter.sync(view, [zero], pak, to_port).is_empty(),
		"a zero-length direction is reproduced as identity orientation, not clamped to a default axis")
	await process_frame
	await RenderingServer.frame_post_draw
	var identity := floor._target.get_texture().get_image()
	var zero_drawn := 0
	for triangle in range(0, 24, 3):
		var offset := _visible_local(painter, 1, triangle) * scale
		if _differs(control, identity, floor._project_native_corpse_fx(center + offset, to_port)):
			zero_drawn += 1
	expect(zero_drawn == 8 and floor._native_corpse_fx.size() == 1,
		"the zero-direction flash draws all 8 triangles with the identity orientation")
	expect(painter.sync(view, [], pak, to_port).is_empty() and floor._native_corpse_fx.is_empty(),
		"clearing the live list retires every flash")
	view.queue_free()
	camera.queue_free()
	await process_frame
	print("gunfire_flash_check\tOK\ttriangles=8\tphase=(3,-1,1)\tcutoff=0.1")


func _differs(before: Image, after: Image, at: Vector2) -> bool:
	var x := int(at.x)
	var y := int(at.y)
	if x < 0 or y < 0 or x >= before.get_width() or y >= before.get_height():
		return false
	return before.get_pixel(x, y) != after.get_pixel(x, y)


## An interior sample point of one authored triangle whose texel is bright in
## the selected mounted texture, so a changed pixel proves that triangle drew.
func _visible_local(painter: RefCounted, texture_index: int, triangle: int) -> Vector3:
	var image: Image = painter._textures[texture_index].get_image()
	var a: Vector3 = painter.LOCAL[triangle]
	var b: Vector3 = painter.LOCAL[triangle + 1]
	var c: Vector3 = painter.LOCAL[triangle + 2]
	var ua: Vector2 = painter.UVS[triangle]
	var ub: Vector2 = painter.UVS[triangle + 1]
	var uc: Vector2 = painter.UVS[triangle + 2]
	var best := (a + b + c) / 3.0
	var brightest := _luminance(image, (ua + ub + uc) / 3.0)
	for step: Vector2 in [Vector2(0.2, 0.2), Vector2(0.6, 0.2), Vector2(0.2, 0.6),
			Vector2(0.45, 0.45), Vector2(0.7, 0.1), Vector2(0.1, 0.7)]:
		var value := _luminance(image, ua + (ub - ua) * step.x + (uc - ua) * step.y)
		if value > brightest:
			best = a + (b - a) * step.x + (c - a) * step.y
			brightest = value
	return best


func _luminance(image: Image, uv: Vector2) -> float:
	var color := image.get_pixel(
		clampi(int(uv.x * image.get_width()), 0, image.get_width() - 1),
		clampi(int(uv.y * image.get_height()), 0, image.get_height() - 1))
	return maxf(color.r, maxf(color.g, color.b))
